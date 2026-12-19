# FRU 多设备选择与 board/product 字段修改 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 FRU 工具能按设备（0/1-4/9/13/14/15/16）查看与修改 board/product 字段，写入走镜像改写，并用本地 SN 身份链把改 SN 前后的备份串成同一台设备。

**Architecture:** 脚本层把 IPMI 通道全部参数化到 `-FruId`，停用会崩溃的 `fru edit`，改为「`fru read` 镜像 → 纯函数解析/改写 → `fru write` → 回读镜像校验」；备份身份改由新增 `scripts/H3C-Fru-Identity.ps1`（`fru-identity.json`）维护，GUI 只读该注册表与 sidecar 元数据。GUI 主窗口顶部新增设备下拉，Show/Set/Restore 统一改用可变的 `CurrentDeviceId`。

**Tech Stack:** PowerShell 5.1（脚本、mock ipmitool、测试）、.NET 8 + WPF + HandyControl + xunit（GUI）。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-14-fru-multi-device-design.md`

## Global Constraints

- 所有 `.ps1` 必须 UTF-8 **带 BOM**（PS5 中文与中文注释依赖 BOM）。新建脚本用 `[IO.File]::WriteAllText($p, $text, (New-Object System.Text.UTF8Encoding($true)))` 落盘；Edit 工具编辑既有文件不改 BOM。
- **禁止删除或改名任何既有备份文件**；迁移只登记 + 写 sidecar。
- 禁止置空字段（复用 `Test-IpmiFruValue`：非空、ASCII 0x20-0x7E、≤63 字节）；允许改短。
- 写入顺序固定：`fru read` → 本地备份 → 改写 → 自检 → `fru write` → 再 `fru read` 回读比对；失败必须 `fru write` 备份回滚。
- 字段契约不变：`result.fields` 仍 12/13 键，不暴露两个 FRU File ID。
- 命令行兼容：`-DeviceId` 不传为 `-1`；IPMI 内部统一用 `$targetFruId = if ($DeviceId -ge 0) { $DeviceId } else { 0 }`。
- 测试入口：脚本 `powershell -NoProfile -ExecutionPolicy Bypass -File tests/<file>.ps1`；全量/过滤 `tests/run-all.ps1 -Filter 'test-fru-*'`；GUI `dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj`。
- 新增脚本测试文件必须登记到 `tests/run-all.ps1` 的 `$script:testFiles`。
- 执行方式：每个任务由独立 subagent 实现，完成后由新 reviewer 复查通过再进入下一任务；结尾整支复查。

## Review Focus

1. **写错设备**：下拉选 9、实际写到 15（或校验读的是别的设备）。每个 IPMI 函数必须显式带 `-FruId`；回读必须用同一 `FruId`。
2. **镜像写坏**：改写后头部/区校验和错误、product 区偏移未重算、multi 区丢失，`fru write` 后设备 FRU 不可读。
3. **SN 改动后备份失联或错误关联**：改 SN 后旧备份找不到；或把 PSU 的备份关联到 RISERA；同一 SN 被两个身份占用。
4. **旧备份迁移重复/篡改**：重复执行重复登记、改文件名、删文件。
5. **区不存在时崩溃或臆造字段**：PSU 无 product 区、board 区字段数少于 4 时臆造空字段或抛裸异常。

---

### Task 1: 测试基建（FRU 镜像夹具 + mock ipmitool 多设备）

**Files:**
- Create: `tests/fru-fixtures.ps1`
- Modify: `tests/mock-ipmitool.ps1`（整体重写）
- Modify: `tests/mock-ipmitool.cmd`（若参数透传不需要改动则跳过）
- Test: `tests/test-fru-mock.ps1`（新建）

**Interfaces:**
- Produces（供后续所有脚本测试使用）：
  - `New-FruImageBytes -Board <hashtable> -Product <hashtable> -Chassis <hashtable> [-MultiRecord <byte[]>] [-Length <int>=256]` → `[byte[]]`；hashtable 键为字段索引 `0..n`，值为 string 或 `[byte[]]`；`-Product $null` 表示无 product 区，`-Chassis $null` 无 chassis 区。
  - `New-MockIpmiStateJson -Devices <array>` → `[string]`；元素 `@{ Id=<int>; Name=<string>; Image=<byte[]> }`，输出无 BOM JSON：`{ "devices": [ { "id":9, "name":"RISERA", "image":"<base64>" } ], "failWrite":false, "corruptWrite":false, "writeCount":0 }`。
- mock 行为契约：
  - `fru print`（无 id）→ 按 id 升序输出每段 `FRU Device Description : <name> (ID <id>)` + 12 行 `Board Mfg` 等标签（格式与旧 mock 一致：`' {0,-22}: {1}'`，空值两个空格）。
  - `fru print <id>` → 单段；id 不存在 → stderr + exit 1。
  - `fru read <id> <file>` → 写出该设备镜像原始字节。
  - `fru write <id> <file>` → 长度必须等于当前镜像长度；`failWrite=true` → stderr + exit 1 且不改状态；`corruptWrite=true` → 写入前把镜像 board 区第一个字段的首字节改成 `'X'`；成功后 `writeCount++`。
  - `fru edit ...` → 不再支持，stderr `fru edit is not supported` + exit 1。
  - `raw 0x0a 0x10 [id]` → 输出 `' <len低字节hex> <len高字节hex>'`（缺 id 视为 0）。
  - mock 自带 FRU 解码：按头部偏移读 chassis/board/product 的 ASCII 字段，标签映射与产品 `$IpmiPrintLabels` 一致。

- [ ] **Step 1: 写失败测试 `tests/test-fru-mock.ps1`**

复用 `tests/test-helpers.ps1` 的 `Assert-Equal`。用例：
```powershell
# 1) 夹具构造：256B、board 4 字段、product 6 字段
$img = New-FruImageBytes -Board @{0='Inspur';1='RI';2='RIR401GN0534A01';3='GZRI-03405-102'} `
                         -Product @{0='Inspur';1='Server';2='PN-1';3='V1';4='PSN-1';5='TAG'} -Length 256
Assert-Equal $img.Length 256 -Msg '夹具长度'
Assert-Equal ([int]$img[0]) 1 -Msg '头部版本应为 1'
Assert-Equal (([int]$img[7] + ($img[0..6] | Measure-Object -Sum).Sum) % 256) 0 -Msg '头校验和自洽'
# 2) mock print 多设备：dev0 与 dev9 两段，名称与字段正确
# 3) mock read/write：read 出 256B；write 后 print 显示新值；writeCount=1
# 4) write 长度不符 / failWrite → exit 1 且原镜像不变
# 5) corruptWrite → write 成功但 print 的 Board Mfg 首字符为 X
# 6) raw 0x0a 0x10 0x09 → 解析出的 size = 该设备镜像长度
```

- [ ] **Step 2: 运行确认失败**

`powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-mock.ps1` → 报 `New-FruImageBytes 无法识别`。

- [ ] **Step 3: 实现 `tests/fru-fixtures.ps1` 与重写 `tests/mock-ipmitool.ps1`**

编码规则（夹具）：区版本 1、区长度按 8 字节对齐、字段 `0xC0|len` + ASCII、`0xC1` 结束、末字节为区和补码；头部 `[0]=1`、`[1..5]` 为 internal/chassis/board/product/multi 偏移 ÷8（无区为 0）、`[7]` 为 `[0..6]` 和的补码；`-Length` 不足时报错，多余填 `0xFF`。
mock 的 `fru print` 字段标签与顺序直接复制旧 mock 的 `$labels` 有序表。

- [ ] **Step 4: 运行测试通过**

`powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-mock.ps1` → 全 PASS。

- [ ] **Step 5: 登记测试并提交**

`tests/run-all.ps1` 的 `$script:testFiles` 中 `'test-fru.ps1'` 前插入 `'test-fru-mock.ps1'`。

```bash
git add tests/fru-fixtures.ps1 tests/mock-ipmitool.ps1 tests/test-fru-mock.ps1 tests/run-all.ps1
git commit -m "test(fru): mock ipmitool 支持多设备与真实二进制镜像"
```

---

### Task 2: FRU 镜像解析与改写（纯函数）

**Files:**
- Modify: `scripts/H3C-IpmiFru.ps1`（在 `Get-IpmiFruDeviceSize` 之后新增）
- Test: `tests/test-fru-image.ps1`（新建，登记 run-all）

**Interfaces:**
- Produces:
  - `Get-IpmiFruImageModel -Bytes <byte[]>` → `[pscustomobject]@{ Version; Offsets=@{Internal;Chassis;Board;Product;Multi}; Board=$null|<pscustomobject>{Offset;Length;Version;Language;MfgDate=[byte[]];Fields=[System.Collections.Generic.List[byte[]]]}; Product=$null|<同上无 MfgDate> }`。格式不支持时 throw，消息含 `不支持该 FRU 格式` 或 `校验和`。
  - `Get-IpmiFruImageValues -Bytes <byte[]>` → `[ordered]` 12 友好键 → 字符串（缺失为 `''`）。
  - `New-IpmiFruPatchedImage -Bytes <byte[]> -FieldValues <hashtable>` → `[byte[]]`（长度与输入相同）。`-FieldValues` 键用 `$script:IpmiFieldMap` 的友好键（`board_manufacturer` 等）。
  - `Assert-IpmiFruImageIntegrity -Bytes <byte[]>` → `$true` 或 throw。
- 依赖 Task 1 的 `New-FruImageBytes` 造夹具。

- [ ] **Step 1: 写失败测试 `tests/test-fru-image.ps1`**

```powershell
# a) 解析：board 4 字段 / product 6 字段读回值正确，Offsets.Board=8、Offsets.Product=board+boardLen
# b) 改短 board_serial_number（'RIR401GN0534A01' → 'N/A'）：长度不变、Get-IpmiFruImageValues 回读 'N/A'、
#    Assert-IpmiFruImageIntegrity 通过、Offsets.Product 前移、product 字段值不变
# c) 改长 board_manufacturer（'Inspur' → 'Inspur Technologies'）：同上，product 后移
# d) 只改 product_name：board 区字节逐字节不变
# e) -Product $null 的镜像改 board 字段：成功后 header[4] 仍为 0
# f) 含 multi 区镜像：改 board 后，原 multi 区字节序列在新镜像中完整出现（比较子序列）
# g) 字段加长导致超过 -Length：throw 消息含 '超过'
# h) 非 ASCII 值（'中文'）/ 空值：throw（复用 Test-IpmiFruValue 消息）
# i) board 区只有 2 个字段时改 board_part_number：throw 消息含 '没有第 3 个字段'
# j) 手工破坏 board 区校验和后解析：throw 消息含 '校验和'
```

- [ ] **Step 2: 运行确认失败**

`powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-image.ps1` → 函数未定义。

- [ ] **Step 3: 实现三个函数**

`Get-IpmiFruImageModel`：头 8 字节；偏移 = `byte*8`；校验 `internal ≤ chassis ≤ board ≤ product ≤ multi`（0 表示缺区，跳过比较）；每区 `< areaEnd` 且版本=1；board 字段自 `off+6`、product 自 `off+3`；读到 `0xC1` 或区尾结束；字段类型非 `0xC0` 视为不支持；区校验和 mod 256 必须为 0。
`New-IpmiFruPatchedImage`：先 `Test-IpmiFruValue` 逐值校验 → 解析模型 → 重建目标区（保留版本/语言/board 日期，按索引替换字段，**字段个数按实际个数重建，不补空字段**，目标索引越界时 throw `board 区没有第 N 个字段`）→ 组装 `[0, boardOff)` + 新 board + 新 product + 原 multi 尾部（`oldMulti..len-1` 整段）→ 超长 throw → 回填 header[3]/[4]/[5]（÷8）与 header[7] → `Assert-IpmiFruImageIntegrity` → 返回。
`Assert-IpmiFruImageIntegrity`：头校验和、偏移递增、各区版本与区校验和。

- [ ] **Step 4: 运行测试通过**

同 Step 2 命令 → 全 PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-IpmiFru.ps1 tests/test-fru-image.ps1 tests/run-all.ps1
git commit -m "feat(fru): 新增 FRU 镜像解析与 board/product 区间改写"
```

---

### Task 3: IPMI 通道 FruId 贯通与设备枚举

**Files:**
- Modify: `scripts/H3C-IpmiFru.ps1`（`Get-IpmiFruFields`、`Get-IpmiFruDeviceSize`、`Backup-IpmiFruImage`、`Restore-IpmiFruImage`、`Merge-IpmiFruValues`、`Initialize-IpmiFruSession`）
- Modify: `scripts/H3C-FRU.ps1`（传递 `$targetFruId`；恢复分支）
- Test: `tests/test-fru-ipmi.ps1`（改造现有用例为多设备 mock）

**Interfaces:**
- Produces:
  - `Get-IpmiFruFields -FruId <int> = 0` → `[ordered]` 12 友好键。
  - `Get-IpmiFruDeviceSize -FruId <int> = 0` → `[int]` 或 `$null`（`raw 0x0a 0x10 <id>` 前两字节小端）。
  - `Get-IpmiFruDeviceList` → `[pscustomobject[]]`，每项 `@{ id; name; boardMfg; boardProduct; boardSerial; productMfg; productName; productSerial }`；名称正则 `^FRU Device Description\s*:\s*(?P<name>.*?)\s*\((?:ID\s+(?P<id>\d+))(?:,\s*LUN\s+\d+)?\)`；无字段段仍返回 id/name（字段为 `''`）。
  - `Get-IpmiFruDeviceName -FruId <int>` → 设备名，取不到返回 `'System'`（会话内缓存 `$script:IpmiDeviceListCache`，`Reset-IpmiFruSession`/`Initialize-IpmiFruSession` 清缓存）。
  - `Initialize-IpmiFruSession ... -FruId <int> = 0`：连通性验证用 `Get-IpmiFruFields -FruId $FruId`。
  - `Merge-IpmiFruValues -Fru <obj> -FruId <int> = 0 -DeviceName <string> = ''`：`Fru` 为 `$null` 时 device.id 用 `-FruId`、device.name 用 `-DeviceName`。
  - `Backup-IpmiFruImage -BackupDir <string> -FruId <int> = 0 -DeviceName <string> = ''`、`Restore-IpmiFruImage -ImagePath <string> -FruId <int> = 0`。
- 本任务**不改**备份命名（Task 8 改）；`scripts/H3C-FRU.ps1` 新增 `$targetFruId` 并透传。

- [ ] **Step 1: 改造 `tests/test-fru-ipmi.ps1` 的 mock 初始化**

用 Task 1 的 `New-MockIpmiStateJson` 造两设备（`0`=Builtin、`9`=RISERA，设备 9 镜像 256B），写入 `$env:MOCK_IPMI_STATE`；删除 `MOCK_IPMI_RESIZE_EXIT` 与 `fru edit`/1152 字节相关断言。新增用例：
```powershell
# 1) Get-IpmiFruDeviceList 返回 2 项，id/name 正确；设备 9 的 boardSerial 来自镜像
# 2) Get-IpmiFruFields -FruId 9 读到 RISERA 的字段；-FruId 0 读到 Builtin 的字段，互不串
# 3) Backup-IpmiFruImage -FruId 9 生成的镜像长度 256（Get-IpmiFruDeviceSize -FruId 9 一致）
# 4) Restore-IpmiFruImage -FruId 9 后设备 9 字段回到备份值，设备 0 不变
# 5) Get-IpmiFruDeviceName -FruId 9 = 'RISERA'；未知 id 返回 'System'
```

- [ ] **Step 2: 运行确认失败**

`powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1` → 参数 `-FruId` 不存在 / mock 状态不兼容。

- [ ] **Step 3: 参数化 IPMI 函数并新增枚举**

改 5 处硬编码 `'0'`（`fru print`、`fru read`、`fru write` 两处、`raw 0x0a 0x10`）为 `[string]$FruId`；`Get-IpmiFruDeviceSize` 第 4 个 raw 参数用 `('0x{0:x2}' -f $FruId)`。新增 `Get-IpmiFruDeviceList` / `Get-IpmiFruDeviceName`。
`scripts/H3C-FRU.ps1`：连接成功后计算 `$targetFruId`，`-RestoreImage` 分支 `Restore-IpmiFruImage -ImagePath $RestoreImage -FruId $targetFruId`，之后 `Get-IpmiFruFields -FruId $targetFruId` 回读。

- [ ] **Step 4: 运行测试通过**

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-IpmiFru.ps1 scripts/H3C-FRU.ps1 tests/test-fru-ipmi.ps1
git commit -m "feat(fru): IPMI 通道支持任意 FRU 设备号并新增设备枚举"
```

---

### Task 4: IPMI 写入改镜像改写（替换 `fru edit`）

**Files:**
- Modify: `scripts/H3C-IpmiFru.ps1`（`Set-FruInfoIpmi`、新增 `Set-IpmiFruImageFields`；删除 `Set-IpmiFruField` 的 `fru edit` 调用）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Set-FruInfo` 增 `-FruId/-DeviceName` 透传；`Get-FruWritableKeys` 的 IPMI 分支收窄）
- Modify: `scripts/H3C-FRU.ps1`（Set 分支传 `-FruId $selDeviceId -DeviceName $devName`）
- Test: `tests/test-fru-ipmi.ps1`

**Interfaces:**
- Produces: `Set-IpmiFruImageFields -FruId <int> -Changes <hashtable> -BackupImage <string>` → `[ordered]` 新镜像解析值；`-BackupImage` 是 `Backup-IpmiFruImage` 产出的原始镜像。
- `Set-FruInfoIpmi -Fru <obj> -Changes <hashtable> -FruId <int> = 0 -DeviceName <string> = ''`：备份 → `Set-IpmiFruImageFields` → 临时镜像 `fru write` → **再 `fru read`** 解析比对 → 失败 `Restore-IpmiFruImage -FruId` 回滚并 throw（消息含 `已自动尝试恢复`）。
- `Set-FruInfo -Fru <obj> -Changes <hashtable> -FruId <int> = 0 -DeviceName <string> = ''`：IPMI 模式下原样透传。
- `Get-FruWritableKeys` 的 IPMI 分支由「12 键（除 configuration_model）」改为 **10 键（仅 board 4 + product 6）**：chassis 两键退出可写集，与「chassis 区只读」一致。
- `Set-FruInfoIpmi` 对 `chassis_*` 键直接 throw `chassis 区不支持写入（只读）`；对目标区不存在（镜像无该区）或字段索引越界，throw `该设备没有 <区> 区（或字段不足），无法写入 <键>`。

- [ ] **Step 1: 写失败测试（`tests/test-fru-ipmi.ps1` 改造 + 追加）**

```powershell
# 0) 既有 writable 断言 12 → 10，且不含 chassis_part_number/chassis_serial_number
# 1) 仅 board 改（board_manufacturer Inspur→N/A、board_product_name RI→N/A）：长度不变、回读一致、
#    board_serial_number/board_part_number 原值保留；writeCount=1
# 2) 仅 product 改（product_name）：board 字节不变
# 3) 两区同时改；字段变长（board_manufacturer → 'Inspur Technologies'）
# 4) 设备 9 写入不影响设备 0 镜像（base64 前后相等）
# 5) failWrite=true：throw 且消息含 '已自动尝试恢复'，设备 9 字段与写前一致
# 6) corruptWrite=true：回读不一致 → 自动回滚，最终字段与写前一致
# 7) 空值 -Set 'board_manufacturer='：exit 1，消息含 '不能为空'
# 8) -Set 'chassis_serial_number=X'：exit 1，消息含 'chassis'
# 9) 无 product 区镜像的设备：-Set 'product_name=X' → throw 消息含 'product 区'
```

- [ ] **Step 2: 运行确认失败**

`Set-IpmiFruImageFields` 未定义（或仍走 `fru edit` 导致 mock exit 1）。

- [ ] **Step 3: 实现**

`Set-IpmiFruImageFields`：读 `-BackupImage` 字节 → `New-IpmiFruPatchedImage` → 临时文件 → `fru write <FruId> <tmp>`（退出码非 0 throw）→ `fru read <FruId> <tmp2>` → `Get-IpmiFruImageValues` → 逐键比对，不一致 throw `回读校验失败：字段 X 期望 '..' 实际 '..'`；返回解析值。
`Set-FruInfoIpmi` 保留现有的「忽略未变化项 / 早退 payload / 失败回滚」结构，仅把逐字段 `fru edit` 循环换成一次镜像写入；不再调用 `Repair-IpmiFruImageHeader`（函数保留给旧镜像工具与既有用例）。`Get-FruWritableKeys` 的 IPMI 分支改为 10 键；`Set-FruInfo` 与 `H3C-FRU.ps1` 透传 `-FruId/-DeviceName`（否则 `-DeviceId 9` 会写到设备 0）。

- [ ] **Step 4: 运行测试通过**

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-IpmiFru.ps1 tests/test-fru-ipmi.ps1
git commit -m "feat(fru): IPMI 写入改为镜像级改写并回读校验"
```

---

### Task 5: `-Action List`、`result.deviceName` 与 Redfish 库放开设备号

**Files:**
- Modify: `scripts/H3C-FRU.ps1`（ValidateSet、`$resultAction`、新增 List 分支、`New-FruResultBody` 增 `deviceName`/`devices`）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Get-FruInfo` 的 IPMI/标准分支）
- Test: `tests/test-fru-list.ps1`（新建，登记 run-all）

**Interfaces:**
- Produces: `H3C-FRU.ps1 -Action List [-Json] [-OutDir]`；`result.json` 增 `deviceName`（string）与 `devices`（数组，非 List 时为空数组），`devices[]` 元素 `@{ id; name; boardMfg; boardProduct; boardSerial; productMfg; productName; productSerial }`。
- 兼容：`$resultAction` 增加 `List` 分支，`New-FruResultBody` 增 `-DeviceName` 与 `-Devices` 参数（默认 `''` / `@()`）。

- [ ] **Step 1: 写失败测试 `tests/test-fru-list.ps1`**

```powershell
# 1) IPMI 路径（mock 两设备）：-Action List -Json -OutDir 后 result.json.action='List'、
#    devices 数量 2、devices[1].name='RISERA'、devices[1].boardSerial 正确
# 2) -OutDir 生成 fru-devices-<ts>.json，内容与 result.devices 一致
# 3) -Action Show -Json：result.deviceName='Builtin FRU Device'（设备 0）
# 4) -DeviceId 9 -Action Show：result.deviceId=9、deviceName='RISERA'、fields.board_serial_number 正确
# 5) 非 IPMI 网页 mock（Legacy）：-Action List 返回 1 个设备，id/name 来自 /api/fru
```

- [ ] **Step 2: 运行确认失败**

- [ ] **Step 3: 实现**

ValidateSet 加 `List`；`$resultAction` 首分支前加 `elseif ($Action -eq 'List') { 'List' }`；List 分支放在 `Show` 分支之前（连接与 IPMI 启用之后）：`$devices = @(Get-IpmiFruDeviceList)`（Ipmi 模式）或由 `Get-FruInfo` 映射。
`Get-FruInfo` 修改（`H3C-Redfish-Lib.ps1:3113-3137`）：
- 纯 IPMI 分支：`Merge-IpmiFruValues -Fru $null -FruId $DeviceId -DeviceName (Get-IpmiFruDeviceName -FruId $DeviceId)`，删除 `throw`；
- RedfishBmc 分支：`DeviceId -ge 0` 时若 Ipmi 模式用 `-FruId $DeviceId` 合并，否则保留原 throw；
- RedfishStandard/Oem 分支：Ipmi 模式且 `DeviceId -ge 0` 时返回 `Merge-IpmiFruValues -Fru $null -FruId $DeviceId ...`，否则保留原逻辑。

- [ ] **Step 4: 运行测试通过，并跑既有 FRU 契约测试**

`tests/run-all.ps1 -Filter 'test-fru*'` → 全 PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-FRU.ps1 scripts/H3C-Redfish-Lib.ps1 tests/test-fru-list.ps1 tests/run-all.ps1
git commit -m "feat(fru): 新增 -Action List 与 result.deviceName"
```

---

### Task 6: SN 身份注册表库

**Files:**
- Create: `scripts/H3C-Fru-Identity.ps1`（纯函数库 + `-Action Migrate` 入口，dot-source 无副作用）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（末尾与 `H3C-IpmiFru.ps1` 一并 dot-source 身份库）
- Test: `tests/test-fru-identity.ps1`（新建，登记 run-all）

**Interfaces:**
- Produces（后续任务与 GUI 依赖）：
  - `Get-FruIdentityFilePath -BackupDir <string>` → `<dir>\fru-identity.json`
  - `Read-FruIdentityFile -BackupDir <string>` → `[pscustomobject]@{ schemaVersion=1; devices=@(); backups=@() }`；损坏时读 `.bak` 并设 `$script:FruIdentityWarning`，两者都坏返回空结构（不 throw）
  - `Save-FruIdentityFile -BackupDir <string> -Identity <obj>`：先旧文件转 `.bak`，再临时文件 + `Move-Item -Force`（原子）
  - `Register-FruIdentityDevice -BackupDir -Serial -DeviceId -DeviceName [-BoardPartNumber] [-Host]` → `identityId`（同 SN 命中则复用并更新 currentSerial/deviceId/deviceName/lastHost）
  - `Find-FruIdentityBySerial -Identity <obj> -Serial <string>` → 设备条目或 `$null`
  - `Get-FruIdentityForDevice -BackupDir -Serial -DeviceId -DeviceName` → `identityId` 或 `$null`（先按 SN，再按 `deviceId+deviceName` 兜底）
  - `Register-FruIdentityBackup -BackupDir -Identity <obj> -File <string> -IdentityId <string> -Serial -DeviceId -DeviceName -Host`：`backups[]` 按文件名去重后追加
  - `Add-FruIdentitySerial -BackupDir -IdentityId -OldSerial [-Force]` → `[pscustomobject]@{ ok; reason; conflictIdentityId; movedFiles=@() }`（只改注册表 + 相关 sidecar，不移动/改名文件）
  - `Get-FruUnclaimedBackups -BackupDir` → `@{ serial; count; lastTime; deviceIds=@(); files=@() }[]`
  - `Get-FruBackupMeta -Path <string>` → sidecar/内嵌元数据对象（无则 `$null`）
- 注册表结构严格按 spec 5.6.1（`identityId`/`serials[]`/`currentSerial`/`deviceId`/`deviceName`/`boardPartNumber`/`lastHost`/`legacy`、`backups[]`）。

- [ ] **Step 1: 写失败测试 `tests/test-fru-identity.ps1`**

```powershell
# 1) 空目录 Read → schemaVersion 1、devices/backups 为空；文件不存在不报错
# 2) Register-FruIdentityDevice 两次同 SN → 同一 identityId；serials 只有 1 条
# 3) 新 SN → 新 identityId；Save 后文件存在且 .bak 在第二次保存后存在；JSON 可解析
# 4) 写入损坏 JSON → Read 从 .bak 恢复，$script:FruIdentityWarning 非空，devices 保留
# 5) Register-FruIdentityBackup 同文件两次 → backups 只有 1 条
# 6) Add-FruIdentitySerial：旧 SN 加入 serials（带 linkedFrom/linkedAt），原 SN 记录保留
# 7) 旧 SN 已属另一 identityId → ok=false、reason 含 '冲突'，注册表未变
# 8) 设备名明显不符（RISERA vs PSU1）且未 -Force → ok=false；-Force → ok=true
# 9) Get-FruUnclaimedBackups：识别 FRU-<SN>-dev9-<name>-<ts>.bin 与 FRU-<SN>-<ts>.bin 的 SN
```

- [ ] **Step 2: 运行确认失败**

- [ ] **Step 3: 实现库**

`H3C-Fru-Identity.ps1` 头部（UTF-8 BOM）：
```powershell
[CmdletBinding()]
param(
    [ValidateSet('', 'Migrate', 'Link')][string]$Action = '',
    [string[]]$BackupDir = @(),
    [string]$IdentityId = '',
    [string]$OldSerial = '',
    [switch]$Force, [switch]$Apply, [switch]$Json, [string]$OutDir
)
```
dot-source 时 `$Action` 为空 → 只定义函数（末尾 `if ($Action -eq 'Migrate') {...}` 与 `if ($Action -eq 'Link') {...}` 守卫）。
`Link` 分支：`Add-FruIdentitySerial` 结果转 JSON/文本，冲突时 exit 1。
所有 JSON 读写用 `[Text.UTF8Encoding]::new($true)` 写、`Get-Content -Raw -Encoding UTF8` 读。

- [ ] **Step 4: 运行测试通过**

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-Fru-Identity.ps1 scripts/H3C-Redfish-Lib.ps1 tests/test-fru-identity.ps1 tests/run-all.ps1
git commit -m "feat(fru): 新增 SN 身份注册表库与关联动作"
```

---

### Task 7: 存量备份迁移

**Files:**
- Modify: `scripts/H3C-Fru-Identity.ps1`（`Invoke-FruIdentityMigration` + `Migrate` 分支）
- Test: `tests/test-fru-identity.ps1`（追加）

**Interfaces:**
- Produces: `Invoke-FruIdentityMigration -BackupDirs <string[]> [-Apply] [-OnlineDevices <object[]>]` → `[pscustomobject]@{ scanned; registered; skipped; unassigned=@(); conflicts=@(); reportPath }`；`-Apply` 时写 sidecar `<file>.meta.json`（`identityId/serialAtBackup/deviceId/deviceName/host/migratedAt`）、更新注册表、在首个目录写 `fru-identity-migration-<ts>.md`。
- 识别规则：`FRU-<ident>-dev<id>-<name>-<ts>.bin`（SN 从同名 `.txt` 解析）、`FRU-<ident>-<ts>.bin`（ident=SN 或 IP）、`<ident>-<ts>-backup.json`（读 `sn`/`host`）、无信息 `.bin` → 未归属。
- 幂等键：路径 + 长度 + `LastWriteTimeUtc`。

- [ ] **Step 1: 写失败测试**

```powershell
# 1) dry-run（无 -Apply）：返回 registered>0，但目录内无 .meta.json、无 fru-identity.json
# 2) -Apply：生成 .meta.json；原文文件数量与名字不变（比较迁移前后文件名集合）
# 3) FRU-192.168.1.2-dev9-20261214120000.bin + 同名 .txt（Board Serial RIR401GN0534A01）
#    → 归属 deviceId 9、name RISERA、serialAtBackup=RIR401GN0534A01
# 4) FRU-<SN>-<ts>.bin（SN 命名）→ 归入该 SN 对应 identity，legacy=true（deviceId 0）
# 5) 两台目录同 SN → conflicts 有记录，且该文件未登记
# 6) 再跑一次 -Apply → registered=0、skipped=文件数
```

- [ ] **Step 2: 运行确认失败**

- [ ] **Step 3: 实现迁移**

按规则生成候选 `@{ file; kind; ident; deviceId; deviceName; serial; host }`；先与 `-OnlineDevices` 匹配（host+deviceId 唯一命中、SN 精确命中）；无法归属进 `unassigned`；同 SN 多机器命中进 `conflicts`。`-Apply` 时逐条 `Register-FruIdentityDevice` + `Register-FruIdentityBackup` + 写 sidecar。

- [ ] **Step 4: 运行测试通过**

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-Fru-Identity.ps1 tests/test-fru-identity.ps1
git commit -m "feat(fru): 存量备份迁移（dry-run/apply、sidecar、幂等）"
```

---

### Task 8: 备份命名/元数据/身份接入与恢复校验

**Files:**
- Modify: `scripts/H3C-IpmiFru.ps1`（`Backup-IpmiFruImage` 命名与 sidecar）
- Modify: `scripts/H3C-FRU.ps1`（字段备份增身份字段、恢复校验改身份链）
- Test: `tests/test-fru-ipmi.ps1`、`tests/test-fru-contract.ps1`（断言更新）

**Interfaces:**
- Produces: 镜像名 `FRU-<SN|NOSN>-dev<id>-<name>-<ts>.bin` + 同名 `.json`：`{ serialAtBackup; deviceId; deviceName; host; identityId; length; sha256; time }`；字段备份新增 `serialAtBackup/deviceId/deviceName/identityId`。
- 恢复校验：`-JsonFile` 含 `identityId` → 与当前身份（`Get-FruIdentityForDevice`）比较，不一致 throw `备份属于其它设备`；无 `identityId` 时保留原 `sn` 硬校验。

- [ ] **Step 1: 改造并新增测试**

`test-fru-ipmi.ps1` 中旧命名断言（`^FRU-MOCK-BMC-SN-\d{14}\.bin$` 等）改为新命名；新增：备份后 sidecar 存在且 `identityId` 能在 `fru-identity.json` 找到；字段备份 JSON 含 `deviceName`；身份不一致的 `-JsonFile` 恢复被拒绝。

- [ ] **Step 2: 运行确认失败**

- [ ] **Step 3: 实现**

`Backup-IpmiFruImage`：先取字段值算 SN（`$script:IpmiSn` 已有，缺省 `NOSN`），再 `Register-FruIdentityDevice` 得 `identityId`，写镜像与 sidecar 后 `Register-FruIdentityBackup`。
`H3C-FRU.ps1` 字段备份块（`:501-511`）追加四个键（`serialAtBackup/deviceId/deviceName/identityId`）；`Select-FruDevice` 之后已有 `$script:IpmiSn`，补取 `$devName`（`Get-FruFieldValue -Path @('device','name')`）供备份与 `Set-FruInfo` 使用。

- [ ] **Step 4: 运行测试通过**

`tests/run-all.ps1 -Filter 'test-fru*'` → 全 PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-IpmiFru.ps1 scripts/H3C-FRU.ps1 tests/test-fru-ipmi.ps1 tests/test-fru-contract.ps1
git commit -m "feat(fru): 备份命名带设备号并接入 SN 身份链"
```

---

### Task 9: GUI Core——设备列表参数与解析

**Files:**
- Create: `gui/src/H3CFruGui.Core/FruDeviceInfo.cs`、`gui/src/H3CFruGui.Core/DeviceListParser.cs`
- Modify: `gui/src/H3CFruGui.Core/FruArgsBuilder.cs`、`gui/src/H3CFruGui.Core/ResultParser.cs`
- Test: `gui/tests/H3CFruGui.Tests/DeviceListParserTests.cs`（新建）、`FruArgsBuilderTests.cs`、`ResultParserTests.cs`

**Interfaces:**
- Produces:
  - `public sealed record FruDeviceInfo(int Id, string Name, string BoardMfg, string BoardProduct, string BoardSerial)`，`Display => $"{Name}（ID {Id}）"`。
  - `public static IReadOnlyList<FruDeviceInfo> DeviceListParser.Parse(string resultPath)`（读 `result.json.devices`；缺失/损坏 → 空列表）。
  - `public static string ListDevices(string? baseUrl, string user, string pass, string outDir, IpmiOptions? ipmi = null)` → `-Base -User -Pass -Action List -Json -Yes -OutDir [IpmiArgs]`。
  - `FruResult` 增 `public string DeviceName { get; init; } = "";` 与 `public IReadOnlyList<FruDeviceInfo> Devices { get; init; } = Array.Empty<FruDeviceInfo>();`

- [ ] **Step 1: 写失败测试**

```csharp
Assert.Equal("-Action List -Json -Yes -OutDir 'C:\\out'", /* 仅断言关键片段 */ );
// 关键片段断言：args 含 "-Action List"、"-Json"、结尾含 "-OutDir"；带 ipmi 时含 "-IpmiPort"
// DeviceListParser：给临时 result.json 写 {"devices":[{ "id":9,"name":"RISERA",...}]} → 1 条、Display="RISERA（ID 9）"
// result.json 含 deviceName → FruResult.DeviceName 正确；缺 devices → 空列表不抛
```

- [ ] **Step 2: 运行确认失败**

`dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj` → 编译失败（类型不存在）。

- [ ] **Step 3: 实现四个文件**

- [ ] **Step 4: 运行测试通过**

- [ ] **Step 5: 提交**

```bash
git add gui/src/H3CFruGui.Core gui/tests/H3CFruGui.Tests
git commit -m "feat(fru-gui): 设备列表参数装配与解析"
```

---

### Task 10: GUI 主窗口设备下拉

**Files:**
- Modify: `gui/src/H3CFruGui/MainWindow.xaml`（顶部设备条）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs`
- Test: 手动 + `dotnet build gui/H3CFruGui.sln`

**Interfaces:**
- Produces: `private int CurrentDeviceId { get; set; }`（构造时 `_session.DeviceId >= 0 ? _session.DeviceId : 0`）；`private void RefreshDeviceList()`（异步跑 `FruArgsBuilder.ListDevices`，读 `DeviceListParser`，失败保留单项 `设备 0`）；`DeviceBox`（`ComboBox`，`DisplayMemberPath="Display"`）、`RefreshDeviceBtn`。
- 行为：`Show`/`Set`/`RestoreImage` 全部改用 `CurrentDeviceId`；下拉切换 → 若为修改页则自动重新 `LoadCurrent_Click`；顶部文本显示 `名称（ID n） · 制造商 · 序列号`。

- [ ] **Step 1: 改 XAML**

`MainWindow.xaml:24-39` 的 Grid 增加两列：`DeviceBox`（Width 260，`SelectionChanged="DeviceBox_SelectionChanged"`）+ `RefreshDeviceBtn`（Content「刷新设备」，`Click="RefreshDevice_Click"`），`SnText` 右侧增 `DeviceMetaText`。

- [ ] **Step 2: 改代码**

替换 `_session.DeviceId` 的 6 处使用（:128、:143、:357、:407、:604、:669-670）为 `CurrentDeviceId`；`OnLoaded` 末尾调用 `RefreshDeviceList()`；`DeviceBox_SelectionChanged` 在 `IsInitialized` 且选中值变化时更新 `CurrentDeviceId` 并刷新会话条（不自动重载，避免误写）；`RefreshDevice_Click` 重新枚举。
`FruSession` 保持不变。

- [ ] **Step 3: 构建验证**

`dotnet build gui/H3CFruGui.sln -c Debug` → 0 error。

- [ ] **Step 4: 手工验收（无设备时）**

启动 GUI，设备下拉显示 `Builtin FRU Device（ID 0）` 或「设备 0」，切换不崩溃，查看/修改页仍可用。

- [ ] **Step 5: 提交**

```bash
git add gui/src/H3CFruGui
git commit -m "feat(fru-gui): 主窗口新增 FRU 设备下拉并贯通写入设备号"
```

---

### Task 11: GUI 备份身份匹配、分组与「关联旧备份」

**Files:**
- Create: `gui/src/H3CFruGui.Core/FruIdentityStore.cs`
- Modify: `gui/src/H3CFruGui.Core/BackupManager.cs`、`gui/src/H3CFruGui/MainWindow.xaml(.cs)`
- Test: `gui/tests/H3CFruGui.Tests/FruIdentityStoreTests.cs`（新建）、`BackupManagerTests.cs`

**Interfaces:**
- Produces:
  - `public sealed class FruIdentityStore(string backupRoot)`：
    - `string? ResolveIdentityId(string file)`（sidecar `.meta.json` / `.json` 内 `identityId` / 注册表 `backups[].file`）
    - `bool IsSameDevice(string file, string? currentIdentityId, string? sn)`
    - `IReadOnlyList<UnclaimedSerial> Unclaimed()`（`record UnclaimedSerial(string Serial, int Count, DateTime LastTime)`)
  - `BackupEntry` 增 `IdentityId`（`string?`）与 `DeviceLabel`（`设备名(ID)` 或 `""`）；`List()` 按「与当前身份匹配」优先排序（新增 `List(string? currentIdentityId)`）。
- GUI：备份列表增「设备」列（`DeviceLabel`）；恢复前 `IsSameDevice` 校验，未匹配且无身份 → 弹窗「旧备份，无法确认归属」默认取消；新增「关联旧备份」按钮 → 选未认领 SN → 确认证据（设备名/ID/零件号/旧 SN/备份数）→ 调 `H3C-Fru-Identity.ps1 -Action Link -BackupDir <root> -IdentityId <id> -OldSerial <sn> -Yes`。

- [ ] **Step 1: 写失败测试**

```csharp
// 1) sidecar 存在 → ResolveIdentityId 返回 sidecar 的 identityId
// 2) 无 sidecar、注册表 backups 有该文件名 → 返回注册表 identityId
// 3) 都没有 → null；IsSameDevice(null, "abc", ...) = false
// 4) List()：匹配当前身份的条目排在前面，DeviceLabel 形如 "RISERA(9)"
// 5) 旧命名 FRU-<SN>-<ts>.bin 仍能解析（Type=Image），IdentityId=null
```

- [ ] **Step 2: 运行确认失败**

- [ ] **Step 3: 实现**

`FruIdentityStore` 用 `System.Text.Json` 读 `<root>/fru-identity.json`（去 BOM）；解析 `<file>.meta.json`。`BackupManager.List` 为每条填 `IdentityId/DeviceLabel`（sidecar 优先，其次注册表）。GUI 恢复校验：`IsSameDevice` 为假时弹「旧备份，无法确认归属」确认框（默认取消）。

- [ ] **Step 4: 运行测试通过**

- [ ] **Step 5: 提交**

```bash
git add gui/src/H3CFruGui.Core gui/src/H3CFruGui gui/tests/H3CFruGui.Tests
git commit -m "feat(fru-gui): 备份按身份链匹配、分组与关联旧备份"
```

---

### Task 12: GUI 改 SN 后关联提醒（默认「是」）

**Files:**
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs`（`ParseSetResult`）
- Test: 手动 + 现有 `dotnet test`

**Interfaces:**
- Produces: `private void PromptLinkOldSerial(FruResult result)`：当 `result.Written` 含 `board_serial_number` 或 `product_serial_number` 且 `old != new` 时，弹 `MessageBoxButton.YesNo`（默认按钮为「是」），文本 `该设备序列号 <old> → <new>，是否把旧 SN 的备份关联到这台设备？`；选「是」→ 以 `-Action Link -BackupDir <root> -IdentityId <当前身份> -OldSerial <old> -Yes -Json -OutDir <out>` 起子进程，读取 `result.json`/stdout 展示结果；失败仅告警不阻断（写入已完成）。

- [ ] **Step 1: 写实现（无可单测分支，靠手动验证）**

在 `ParseSetResult` 的 `verify == "passed"` 分支末尾调用 `PromptLinkOldSerial(result)`。

- [ ] **Step 2: 构建验证**

`dotnet build gui/H3CFruGui.sln -c Debug` → 0 error。

- [ ] **Step 3: 手动验收（mock/真机）**

改设备 9 的 `board_serial_number` 为 `N/A`：提交成功后弹窗默认「是」；选「是」后 `fru-identity.json` 的该设备 `serials` 出现旧 SN 且带 `linkedFrom`。

- [ ] **Step 4: 提交**

```bash
git add gui/src/H3CFruGui/MainWindow.xaml.cs
git commit -m "feat(fru-gui): 改 SN 后提醒关联旧备份（默认是）"
```

---

### Task 13: GUI 迁移旧备份入口

**Files:**
- Modify: `gui/src/H3CFruGui/ScriptPaths.cs`（`IdentityScript`）、`gui/src/H3CFruGui.Core/FruArgsBuilder.cs`（`MigrateIdentity`）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml(.cs)`
- Test: `FruArgsBuilderTests.cs`

**Interfaces:**
- Produces: `public static string MigrateIdentity(IReadOnlyList<string> dirs, bool apply, string outDir)` → `-Action Migrate -BackupDir 'a','b' [-Apply] -Json -OutDir <dir>`；`ScriptPaths.IdentityScript => scripts/H3C-Fru-Identity.ps1`。
- GUI：备份页「迁移旧备份」按钮 → 默认目录 `ScriptPaths.BackupRoot` + `C:\fru-backups`（存在才加）→ 先 dry-run，弹窗展示 `registered/skipped/conflicts/unassigned` 摘要与报告路径 → 确认后 `-Apply` → 刷新列表与身份。

- [ ] **Step 1: 写失败测试**

```csharp
// args 含 "-Action Migrate"、"-BackupDir 'C:\\b1','C:\\b2'"、dry-run 不含 "-Apply"、apply 含 "-Apply"
```

- [ ] **Step 2: 运行确认失败**

- [ ] **Step 3: 实现**

- [ ] **Step 4: 运行测试通过 + 构建**

`dotnet test ...`、`dotnet build gui/H3CFruGui.sln -c Debug`。

- [ ] **Step 5: 提交**

```bash
git add gui/src/H3CFruGui gui/src/H3CFruGui.Core gui/tests/H3CFruGui.Tests
git commit -m "feat(fru-gui): 新增旧备份迁移入口（dry-run 后确认）"
```

---

### Task 14: 文档、版本与打包

**Files:**
- Modify: `h3c-bios-config/README.md`（若不存在则改 `docs/使用手册-命令版.md` 顶部说明）、`docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`
- Modify: `VERSION`（`1.14.0` → `1.15.0`）
- Modify: `gui/pack-gui.ps1`（脚本清单加 `H3C-Fru-Identity.ps1`）

**Interfaces:** 无新代码接口；打包产物 `dist/h3c-bios-config.zip`、`dist/h3c-bios-config-v1.15.0.zip`、`dist/h3c-fru-gui.zip`、`dist/h3c-fru-gui-v1.15.0.zip`。

- [ ] **Step 1: 更新文档**

补充：`-Action List` 用法与输出、`-DeviceId`/`-FruId` 关系、镜像改写与回读回滚、禁止置空/63 字节、SN 身份链与「关联旧备份」、`-Action Migrate` dry-run/apply 与「不改名不删除」、限制（非 ASCII/多记录区/超容量）。

- [ ] **Step 2: 版本与打包**

`VERSION` 改为 `1.15.0`；`pack-gui.ps1` 的脚本复制清单加入 `H3C-Fru-Identity.ps1`。

- [ ] **Step 3: 跑打包与全量测试**

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-gui.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1
```

期望：两个 zip 均生成（带/不带版本号），run-all 无 FAILED。

- [ ] **Step 4: 提交**

```bash
git add VERSION gui/pack-gui.ps1 docs README.md
git commit -m "docs(fru): 多设备与身份链用法，版本 1.15.0"
```

- [ ] **Step 5: 真机手工验收（设计 §8 末）**

`-Action List` 列出 0/1/2/3/4/9/13/14/15/16；设备 9 改 Mfg/Product/Serial 为 `N/A` 后回读一致、Part Number 不变，再改回；GUI 切换 9/15 走通查看/提交/备份/恢复。

---

## 任务依赖与执行顺序

1 → 2 → 3 → 4 → 5 → 6 → 7 → 8 → 9 → 10 → 11 → 12 → 13 → 14。
Task 6/7（脚本身份链）必须先于 8；Task 9 必须先于 10/11/12/13。N/A

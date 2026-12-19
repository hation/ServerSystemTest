# FRU 多设备选择与 board/product 字段修改 — 设计文档

- 日期：2026-12-14
- 范围：`h3c-bios-config`（`scripts/H3C-FRU.ps1`、`scripts/H3C-IpmiFru.ps1`、`scripts/H3C-Redfish-Lib.ps1`、`gui/src/H3CFruGui*`、`tests/*`）
- 状态：待评审（已过一轮构建者审阅并修正）

## 1. 背景

GUI 目前只能改「设备 0」：浪潮（RedfishStandard）通道下 Redfish 只暴露 1 个伪设备，IPMI 通道的 `fru print 0` 在 `H3C-IpmiFru.ps1` 里写死。实机除设备 0 外还有 PSU0–3、RISERA、FrontPlane0/1、BMC、SWITCH 等独立 FRU，需要能按设备选择、查看并修改其 board/product 字段。

同时：本机打包的 `ipmitool`（1.8.18.1-Sugon）执行 `fru edit` 把字段改短会 cygwin 崩溃（exit 35584），`fru read` / `fru write` 正常。字段修改必须改走镜像级改写。

## 2. 现状（代码证据）

GUI：
- 设备号输入在 `gui/src/H3CFruGui/LoginWindow.xaml:75` 的 `DeviceIdBox`；`MainWindow.xaml:20-39` 只有 `SessionText` / `SnText`，没有设备选择。
- `FruSession` 是不可变 record，页面统一读 `_session.DeviceId`；主窗口内切换设备需要新增可变的当前设备状态。
- `FruArgsBuilder.cs:22-33 / 38-60 / 82-93` 的 Show / Set / RestoreImage 都已接受 `deviceId` 并拼 `-DeviceId`，无需改签名。

脚本：
- `H3C-FRU.ps1:37` 的 `-Action` ValidateSet 只有 `Show/Set/Interactive`；`:207` 的 `$resultAction` 需要补 `List`。
- `H3C-FRU.ps1:166` 的 `result.json` 已有 `deviceId`（`ResultParser.cs:73` 已解析），只需补 `deviceName`。
- 备份身份目前以 SN 为准：镜像 `FRU-<SN>-<ts>.bin`（`H3C-IpmiFru.ps1:228-258`），字段备份 `<SN>-<ts>-backup.json`（`H3C-FRU.ps1:501-511`），GUI `BackupManager.cs:15-23 / 81-110` 按文件名前缀或 JSON 内 `sn` 判归属。改 Board Serial 后旧备份即与设备失配；空 SN 设备回退主机名，可能同名。
- `H3C-FRU.ps1:177-203` `Get-FruReportLines` 已按 `device.name` / `device.id` 遍历多台 FRU（网页 `/api/fru` 数据源）。
- `H3C-IpmiFru.ps1` 写死设备 0 的位置共 5 处：`:152`（`fru print`）、`:247`（`fru read`）、`:325`（`fru edit`，本次移除）、`:351` 与 `:489`（`fru write`）。
- `H3C-IpmiFru.ps1:180` `Get-IpmiFruDeviceSize` 的 `raw 0x0a 0x10 0x00` 首字节即 FRU 设备号；`:275` `Repair-IpmiFruImageHeader` 同样绑定设备号。
- `H3C-IpmiFru.ps1:133` `Test-IpmiFruValue` 对空值直接抛错（本次保留该规则）。
- `H3C-Redfish-Lib.ps1` 的 `Get-FruInfo` 在 `:3114-3116`、`:3129` 对 IPMI / RedfishStandard 模式下 `DeviceId≠0` 直接抛异常，必须放开。
- 现有 `$IpmiFieldMap` 的 board 索引 0-4、product 索引 0-6 与 IPMI FRU 规范一致。

测试：
- 脚本测试为 PowerShell：`tests/test-fru-ipmi.ps1` + `run-all.ps1`。
- `tests/mock-ipmitool.ps1` 目前只接受设备 0（`:110`），`fru read` 写出 1152 字节 JSON 镜像（`:143-157`），`fru write` 强制 1152 字节 → 必须先改造成支持任意设备号 + 真实 256 字节二进制镜像，现有用例同步调整。
- `gui/tests/H3CFruGui.Tests` 只覆盖 C# 侧解析与参数装配。

## 3. 真机事实（浪潮，BMC 192.168.1.2）

`ipmitool -I lanplus ... fru print`（不带设备号）按设备分段输出，自带名称，与 BMC 网页一致：

```
FRU Device Description : Builtin FRU Device (ID 0)
 Chassis Type          : Rack Mount Chassis
 Board Mfg             : N/A
...
FRU Device Description : RISERA (ID 9)
 Board Mfg Date        : Tue Apr  8 01:50:00 2025
 Board Mfg             : Inspur
 Board Product         : RI
 Board Serial          : RIR401GN0534A01
 Board Part Number     : GZRI-03405-102
FRU Device Description : BMC (ID 15)
...
```

设备 9 的 EEPROM 镜像 256 字节，board 区结构：

```
00-07 头：01 00 00 01 00 00 00 FE   （版本、internal/chassis/board/product/multi 偏移×8、头校验和）
08-0F  board 区：01 07 00 CE E1 EA C6 4E（版本、区长度/8、语言、日期 3B、首字段长度字节 0xC6）
...
3F     board 区校验和 F3
40-FF  0xFF 填充
```

字段编码：`lenByte = 0xC0 | 数据长度`（高 2 位为 ASCII 类型），字段结束 `0xC1`；区按 8 字节对齐，末字节为区校验和（整区字节和 mod 256 = 0）。

`0xC1` 歧义：它既是结束标记，又是「长度 1 的长度字节」。部分真机（如 GreatWall RH5260 V6 的 chassis/board/product 区末尾）用它承载厂商 1 字节数据（典型字节序列 `0xC1 0x20`）。解析按其后字节消解：`0xC1` 后无字节（已到区校验和前一字节）、或后一字节是填充（`0x00`/`0xFF`，本程序与设备侧的填充约定）→ 结束标记；否则 → 长度 1 的字段，读取其后 1 字节数据继续。写侧仍拒绝用户写入 1 字节值（对外写入的 `0xC1` 会与其他读取方（如 ipmitool）的结束标记语义冲突），但重建既有区时按原字节写回这些厂商字段。

## 4. 目标 / 非目标

目标：
1. 主窗口顶部增加 FRU 设备下拉，按「设备名（ID n）」选择，旁边显示制造商/产品名/序列号；一次只改一个设备。
2. 选中设备支持查看全部字段，并修改 board 区（Mfg / Product / Serial / Part Number）与 product 区（Manufacturer / Name / Part Number / Version / Serial / Asset Tag）。
3. 写入走「镜像级改写 + `fru write`」，写前自动备份，写后用新的 `fru read` 镜像回读校验，失败自动回滚。
4. H3C 网页模式与浪潮 IPMI 通道使用同一套设备下拉。

非目标：
- 批量一次改多个设备。
- 修改 chassis 区（只读展示）。
- 修改两个 FRU File ID（不暴露，改写时原样保留）。
- 抓取 BMC 私有 Web 接口取设备清单（IPMI 已能给出名称）。
- 非 ASCII 字段。

## 5. 设计

### 5.1 脚本层：设备枚举与参数化

`H3C-IpmiFru.ps1`
- 新增 `-FruId <int>`（默认 0）：`fru print` / `fru read` / `fru write`、`Get-IpmiFruDeviceSize` 的 `raw 0x0a 0x10 0x00` 首字节、`Repair-IpmiFruImageHeader` 全部改用该值；删除 `fru edit` 调用路径。
- 新增 `Get-IpmiFruDeviceList`：执行 `ipmitool fru print`（不带 id），按 `FRU Device Description : <name> (ID <n>)` 切段，解析该段 Board/Product 字段，输出 `{ id, name, boardMfg, boardProduct, boardSerial, productMfg, productName, productSerial }`；无字段的段落（如 FrontPlane1）仍返回 id/name。
- 新增 `Set-IpmiFruAreaFields`：镜像级改写（见 5.3），替代 `fru edit`。

`H3C-FRU.ps1`
- `-Action` ValidateSet 增加 `List`；`$resultAction` 增加 `List` 映射。
- `List` 数据源：
  - 网页模式（H3C `/api/fru`）：由 `Get-FruInfo` 的 `device.id` / `device.name` 映射。
  - IPMI / RedfishStandard 模式：调用 `Get-IpmiFruDeviceList`。
- `-Json` 输出纯 JSON；`-OutDir` 时落盘 `fru-devices-<ts>.json`。
- `result.json` 增加 `deviceName`（`deviceId` 已有）。

`H3C-Redfish-Lib.ps1`
- `Get-FruInfo` 在 IPMI / RedfishStandard 模式下允许 `DeviceId` 为任意设备号：交由 IPMI 通道按该设备号读取（不再对 `DeviceId≠0` 抛异常）；网页/Redfish BMC 模式保持原有设备筛选语义。

### 5.2 字段映射与约束

| 区 | 索引 | 友好键 | ipmitool 标签 |
|---|---|---|---|
| board | 0 | board_manufacturer | Board Mfg |
| board | 1 | board_product_name | Board Product |
| board | 2 | board_serial_number | Board Serial |
| board | 3 | board_part_number | Board Part Number |
| board | 4 | （不暴露） | — |
| product | 0 | product_manufacturer | Product Manufacturer |
| product | 1 | product_name | Product Name |
| product | 2 | product_part_number | Product Part Number |
| product | 3 | product_version | Product Version |
| product | 4 | product_serial_number | Product Serial |
| product | 5 | asset_tag | Product Asset Tag |
| product | 6 | （不暴露） | — |

约束：
- 只接受 ASCII 可见字符，单字段 ≤63 字节（长度字节 6 位）。
- **禁止置空**：沿用 `Test-IpmiFruValue` 的既有规则，空值直接拒绝；允许改短（如 `Inspur` → `N/A`）。
- 两个 FRU File ID 不进 `result.fields`、不进 GUI 网格，保持现有 13 键 payload 不变；改写镜像时原样保留。
- 目标区不存在的设备（如 PSU 无 board 区）拒绝写该区字段并明确提示。

### 5.3 镜像改写算法（核心）

输入：`fru read <id>` 的原始镜像 `buf`、字段字典（5.2 友好键）。

1. 头解析：`ver=buf[0]`（须为 1）、`internal=buf[1]*8`、`chassis=buf[2]*8`、`board=buf[3]*8`、`product=buf[4]*8`、`multi=buf[5]*8`；偏移为 0 表示该区不存在。
2. 区解析：
   - board：`buf[off]`=区版本 1，`buf[off+1]`=区长度/8，`off+2`=语言，`off+3..5`=制造日期，字段自 `off+6`。
   - product：`buf[off]`=版本 1，`buf[off+1]`=区长度/8，`off+2`=语言，字段自 `off+3`（无日期）。
   - 逐字段读 `lenByte` 与 ASCII 数据，遇 `0xC1` 结束；`0xC1` 按第 3 节的「`0xC1` 歧义」规则消解（后接填充才是结束标记，否则是长度 1 的字段），字段数据不得越过区校验和前一字节；字段不足时不臆造，按实际个数重建。
3. 重建区：保留版本/语言/日期；替换目标字段数据；把解析出的其余字段（含末尾 `0xC1` + 1 字节数据的厂商字段）按原顺序原样写回；追加 `0xC1`；用 `0x00` 补齐到「`(当前长度+1) % 8 == 0` 的最小值」；回填长度字节；最后追加校验和（区字节和补码）。
4. 区域重排：
   - `newBoardLen`、`newProductLen`（product 不存在则为 0）。
   - `newProductOff = boardOff + newBoardLen`（product 存在时）；`newMultiOff = newProductOff + newProductLen`（multi 存在时）。
   - 新镜像 = `[0, boardOff)` 原样 + 新 board 区 + 新 product 区（若存在）+ 旧 multi 区（从旧 `multiOff` 到镜像末尾整段搬运；multi 无长度字节，靠记录内 end-of-list 结束）+ `0xFF` 补齐到原镜像长度。
   - 头部回填 `buf[3]/buf[4]/buf[5]`（8 的倍数，缺区写 0），重算 `buf[7]`（0..6 字节和的补码）。
   - 新镜像长度超过原长度 → 报错不写。
5. 自检（任一失败即中止，不写设备）：区校验和 mod 256 = 0；头校验和 mod 256 = 0；偏移按 internal ≤ chassis ≤ board ≤ product ≤ multi 递增（允许 0 缺区）；board/product/chassis 区版本 = 1；字段链能完整解析到 `0xC1` 结束标记，且此后到区校验和之前只能是填充（`0x00`/`0xFF`）。
   - 自检对所有区（含原样复制的 chassis 区）执行，因此规则必须与解析一致：`0xC1` 按第 3 节的歧义规则判定，`0xC1 0x20` 这类厂商 1 字节字段算作正常字段而不是「结束标记后的非填充数据」；只有 `0xC1` 之后残留的 ASCII/长度字节（真正被截断的字段链）才会被判失败。
   - 自检与解析都不把区校验和当作字段数据（上界取区校验和前一字节），避免「结束标记紧邻校验和」时把校验和误读成 1 字节字段值。
   - **新增拒绝形态（相对旧实现的规范收紧）**：字段数据覆盖区校验和、或越过区尾的镜像一律拒绝，报错文案「字段数据越过区尾/区校验和」。旧实现允许字段数据读到区校验和末字节，会把校验和误当成字段数据、重建后写出损坏镜像；现按「字段上界 = 区校验和前一字节」严格判定，宁可拒写也不猜。
6. 不再调用 `Repair-IpmiFruImageHeader`（该修复针对旧 1152 字节 JSON 镜像）。

写入流程：`fru read` → 本地备份 `.bin` + 文本快照 → 解析/改写 → 自检 → GUI 确认 → `fru write` → **再次 `fru read` 并解析镜像**，比对各目标字段（不用 `fru print`，它不显示 FRU File ID 等字段）→ 不一致则 `fru write` 备份回滚并报错。

### 5.4 GUI

- `FruArgsBuilder` 新增 `ListDevices(baseUrl,user,pass,outDir,ipmi)` → `-Action List -Json -Yes -OutDir ...`。
- 主窗口顶部（`MainWindow.xaml:20-39` 区域）把设备条改为：`[设备下拉] 名称（ID n） · 制造商 · 序列号`，并加「刷新设备」。
- 下拉数据来自 `List`；加载失败或无多设备时退化为单设备展示，不阻断现有流程。
- 登录页 `DeviceIdBox` 保留兼容（默认 0/沿用记忆值），主窗口下拉初始化时优先用枚举结果；`FruSession` 保持不可变，主窗口新增 `CurrentDeviceId` 状态，Show / Set / Restore 全部使用它（`FruArgsBuilder` 签名不变）。
- 切换下拉：重新执行 Show（带新 DeviceId），刷新「查看」页与「修改」页字段网格。
- 字段网格按区分组：board / product 可编辑，chassis 只读；只渲染设备实际存在的区。
- 提交前确认弹窗包含 `名称（ID n）` 与变更字段数；备份与「从备份恢复」按选中设备执行。

### 5.5 数据契约

`-Action List -Json`：

```json
{
  "success": true,
  "action": "List",
  "vendor": "Inspur",
  "mode": "Ipmi",
  "devices": [
    { "id": 9, "name": "RISERA", "boardMfg": "Inspur", "boardProduct": "RI",
      "boardSerial": "RIR401GN0534A01", "productMfg": null, "productName": null, "productSerial": null }
  ]
}
```

`result.json`：在现有结构上仅新增 `deviceName`；`fields` 保持 13 键不变。

### 5.6 备份与恢复：SN 身份链

原则：**不用 host/IP 做身份**（地址会变）。以 FRU 序列号为标记，另建一份本地“SN 身份链”注册表，把设备改 SN 前后的备份串成同一台设备；关联必须人工确认，绝不自动合并。

#### 5.6.1 身份注册表

位置：`<备份根目录>\fru-identity.json`（与备份同目录，随目录搬迁，不依赖 IP）。

```json
{
  "schemaVersion": 1,
  "devices": [
    {
      "identityId": "3f9c...uuid",
      "serials": [
        { "value": "RIR401GN0534A01", "firstSeen": "2026-12-14T12:00:00" },
        { "value": "N/A", "firstSeen": "2026-12-14T13:00:00",
          "linkedFrom": "RIR401GN0534A01", "linkedAt": "2026-12-14T13:00:00" }
      ],
      "currentSerial": "N/A",
      "deviceId": 9,
      "deviceName": "RISERA",
      "boardPartNumber": "GZRI-03405-102",
      "lastHost": "192.168.1.2",
      "legacy": false
    }
  ],
  "backups": [
    { "file": "FRU-RIR401GN0534A01-dev9-RISERA-20261214120000.bin",
      "identityId": "3f9c...uuid", "serialAtBackup": "RIR401GN0534A01",
      "deviceId": 9, "deviceName": "RISERA", "host": "192.168.1.2",
      "time": "2026-12-14T12:00:00" }
  ]
}
```

- `identityId` 为本地生成的 UUID，**永不变化**；`serials` 是该设备用过的所有 SN（身份链）。
- `host`、`deviceId`、`deviceName`、`boardPartNumber` 只作辅助证据与展示，不单独作为判定主键。
- 原子写入（临时文件 + 替换），并保留 `fru-identity.json.bak`；注册表损坏时以备份恢复并告警。

#### 5.6.2 备份命名（仍以 SN 为标记）

- 镜像：`FRU-<SN|NOSN>-dev<id>-<name>-<ts>.bin`，同目录写同名 `.json` 元数据：`serialAtBackup / deviceId / deviceName / host / identityId / length / sha256`。
- 字段备份：`<SN|NOSN>-dev<id>-<name>-<ts>-backup.json`，文件内增加 `serialAtBackup`、`deviceId`、`deviceName`、`identityId`。
- `dev<id>` 是必要消歧段：两块设备都被改成 `N/A` 后，仅靠 SN 无法区分。
- 旧命名（`FRU-<SN|IP>-<ts>.bin`、`<ident>-<ts>-backup.json`）继续可解析，不迁移、不删除。

#### 5.6.3 SN 变更后的关联流程

触发时机（两处都必须有）：
1. **写入成功后**：若本次改动了 `board_serial_number` 或 `product_serial_number`，立即询问“该设备序列号 `RIR401GN0534A01` → `N/A`，是否把旧 SN 的备份关联到这台设备？”，**默认选“是”**（仍可取消）。
2. **连接/刷新设备列表时扫描**：若当前 SN 在注册表中无身份，且备份目录存在“未被任何在线设备认领”的 SN 备份，且设备号/设备名/零件号能对上，则提示关联，**默认选“是”**；候选多于一个时让用户从列表选择（不预选）。

关联动作（只改注册表，不动备份文件）：
- 把旧 SN 追加进该设备的 `serials`，记录 `linkedFrom` / `linkedAt`；把该 SN 名下的备份 `identityId` 指向本设备。
- 关联前展示证据：设备名、设备号、Board Part Number、旧 SN、将关联的备份清单（数量 + 最近时间）。

防错关联（硬规则）：
- 同一 SN 已属于另一 `identityId` → 不覆盖、不自动合并，提示冲突并要求人工处理。
- 设备名/设备号/零件号明显不一致（如 RISERA vs PSU1）→ 默认禁止，仅当用户勾选“我确认这是同一块板”才允许强制关联。
- 只追加不合并：不支持把两个 `identityId` 合成一个；不删除既有 SN 记录。
- 关联/解除关联都不删除任何备份文件。

#### 5.6.4 恢复判定

1. 由备份元数据取 `identityId`；旧备份无此字段时用 `serialAtBackup` 在注册表反查。
2. 当前设备：先按当前 SN 查 `identityId`；查不到再按 `deviceId + deviceName` 找候选。
3. 两者 `identityId` 相同 → 允许恢复。
4. 备份无身份且无法反查 → 提示“旧备份，无法确认归属”，要求用户确认目标设备（默认否）。
5. `host` 仅用于展示“备份来自 192.168.1.2”，不参与允许/拒绝判定。
6. 恢复前自动备份当前设备，恢复后回读校验，失败用该备份回滚。

#### 5.6.5 GUI

- 备份页每条显示 `时间 · 备份时 SN · 设备名(ID) · 类型`；与当前设备身份匹配的置顶，其它设备/未关联条目分组显示。
- 新增「关联旧备份」入口：列出未认领 SN 的备份，选设备后走 5.6.3 的确认流程。
- 写入前若会改变 SN，确认弹窗预告“改后需关联旧备份”。
- 「从备份恢复」入口始终携带当前选中 `DeviceId` 与当前身份。

#### 5.6.6 脚本改动

- 新增共享库 `scripts/H3C-Fru-Identity.ps1`：注册表读写、SN→identityId 解析、关联/冲突检测，脚本与 GUI 共用。
- `Backup-IpmiFruImage`：命名带 SN + `dev<id>` + 设备名，写 `.json` 元数据、登记注册表，返回元数据供自动回滚使用。
- `H3C-FRU.ps1` 字段备份：写入 `serialAtBackup / deviceId / deviceName / identityId`；恢复校验由“SN 必须一致”改为“身份链一致”，`sn` 降级为提示。

### 5.7 存量备份迁移方案

目标：把现有备份（当前只有两台机器：`10.0.0.10`、`192.168.1.2`）一次性纳入 SN 身份链，迁移后所有旧备份都能被正确识别与恢复。

入口：GUI「备份 → 迁移旧备份」，或 `scripts/H3C-Fru-Identity.ps1 -Action Migrate -BackupDir <dir>[,<dir>] [-Apply]`。默认 **dry-run**，只输出报告；`-Apply` 才写注册表与 sidecar 元数据。**不重命名、不删除任何备份文件**。

扫描范围：GUI 的 `backups\`（exe 同级，`ScriptPaths.BackupRoot`）与手工目录 `C:\fru-backups`，可追加其它目录。

识别规则（按文件名 + 伴随文件）：
1. `FRU-<ident>-<ts>.bin`：`ident` 为 SN 或 IP；
2. `FRU-<host>-dev<id>-<ts>.bin`（本次原型产物）：`host` 为 IP、`id` 为设备号，SN 从同名 `.txt` 的 `Board Serial` / `Product Serial` 解析；
3. `<ident>-<ts>-backup.json`（字段备份）：读文件内 `sn` / `host`；
4. 无伴随信息的 `.bin`：只登记路径与长度，标记“待人工确认”。

归属规则：
- `ident` 是 SN 且在在线设备枚举结果中精确匹配 → 归入该设备（新建 identity，SN 入链）。
- `ident` 是 IP（`10.0.0.10` / `192.168.1.2`）→ 视为旧版“整机设备 0”备份：identity 记 `deviceId=0`、`deviceName="Builtin FRU Device"`、`legacy=true`，`lastHost` 仅展示。
- 文件名带 `dev<id>`（如 `192.168.1.2-dev9`）→ 用 host + deviceId 匹配在线设备，唯一命中则归入；SN 从 `.txt` 补齐为 `serialAtBackup`。
- 两台机器之间同一 SN 同时命中 → 不自动归属，列冲突清单人工指定。
- 完全无法归属的文件：保留原状，列入“未归属”，可在 GUI 手动关联。

迁移产物：
- 更新 `fru-identity.json`（`identityId`、`serials`、`backups` 登记）。
- 每个被纳管文件旁新增 `<file>.meta.json`（`identityId`、`serialAtBackup`、`deviceId`、`deviceName`、`host`、`migratedAt`），不改原文件。
- 迁移报告 `fru-identity-migration-<ts>.md`：按机器/设备列出文件数、最近时间、未归属清单与原因。
- 幂等：按“路径 + 大小 + 修改时间”跳过已登记文件，重复执行只补增量。

两台机器的预期结果：
- `192.168.1.2`：`dev9` → RISERA（SN 来自 `.txt` 的 `RIR401GN0534A01`），`dev15` → BMC（`CAR413GK0133B90`）；今天原型生成的备份全部归位。
- `10.0.0.10`：旧 `FRU-<SN>-<ts>.bin` 与 `<SN>-<ts>-backup.json` 按 SN 归入其设备（XorcoreBMC 单 FRU 场景归入设备 0），`legacy` 标记仅表示“迁移自旧格式”，不影响恢复。

验收：迁移后旧备份在 GUI 中显示对应设备名(ID)，可正常恢复；`-Action Migrate` 再跑一次显示“无新增”，文件数量与迁移前一致（不多不少、不改名）。

## 6. 错误处理

- 枚举失败：保留单设备体验并提示原因，不阻断连接。
- `fru read` 失败 / 镜像解析或自检失败：不写设备，保留备份并报错。
- `fru write` 失败或回读不一致：自动回写备份镜像并报错。
- 用户取消确认：不写设备，清理临时镜像文件。

## 7. 限制与兼容

- 非 ASCII 字段、区版本非 1、含非法偏移的 FRU：报“不支持该 FRU 格式”，不写。
- 改写后镜像必须与 `fru read` 返回长度一致。
- H3C 网页模式写入仍走 `/api/setfru`，不参与镜像改写；只有 IPMI 写入模式走镜像改写。
- 命令行接口保持兼容：`-DeviceId` 不传时默认 `-1`（Show 全部、Set 交互选择）不变。

## 8. 测试计划

PowerShell 脚本测试（`tests/test-fru-ipmi.ps1`、`run-all.ps1`）：
- 先改造 `tests/mock-ipmitool.ps1`：支持任意 `-FruId`、提供 256 字节真实二进制镜像夹具（由设备 9 备份脱敏）、`fru write` 校验长度一致、`fru print`（不带 id）输出多设备分段文本。
- 用例：设备枚举解析（含空段落、乱序）；`FruId` 贯通（print/read/write/size）；仅 board 改、仅 product 改、两区同时改；字段变长/变短；product 不存在；含 multi 区搬运；校验和与头部偏移；超容量拒绝；空值拒绝；回读校验与失败回滚。

GUI 测试（`gui/tests/H3CFruGui.Tests`）：
- `ListDevices` 参数装配；`List` JSON → 设备模型解析（设备名/ID/制造商）；`result.json` 的 `deviceName` 解析。
- `BackupManager`：新命名解析（`FRU-<SN>-dev<id>-<name>-<ts>.bin`、`<SN>-dev<id>-<name>-<ts>-backup.json`）、旧命名兼容、按身份链过滤、未关联条目分组、元数据缺失时的降级行为。

备份与身份链用例（脚本 + GUI）：
- 改 Board Serial 后：注册表新增 SN 链，旧 SN 名下备份自动归到同一 `identityId`，仍可恢复。
- 两块设备都改成 `N/A`：`dev<id>` 消歧，备份互不串用。
- 关联防错：同一 SN 属于另一身份 → 冲突提示且不覆盖；设备名/零件号不符 → 默认禁止，需显式勾选。
- 旧格式备份：反查不到身份时提示“无法确认归属”，需人工确认才恢复。
- 恢复前自动备份当前镜像，恢复失败自动回滚。
- 注册表损坏/缺失：从 `.bak` 恢复并告警，不影响备份文件本身。

存量迁移用例：
- dry-run 只出报告、不写注册表；`-Apply` 后旧文件被登记且原文件未改名、未删除。
- `192.168.1.2` 的 `dev9/dev15` 原型备份分别归到 RISERA / BMC，SN 从 `.txt` 正确解析。
- `10.0.0.10` 的旧 SN 命名备份归入对应设备（单 FRU 场景归设备 0）。
- 两台机器同 SN 冲突时不自动归属，进入人工清单。
- 重复执行幂等：报告显示“无新增”，文件数量不变。

真机手工验收（交付前）：
1. `-Action List` 列出 0/1/2/3/4/9/13/14/15/16 且名称正确。
2. 设备 9：Board Mfg/Product/Serial 改为 `N/A`，回读一致，Part Number 不变；再改回 Inspur/RI/RIR401GN0534A01。
3. 设备 15 同上。
4. GUI 中切换 9/15，查看、提交、备份、恢复全流程走通，下拉信息能唯一识别目标。

## 9. 文档与打包

- 更新 `README.md`、`docs/operation-manual.md`（或 `使用手册-*.md`），补充多设备用法与限制。
- 版本号递增次版本号；产出 `h3c-bios-config.zip` 与 `h3c-bios-config-vX.Y.Z.zip`，内容一致。

## 10. 我做的判断（请顺手核对）

- 设备名取 `ipmitool fru print` 的 `FRU Device Description`，与 BMC 网页一致，不接私有接口。
- 禁止置空，允许改短；两个 FRU File ID 不暴露、原样保留，`fields` 仍为 13 键。
- 写入一律走镜像改写 + `fru write`，停用 `fru edit`。
- 回读校验用再次 `fru read` 的镜像解析，不用 `fru print`。
- 备份身份用本地 SN 身份链（`fru-identity.json`，`identityId` 不变 + `serials` 追加）；host 只展示不判定；旧备份无法反查身份时需人工确认才恢复；关联只追加、不自动合并、不删文件。
- 写入后关联提示默认选“是”；存量迁移默认 dry-run，只登记不改名不删除，两台机器按 SN 与 `dev<id>` 归属。
- 主窗口下拉只改变“操作对象”，不改 Show/Set/Restore 参数形态；`FruSession` 不重构为可变对象。

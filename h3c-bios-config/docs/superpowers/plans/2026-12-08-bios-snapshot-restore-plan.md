# BIOS 配置快照与恢复 实施计划

- 计划日期：2026-12-08
- 对应设计：[2026-12-08-bios-snapshot-restore-design.md](../specs/2026-12-08-bios-snapshot-restore-design.md)
- 执行方式：subagent-driven（每任务独立实现者 + 独立新评审者；末尾整支复查）
- 版本：1.5.0 → 1.6.0

## 全局约束

1. Windows PowerShell 5.1；脚本禁用 `&&`，中文 `.ps1` 必须 UTF-8 **BOM**（用 `[IO.File]::WriteAllText($p,$s,(New-Object System.Text.UTF8Encoding($true)))` 或确认 Write 工具写出的文件带 BOM，无 BOM 需转换）。
2. 不得调用 `Bios.ResetBios` / `Bios.ChangePassword`；脚本中不得出现这两个端点字符串。
3. 只操作精确文件；不 `git add -A`；spec/plan 与 `.superpowers/` 不提交。
4. 每个任务由实现者提交一次，提交信息格式：`feat(bios-snapshot): 一句话` + 空行 + `原因：...`、`改动：...`、`影响：...`。
5. 每任务完成后由**新的**评审 subagent 复查该任务提交 diff；发现问题回到实现者修复，直至通过。

---

## Task 1：新增 `scripts/H3C-Bios-Snapshot.ps1`

**文件**：`h3c-bios-config/scripts/H3C-Bios-Snapshot.ps1`（新建，UTF-8 BOM）

**参数**

```powershell
[CmdletBinding()]
param(
    [ValidateSet('Snapshot','Restore','Verify')][string]$Action = 'Snapshot',
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [string]$SnapshotPath,
    [string]$OutDir,
    [switch]$Json,
    [switch]$IncludeNetwork,
    [switch]$AllowIrreversible,
    [switch]$Reboot,
    [int]$RebootTimeoutSec = 900,
    [switch]$Force,
    [switch]$Yes
)
```

- `$ErrorActionPreference = 'Stop'`；`[Console]::OutputEncoding = [Text.Encoding]::UTF8`。
- 连接前保存 `$paramBase = $Base`，dot-source 后恢复 `$Base = $paramBase`（lib 顶层 `$script:Base` 会覆盖同名参数）。
- 密码补全顺序与现有脚本一致：`-Pass` → `Get-LocalPassword -Username $User -PasswordFile $PasswordFile` → `Read-Host -AsSecureString`；`Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:$false`。

**内部函数（建议命名）**

- `Get-PlainText`：同现有脚本。
- `Get-RfWithEtag -Path`：调用 lib 的 `Invoke-CurlRaw -Method GET`，`Status -ge 400`/`-1` 时 throw；解析响应头首行 `ETag:`（大小写不敏感），返回 `[pscustomobject]@{ Doc=<ConvertFrom-Json 或原始串>; Etag=<string 或 ''> }`。
- `Get-SysInfo`：`GET /redfish/v1/Systems/1` 取 `SerialNumber`/`Model`/`BiosVersion`（缺字段回退 `Chassis/1` 的 SN；再缺用空串）。
- `New-SnapshotDoc`：组装第 6 节结构。
  - `bios`/`settings` 用 `Get-RfWithEtag`；`settings.attributes` 为 `$null` 时保留 `null`（不要伪造空对象？设计允许 `null`）。
  - `network`：分别 GET eth0/eth1，映射 `MACAddress`、`InterfaceEnabled`、`IPv4Addresses`（保留 Address/AddressOrigin/SubnetMask/Gateway 四字段，属性名用 camelCase：`address/addressOrigin/subnetMask/gateway`）；读取失败置 `$null` 并 `Write-Warning` 等价提示。
  - `accounts`：`GET /redfish/v1/AccountService/Accounts`，对 `Members` 仅保留 `Id/UserName/RoleId/Enabled/Locked`（字段名 camelCase）。**不得**读取或写入任何密码字段。
  - `passwordPolicy`：`GET /AccountService/PasswordPolicy` 原样保存；失败为 `$null`。
- `Get-AttrSafe -Obj -Name`：字段不存在返回 `$null`。
- `Get-DesktopDiff`（名字自定）：按设计 7.2 计算 `targets`（hashtable field→target）、`skipped`（List of `{field, reason}`）、`baseline` 来源说明。
- `Test-FieldKnown -Field -Settings -Bios`：字段在 Settings 或 Bios 的 Attributes 中存在。
- `Write-Result -Result -Json -OutDir`：`-Json` 时 stdout 输出 `ConvertTo-Json -Depth 8 -Compress`；`-OutDir` 时建目录并写 `result.json`（UTF-8 BOM）。

**Snapshot 流程**

1. 连接 → 读服务器信息 → 读 bios/settings/network/accounts/passwordPolicy。
2. `-SnapshotPath` 为空时：`outputs\bios-snapshot-<SN|unknown>-<yyyyMMdd-HHmmss>.json`（相对当前目录，`New-Item -ItemType Directory -Force`）。
3. 写 UTF-8（BOM 与否均可，建议无 BOM）+ `ConvertTo-Json -Depth 12`；打印路径与 server/bios/settings 概要。
4. `code=0`；`changes` 空数组。

**Restore 流程**

1. 读取快照：文件不存在/JSON 解析失败/`version -ne 1` → exit 1。
2. 连接；SN 护栏：快照 SN 与当前 SN 均非空且不同 → 若未 `-Force`，输出错误、`code=3`、exit 3。
3. `-IncludeNetwork` 且无 `-AllowIrreversible` → `code=3`、exit 3（在连接后、任何写操作前判断）。
4. 读 `Bios`、`Bios/Settings`；按 7.2 求候选差异：`base` 取 Settings 值，若 Settings 无该字段则取 Bios 值；与 target 相同跳过。
5. 逐个候选校验：`Test-ValueAllowed` 且 `Test-FieldKnown`；不合格进 `skipped`（原因区分「不在允许值列表」「当前资源无此字段」）。
6. 无候选 → 打印「当前配置与快照一致，无需恢复」→ exit 0。
7. `PATCH /redfish/v1/Systems/1/Bios/Settings`，body `{"Attributes":{...}}`（只含候选差异）。
8. 回读 Settings 核对（一次重试间隔 2 秒）；不一致写入 `warnings`。
9. `-Reboot`：`POST /Systems/1/Actions/ComputerSystem.Reset` body `{"ResetType":"ForceRestart"}`；循环 `Start-Sleep -Seconds 10` + GET Bios，直到所有本次 PATCH 字段等于 target 或超时；超时 `code=1`、`error` 写明剩余字段，exit 1。
10. 未 `-Reboot`：提示「已提交，需重启后生效」，给出 Verify 命令。
11. 网络恢复：仅当两开关同时给：eth1 `AddressOrigin` 差异 → PATCH `{"IPv4Addresses":[{"AddressOrigin":"<值>"}]}`；eth0/地址字段进 `skipped`。
12. 账号/密码策略固定进 `skipped`（原因：不可经 Redfish 安全还原）。
13. `code=0`，输出 `changes/patched/skipped/warnings`。

**Verify 流程**

1. 读快照 + 连接；SN 护栏同 Restore（`-Force` 可跳过）→ 否则 exit 3。
2. GET Bios；对快照 `bios.attributes` 全字段比较（字符串比较，`$null` 视为不同）；收集 `differences`。
3. 有差异 → 打印表（Field/期望/实际）+ `code=2` + exit 2；无差异 → `code=0` + exit 0。
4. 读 Settings 与快照 settings 比较，打印「待生效差异」提示（不计入退出码，写入 `warnings` 可接受）。

**验收**

- `powershell -NoProfile -Command "& { . 'scripts/H3C-Redfish-Lib.ps1' }"` 不必要；直接用 PSScriptAnalyzer 不可用，则以 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 -Action Verify -SnapshotPath missing.json -Base http://127.0.0.1:1 -User a -Pass b` 确认参数解析、异常路径 exit 1（不产生未捕获堆栈）。
- 脚本内 `Select-String -Pattern 'ResetBios|ChangePassword'` 无命中。
- 文件为 UTF-8 BOM。

---

## Task 2：新增端到端测试并登记

**文件 1**：`h3c-bios-config/tests/test-bios-snapshot.ps1`（新建，UTF-8 BOM）

结构照抄现有测试（参考 `tests/test-apply-all.ps1` 的 `Start-Mock`/断言/失败计数风格），要求：

- 顶部：`. "$PSScriptRoot\Mock-Redfish-Server.ps1"`；`Start-Mock -Port 19080 -AuthMode Basic`（如函数签名支持 `-LogFile`，传入临时日志路径）。
- 公共函数：
  - `Invoke-SnapshotScript -Args`：`& powershell.exe -NoProfile -ExecutionPolicy Bypass -File <脚本> @Args`，返回 `$LASTEXITCODE`（子进程方式，避免 dot-source 干扰）。
  - `Invoke-RfTest`：用 `curl.exe -sk --http1.1 --noproxy *` 直接在测试进程里 GET/PATCH，解析 JSON。
  - `Assert-Equal` / `Assert-True`：沿用现有测试风格，累计失败数。
- 用例（设计与第 10 节一一对应）：
  1. Snapshot：exit 0；文件存在；`version=1`；`bios.attributes.IOMMU` 存在；`accounts` 每项无 `Password` 属性。
  2. Verify（未改动）exit 0。
  3. 复制快照并改 `bios.attributes.IOMMU='Enabled'` → Verify exit 2，输出含 IOMMU。
  4. PATCH Settings `IOMMU=Enabled`（curl），Restore（用原始快照）exit 0；再 GET Settings 断言 `IOMMU=Disabled`；mock 日志不含 `ResetBios`/`ChangePassword`。
  5. 再次 Restore exit 0 且输出「无需恢复」；统计日志中 `PATCH /redfish/v1/Systems/1/Bios/Settings` 出现次数不增加（用两次调用前后计数比较）。
  6. 快照副本 `server.serialNumber='MISMATCH'` → Verify exit 3。
  7. `-IncludeNetwork` 无 `-AllowIrreversible` → Restore exit 3（用未改动快照，确认无写操作）。
  8. 快照副本 `settings.attributes` 加 `NoSuchField='X'` → Restore exit 0，输出/skipped 含 `NoSuchField`。
  9. `-Reboot`：PATCH Settings 改 IOMMU 后 Restore -Reboot exit 0；日志含 `POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset`。
- 结束：`Stop-Mock`；输出 `通过 X / 失败 Y`；失败则 `exit 1`。

**文件 2**：`h3c-bios-config/tests/run-all.ps1`
- 在固定测试数组末尾新增 `'test-bios-snapshot.ps1'`（保持既有顺序与写法）。
- 更新文件头部注释/总数（若有人脸数字）。

**验收**

- `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-snapshot.ps1` 全部通过。
- `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1` 全部通过（含新旧全部用例）。

---

## Task 3：文档、版本、打包

**VERSION**：`h3c-bios-config/VERSION` → `1.6.0`（保留文件原有换行风格）。

**`cmd.txt` 与 `docs/cmd.txt`**：各追加三条示例（保持现有排版风格）：

```powershell
# BIOS 快照（测试前）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 -Action Snapshot -Base http://10.0.0.10 -User admin
# 恢复并重启（测试后）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 -Action Restore -SnapshotPath outputs\bios-snapshot-9800-20261208-100000.json -Base http://10.0.0.10 -User admin -Reboot
# 复核（重启完成、BMC 可访问后）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 -Action Verify -SnapshotPath outputs\bios-snapshot-9800-20261208-100000.json -Base http://10.0.0.10 -User admin
```

**`docs/使用手册-命令版.md`**：新增「BIOS 快照与恢复」小节：三动作命令、参数表、退出码（0/1/2/3）、默认快照路径、Restore 差异回写原理（只回写差异；H3C Settings 无 Attributes 时用 Bios 值兜底）、`-Reboot` 说明、网络恢复双开关与断连风险、账号/密码不恢复。

**`docs/使用手册-详细讲解版.md`**：新增对应章节：测试前/中/后完整操作流程（快照 → 逐项实测 → 重启 → Restore -Reboot → Verify）、为什么不用 `Bios.ResetBios`、为什么账号与密码无法恢复、常见问题（SN 不一致 exit 3、Verify exit 2 怎么读差异表、恢复后仍有差异排查）。

**打包**：`powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1`，确认生成的 zip 内含 `scripts/H3C-Bios-Snapshot.ps1`，版本号 1.6.0；不提交 zip 产物（若产物目录本就未跟踪则忽略）。

**验收**

- 手册中命令与脚本实际参数名一致（`-Action/-SnapshotPath/-Reboot/-IncludeNetwork/-AllowIrreversible/-RebootTimeoutSec/-Force/-Json/-OutDir`）。
- `run-all.ps1` 在文档改动后仍全部通过（文档改动不涉代码，可只跑一次）。

---

## 最终复查（整支）

- 复查三次提交的累计 diff：无 `ResetBios`/`ChangePassword`、无密码泄露、退出码与文档一致、测试覆盖设计 10 节 9 个用例。
- 在 mock 上手工跑一遍「Snapshot → 改 Settings → Verify(2) → Restore -Reboot → Verify(0)」，记录实际输出摘要用于向用户汇报。

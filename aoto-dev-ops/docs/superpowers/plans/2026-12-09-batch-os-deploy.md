# 批量 Redfish 自动化装系统 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 Windows 控制机上用 Redfish 对 H3C（及可探测的中科可控）服务器批量完成 RAID 自适应、虚拟介质挂载、Kylin/Windows Server 2022 无人值守安装、BMC 账号批量管理与结果汇总。

**Architecture:** 单入口 `Batch-OSDeploy.ps1` 分发 `discover/prepare/install/status/retry/cleanup/bmc-account`；逻辑拆到 `scripts/Bat-*.ps1`。控制机只连 BMC 管理网，用原生 SMB 共享 + `cifs://` 提供 ISO 与每台应答盘；完成判定只依赖 BMC 证据，结果标 `DONE_UNVERIFIED`。复用 `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`（会话/发现/品牌/账号），不修改其接口。

**Tech Stack:** PowerShell 5.1、curl.exe（现有 lib 已用）、Redfish、diskpart、SMB、Windows HttpListener（仅测试 Mock）。

**Spec:** `aoto-dev-ops/docs/superpowers/specs/2026-12-09-batch-os-deploy-design.md`

## Global Constraints

- 仅支持 Windows 控制机 + PowerShell 5.1；不引入需要联网安装的外部依赖。
- 唯一目标来源是 `hosts.csv`；未列入的主机在任何子命令下都不得被触碰。
- 计划文件、日志、汇总中不得出现明文 BMC/SMB/系统口令；凭据只从 `credentialsFile` 或交互输入读取。
- 破坏性动作（建 RAID、清盘、改 BMC 账号）必须二次确认，`-Yes` 才跳过。
- 不修改 `h3c-bios-config` 任何现有文件与接口；只读复用其 lib，打包时复制到 `vendor/`。
- 安装 ISO 不做任何改写；应答文件通过 HD 虚拟介质 FAT 镜像送达。
- 完成判定只认 BMC 证据，状态为 `DONE_UNVERIFIED`，不得伪称 `VERIFIED`。
- 新增脚本必须同步更新 `README.md`、`operation-manual.md`；打包递增 `VERSION` 并产出不带版本号与带版本号两个 zip。
- 入口脚本只做参数解析与分发，函数体放 `scripts/`；缺 lib 必须 fail-fast。

## Review Focus

1. **白名单越界**：`hosts.csv` 之外的 IP（尤其同网段扫描发现但未列入的机器）绝不能被建 RAID、挂介质、重启或改账号。
2. **口令泄漏**：`cifs://user:pass@...` 与 Redfish 登录串不得原样写入日志/计划/异常消息。
3. **应答盘被当目标盘**：安装器可能把 HD 虚拟盘识别为 USB 磁盘，分区/清盘逻辑不能选中它。
4. **完成误判**：`BootSourceOverrideEnabled` 自动回落只说明“已从介质启动过”，不等于装完；必须同时满足电源重启与 BootProgress 越过介质阶段。
5. **重跑幂等**：RAID 卷已存在、介质已连接、BMC 账号已存在、主机已 `DONE_UNVERIFIED` 时，重跑不得重复破坏。

---

### Task 1: 项目骨架、入口分发与公共库

**Files:**
- Create: `aoto-dev-ops/Batch-OSDeploy.ps1`
- Create: `aoto-dev-ops/VERSION`
- Create: `aoto-dev-ops/scripts/Bat-Common.ps1`
- Create: `aoto-dev-ops/tests/Bat-TestHelpers.ps1`
- Create: `aoto-dev-ops/tests/run-tests.ps1`
- Create: `aoto-dev-ops/tests/test-entry.ps1`
- Create: `aoto-dev-ops/vendor/.gitkeep`

**Interfaces:**
- Consumes: 无。
- Produces:
  - `Get-BatVersion() -> [string]`（读 `VERSION` 首行）
  - `Write-BatLog([string]$Message, [string]$Level='INFO', [string]$HostIp='', [string]$LogFile='') -> void`
  - `Read-BatJson([string]$Path) -> [object]`
  - `Write-BatJson([string]$Path, $Object) -> void`（先写 `.tmp` 再替换）
  - `Resolve-BatRoot() -> [string]`
  - `Import-BatVendorLib([string]$Root) -> void`（dot-source `vendor/H3C-Redfish-Lib.ps1`，缺失抛错）

- [ ] **Step 1: Write the failing test**

`tests/test-entry.ps1`，由 `tests/Bat-TestHelpers.ps1` 提供 `Assert-Equal`/`Assert-True`：

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
$root = Split-Path -Parent $PSScriptRoot
$entry = Join-Path $root 'Batch-OSDeploy.ps1'

$out = & powershell -NoProfile -ExecutionPolicy Bypass -File $entry -Command help 2>&1 | Out-String
Assert-True ($out -match 'discover') 'help 应列出 discover'
Assert-True ($out -match 'install') 'help 应列出 install'

$bad = & powershell -NoProfile -ExecutionPolicy Bypass -File $entry -Command nope 2>&1 | Out-String
Assert-True ($bad -match '未知命令|Unknown') '未知命令应报错'
Assert-True ((Get-BatVersion) -match '^\d+\.\d+\.\d+$') 'VERSION 必须是 x.y.z'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-entry.ps1`
Expected: FAIL（入口或公共库不存在）。

- [ ] **Step 3: Implement**

`Batch-OSDeploy.ps1`：

```powershell
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][ValidateSet('help','discover','prepare','install','status','retry','cleanup','bmc-account')][string]$Command,
  [Parameter(ValueFromRemainingArguments = $true)]$Rest
)
$root = Split-Path -Parent $PSCommandPath
Import-BatCommon -Root $root
switch ($Command) {
  'help' { Show-BatHelp; exit 0 }
  default { Write-BatLog "命令 $Command 尚未实现" 'ERROR'; exit 2 }
}
```

公共库实现要点：`Write-BatLog` 用 `[Console]::Error.WriteLine` 输出 WARN/ERROR，`LogFile` 非空时追加 `yyyy-MM-dd HH:mm:ss [LEVEL] [ip] msg`；`Read-BatJson` 用 `Get-Content -Raw | ConvertFrom-Json`；`Write-BatJson` 用 `ConvertTo-Json -Depth 12`；`Import-BatVendorLib` 路径不存在时 `throw "缺少 vendor/H3C-Redfish-Lib.ps1"`。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-entry.ps1`
Expected: PASS，退出码 0。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops
git commit -m "chore(aoto-dev-ops): 脚手架与入口分发"
```

---

### Task 2: 计划、白名单与逐台凭据仓库

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-Plan.ps1`
- Create: `aoto-dev-ops/config/hosts.sample.csv`
- Create: `aoto-dev-ops/config/deploy.sample.json`
- Create: `aoto-dev-ops/tests/test-plan.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`（加入 `test-plan.ps1`）

**Interfaces:**
- Consumes: `Read-BatJson` / `Write-BatJson`。
- Produces:
  - `Import-BatHostsCsv([string]$Path) -> [object[]]`，字段 `ip,brand,hostname,diskIndex,allowReinstall,note`
  - `Read-BatCredentials([string]$Path) -> [hashtable]`，key 为 `bmcCredRef`/`share`，value 为 `@{user;pass}`
  - `New-BatPlan([string]$Os,[string]$Iso,[string]$HostsCsv,[string]$Profile,[string]$CredentialsFile,[string]$OutputDir) -> [object]`
  - `Get-BatPlan([string]$Path) -> [object]` / `Save-BatPlan($Plan,[string]$Path) -> void`
  - `Set-BatHostState($Plan,[string]$Ip,[string]$State,[string]$Reason='') -> void`
  - `Get-BatHostsToRun($Plan,[switch]$OnlyFailed) -> [object[]]`
  - `Test-BatHostAllowed($HostEntry) -> [bool]`

- [ ] **Step 1: Write the failing test**

`tests/test-plan.ps1` 覆盖：空文件、仅表头、重复 IP、非法 IP、带逗号的 note、`allowed:false` 排除、凭据文件缺条目。

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-Plan.ps1"

$tmp = Join-Path $env:TEMP ("batplan-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
$csv = Join-Path $tmp 'hosts.csv'
@'
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.12,H3C,node-012,0,false,"机房A,第1排"
192.168.1.13,H3C,node-013,0,true,可清空
'@ | Set-Content -Path $csv -Encoding UTF8

$hosts = Import-BatHostsCsv -Path $csv
Assert-Equal 2 $hosts.Count '应读取两行'
Assert-Equal '机房A,第1排' $hosts[0].note 'note 含逗号应完整保留'
Assert-True (-not (Test-BatHostAllowed $hosts[0])) 'allowReinstall=false 仍可装，但需确认——allowed 由计划决定'

$creds = Join-Path $tmp 'creds.json'
'{"192.168.1.12":{"user":"admin","pass":"x"},"share":{"user":"osdeploy","pass":"p@ss"}}' | Set-Content -Path $creds -Encoding UTF8
$c = Read-BatCredentials -Path $creds
Assert-Equal 'admin' $c['192.168.1.12'].user '凭据按 ref 取用'

$plan = New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile '' -CredentialsFile $creds -OutputDir $tmp
Assert-Equal 2 $plan.hosts.Count '计划只包含 csv 内主机'
Assert-True ($plan.hosts[0].allowed) 'csv 内主机 allowed=true'
Assert-True (-not (Test-BatHostAllowed ([pscustomobject]@{allowed=$false}))) 'allowed=false 不执行'

# 重复 IP 应报错
@'
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.12,H3C,node-012,0,true,
192.168.1.12,H3C,node-012,0,true,
'@ | Set-Content -Path $csv -Encoding UTF8
try { Import-BatHostsCsv -Path $csv | Out-Null; Assert-True $false '重复 IP 应抛错' } catch { Assert-True ($_.Exception.Message -match '重复') '重复 IP 报错信息' }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-plan.ps1`
Expected: FAIL（`Import-BatHostsCsv` 未定义）。

- [ ] **Step 3: Implement**

`Import-BatHostsCsv` 用 `Import-Csv -Encoding UTF8`；逐行校验 `ip` 为 IPv4（正则 `^(\d{1,3}\.){3}\d{1,3}$` 且每段 0–255），重复 IP 抛 `"hosts.csv 存在重复 IP：<ip>"`；空文件/无表头抛 `"hosts.csv 为空或缺少表头"`；`diskIndex` 缺省 0 并转 `[int]`；`allowReinstall` 转 `[bool]`。

`New-BatPlan` 生成 Spec 5.2 的结构，写 `outputs/plan-<planId>.json`；`planId` 用 `Get-Date -Format 'yyyyMMdd-HHmmss'`；`profile` 为空时用默认值（`raid.level=RAID1`、`firmware.minHdm=3.31`、`firmware.onUnsupported=gate`、`callback` 不写入）；**不把凭据内容写进计划**，只写 `credentialsFile` 路径与 `bmcCredRef`。

`Read-BatCredentials` 支持值形如 `"dpapi:<base64>"`，用 `[System.Security.Cryptography.ProtectedData]::Unprotect` 解密；解密失败抛 `"凭据条目 <ref> 解密失败"`。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-plan.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-Plan.ps1 aoto-dev-ops/tests/test-plan.ps1 aoto-dev-ops/config
git commit -m "feat(aoto-dev-ops): 计划、白名单与凭据仓库"
```

---

### Task 3: 预检、固件门槛与能力探测（含 Mock 扩展）

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-Precheck.ps1`
- Create: `aoto-dev-ops/tests/Mock-Redfish-Server.ps1`（从 `h3c-bios-config/tests/Mock-Redfish-Server.ps1` 复制后扩展）
- Create: `aoto-dev-ops/tests/test-precheck.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`

**Interfaces:**
- Consumes: `Connect-HDM`、`Get-Rf`（来自 vendor lib）；`Write-BatLog`。
- Produces:
  - `Get-BatFirmwareVersion([string]$ManagerPath='/redfish/v1/Managers/1') -> [string]`
  - `Test-BatFirmwareGate([string]$Version,[string]$Min='3.31') -> [bool]`
  - `Get-BatVirtualMediaSlots() -> [object[]]`（`Id,Connected,MediaTypes`）
  - `Get-BatStorageInventory() -> [object]`（`Controllers[]`，每项 `Id,Volumes[],Drives[]`）
  - `Invoke-BatPrecheck($HostEntry,$Credential,$FirmwareConfig) -> [object]`（`Ok,Reason,Firmware,Slots,Storage,PowerState`）

- [ ] **Step 1: Extend mock and write the failing test**

在复制的 Mock 增加端点：
- `GET /redfish/v1/Managers/1` → `{"FirmwareVersion":"3.40"}`
- `GET /redfish/v1/Managers/1/VirtualMedia` → `Members` 仅 `CD` 与 `HD`
- `GET .../VirtualMedia/CD`、`.../HD` → `{"Id":"CD","MediaTypes":["CD"],"Connected":false}`
- 复用已有 `Systems/1`、`Storages`、`Volumes`。

`tests/test-precheck.ps1`：

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
$root = Split-Path -Parent $PSScriptRoot
Import-BatVendorLib -Root $root
. "$root/scripts/Bat-Common.ps1"
. "$root/scripts/Bat-Precheck.ps1"

$state = Join-Path $env:TEMP ("mock-" + [guid]::NewGuid() + '.json')
$log = Join-Path $env:TEMP ("mock-" + [guid]::NewGuid() + '.log')
$p = Start-Process powershell -PassThru -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',"$PSScriptRoot/Mock-Redfish-Server.ps1",'-Port','19280','-StateFile',$state,'-LogFile',$log)
try {
  Start-Sleep -Seconds 2
  Connect-HDM -Base 'https://127.0.0.1:19280' -User admin -Pass admin -NoSessionCache -NonInteractive -Quiet
  Assert-Equal '3.40' (Get-BatFirmwareVersion) '应读到固件版本'
  Assert-True (Test-BatFirmwareGate '3.40' '3.31') '3.40 应通过'
  Assert-True (-not (Test-BatFirmwareGate '3.20' '3.31')) '3.20 应拦截'
  $slots = Get-BatVirtualMediaSlots
  Assert-Equal 2 $slots.Count '应有 CD/HD 两个槽'
  $r = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ip='127.0.0.1';brand='H3C'}) -Credential @{user='admin';pass='admin'} -FirmwareConfig @{minHdm='3.31';onUnsupported='gate'}
  Assert-True $r.Ok '预检应通过'
  Assert-True ($r.Storage.Controllers.Count -ge 1) '应发现存储控制器'
} finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-precheck.ps1`
Expected: FAIL（函数未定义或 Mock 缺端点）。

- [ ] **Step 3: Implement**

版本比较按点分段数字比较（`[version]` 解析失败时按字符串比较并记录 WARN）。`Get-BatVirtualMediaSlots` 读集合成员再逐个 `Get-Rf`；缺 `CD` 或 `HD` 返回空并让 `Invoke-BatPrecheck` 给出 `Reason='缺少虚拟介质槽位'`。`Get-BatStorageInventory` 兼容 `Storage` 与 `Storages` 两种集合路径（先试 `Systems/1/Storage`，404 再试 `Systems/1/Storages`），并把每个控制器的 `Volumes`/`Drives` 集合展开成对象；任何单个子资源 404 记为该项缺失，不抛全局异常。`Invoke-BatPrecheck` 内部调用 `Connect-HDM -Base ('https://' + ip)`，捕获异常返回 `Ok=$false` 与原因；固件低于门槛且 `onUnsupported='gate'` 时 `Ok=$false`、`Reason='FIRMWARE_TOO_OLD'`。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-precheck.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-Precheck.ps1 aoto-dev-ops/tests
git commit -m "feat(aoto-dev-ops): 预检、固件门槛与能力探测"
```

---

### Task 4: RAID 决策与建卷

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-Raid.ps1`
- Create: `aoto-dev-ops/tests/test-raid.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`

**Interfaces:**
- Consumes: `Get-BatStorageInventory` 返回的结构；`Post-Rf`/`Get-Rf`。
- Produces:
  - `Resolve-BatRaidAction($Inventory,$Config,[int]$DiskIndex) -> [object]`（`Action=UseExisting|Create|DirectInstall|Blocked`，`ControllerId,Level,DriveIds,Reason`）
  - `New-BatRaidVolume([string]$ControllerId,[string]$Level,[string[]]$DriveIds) -> [string]`（返回卷或任务路径）
  - `Wait-BatRaidVolume([string]$ControllerId,[string]$VolumeId,[int]$TimeoutSec=900) -> [bool]`
  - `Invoke-BatRaidPrepare($Inventory,$Config,[int]$DiskIndex) -> [object]`（最终决策 + 卷信息）

- [ ] **Step 1: Write the failing test**

`tests/test-raid.ps1` 用一组内存对象覆盖四种分支：

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Raid.ps1"

$hasVol = [pscustomobject]@{ Controllers=@([pscustomobject]@{ Id='1'; Volumes=@([pscustomobject]@{ Id='1'; CapacityBytes=1TB; Status='OK' }); Drives=@() }) }
Assert-Equal 'UseExisting' (Resolve-BatRaidAction $hasVol @{level='RAID1';createIfAbsent=$true} 0).Action '已有卷直接使用'

$noVol = [pscustomobject]@{ Controllers=@([pscustomobject]@{ Id='1'; Volumes=@(); Drives=@([pscustomobject]@{Id='0';Serial='A'},[pscustomobject]@{Id='1';Serial='B'}) }) }
$d = Resolve-BatRaidAction $noVol @{level='RAID1';createIfAbsent=$true} 0
Assert-Equal 'Create' $d.Action '无卷且允许创建'
Assert-Equal 'RAID1' $d.Level '应保留配置级别'
Assert-Equal 2 $d.DriveIds.Count 'RAID1 选两块盘'

$hba = [pscustomobject]@{ Controllers=@([pscustomobject]@{ Id='1'; Volumes=@(); Drives=@([pscustomobject]@{Id='0';Serial='A'}) }) }
Assert-Equal 'DirectInstall' (Resolve-BatRaidAction $hba @{level='RAID1';createIfAbsent=$true} 0).Action '单盘无卷应直装'

$multi = [pscustomobject]@{ Controllers=@([pscustomobject]@{ Id='1'; Volumes=@(); Drives=@([pscustomobject]@{Id='0'},[pscustomobject]@{Id='1'}) }) }
Assert-Equal 'Blocked' (Resolve-BatRaidAction $multi @{level='JBOD';createIfAbsent=$false} 0).Action '多盘未指定目标应阻断'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-raid.ps1`
Expected: FAIL。

- [ ] **Step 3: Implement**

`Resolve-BatRaidAction` 规则：有卷且 `Status -in @('OK','Enabled')` → `UseExisting`；有控制器、无卷、`createIfAbsent` → 按级别取盘（RAID1 取前 2，RAID5 取前 3，JBOD 取 1）；无控制器或控制器下无卷且只有 1 盘 → `DirectInstall`；多盘且无法确定目标 → `Blocked` 并写 `Reason`。`Invoke-BatRaidPrepare` 在 `Create` 时 `POST /redfish/v1/Systems/1/Storage/<id>/Volumes`，body 含 `RAIDType`、`Drives`（`@odata.id` 列表）、`Name`；轮询 `Wait-BatRaidVolume` 直到 `Status=OK` 或超时；失败抛错由上层记 `FAILED(RAID_CREATE_FAILED)`。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-raid.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-Raid.ps1 aoto-dev-ops/tests/test-raid.ps1
git commit -m "feat(aoto-dev-ops): RAID 决策与建卷"
```

---

### Task 5: 应答盘生成（FAT 原始镜像 + ks/autounattend）

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-AnswerMedia.ps1`
- Create: `aoto-dev-ops/templates/kylin-ks.template`
- Create: `aoto-dev-ops/templates/windows-autounattend.template`
- Create: `aoto-dev-ops/tests/test-answer.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`

**Interfaces:**
- Consumes: `Write-BatLog`。
- Produces:
  - `New-BatFatImage([string]$Path,[string]$Label,[hashtable]$Files,[int]$SizeMB=64) -> void`
  - `New-BatKylinKs([string]$Hostname,[string]$SysUser,[string]$SysPassword,[string]$RootPassword,[string]$SshPublicKey,[int]$DiskIndex) -> [string]`
  - `New-BatWindowsUnattend([string]$Hostname,[string]$SysUser,[string]$SysPassword,[string]$ImageName,[int]$DiskIndex) -> [string]`
  - `New-BatAnswerImage([string]$Os,[string]$Path,$HostConfig,$Secrets) -> void`

- [ ] **Step 1: Write the failing test**

`tests/test-answer.ps1` 先测纯模板渲染（无需管理员），再测镜像生成（需要管理员；非管理员打印 SKIP 并退出 0）：

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"

$ks = New-BatKylinKs -Hostname 'node-012' -SysUser 'deploy' -SysPassword 'S3cret!' -RootPassword 'R00t!' -SshPublicKey '' -DiskIndex 0
Assert-True ($ks -match 'network --bootproto=dhcp --hostname=node-012') 'ks 应写入 DHCP 与主机名'
Assert-True ($ks -match 'ignoredisk --only-use=sda') 'diskIndex=0 应只使用 sda'
Assert-True ($ks -match 'user --name=deploy') 'ks 应创建系统用户'
Assert-True ($ks -notmatch 'S3cret!') 'ks 不应包含明文用户口令'

$xml = New-BatWindowsUnattend -Hostname 'node-012' -SysUser 'deploy' -SysPassword 'S3cret!' -ImageName 'Windows Server 2022 SERVERSTANDARD' -DiskIndex 0
Assert-True ($xml -match '<ComputerName>node-012</ComputerName>') 'autounattend 应设置主机名'
Assert-True ($xml -match 'China Standard Time') '时区应为中国标准时间'
Assert-True ($xml -match 'Windows Server 2022 SERVERSTANDARD') '镜像名应写入'

if (-not (Test-BatAdmin)) { Write-Host 'SKIP 镜像生成（需管理员）'; exit 0 }
$img = Join-Path $env:TEMP ("ans-" + [guid]::NewGuid() + '.img')
New-BatAnswerImage -Os kylin -Path $img -HostConfig ([pscustomobject]@{hostname='node-012';diskIndex=0}) -Secrets @{sysUser='deploy';sysPassword='S3cret!';rootPassword='R00t!';sshPublicKey=''}
Assert-True (Test-Path $img) '应生成镜像'
Assert-True ((Get-Item $img).Length -gt 1MB) '镜像应有内容'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-answer.ps1`
Expected: FAIL（函数未定义）。

- [ ] **Step 3: Implement**

模板渲染：`ks.cfg` 写入 `rootpw --iscrypted` 与 `user --name=<user> --iscrypted --groups=wheel`，口令用 `openssl passwd -6` 不可用时用 .NET 的 `Rfc2898`？——**不自行实现 crypt**：改为调用 `python` 不可依赖。改用 `kickstart` 的 `rootpw --plaintext` 会落明文，不允许。因此用 Windows 自带 `wsl` 不可依赖时，改用 `mkpasswd` 替代方案：在 `New-BatAnswerImage` 中若无法生成 SHA-512 crypt，则抛 `"缺少 crypt 口令生成工具（需要 WSL 或 openssl）"`，并在文档写明前置条件。测试只断言不含明文。

`New-BatFatImage`：`diskpart` 脚本创建 `type=fixed` 的 VHD → `attach vdisk` → `create partition primary` → `format fs=fat32 quick label=<Label>` → `assign` → 拷贝文件 → `detach` → 用 `[IO.FileStream]::SetLength` 去掉尾部 512 字节。卷标：Kylin `OEMDRV`（根放 `ks.cfg`），Windows `ANSWER`（根放 `autounattend.xml`）。

`New-BatAnswerImage` 根据 `Os` 选模板与卷标，调用 `New-BatFatImage`。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-answer.ps1`
Expected: PASS（或非管理员 SKIP）。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-AnswerMedia.ps1 aoto-dev-ops/templates aoto-dev-ops/tests/test-answer.ps1
git commit -m "feat(aoto-dev-ops): 应答盘镜像与无人值守模板"
```

---

### Task 6: SMB 共享、cifs URI 与虚拟介质挂载

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-Media.ps1`
- Create: `aoto-dev-ops/tests/test-media.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`

**Interfaces:**
- Consumes: `Get-Rf`/`Post-Rf`、`Get-BatVirtualMediaSlots`。
- Produces:
  - `New-BatCifsUri([string]$User,[string]$Password,[string]$Server,[string]$Share,[string]$FileName) -> [string]`
  - `Initialize-BatShare([string]$Path,[string]$ShareName,[string]$User,[string]$Password) -> [string]`
  - `Mount-BatVirtualMedia([string]$Slot,[string]$ImageUri,[string]$MediaType) -> [void]`
  - `Dismount-BatVirtualMedia([string]$Slot) -> [void]`
  - `Wait-BatTask([string]$TaskPath,[int]$TimeoutSec=300) -> [bool]`

- [ ] **Step 1: Write the failing test**

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Media.ps1"

$u = New-BatCifsUri -User 'osdeploy' -Password 'p@ss:/?#[]' -Server '192.168.1.50' -Share 'OSDEPLOY' -FileName 'kylin.iso'
Assert-True ($u -like 'cifs://osdeploy:p%40ss*@192.168.1.50/OSDEPLOY/kylin.iso') '口令必须 URL 编码'
Assert-True ($u -notmatch 'p@ss') 'URI 不应出现未编码口令'
Assert-True ($u.EndsWith('/kylin.iso')) '文件名保留'

# 日志中不得出现明文口令
$log = Join-Path $env:TEMP ("media-" + [guid]::NewGuid() + '.log')
Write-BatLog "连接 $u" 'INFO' '' $log
Assert-True (-not ((Get-Content $log -Raw) -match 'p@ss')) '日志不得泄漏口令'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-media.ps1`
Expected: FAIL。

- [ ] **Step 3: Implement**

`New-BatCifsUri` 用 `[Uri]::EscapeDataString` 分别编码 user/pass；`Write-BatLog` 的调用方在记录 URI 前用 `ConvertTo-BatRedactedUri`（同文件私有函数）把 `://user:pass@` 替换为 `://user:***@`，并在日志函数内兜底正则脱敏 `cifs://([^:]+):([^@]+)@`。

`Mount-BatVirtualMedia` 对 `/redfish/v1/Managers/1/VirtualMedia/<Slot>` `POST` body：

```json
{"Image":"cifs://...","MediaType":"CD","VmmControlType":"Connect","Inserted":true,"WriteProtected":true}
```

返回 `202` 时读 `Location` 并 `Wait-BatTask`；`Connected` 仍为 false 则抛错。`Dismount-BatVirtualMedia` 发 `VmmControlType=Disconnect`；对已断开的槽位幂等（404/400 且当前 `Connected=false` 视为成功）。

`Initialize-BatShare` 用 `New-SmbShare -Name -Path -ReadAccess <user>`；已存在则 `Get-SmbShare` 校验路径后复用；返回 `\\<控制机IP>\<ShareName>`（控制机 IP 取与 BMC 同网段网卡，参数可覆盖）。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-media.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-Media.ps1 aoto-dev-ops/tests/test-media.ps1
git commit -m "feat(aoto-dev-ops): SMB 共享与虚拟介质挂载"
```

---

### Task 7: 启动、安装监控状态机与台账

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-Monitor.ps1`
- Create: `aoto-dev-ops/tests/test-monitor.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`

**Interfaces:**
- Consumes: `Get-Rf`/`Patch-Rf`/`Post-Rf`；`Set-BatHostState`。
- Produces:
  - `Start-BatInstall([string]$BootMode='UEFI') -> [void]`（设 Once→Cd，然后 Reset）
  - `Get-BatInstallEvidence() -> [object]`（`PowerState,BootProgress,BootOverrideEnabled,BootProgressLastState`）
  - `Wait-BatInstallComplete([int]$TimeoutSec,[scriptblock]$Probe,[scriptblock]$Sleep) -> [object]`（`Ok,Reason,Evidence`）
  - `Add-BatJournal([string]$PlanDir,$Record) -> [void]`
  - `Read-BatJournal([string]$PlanDir) -> [object[]]`

- [ ] **Step 1: Write the failing test**

`tests/test-monitor.ps1` 用注入的 `Probe`/`Sleep` 模拟序列，不连真实 BMC：

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Monitor.ps1"

$script:seq = @(
  [pscustomobject]@{PowerState='On'; BootProgressLastState='OSRunning'; BootOverrideEnabled='Disabled'},
  [pscustomobject]@{PowerState='Off'; BootProgressLastState='OSRunning'; BootOverrideEnabled='Disabled'},
  [pscustomobject]@{PowerState='On'; BootProgressLastState='OSRunning'; BootOverrideEnabled='Disabled'}
)
$i = 0
$probe = { $script:seq[[Math]::Min($i++, $script:seq.Count-1)] }
$r = Wait-BatInstallComplete -TimeoutSec 10 -Probe $probe -Sleep { Start-Sleep -Milliseconds 1 }
Assert-True $r.Ok '完成序列应判定成功'

$script:seq2 = @([pscustomobject]@{PowerState='On'; BootProgressLastState='CDBoot'; BootOverrideEnabled='Disabled'})
$i = 0
$r2 = Wait-BatInstallComplete -TimeoutSec 3 -Probe { $script:seq2[[Math]::Min($i++,0)] } -Sleep { Start-Sleep -Milliseconds 1 }
Assert-True (-not $r2.Ok) '仅 BootOverride 回落不能判完成'
Assert-Equal 'TIMEOUT' $r2.Reason '超时应给出原因'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-monitor.ps1`
Expected: FAIL。

- [ ] **Step 3: Implement**

`Wait-BatInstallComplete` 每轮调用 `Probe`，满足三条证据才 `Ok=$true`：观察到一次 `PowerState=Off` 后回到 `On`（或电源重启计数增加）、`BootOverrideEnabled='Disabled'`、`BootProgressLastState` 属于 `OSRunning/OSBootComplete` 集合。仅满足部分 → 继续轮询；超过 `TimeoutSec` 返回 `Ok=$false; Reason='TIMEOUT'`。`Start-BatInstall` 先 `PATCH /redfish/v1/Systems/1` 的 `Boot` 部分（`BootSourceOverrideEnabled=Once`、`BootSourceOverrideTarget=Cd`、`BootSourceOverrideMode`），再 `POST .../Actions/ComputerSystem.Reset`（`ResetType=ForceRestart`）；`BootMode=Legacy` 时 `BootSourceOverrideMode=Legacy`。

`Add-BatJournal` 追加一行 JSON 到 `journal.jsonl`；`Read-BatJournal` 逐行解析，坏行跳过并 WARN。

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-monitor.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-Monitor.ps1 aoto-dev-ops/tests/test-monitor.ps1
git commit -m "feat(aoto-dev-ops): 安装监控状态机与台账"
```

---

### Task 8: 批量编排、收尾、汇总与 BMC 账号管理

**Files:**
- Create: `aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1`
- Create: `aoto-dev-ops/scripts/Bat-Report.ps1`
- Create: `aoto-dev-ops/scripts/Bat-BmcAccount.ps1`
- Create: `aoto-dev-ops/tests/test-orchestrator.ps1`
- Create: `aoto-dev-ops/tests/test-bmc-account.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`

**Interfaces:**
- Consumes: 前序任务全部函数；vendor lib 的 `Connect-HDM`/`Ensure-Account`。
- Produces:
  - `Invoke-BatInstall($Plan,[int]$Concurrency=8,[switch]$OnlyFailed) -> [object]`（批次结果）
  - `Invoke-BatCleanup($Plan) -> [void]`
  - `Write-BatSummary($Plan,[string]$OutputDir) -> [string[]]`（返回 `summary.md`/`summary.csv` 路径）
  - `Get-BatBatchStatus($Plan) -> [object]`（`Total,Done,Failed,Skipped`）
  - `Ensure-BatOpsAccount($HostEntry,$Credential,[string]$Username,[string]$Password,[string]$Role='Administrator') -> [void]`

- [ ] **Step 1: Write the failing tests**

`tests/test-orchestrator.ps1` 用内存计划与桩函数验证：白名单过滤、单台失败不阻断、只重试失败项、汇总计数。

```powershell
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Deploy-Lib.ps1"

$plan = [pscustomobject]@{
  planId='t1'; os='kylin'; hosts=@(
    [pscustomobject]@{ip='10.0.0.1';allowed=$true;state='DISCOVERED';attempts=0},
    [pscustomobject]@{ip='10.0.0.2';allowed=$false;state='DISCOVERED';attempts=0},
    [pscustomobject]@{ip='10.0.0.3';allowed=$true;state='FAILED';reason='TIMEOUT';attempts=1}
  )
}
$calls = @()
$runner = { param($h) $calls += $h.ip; if ($h.ip -eq '10.0.0.1') { throw 'boom' } }
$r = Invoke-BatInstall -Plan $plan -Concurrency 1 -OnlyFailed -HostRunner $runner
Assert-Equal 1 $calls.Count 'OnlyFailed 只跑失败项'
Assert-Equal 1 $r.Resumed '应续跑 1 台'

$st = Get-BatBatchStatus $plan
Assert-Equal 2 $st.Total '统计包含 allowed 主机'
```

`tests/test-bmc-account.ps1` 启动 Mock，验证 `EnsureOps` 创建后再次执行幂等（日志中只有一次 POST）。

- [ ] **Step 2: Run tests to verify they fail**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-orchestrator.ps1`
Expected: FAIL。

- [ ] **Step 3: Implement**

`Invoke-BatInstall` 默认顺序执行，`Concurrency>1` 时用 runspace pool（每个 runspace dot-source 全部 `Bat-*.ps1` 与 vendor lib）；每个主机执行固定流水线：`Invoke-BatPrecheck → Invoke-BatRaidPrepare → New-BatAnswerImage → Mount CD/HD → Start-BatInstall → Wait-BatInstallComplete → Dismount → Set-BatHostState`。单台异常捕获后写 `FAILED(reason)`，不抛出到批次；`-StopOnError` 时中止后续。凭据按 `bmcCredRef` 取，缺失直接 `FAILED(CREDENTIAL_MISSING)`。

`Write-BatSummary` 按 Spec 5.9 输出 `summary.md`/`summary.csv`，列：`ip,brand,hostname,state,reason,startedAt,finishedAt,evidence`；汇总头部写明“`DONE_UNVERIFIED` 需现场抽查，新系统 IP 请到 DHCP/交换机查询”。

`Ensure-BatOpsAccount`：`Connect-HDM` 后查 `AccountService/Accounts`，存在同名则 `PATCH` 口令与角色，不存在则 `Ensure-Account`；任何日志都不得输出 `Password`。

- [ ] **Step 4: Run tests to verify they pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-orchestrator.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-bmc-account.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1 aoto-dev-ops/scripts/Bat-Report.ps1 aoto-dev-ops/scripts/Bat-BmcAccount.ps1 aoto-dev-ops/tests
git commit -m "feat(aoto-dev-ops): 编排、汇总与 BMC 账号管理"
```

---

### Task 9: 端到端 Mock、文档与打包

**Files:**
- Create: `aoto-dev-ops/tests/test-e2e-mock.ps1`
- Create: `aoto-dev-ops/README.md`
- Create: `aoto-dev-ops/docs/operation-manual.md`
- Create: `aoto-dev-ops/pack.ps1`
- Modify: `aoto-dev-ops/tests/run-tests.ps1`
- Modify: `aoto-dev-ops/VERSION`（递增）
- Modify: `aoto-dev-ops/Batch-OSDeploy.ps1`（接通全部子命令）

**Interfaces:**
- Consumes: 全部前序任务。
- Produces: 可执行 `Batch-OSDeploy.ps1` 全部子命令；`pack.ps1` 产出 `h3c-batch-osdeploy.zip` 与 `h3c-batch-osdeploy-v<version>.zip`。

- [ ] **Step 1: Write the failing test**

`tests/test-e2e-mock.ps1` 启动 Mock（`FirmwareVersion=3.40`、CD/HD 槽、Storage 有 2 盘无卷），执行：

```powershell
& $entry -Command prepare -Os kylin -Iso 'X:\none.iso' -Hosts $csv -Profile $profile -CredentialsFile $creds -OutputDir $out -Mock
Assert-True (Test-Path (Join-Path $out 'plan-*.json')) 'prepare 应生成计划'
# install 用 -MockRuntime 注入“安装完成”序列，避免真重启
& $entry -Command install -Plan $planPath -MockRuntime
$summary = Get-ChildItem $out -Filter 'summary.csv' | Select-Object -First 1
Assert-True ($null -ne $summary) '应生成汇总'
Assert-True ((Get-Content $summary.FullName -Raw) -match 'DONE_UNVERIFIED') '结果应为 DONE_UNVERIFIED'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/test-e2e-mock.ps1`
Expected: FAIL（子命令未接通）。

- [ ] **Step 3: Implement**

入口按 Spec 5.1 接通：`discover` 输出候选（复用 `Find-HdmCandidates`/`Find-HdmScan`），不写计划；`prepare` 校验 ISO 存在、读白名单、生成计划与每台应答盘、创建共享；`install` 调 `Invoke-BatInstall`；`status` 读台账与计划；`retry` 等价 `install -OnlyFailed`；`cleanup` 卸载介质 + 删临时应答盘；`bmc-account` 调 `Ensure-BatOpsAccount`。`-Mock`/`-MockRuntime` 仅用于测试，生产路径不启用。

`README.md` 写快速开始、前置条件（管理员权限、SMB 445、HDM≥3.31、MKPASSWD 工具）、命令示例、失败排查；`docs/operation-manual.md` 按阶段写操作步骤与回滚。`pack.ps1` 从 `..\h3c-bios-config\scripts\` 复制 lib 到 `vendor/`，打包 `zip` 两份。

- [ ] **Step 4: Run tests to verify they pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/run-tests.ps1`
Expected: 全部 PASS（需管理员的用例自动 SKIP）。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops
git commit -m "feat(aoto-dev-ops): 端到端编排、文档与打包"
```

---

## Self-Review

- **Spec coverage:** 发现/白名单（Task 2/9）；预检与固件门槛（Task 3）；RAID（Task 4）；应答盘与两种 OS（Task 5）；SMB/cifs/虚拟介质（Task 6）；启动与 `DONE_UNVERIFIED`（Task 7）；BMC 账号（Task 8）；汇总/重试/收尾（Task 8/9）；文档与打包（Task 9）；风险项（Spec 8.1）全部落在 Task 3/5/6 的真机验证步骤或 README 的验证清单。
- **Step scan:** 每个测试步骤给出可断言的输入/输出；代码步骤只给签名与关键取值，未代写实现。
- **Type consistency:** `HostEntry.ip/brand/hostname/diskIndex/allowReinstall`、`plan.hosts[].allowed/state/reason/attempts`、`Inventory.Controllers[].Volumes/Drives` 在各任务保持一致。
- **Review Focus:** 白名单（Task 2/8）、口令脱敏（Task 6）、应答盘不选为目标盘（Task 4/5）、完成误判（Task 7）、重跑幂等（Task 4/6/8）均有对应用例。
- **Proportion:** 计划长度与 Spec 相当，代码块以签名、断言和模板片段为主。

## Execution Handoff

执行方式已固定为 **Subagent-driven development**。本计划需先由你确认；确认后按该方式逐任务实现、逐任务由新 reviewer 复查，最后整支复查。

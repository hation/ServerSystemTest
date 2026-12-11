# 会话缓存登录 + BMC 自动发现 实现计划

> **历史归档（已取代）**：本计划为 2026-12-07 的实现计划快照。其中 `H3C-Discover` 的退出码契约（`2`=未发现 / `1`=参数错误）已由 2026-12-11 共享架构重构统一为 `0`=有候选 / `1`=零候选 / `2`=参数或库缺失。以下正文保留原貌；当前契约以 `docs/使用手册-命令版.md` 与 `docs/使用手册-详细讲解版.md` 为准。

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 Redfish Session Token 跨进程复用，并在不传 `-Base` 时自动发现 BMC；同时为 GUI 提供稳定的 `H3C-Discover.ps1 -Json` 机器可读入口。

**Architecture:** 会话缓存与发现都收进 `scripts\H3C-Redfish-Lib.ps1`：缓存层负责 DPAPI 加密落盘与原子写，`Connect-HDM` 先尝试缓存 Token 再回退原有登录；发现层先生成候选地址（历史 → 邻近 → 常用默认 → 本机网段），再做 TCP 端口探测与 Redfish 根资源校验。`scripts\H3C-Discover.ps1` 只做参数解析与 JSON/退出码契约，不重复扫描逻辑。

**Tech Stack:** Windows PowerShell 5.1、curl.exe、.NET `ProtectedData`（DPAPI）、`System.Net.Sockets`、现有 mock Redfish 测试框架（`tests\Mock-Redfish-Server.ps1`）。

**Spec:** `docs/superpowers/specs/2026-12-07-session-cache-and-hdm-discovery-design.md`

## Global Constraints

- 目标版本 1.5.0；不改 `gui/` 任何代码。
- 所有 HTTP 仍走 `curl.exe -sk --http1.1 --noproxy *`；不得引入新依赖。
- 新增/修改的 `.ps1` 保存为 UTF-8 with BOM（与现有脚本一致）；注释与提示用中文。
- 缓存不得落明文密码；Token 必须 DPAPI（CurrentUser）加密；错误信息不得打印 Token。
- 显式传 `-Base` 时不得执行任何发现/扫描动作。
- 非交互（`-Yes`、`-OutDir`、`-Json`、`H3C_NONINTERACTIVE=1`）下发现到多台必须报错列出候选，禁止 `Read-Host` 挂起。
- 测试隔离：测试进程必须设置 `H3C_SESSION_CACHE` 指向临时文件，禁止读写真实 `%LOCALAPPDATA%`。
- 发现失败不得静默回退到 `10.0.0.10`。
- **向后兼容（硬性，GUI 在另一会话直接调用旧脚本）**：
  - 六个入口脚本（`H3C-FRU`、`H3C-Apply-All`、`H3C-CheckAll`、`H3C-Step`、`H3C-Step-Rev`、`H3C-SetBmcDhcp`）的 param 块**只允许**把 `H3C-FRU.ps1` 的 `$Base` 默认值从 `'https://10.0.0.10'` 改为 `''`；参数名、参数类型、参数顺序、其他默认值一律不动。
  - `-Base` 显式传入时行为与 1.4.2 完全一致：不发现、不扫描、不额外探测。
  - FRU 的 `-Yes` / `-OutDir` / `-BackupFile` / `progress.jsonl` / `result.json` 字段与退出码语义不变（`test-fru-contract.ps1` 必须持续通过）。
  - `Connect-HDM` 及库里既有导出函数只增参数/新增函数，不改既有签名与返回结构；新参数全部带默认值，旧调用方式无需修改。
  - 省略 `-Base` 的唯一语义变化：FRU 由“固定连 10.0.0.10”改为“自动发现”（常用默认必须包含 `https://10.0.0.10`~`10.0.0.20` 与 `https://192.168.1.2`，保证旧目标仍能命中）；其余五个脚本由“交互询问地址”改为“自动发现”。

## Review Focus

- **显式 `-Base` 的零开销**：普通调用不得多一次扫描或探测请求，否则每次执行都变慢。
- **缓存异常不得阻断业务**：JSON 损坏、目录无权限、DPAPI 解密失败（换用户/换机器）都必须按“未命中”继续登录。
- **非交互多候选**：`-Yes` / `-OutDir` / GUI 调用遇到多台设备必须立即失败并列出候选，不能等待输入。
- **凭据错误不等于没设备**：发现阶段不得因登录 401 丢弃候选，应交给 `Connect-HDM` 抛出清晰认证失败。
- **同主机多端口/过期/401**：缓存 key 必须含非默认端口；过期或 Token 被拒时必须删除/忽略条目并回退登录。
- **旧调用方回归**：GUI 等旧调用方按 1.4.2 方式传参（显式 `-Base`、`-Yes`、`-OutDir`）时，参数、stdout 关键内容、`result.json` 契约与退出码均不得变化。

---

### Task 1: 会话缓存存储层

**Files:**
- Modify: `scripts/H3C-Redfish-Lib.ps1`（在 `Connect-HDM` 之前新增缓存函数区）
- Test: `tests/test-session-cache.ps1`（新建）
- Modify: `tests/run-all.ps1`（把 `test-session-cache.ps1` 加入 `$script:testFiles`）

**Interfaces:**
- Consumes: 无
- Produces:
  - `Get-HdmSessionCachePath([string]$Path) -> string`：显式 `-Path` > `$env:H3C_SESSION_CACHE` > `$env:LOCALAPPDATA\h3c-bios-config\sessions.json`（`LOCALAPPDATA` 为空时 `$env:TEMP\h3c-bios-config-sessions.json`）。
  - `Get-HdmSessionCache([string]$Path) -> [pscustomobject]`：`{ Version = 1; Entries = [hashtable] }`；文件缺失返回空表；解析失败把文件改名为 `<path>.corrupt-<yyyyMMddHHmmss>` 后返回空表。
  - `Set-HdmSessionCacheEntry([string]$Key, $Entry, [string]$Path)`：添加/覆盖并落盘；总条目超过 20 时按 `lastOkUtc` 升序删最旧。
  - `Remove-HdmSessionCacheEntry([string]$Key, [string]$Path)` / `Clear-HdmSessionCache([string]$Path)`。
  - `Get-HdmSessionCacheKey([string]$Base, [string]$User) -> string`：`host[:port]|user`；host 小写；https=443/http=80 时省略端口。
  - `ConvertTo-HdmProtectedToken([string]$Token) -> string`：返回 `DPAPI:<base64>`。
  - `ConvertFrom-HdmProtectedToken([string]$Protected) -> string`：解密失败返回 `$null`（不抛）。
  - 条目字段固定为：`base`、`user`、`vendor`、`token`、`sessionId`、`expiresUtc`、`updatedUtc`、`lastOkUtc`（时间均为 UTC ISO-8601 字符串，`expiresUtc` 可为 `$null`）。

- [ ] **Step 1: 写失败测试**

```powershell
# tests/test-session-cache.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$cacheFile = Join-Path $env:TEMP ('h3c-cache-test-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheFile

function New-TestEntry([string]$Base, [string]$Token, [datetime]$LastOk) {
    @{
        base = $Base; user = 'admin'; vendor = 'H3C'
        token = (ConvertTo-HdmProtectedToken $Token); sessionId = '/redfish/v1/SessionService/Sessions/1'
        expiresUtc = (Get-Date).AddHours(1).ToUniversalTime().ToString('o')
        updatedUtc = $LastOk.ToUniversalTime().ToString('o')
        lastOkUtc  = $LastOk.ToUniversalTime().ToString('o')
    }
}

# key 规则
Assert-Equal (Get-HdmSessionCacheKey -Base 'https://10.0.0.12' -User 'admin') '10.0.0.12|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'https://10.0.0.12:443' -User 'admin') '10.0.0.12|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'http://10.0.0.12:80' -User 'admin') '10.0.0.12|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'https://10.0.0.12:8443' -User 'admin') '10.0.0.12:8443|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'HTTPS://BMC.Example.COM' -User 'admin') 'bmc.example.com|admin'
Assert-Equal (Get-HdmSessionCachePath) $cacheFile

# DPAPI 往返：密文不含明文，可解回
$p = ConvertTo-HdmProtectedToken 'testtoken'
Assert-Equal ($p -match '^DPAPI:') $true -Msg 'Token 应为 DPAPI: 前缀'
Assert-Equal ($p -match 'testtoken') $false -Msg '密文不得含明文 Token'
Assert-Equal (ConvertFrom-HdmProtectedToken $p) 'testtoken'
Assert-Equal (ConvertFrom-HdmProtectedToken 'DPAPI:not-base64!!') $null -Msg '坏密文应返回 $null'

# 读写往返
$key = Get-HdmSessionCacheKey -Base 'https://10.0.0.12' -User 'admin'
Set-HdmSessionCacheEntry $key (New-TestEntry 'https://10.0.0.12' 'tok-a' (Get-Date)) -Path $cacheFile
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal ($c.Entries[$key].base) 'https://10.0.0.12'
Assert-Equal (ConvertFrom-HdmProtectedToken $c.Entries[$key].token) 'tok-a'
$raw = [IO.File]::ReadAllText($cacheFile)
Assert-Equal ($raw -match 'tok-a') $false -Msg '磁盘文件不得出现明文 Token'

# 上限 20：最旧被淘汰
for ($i = 0; $i -lt 21; $i++) {
    Set-HdmSessionCacheEntry ("10.0.0.{0}|admin" -f (100 + $i)) (New-TestEntry 'https://x' "t$i" (Get-Date).AddMinutes($i)) -Path $cacheFile
}
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal $c.Entries.Count 20 -Msg '条目上限应为 20'
Assert-Equal ($c.Entries.ContainsKey('10.0.0.100|admin')) $false -Msg '最旧条目应被淘汰'

# 删除/清空
Remove-HdmSessionCacheEntry '10.0.0.101|admin' -Path $cacheFile
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal ($c.Entries.ContainsKey('10.0.0.101|admin')) $false
Clear-HdmSessionCache -Path $cacheFile
Assert-Equal (Get-HdmSessionCache -Path $cacheFile).Entries.Count 0

# 损坏 JSON → 备份后重建
[IO.File]::WriteAllText($cacheFile, '{broken')
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal $c.Entries.Count 0 -Msg '损坏文件应按空缓存处理'
Assert-Equal (@(Get-ChildItem -LiteralPath (Split-Path -Parent $cacheFile) -Filter ((Split-Path -Leaf $cacheFile) + '.corrupt-*') -File).Count -ge 1) $true -Msg '损坏文件应被改名备份'
Set-HdmSessionCacheEntry $key (New-TestEntry 'https://10.0.0.12' 'tok-b' (Get-Date)) -Path $cacheFile
Assert-Equal ((Get-HdmSessionCache -Path $cacheFile).Entries.Count) 1 -Msg '损坏后应可重建'

Remove-Item -Force $cacheFile -ErrorAction SilentlyContinue
Write-Output 'PASS: test-session-cache.ps1 全部通过'
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-session-cache.ps1`
Expected: FAIL，提示 `ConvertTo-HdmProtectedToken` / `Get-HdmSessionCacheKey` 等命令不存在。

- [ ] **Step 3: 实现缓存函数区**

在 `scripts/H3C-Redfish-Lib.ps1` 的 `Connect-HDM` 定义之前插入（约第 91 行）。要点：

- `Get-HdmSessionCachePath`：参数优先，其次环境变量，最后默认路径；返回绝对路径。
- `Get-HdmSessionCache`：`Test-Path` 缺失即返回 `[pscustomobject]@{ Version = 1; Entries = @{} }`；`ConvertFrom-Json` 失败则 `Move-Item` 到 `.corrupt-<yyyyMMddHHmmss>` 再返回空表；成功时把 `$raw.Entries` 的 PSCustomObject 属性复制到 `[hashtable]`（key 不区分大小写）。
- `Set-HdmSessionCacheEntry`：读→改→写；确保目录存在；写同目录临时文件（`[IO.Path]::GetTempFileName()` 落在系统临时目录时改用 `$dir\.sessions.<guid>.tmp`），`Move-Item -Force` 原子替换；超过 20 条按 `lastOkUtc` 字符串（ISO 可字典序比较）升序删除。
- `Remove-HdmSessionCacheEntry` / `Clear-HdmSessionCache`：读→改→写；文件不存在直接返回。
- `Get-HdmSessionCacheKey`：`[Uri]$Base` 取 `Host.ToLowerInvariant()` 与 `Port`；`(https,443)` / `(http,80)` 省略端口；`"$host|$User"`。
- `ConvertTo-HdmProtectedToken`：`[Text.Encoding]::UTF8.GetBytes($Token)` → `[Security.Cryptography.ProtectedData]::Protect($bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)` → `'DPAPI:' + [Convert]::ToBase64String(...)`；`$Token` 为空返回 `''`。
- `ConvertFrom-HdmProtectedToken`：非 `DPAPI:` 前缀或解密异常返回 `$null`。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-session-cache.ps1`
Expected: `PASS: test-session-cache.ps1 全部通过`，退出码 0。

- [ ] **Step 5: 登记到全量 runner 并提交**

把 `test-session-cache.ps1` 加到 `tests/run-all.ps1` 的 `$script:testFiles`（放在 `test-http-layer.ps1` 之后）。

```bash
git add scripts/H3C-Redfish-Lib.ps1 tests/test-session-cache.ps1 tests/run-all.ps1
git commit -m "feat: add DPAPI-backed Redfish session cache storage"
```

---

### Task 2: Connect-HDM 复用缓存 + Mock 支持

**Files:**
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Connect-HDM`，约 92-152 行）
- Modify: `tests/Mock-Redfish-Server.ps1`（根资源加 `RedfishVersion`；新增 `SessionService` 与 `DELETE Sessions` 路由）
- Modify: `tests/test-helpers.ps1`（默认隔离缓存路径）
- Test: `tests/test-connect-cache.ps1`（新建）
- Modify: `tests/run-all.ps1`

**Interfaces:**
- Consumes: Task 1 的全部缓存函数。
- Produces:
  - `Connect-HDM` 新签名：
    ```powershell
    param(
        [string]$Base = '',
        [Parameter(Mandatory = $true)][string]$User,
        [Parameter(Mandatory = $true)][string]$Pass,
        [switch]$NoSessionCache,
        [switch]$NonInteractive,
        [string]$SessionCachePath,
        [string[]]$Subnets,
        [scriptblock]$ProbeScript
    )
    ```
  - 行为：缓存可用时，先按 key 取 Token；Token 非空且未过期 → `GET /redfish/v1/Systems/1`；200 则 `$script:AuthMode='Session'`、`$script:Token` 复用并更新 `lastOkUtc`；401/403 删除条目；其他状态不删条目。均回退原登录流程。
  - 新登录成功：Session → 读 `GET /redfish/v1/SessionService` 的 `SessionTimeout`（缺失/失败用 1800），`expiresUtc = utcnow + timeout - 60`，`sessionId` 取登录响应 `Location` 头末段并写缓存；Basic → 写 `token=''`、`expiresUtc=$null` 的条目。
  - 关闭：`-NoSessionCache` 或 `$env:H3C_NO_SESSION_CACHE=1`；路径：`-SessionCachePath` 或 `$env:H3C_SESSION_CACHE`。
  - `-Base` 为空时本任务先 `throw '未指定 HDM 地址（Base）'`；Task 3 替换为自动发现。

- [ ] **Step 1: 改 Mock 与测试隔离（先让新测试有可观测行为）**

`tests/Mock-Redfish-Server.ps1`：
- 两处根资源响应体（`ProtectedAuthRequired` 分支与普通 `GET /redfish/v1/`）加入 `"RedfishVersion":"1.15.0"`。
- 在 `POST /redfish/v1/SessionService/Sessions` 路由后新增：
  - `GET /redfish/v1/SessionService` → 200 `{"@odata.id":"/redfish/v1/SessionService","Id":"SessionService","SessionTimeout":1800}`
  - `DELETE /redfish/v1/SessionService/Sessions/<任意>` → 204 空体

`tests/test-helpers.ps1` 顶部（`$ErrorActionPreference` 之前）加入：
```powershell
# 测试隔离：默认把会话缓存写到临时文件，避免污染真实 %LOCALAPPDATA%
$env:H3C_SESSION_CACHE = Join-Path $env:TEMP ('h3c-test-sessions-' + [guid]::NewGuid().ToString('N') + '.json')
```

- [ ] **Step 2: 写失败测试**

```powershell
# tests/test-connect-cache.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = 'http://127.0.0.1:19080'
$cache = Join-Path $env:TEMP ('h3c-connect-cache-' + [guid]::NewGuid().ToString('N') + '.json')
$key = Get-HdmSessionCacheKey -Base $MockBase -User 'admin'
$loginPattern = '^POST /redfish/v1/SessionService/Sessions '

function Put-Entry([string]$Token, [datetime]$Expires) {
    Set-HdmSessionCacheEntry $key @{
        base = $MockBase; user = 'admin'; vendor = 'Unknown'; token = (ConvertTo-HdmProtectedToken $Token)
        sessionId = '/redfish/v1/SessionService/Sessions/9'
        expiresUtc = $Expires.ToUniversalTime().ToString('o')
        updatedUtc = (Get-Date).ToUniversalTime().ToString('o')
        lastOkUtc  = (Get-Date).ToUniversalTime().ToString('o')
    } -Path $cache
}

# 1) Session 登录写缓存，第二次不发登录请求
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    $first = (ConvertFrom-HdmProtectedToken (Get-HdmSessionCache -Path $cache).Entries[$key].token)
    Assert-Equal $first 'testtoken' -Msg '首次 Session 登录应写缓存 Token'
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal (@($log | Where-Object { $_ -match $loginPattern }).Count) 1 -Msg '第二次连接不应再登录'
    Assert-Equal $script:AuthMode 'Session'
    Assert-Equal $script:Token 'testtoken'
} finally { Stop-Mock }

# 2) Token 401 → 删除并回退登录
Put-Entry 'badtoken' (Get-Date).AddHours(1)
Start-Mock -AuthMode Basic -ProtectedAuthRequired
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    Assert-Equal $script:AuthMode 'Session' -Msg '坏 Token 应回退 Session 登录'
    $newToken = ConvertFrom-HdmProtectedToken (Get-HdmSessionCache -Path $cache).Entries[$key].token
    Assert-Equal $newToken 'testtoken' -Msg '401 后应写入新 Token'
    $log = Get-Content -LiteralPath $script:MockLogFile -Raw -Encoding UTF8
    Assert-Equal ($log -match 'GET /redfish/v1/Systems/1 401') $true -Msg '应先发生 Token 校验 401'
} finally { Stop-Mock }

# 3) 过期 → 直接登录，不做 Token 校验
Put-Entry 'testtoken' (Get-Date).AddMinutes(-5)
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal ($log[0] -match '^GET /redfish/v1/ ') $true -Msg '过期条目应直接走 Basic 探测'
    Assert-Equal (@($log | Where-Object { $_ -match $loginPattern }).Count) 1
} finally { Stop-Mock }

# 4) Basic 设备写空 token 条目
$cache2 = Join-Path $env:TEMP ('h3c-connect-cache-basic-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache2
    $e = (Get-HdmSessionCache -Path $cache2).Entries[$key]
    Assert-Equal $e.token '' -Msg 'Basic 条目 token 应为空'
    Assert-Equal $e.expiresUtc $null
} finally { Stop-Mock }

# 5) 损坏 JSON → 重建且继续
$cache3 = Join-Path $env:TEMP ('h3c-connect-cache-broken-' + [guid]::NewGuid().ToString('N') + '.json')
[IO.File]::WriteAllText($cache3, '{broken')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache3
    Assert-Equal $script:AuthMode 'Basic'
    Assert-Equal ((Get-HdmSessionCache -Path $cache3).Entries.Count) 1 -Msg '损坏后应重建条目'
} finally { Stop-Mock }

# 6) 无法解密的 Token → 视为未命中
$cache4 = Join-Path $env:TEMP ('h3c-connect-cache-badtoken-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry $key @{ base = $MockBase; user = 'admin'; vendor = ''; token = 'DPAPI:zzz'; sessionId = ''; expiresUtc = (Get-Date).AddHours(1).ToUniversalTime().ToString('o'); updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o') } -Path $cache4
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache4
    Assert-Equal $script:AuthMode 'Basic' -Msg '坏密文应回退登录'
} finally { Stop-Mock }

# 7) -NoSessionCache 不落盘
$cache5 = Join-Path $env:TEMP ('h3c-connect-cache-off-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache5 -NoSessionCache
    Assert-Equal (Test-Path -LiteralPath $cache5) $false -Msg '-NoSessionCache 不应写文件'
} finally { Stop-Mock }

# 8) 端口隔离：别的端口条目不影响本端口
$cache6 = Join-Path $env:TEMP ('h3c-connect-cache-port-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry '127.0.0.1:19081|admin' @{ base = 'http://127.0.0.1:19081'; user = 'admin'; vendor = ''; token = (ConvertTo-HdmProtectedToken 'badtoken'); sessionId = ''; expiresUtc = (Get-Date).AddHours(1).ToUniversalTime().ToString('o'); updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o') } -Path $cache6
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache6
    Assert-Equal $script:AuthMode 'Session'
    Assert-Equal ((Get-HdmSessionCache -Path $cache6).Entries.ContainsKey($key)) $true -Msg '应写入本端口 key'
} finally { Stop-Mock }

Remove-Item -Force $cache, $cache2, $cache3, $cache4, $cache5, $cache6 -ErrorAction SilentlyContinue
Write-Output 'PASS: test-connect-cache.ps1 全部通过'
```

- [ ] **Step 3: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-connect-cache.ps1`
Expected: FAIL（缓存未写入/第二次仍登录）。

- [ ] **Step 4: 改造 Connect-HDM**

保持现有 Basic 探测与 Session 登录代码不变，在前后插入：

1. 参数与状态：新增 `-NoSessionCache/-NonInteractive/-SessionCachePath/-Subnets/-ProbeScript`；`Base` 默认 `''`。空 Base 暂 `throw '未指定 HDM 地址（Base）'`。
2. 计算 `$useCache = -not $NoSessionCache -and $env:H3C_NO_SESSION_CACHE -ne '1'`；`$cachePath = Get-HdmSessionCachePath -Path $SessionCachePath`；`$cacheKey = Get-HdmSessionCacheKey -Base $script:Base -User $User`。
3. 缓存复用（在原 Basic 探测之前）：
   - `$entry = (Get-HdmSessionCache -Path $cachePath).Entries[$cacheKey]`；
   - 仅当 `$entry` 存在、`$entry.token` 非空、`ConvertFrom-HdmProtectedToken` 成功、`expiresUtc` 未过期时：临时 `$script:Token = $plain`、`$script:AuthMode = 'Session'`，`GET /redfish/v1/Systems/1`；200 → 更新条目 `lastOkUtc/updatedUtc` 并 `return`；401/403 → `Remove-HdmSessionCacheEntry`；其他 → 清空 `$script:Token/$script:AuthMode` 后继续。
4. 原登录流程成功后写缓存（仅 `$useCache`）：
   - Session：解析登录响应 `Location` 头；`GET /redfish/v1/SessionService` 取 `SessionTimeout`（失败/缺失 1800）；条目 `token = ConvertTo-HdmProtectedToken $script:Token`，`expiresUtc = utcnow.AddSeconds(timeout-60)`。
   - Basic：`token=''`、`sessionId=''`、`expiresUtc=$null`。
   - 写前若旧条目存在、其 Token 可解密且未过期、且 `sessionId` 与新值不同，则用旧 Token `DELETE` 旧 `sessionId`（失败忽略）。

- [ ] **Step 5: 运行定向测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-connect-cache.ps1`
Expected: PASS。

再跑现有 HTTP 层回归（缓存改动影响公共层）：
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1`
Expected: `PASS: test-http-layer.ps1 全部通过`。

- [ ] **Step 6: 登记并提交**

`tests/run-all.ps1` 加入 `test-connect-cache.ps1`。

```bash
git add scripts/H3C-Redfish-Lib.ps1 tests/Mock-Redfish-Server.ps1 tests/test-helpers.ps1 tests/test-connect-cache.ps1 tests/run-all.ps1
git commit -m "feat: reuse cached Redfish session tokens in Connect-HDM"
```

---

### Task 3: BMC 发现引擎

**Files:**
- Modify: `scripts/H3C-Redfish-Lib.ps1`（新增发现函数区，放在缓存函数之后）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Connect-HDM` 空 `Base` 分支改为调用 `Resolve-HdmEndpoint`）
- Test: `tests/test-discover.ps1`（新建）
- Modify: `tests/run-all.ps1`

**Interfaces:**
- Consumes: `Get-HdmSessionCache`、`Get-HdmSessionCacheKey`。
- Produces:
  - `Get-HdmDiscoverySubnets([string[]]$Subnets) -> string[]`：传入 CIDR 原样返回（只保留 `IPv4/前缀`）；否则枚举 `Get-NetIPAddress -AddressFamily IPv4`，排除 Loopback/APIPA(169.254.)/`AddressState -ne 'Preferred'`/虚拟网卡（描述匹配 `Hyper-V|VMware|VirtualBox|WSL|Bluetooth|Loopback`），按 /24 生成去重 CIDR；前缀 < 24 时只取自身 /24；无默认网关的接口排在前面（`Get-NetIPConfiguration` 的 `IPv4DefaultGateway` 为空）。
  - `Get-HdmScanTargets([string[]]$Subnets, [string]$SessionCachePath, [string[]]$CommonTargets, [int[]]$Ports = @(443,80)) -> object[]`：元素 `{ Ip; Port; Base; Source }`，按 `cache → neighbor → common → subnet` 排序，按 `Ip:Port` 去重；`Source` 取值 `cache|neighbor|common|subnet`。cache 目标使用条目自身的端口，其余三类使用 `-Ports` 生成。
  - `Find-HdmCandidates([string[]]$Subnets, [string]$SessionCachePath, [string[]]$CommonTargets, [int[]]$Ports = @(443,80), [int]$TimeoutSec = 15, [string]$User, [string]$Pass, [scriptblock]$ProbeScript) -> object[]`：返回 `{ Base; Ip; Port; Scheme; Vendor; Product; Serial; AuthRequired; Source }`。
  - `Resolve-HdmEndpoint([string]$User, [string]$Pass, [switch]$NonInteractive, [string[]]$Subnets, [int]$TimeoutSec = 15, [string]$SessionCachePath, [string[]]$CommonTargets, [scriptblock]$ProbeScript) -> object`：先按 `lastOkUtc` 倒序探测历史地址（最多 3 条，命中即返回）；未命中再 `Find-HdmCandidates` 全量扫描。0 台 `throw "未发现 BMC..."`（含扫描网段与排查提示）；多台且 `-NonInteractive` `throw`（含全部候选 IP/品牌）；单台直接返回候选对象。
  - 常用默认地址：`@('192.168.1.2') + (10..20 | % { "10.0.0.$_" })`；`$env:H3C_DISCOVER_NO_DEFAULTS=1` 时置空（供测试/CI）。

- [ ] **Step 1: 写失败测试**

```powershell
# tests/test-discover.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$cache = Join-Path $env:TEMP ('h3c-disc-cache-' + [guid]::NewGuid().ToString('N') + '.json')
function Put([string]$Base, [datetime]$When) {
    Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $Base -User 'admin') @{
        base = $Base; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
        expiresUtc = $null
        updatedUtc = $When.ToUniversalTime().ToString('o'); lastOkUtc = $When.ToUniversalTime().ToString('o')
    } -Path $cache
}
Put 'https://10.9.9.12' (Get-Date)
Put 'https://10.8.8.30' (Get-Date).AddMinutes(-5)

# 1) 目标排序：cache（新→旧）→ neighbor → common → subnet，且去重
$targets = @(Get-HdmScanTargets -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @('192.168.1.2'))
Assert-Equal $targets[0].Ip '10.9.9.12' -Msg '最新历史应排第一'
Assert-Equal $targets[0].Source 'cache'
Assert-Equal $targets[1].Ip '10.8.8.30' -Msg '次新历史应排第二'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'neighbor' -and $_.Ip -eq '10.9.9.4' -and $_.Port -eq 443 }).Count) 1 -Msg '应含最近命中地址 -8'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'neighbor' -and $_.Ip -eq '10.9.9.20' -and $_.Port -eq 443 }).Count) 1 -Msg '应含最近命中地址 +8'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'common' -and $_.Ip -eq '192.168.1.2' -and $_.Port -eq 443 }).Count) 1
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'subnet' -and $_.Port -eq 443 }).Count) 254 -Msg '/24 应生成 254 个 443 候选'
Assert-Equal (@($targets | Where-Object { $_.Ip -eq '10.9.9.12' -and $_.Port -eq 443 }).Count) 1 -Msg '同 IP:Port 去重后只保留一次（cache 优先）'

# 2) 注入 ProbeScript：只返回指定地址，候选字段完整，且凭据错误不影响候选
$seen = New-Object System.Collections.ArrayList
$probe = {
    param($t)
    [void]$seen.Add("$($t.Ip):$($t.Port)")
    if ($t.Ip -eq '10.9.9.12' -and $t.Port -eq 443) {
        return [pscustomobject]@{ Base = $t.Base; Ip = $t.Ip; Port = $t.Port; Scheme = $t.Scheme; Vendor = 'XorcoreBMC'; Product = '2U Rack Server'; Serial = '9800200308400719'; AuthRequired = $true; Source = $t.Source }
    }
    return $null
}
$cands = @(Find-HdmCandidates -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $probe -TimeoutSec 10)
Assert-Equal $cands.Count 1
Assert-Equal $cands[0].Base 'https://10.9.9.12'
Assert-Equal $cands[0].Vendor 'XorcoreBMC'
Assert-Equal $cands[0].AuthRequired $true -Msg '鉴权失败仍应作为候选返回'
Assert-Equal ($seen.Count -gt 0) $true -Msg 'ProbeScript 应被调用'

# 3) Resolve：单台返回；0 台抛错；多台非交互抛错并列出候选
$one = Resolve-HdmEndpoint -User admin -Pass admin -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $probe
Assert-Equal $one.Base 'https://10.9.9.12'
Assert-Equal $one.Vendor 'XorcoreBMC'

$none = { param($t) return $null }
$err0 = $null
try { Resolve-HdmEndpoint -User admin -Pass admin -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $none | Out-Null } catch { $err0 = $_.Exception.Message }
Assert-Equal ($err0 -match '未发现 BMC') $true -Msg "0 台应抛未发现（实际：$err0）"

$two = {
    param($t)
    if ($t.Ip -eq '10.9.9.13' -or $t.Ip -eq '10.9.9.14') {
        return [pscustomobject]@{ Base = $t.Base; Ip = $t.Ip; Port = $t.Port; Scheme = $t.Scheme; Vendor = 'H3C'; Product = ''; Serial = ''; AuthRequired = $false; Source = $t.Source }
    }
}
$err2 = $null
try { Resolve-HdmEndpoint -User admin -Pass admin -NonInteractive -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $two | Out-Null } catch { $err2 = $_.Exception.Message }
Assert-Equal ($err2 -match '10\.9\.9\.13' -and $err2 -match '10\.9\.9\.14') $true -Msg "多台非交互应列出候选（实际：$err2）"

# 4) 真实扫描路径：本地 mock（需 Mock 根资源带 RedfishVersion）
Start-Mock -AuthMode Basic
try {
    $real = @(Find-HdmCandidates -Subnets @('127.0.0.1/32') -CommonTargets @() -Ports @(19080) -TimeoutSec 10)
    Assert-Equal $real.Count 1 -Msg "真实扫描应发现本地 mock（实际：$($real.Count)）"
    Assert-Equal $real[0].Port 19080
    Assert-Equal $real[0].Scheme 'http'
    Assert-Equal $real[0].Source 'subnet'
} finally { Stop-Mock }

# 5) 0 台（TEST-NET-1，不可路由）
$empty = @(Find-HdmCandidates -Subnets @('192.0.2.0/32') -CommonTargets @() -Ports @(80) -TimeoutSec 3)
Assert-Equal $empty.Count 0

# 6) 显式 -Base 的 Connect-HDM 不触发发现（发现函数被替换后仍可连接）
$cache2 = Join-Path $env:TEMP ('h3c-disc-c2-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base 'http://127.0.0.1:19080' -User admin -Pass admin -SessionCachePath $cache2 -NoSessionCache
    Assert-Equal $script:AuthMode 'Basic'
} finally { Stop-Mock }

Remove-Item -Force $cache, $cache2 -ErrorAction SilentlyContinue
Write-Output 'PASS: test-discover.ps1 全部通过'
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover.ps1`
Expected: FAIL（`Get-HdmScanTargets` 等命令不存在）。

- [ ] **Step 3: 实现发现引擎**

要点（算法部分照此实现）：

1. `Get-HdmDiscoverySubnets`：参数 `-Subnets` 非空时逐个 `[IPAddress]`/`[Uri]` 式校验并返回；否则枚举网卡，过滤规则见 Interfaces，输出 `"<network>/24"` 去重列表。
2. `Get-HdmScanTargets`：
   - cache：`Get-HdmSessionCache` 条目按 `lastOkUtc` 倒序，`[Uri]$_.base` → `{Ip, Port, Base, Source='cache'}`；
   - neighbor：取第一条 cache 的 IP，同 /24 的 `ip-8..ip+8`（排除自身），端口 443/80 各一条，`Source='neighbor'`；
   - common：`$CommonTargets`（未传时用全局默认，`H3C_DISCOVER_NO_DEFAULTS=1` 为空），`Source='common'`；
   - subnet：每个 CIDR 的可用地址（排除网络号/广播地址），端口 443/80，`Source='subnet'`；
   - 按 `"$Ip`:$Port"` 小写去重，保留首次出现。
3. `Find-HdmCandidates`：
   ```
   targets = Get-HdmScanTargets ...
   if ProbeScript: foreach t -> $r = & ProbeScript $t; 收集非空；到 TimeoutSec 停止
   else:
     open = TCP 扫描 targets 的端口（Socket.BeginConnect + WaitHandle，300ms，每批 128）
     foreach open: curl -sk --connect-timeout 2 --max-time 3 GET <Base>/redfish/v1/
       解析 JSON：有 RedfishVersion，或 Vendor/Product/Manufacturer 命中 H3C|New H3C|Xorcore|Sugon|中科可控 → 候选
       匿名 401/403 且提供了 User/Pass → 用 Basic 再试一次；仍 401 → 候选 AuthRequired=$true
       返回 4xx 且响应体含 Redfish 错误结构（error / @Message.ExtendedInfo）→ 也列为候选 AuthRequired=$true
       200 后可再 Basic GET /redfish/v1/Systems/1 尝试补 Product/Serial（失败忽略）
     Vendor 归一：H3C→'H3C'；Xorcore|Sugon|中科可控→'XorcoreBMC'；否则 'Unknown'
   总耗时超过 TimeoutSec 立即返回当前结果
   ```
4. `Resolve-HdmEndpoint`：调用 `Find-HdmCandidates`（透传 `-Subnets/-SessionCachePath/-CommonTargets/-ProbeScript/-TimeoutSec/-User/-Pass`）；0/多台/单台按 Interfaces 处理；选中后若缓存可用，写一条 `token=''` 的历史条目（`lastOkUtc=now`），供下次发现优先命中。
5. `Connect-HDM` 空 Base 分支改为：
   ```powershell
   if ([string]::IsNullOrWhiteSpace($Base)) {
       $ep = Resolve-HdmEndpoint -User $User -Pass $Pass -NonInteractive:$NonInteractive `
             -Subnets $Subnets -SessionCachePath $SessionCachePath -ProbeScript $ProbeScript
       $Base = $ep.Base
       Write-Host ("已自动发现 BMC：{0}（{1}）" -f $ep.Ip, $ep.Vendor)
   }
   ```
   `$Subnets/$ProbeScript` 已存在于 Task 2 签名。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover.ps1`
Expected: PASS。
再跑 `tests/test-connect-cache.ps1`（Connect-HDM 改动回归）：Expected PASS。

- [ ] **Step 5: 登记并提交**

`tests/run-all.ps1` 加入 `test-discover.ps1`。

```bash
git add scripts/H3C-Redfish-Lib.ps1 tests/test-discover.ps1 tests/run-all.ps1
git commit -m "feat: discover BMC candidates across cached, common and local subnets"
```

---

### Task 4: H3C-Discover.ps1 机器可读入口

**Files:**
- Create: `scripts/H3C-Discover.ps1`（UTF-8 BOM）
- Test: `tests/test-discover-script.ps1`（新建）
- Modify: `tests/run-all.ps1`

**Interfaces:**
- Consumes: `Find-HdmCandidates`、`Get-HdmSessionCacheKey`。
- Produces（冻结契约）：
  ```
  H3C-Discover.ps1 [-User <string>] [-Pass <string>] [-Json] [-OutDir <string>]
                   [-TimeoutSec <int=15>] [-ScanRanges <string[]>] [-Yes]
  ```
  - stdout（`-Json`）：`{ success; action="Discover"; count; candidates[]; selected; error }`；`selected` 仅 `count -eq 1` 时非空，结构同候选。
  - 候选字段：`base、ip、port、scheme、user、vendor、product、serial、authRequired、source`；不含密码。
  - `-OutDir` 同时写 `<OutDir>\result.json`（UTF-8 BOM，与 GUI 现有解析一致）。
  - 退出码：`0` 至少 1 个候选；`2` 未发现；`1` 参数/内部错误。

- [ ] **Step 1: 写失败测试**

```powershell
# tests/test-discover-script.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Discover.ps1'
$cache = Join-Path $env:TEMP ('h3c-disc-script-' + [guid]::NewGuid().ToString('N') + '.json')
$user = 'admin'

# 历史命中 → 单候选 JSON 契约（子进程继承 H3C_SESSION_CACHE / H3C_DISCOVER_NO_DEFAULTS）
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base 'http://127.0.0.1:19080' -User $user) @{
    base = 'http://127.0.0.1:19080'; user = $user; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache
$oldCache = $env:H3C_SESSION_CACHE; $oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir = Join-Path $env:TEMP ('h3c-disc-out-' + [guid]::NewGuid().ToString('N'))
try {
    $psArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$scriptPath,'-User',$user,'-Pass','admin','-Json','-OutDir',$outDir,'-TimeoutSec','15','-Yes')
    $out = (& powershell.exe @psArgs | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg "发现成功应 exit 0（输出：$out）"
    $j = $out | ConvertFrom-Json
    Assert-Equal $j.success $true
    Assert-Equal $j.action 'Discover'
    Assert-Equal $j.count 1
    Assert-Equal $j.candidates[0].base 'http://127.0.0.1:19080'
    Assert-Equal $j.candidates[0].user $user
    Assert-Equal $j.candidates[0].source 'cache'
    Assert-Equal $j.selected.base 'http://127.0.0.1:19080'
    Assert-Equal ($out -match 'admin:') $false -Msg '不得输出密码'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDir 'result.json')) $true -Msg '应写 result.json'
    $rj = Get-Content -LiteralPath (Join-Path $outDir 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $rj.count 1
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
}

# 0 台 → exit 2、success=false、error 非空
$cacheEmpty = Join-Path $env:TEMP ('h3c-disc-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheEmpty; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
try {
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json -ScanRanges '192.0.2.0/32' -TimeoutSec 3 -Yes | Out-String)
    Assert-Equal $LASTEXITCODE 2 -Msg "0 台应 exit 2（输出：$out）"
    $j = $out | ConvertFrom-Json
    Assert-Equal $j.success $false
    Assert-Equal $j.count 0
    Assert-Equal ([string]::IsNullOrWhiteSpace($j.error)) $false -Msg 'error 应给排查原因'
} finally {
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheEmpty -ErrorAction SilentlyContinue
}

# 参数错误 → exit 1
$out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -ScanRanges 'not-a-cidr' -Json 2>&1 | Out-String)
Assert-Equal $LASTEXITCODE 1 -Msg "非法网段应 exit 1（输出：$out）"

Remove-Item -Force $cache -ErrorAction SilentlyContinue
Write-Output 'PASS: test-discover-script.ps1 全部通过'
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-script.ps1`
Expected: FAIL（脚本不存在）。

- [ ] **Step 3: 实现脚本**

`scripts/H3C-Discover.ps1`：
- `param([string]$User = 'admin', [string]$Pass, [switch]$Json, [string]$OutDir, [int]$TimeoutSec = 15, [string[]]$ScanRanges, [switch]$Yes)`。
- `. "$PSScriptRoot\H3C-Redfish-Lib.ps1"`。
- `try { ... } catch { $result = @{ success=$false; action='Discover'; count=0; candidates=@(); selected=$null; error=$_.Exception.Message }; 输出; exit 1 }`。
- `$cands = @(Find-HdmCandidates -Subnets $ScanRanges -TimeoutSec $TimeoutSec -User $User -Pass $Pass)`。
- 映射候选字段时加 `user = $User`；`base/ip/port/scheme/vendor/product/serial/authRequired/source` 原样。
- `$result.success = $cands.Count -gt 0`；`count = $cands.Count`；`selected = if ($cands.Count -eq 1) { $cands[0] } else { $null }`；0 台时 `error = '未发现 BMC：请确认已直连管理口/同网段，或改用 -Base 显式指定；已尝试历史地址、常用地址与本机网段。'`。
- `-Json` 时 `$result | ConvertTo-Json -Depth 6` 写 stdout；`-OutDir` 时创建目录并写 `result.json`（`[IO.File]::WriteAllText(..., UTF8Encoding($true))`）。
- 退出码：`if ($cands.Count -eq 0) { exit 2 } else { exit 0 }`。
- 不得 `Read-Host`；`-Yes` 仅用于保持与现有脚本参数风格一致。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-script.ps1`
Expected: `PASS: test-discover-script.ps1 全部通过`。

- [ ] **Step 5: 登记并提交**

`tests/run-all.ps1` 加入 `test-discover-script.ps1`。

```bash
git add scripts/H3C-Discover.ps1 tests/test-discover-script.ps1 tests/run-all.ps1
git commit -m "feat: add H3C-Discover.ps1 with stable JSON contract"
```

---

### Task 5: 入口脚本接入自动发现

**Files:**
- Modify: `scripts/H3C-FRU.ps1:33`（`[string]$Base = ''`）、`:200`（传 `-NonInteractive`）
- Modify: `scripts/H3C-Apply-All.ps1:68,72`、`scripts/H3C-CheckAll.ps1:91,95`、`scripts/H3C-Step.ps1:326,330`、`scripts/H3C-Step-Rev.ps1:68,72`、`scripts/H3C-SetBmcDhcp.ps1:52,56`
- Test: `tests/test-auto-discover-e2e.ps1`（新建）
- Modify: `tests/run-all.ps1`

**Interfaces:**
- Consumes: Task 2 的 `Connect-HDM`（空 Base → 发现）与 Task 3 的 `Resolve-HdmEndpoint`。
- Produces: 所有入口脚本 `-Base` 为空时走自动发现；不再出现 `Read-Host -Prompt 'HDM 地址...'`。
  - `H3C-FRU.ps1`：`Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:([bool]$Yes -or [bool]$OutDir)`。
  - 其余五个脚本：删除 `if (-not $Base) { $Base = Read-Host ... }`，调用改为 `Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:$false`。
  - 脚本内部的重连（`H3C-Apply-All.ps1:273`、`H3C-Step.ps1:256` 用 `$script:Base`）保持不变。

- [ ] **Step 1: 写失败测试**

```powershell
# tests/test-auto-discover-e2e.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$root = Split-Path -Parent $PSScriptRoot
$scripts = @('H3C-FRU.ps1','H3C-Apply-All.ps1','H3C-CheckAll.ps1','H3C-Step.ps1','H3C-Step-Rev.ps1','H3C-SetBmcDhcp.ps1')

# 1) 静态契约：Base 默认空 + 不再交互问地址 + 非交互状态透传
foreach ($s in $scripts) {
    $text = [IO.File]::ReadAllText((Join-Path $root "scripts\$s"), [Text.Encoding]::UTF8)
    Assert-Equal ($text -match "Read-Host -Prompt 'HDM 地址") $false -Msg "$s 不应再询问 HDM 地址"
    Assert-Equal ($text -match 'Connect-HDM -Base \$Base -User \$User -Pass \$Pass -NonInteractive:') $true -Msg "$s 应把 NonInteractive 传给 Connect-HDM"
}
$fruText = [IO.File]::ReadAllText((Join-Path $root 'scripts\H3C-FRU.ps1'), [Text.Encoding]::UTF8)
$m = [regex]::Match($fruText, '(?s)param\((?<body>.*?)\r?\n\)')
Assert-Equal ($m.Groups['body'].Value -match "\[string\]\`$Base = ''") $true -Msg 'H3C-FRU.ps1 的 Base 默认值应为空'

# 1b) 向后兼容：六个入口脚本的 param 名称/顺序与 1.4.2 完全一致（GUI 在另一会话直接调用）
#     用 PowerShell AST 解析 param 块，避免正则误判；唯一允许的变化是 FRU 的 Base 默认值。
$expectedParams = @{
    'H3C-FRU.ps1'        = 'Base,User,Pass,PasswordFile,Action,Set,JsonFile,DeviceId,Force,Json,Yes,OutDir,BackupFile,IpmiTool,IpmiUser,IpmiPass,IpmiPort,NoIpmi,BackupDir,RestoreImage'
    'H3C-Apply-All.ps1'  = 'Base,User,Pass,AdminPassword,TaobaoPassword,PasswordFile,Confirm,NoReboot,IncludeConfirm,OutCsv,ManifestPath,MemoryInterleave'
    'H3C-CheckAll.ps1'   = 'Base,User,Pass,PasswordFile,OutCsv,ManifestPath,MemoryInterleave'
    'H3C-Step.ps1'       = 'Base,User,Pass,AdminPassword,TaobaoPassword,PasswordFile,ManifestPath,MemoryInterleave'
    'H3C-Step-Rev.ps1'   = 'Base,User,Pass,PasswordFile,Confirm,NoReboot,OutCsv'
    'H3C-SetBmcDhcp.ps1' = 'Base,User,Pass,PasswordFile,ManifestPath'
}
foreach ($s in $expectedParams.Keys) {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root "scripts\$s"), [ref]$tok, [ref]$err)
    $actual = (@($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) -join ',')
    Assert-Equal $actual $expectedParams[$s] -Msg "$s 的参数列表与 1.4.2 不一致（GUI 兼容性）"
    $baseParam = @($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Base' })[0]
    if ($s -eq 'H3C-FRU.ps1') {
        Assert-Equal ([string]$baseParam.DefaultValue.Extent.Text) "''" -Msg '仅 H3C-FRU.ps1 的 Base 默认值允许改为空串'
    } else {
        Assert-Equal ($null -eq $baseParam.DefaultValue) $true -Msg "$s 的 Base 不应新增默认值"
    }
}

# 2) 端到端：不传 -Base，由历史缓存发现 mock 并完成 Show
$cache = Join-Path $env:TEMP ('h3c-e2e-cache-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base 'http://127.0.0.1:19080' -User 'admin') @{
    base = 'http://127.0.0.1:19080'; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache
$oldCache = $env:H3C_SESSION_CACHE; $oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir = Join-Path $env:TEMP ('h3c-e2e-out-' + [guid]::NewGuid().ToString('N'))
try {
    $psArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $root 'scripts\H3C-FRU.ps1'),
                '-User','admin','-Pass','admin','-Action','Show','-Yes','-OutDir',$outDir)
    $out = (& powershell.exe @psArgs | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg "不传 -Base 应自动发现并成功（输出：$out）"
    $result = Get-Content -LiteralPath (Join-Path $outDir 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true
    Assert-Equal $result.action 'Show'
    Assert-Equal ($out -match '已自动发现 BMC') $true -Msg '应提示已自动发现'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cache -ErrorAction SilentlyContinue
}

# 3) 显式 -Base 回归：不得依赖发现（缓存指向空文件也必须成功）
$emptyCache = Join-Path $env:TEMP ('h3c-e2e-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $emptyCache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir2 = Join-Path $env:TEMP ('h3c-e2e-out2-' + [guid]::NewGuid().ToString('N'))
try {
    $psArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $root 'scripts\H3C-FRU.ps1'),
                '-Base','http://127.0.0.1:19080','-User','admin','-Pass','admin','-Action','Show','-OutDir',$outDir2)
    $out = (& powershell.exe @psArgs | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg "显式 -Base 应无需发现直接成功（输出：$out）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir2 -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $emptyCache -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-auto-discover-e2e.ps1 全部通过'
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-auto-discover-e2e.ps1`
Expected: FAIL（仍存在 `Read-Host 'HDM 地址'`、`NonInteractive` 未传、FRU 默认 Base 非空）。

- [ ] **Step 3: 修改入口脚本**

- `H3C-FRU.ps1`：第 33 行改 `[string]$Base = ''`；第 200 行改
  `Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:([bool]$Yes -or [bool]$OutDir)`。
- 其余五个脚本：删除 `if (-not $Base) { $Base = Read-Host -Prompt 'HDM 地址（如 http://192.168.1.2）' }` 一行；Connect 调用加 `-NonInteractive:$false`。
- 不顺带重构其他逻辑；`$Pass` 交互输入、`-Confirm` 行为保持不变。
- **不得改动任何脚本的 param 块**（FRU 仅允许改 `$Base` 默认值）；只改 Connect 调用行与删除 `Read-Host` 那段。保持对 GUI 的接口冻结。

- [ ] **Step 4: 运行定向测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-auto-discover-e2e.ps1`
Expected: PASS。
再跑 `tests/test-fru-contract.ps1`（显式 `-Base` 的 GUI 契约回归）：Expected PASS。

- [ ] **Step 5: 登记并提交**

`tests/run-all.ps1` 加入 `test-auto-discover-e2e.ps1`。

```bash
git add scripts/H3C-FRU.ps1 scripts/H3C-Apply-All.ps1 scripts/H3C-CheckAll.ps1 scripts/H3C-Step.ps1 scripts/H3C-Step-Rev.ps1 scripts/H3C-SetBmcDhcp.ps1 tests/test-auto-discover-e2e.ps1 tests/run-all.ps1
git commit -m "feat: auto-discover BMC when -Base is omitted in entry scripts"
```

---

### Task 6: 文档、版本、打包与部署同步

**Files:**
- Modify: `VERSION`（`1.4.2` → `1.5.0`）
- Modify: `cmd.txt`、`docs/cmd.txt`
- Modify: `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`
- Modify: 部署目录 `C:\h3c-bios-config`（同步脚本/文档/VERSION，保留运行数据）

**Interfaces:**
- Consumes: 前面所有任务的最终脚本与测试。
- Produces: 1.5.0 绿色包与部署目录；文档覆盖新行为。

- [ ] **Step 1: 更新三处文档**

在每个命令行示例清单（`cmd.txt`、`docs/cmd.txt`、`docs/使用手册-命令版.md`）新增：

```text
# 不传 -Base：自动发现 BMC（历史 → 邻近 → 常用 → 本机网段）
powershell -ExecutionPolicy Bypass -File scripts\H3C-FRU.ps1 -User admin -Action Show

# 机器可读发现（GUI/脚本集成）
powershell -ExecutionPolicy Bypass -File scripts\H3C-Discover.ps1 -User admin -Json -OutDir .\discover

# 关闭会话缓存（排查认证问题时）
powershell -ExecutionPolicy Bypass -File scripts\H3C-FRU.ps1 -User admin -Action Show -NoSessionCache
```

在 `docs/使用手册-详细讲解版.md` 增加一节「会话缓存与自动发现」，必须写清：
- 缓存文件：`%LOCALAPPDATA%\h3c-bios-config\sessions.json`；Token 经 DPAPI 当前用户加密；上限 20 条。
- 清理：`Remove-Item "$env:LOCALAPPDATA\h3c-bios-config\sessions.json"`，或 `Clear-HdmSessionCache`。
- 环境变量：`H3C_SESSION_CACHE`（路径）、`H3C_NO_SESSION_CACHE=1`、`H3C_NONINTERACTIVE=1`。
- 发现失败排查：网线直连/同网段、BMC 443/80 可达、防火墙；多台时显式 `-Base`。
- `H3C-Discover.ps1` 完整 JSON 字段与退出码 `0/2/1`；明确不返回密码。
- GUI 集成说明：调用 `H3C-Discover.ps1` 后自行填充密码（GUI 凭据库 → `passwords.json` 的 `admin`）。
- 旧行为变更：`H3C-FRU.ps1` 不再默认 `https://10.0.0.10`；依赖默认 IP 的调用方必须显式传 `-Base`。

- [ ] **Step 2: 升版本并跑全量回归**

`VERSION` 改为 `1.5.0`。

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1`
Expected: `PASS: <N>/<N> 全部通过`（N = 原 12 + 新增 5 = 17），退出码 0。

- [ ] **Step 3: 打包**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1`
Expected: 生成 `dist\h3c-bios-config.zip` 与版本 zip；控制台无错误。

- [ ] **Step 4: 同步部署目录（保留运行数据）**

先备份，再覆盖脚本/文档/版本文件，不删除 `passwords.json`、`fru-backups\`、`outputs\`：

```powershell
$src = 'c:\Users\ganxin01\Documents\trae-work\ServerSystemTest\h3c-bios-config'
$dst = 'C:\h3c-bios-config'
New-Item -ItemType Directory -Force "$dst\scripts", "$dst\docs" | Out-Null
Copy-Item "$src\scripts\*" "$dst\scripts\" -Recurse -Force
Copy-Item "$src\docs\*" "$dst\docs\" -Recurse -Force
Copy-Item "$src\cmd.txt","$src\VERSION","$src\backup.ps1" $dst -Force
Get-Content "$dst\VERSION"
```

Expected: 输出 `1.5.0`，且 `Test-Path "$dst\passwords.json"` 为 True。

- [ ] **Step 5: 提交**

```bash
git add VERSION cmd.txt docs/cmd.txt docs/使用手册-命令版.md docs/使用手册-详细讲解版.md
git commit -m "docs: document session cache and BMC auto-discovery for 1.5.0"
```

---

## 执行顺序与依赖

1. Task 1（缓存存储层）→ Task 2（Connect-HDM 复用）→ Task 3（发现引擎）→ Task 4（H3C-Discover.ps1）→ Task 5（入口脚本）→ Task 6（文档/版本/打包）。
2. Task 2/3 改动公共层，各自完成后跑对应定向测试 + 受影响的上一任务测试；Task 6 才跑 `run-all.ps1` 全量。
3. 每个任务由独立 subagent 实现，完成后由新的 reviewer subagent 复查再进入下一任务；全部完成后整支复查。


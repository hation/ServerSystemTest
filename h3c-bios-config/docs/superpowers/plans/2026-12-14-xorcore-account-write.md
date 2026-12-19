# 中科可控（XorcoreBMC）账号写能力开启 — 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让工具在中科可控（BMC 品牌 `XorcoreBMC`）真机上通过 Redfish 实际创建/改密账号，而不是整段跳过；同时消除读取配置时写死 `eth1` 造成的 404 警告。

**Architecture:** 三项互相独立的开关式改动：①品牌 profile 能力翻转（`accountsWrite`/`accountsCreate`/`passwordPolicyWrite`）；②复杂度关闭路由把 `XorcoreBMC` 从 H3C 老路径移出，并为其标准探测追加 OpenBMC 风格候选（品牌门控）；③读当前网络值时优先用统一资源解析出的 `ManagementInterface`，为空回退 `eth1`。全部通过 Mock 驱动测试验证，不需要真机。

**Tech Stack:** PowerShell 5.1 脚本（无外部依赖）、自研 Mock Redfish 服务器（`tests/Mock-Redfish-Server.ps1`）、`build/Sync-Shared.ps1` 共享库物化。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-14-xorcore-account-write-design.md`

## Global Constraints

- 只改 canonical 源：`shared/powershell/brands/xorcore.brand.json`、`shared/powershell/H3C-Redfish-Lib.ps1`。`h3c-bios-config/scripts/brands/*` 与 `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1` 由 `build/Sync-Shared.ps1` 物化，**禁止手改**；`h3c-bios-config/scripts/H3C-Brand-Lib.ps1` 同理。
- 物化后必须跑 `build/Test-SharedSync.ps1`，退出码 0。
- 不改其它品牌（H3C/Dell/HPE/Huawei/Lenovo/Inspur/Unknown）的账号能力、复杂度路由与网络读行为。
- 不改 GUI（C#）；不引入 If-Match/ETag 通道改造（那是另一计划「子系统 B」）。
- 不改网络行的 `interface` 标识来源（仍来自 manifest/config），只改「读当前值」用的资源路径。
- 复杂度探测**禁止** PATCH `Enabled` / `PasswordPolicyEnabled`（会关掉整个账号策略）。
- 复杂度关闭失败时只提示手动步骤，**不得**阻断账号创建。
- 真机不可用：所有验收皆以 Mock（`-Brand Xorcore`）为准。
- 禁止删除任何用户文件；清理只允许删除本任务自建的临时文件。
- 提交消息：`type(scope): 一句话`，正文中文，含「原因 / 改动 / 影响」三段。
- 测试命令统一在 `h3c-bios-config` 目录执行：`powershell -NoProfile -ExecutionPolicy Bypass -File tests/<name>.ps1`；直接单跑时 Mock 端口固定 `19080`，`tests/run-all.ps1` 会分配端口，勿硬编码。

## Review Focus

1. **已存在的账号**（如 `accgate` 二次下发）必须走 PATCH 改密并带 `RoleId`，不得再发 POST 造重复账号 —— Mock 对「PATCH 带 Password 但不带 RoleId」返回 400，能真实验证。→ Task 1 Step 2 用例 8.2b。
2. **复杂度关不掉时不阻断**：仍要建号成功（POST 201 + 账号行 `已写入`），只多一条人工步骤警告。→ Task 2 Step 3 用例 12.3。
3. **不得关闭整个密码策略**：标准路径候选只能是复杂度语义字段，绝不能 PATCH `Enabled`/`PasswordPolicyEnabled`。→ Task 2 Step 6 跑既有 `-PolicyEnabledOnly` 用例（`test-multibrand-accounts.ps1`）。
4. **读路径改动不破坏网络语义**：网络行仍只有 1 条、`Field=AddressOrigin`，Apply 仍按 config 的 `interface` 匹配。→ Task 3 Step 2 断言 + Step 6 跑 `test-multibrand-network.ps1` / `test-config-apply.ps1`。
5. **文档不得再宣称「不支持」**：现场按文档操作，残留 `accountsWrite=false` 文案会误导。→ Task 4 Step 4 `git grep` 断言 0 命中。

---

### Task 1: 品牌能力翻转 + 账号写入测试翻转为真实建号（D1）

**Files:**
- Modify: `shared/powershell/brands/xorcore.brand.json`（`capabilities` 三个字段，约第 62-64 行）
- Modify: `h3c-bios-config/tests/test-xorcore-config.ps1:300-327`（第 8 节 8.1 / 8.2）
- Materialized by tool: `h3c-bios-config/scripts/brands/xorcore.brand.json`、`aoto-dev-ops/vendor/brands/xorcore.brand.json`

**Interfaces:**
- Consumes: 无（首个任务）
- Produces: `$script:RfRes.Capabilities.accountsWrite = $true`、`accountsCreate = 'post'`、`passwordPolicyWrite = 'standard'`，供 Task 2/3 的 `-Brand Xorcore` Apply 用例使用。

- [ ] **Step 1: 改测试 8.1（账号读取断言翻转）**

把 `h3c-bios-config/tests/test-xorcore-config.ps1` 第 301-307 行整段替换为：

```powershell
        # accountsWrite=true：目录构建会读账号集合与成员（账号行 current 才有值）
        $log9Apply = @($log9 | Select-Object -Skip $logBefore)
        Assert-True (@($log9Apply | Where-Object { $_ -match '^GET /redfish/v1/AccountService/Accounts 200$' }).Count -ge 1) 'accountsWrite=true 时应读取账号集合'
        Assert-True (@($log9Apply | Where-Object { $_ -match '^GET /redfish/v1/AccountService/Accounts/[^/]+ 200$' }).Count -ge 1) 'accountsWrite=true 时应读取账号成员'
        Assert-Equal (@($log9Apply | Where-Object { $_ -match '^GET /redfish/v1/AccountService/PasswordPolicy' }).Count) 0 '目录构建不应读取密码策略（策略只在账号写入前读取）'
```

- [ ] **Step 2: 改测试 8.2（跳过 → 真实建号，并新增「已存在账号走改密」用例）**

把第 309-327 行整段替换为（8.2 建号 + 8.2b 改密）：

```powershell
        # 8.2 带 -ConfigPath（仅账号）：accountsWrite=true 的品牌必须真实 POST 建号
        $accCfg = [ordered]@{
            bios     = @()
            accounts = @([ordered]@{ username = 'accgate'; password = 'Acc@123456'; roleId = 'Administrator'; apply = $true })
        }
        [IO.File]::WriteAllText($accCfgPath, ($accCfg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
        $logBefore2 = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $r10 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-ConfigPath', $accCfgPath, '-BackupPath', $snapPath, '-Yes'))
        Assert-Equal $r10.ExitCode 0 ("带账号配置的 Apply 应 exit 0（输出：{0}）" -f $r10.Output)
        $doc10 = ConvertFrom-JsonOutput $r10.Output
        Assert-True ($null -ne $doc10) '带账号配置的 Apply 应输出单个可解析 JSON 对象'
        if ($null -ne $doc10) {
            $accRows = @($doc10.rows | Where-Object { [string]$_.type -eq 'account' })
            Assert-Equal $accRows.Count 1 '应输出 1 个账号行'
            if ($accRows.Count -eq 1) { Assert-Equal ([string]$accRows[0].verdict) '已写入' 'accountsWrite=true 时账号行 verdict 应为 已写入' }
            Assert-True ((@($doc10.warnings) -join '|') -notmatch '账号写入已跳过') '不应再输出账号写入已跳过的 warning'
        }
        $log10 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logBefore2)
        Assert-Equal (@($log10 | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count) 1 '应真实 POST 创建 1 个账号'
        Assert-Equal (@($log10 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/PasswordPolicy 200$' }).Count) 1 '建号前应成功关闭密码复杂度'

        # 8.2b 已存在账号（沿用 8.2 刚建的 accgate）：走 PATCH 改密且必须带 RoleId，不得重复 POST
        $existCfg = [ordered]@{
            bios     = @()
            accounts = @([ordered]@{ username = 'accgate'; password = 'NewAcc@123'; roleId = 'Administrator'; apply = $true })
        }
        [IO.File]::WriteAllText($accCfgPath, ($existCfg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
        $logBefore2b = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $r10b = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-ConfigPath', $accCfgPath, '-BackupPath', $snapPath, '-Yes'))
        Assert-Equal $r10b.ExitCode 0 ("已存在账号改密的 Apply 应 exit 0（输出：{0}）" -f $r10b.Output)
        $doc10b = ConvertFrom-JsonOutput $r10b.Output
        Assert-True ($null -ne $doc10b) '改密 Apply 应输出单个可解析 JSON 对象'
        if ($null -ne $doc10b) {
            $accRowsB = @($doc10b.rows | Where-Object { [string]$_.type -eq 'account' })
            Assert-Equal $accRowsB.Count 1 '应输出 1 个账号行'
            if ($accRowsB.Count -eq 1) { Assert-Equal ([string]$accRowsB[0].verdict) '已写入' '已存在账号改密成功后 verdict 应为 已写入' }
        }
        $log10b = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logBefore2b)
        Assert-Equal (@($log10b | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/Accounts/[^/]+ 200$' }).Count) 1 '已存在账号应 PATCH 改密成功（缺 RoleId 时 Mock 返回 400）'
        Assert-Equal (@($log10b | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts' }).Count) 0 '已存在账号不应再 POST 创建'
```

- [ ] **Step 3: 跑测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`（cwd=`h3c-bios-config`）
Expected: FAIL，出现 `账号写入已跳过` 相关断言失败与「应真实 POST 创建 1 个账号」失败。

- [ ] **Step 4: 翻转 canonical profile 能力**

编辑 `shared/powershell/brands/xorcore.brand.json` 的 `capabilities`，三行改为：

```json
    "passwordPolicyWrite": "standard",
    "accountsWrite": true,
    "accountsCreate": "post",
```

其余键（`biosRead`/`biosWrite`/`dhcpWrite`/`assetTagWrite` 等）保持原值；`accountsWriteReason` 本品牌不存在，无需处理。

- [ ] **Step 5: 物化共享库并校验同步**

Run（cwd=仓库根 `ServerSystemTest`）:
```
powershell -NoProfile -ExecutionPolicy Bypass -File build/Sync-Shared.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File build/Test-SharedSync.ps1
```
Expected: 两条均退出码 0；`h3c-bios-config/scripts/brands/xorcore.brand.json` 与 `aoto-dev-ops/vendor/brands/xorcore.brand.json` 出现同样三行改动（属预期外溢，见 spec §10 Q2）。

- [ ] **Step 6: 跑测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`
Expected: PASS，输出 `通过 N / 失败 0`。

- [ ] **Step 7: 提交**

```
git add shared/powershell/brands/xorcore.brand.json h3c-bios-config/scripts/brands/xorcore.brand.json aoto-dev-ops/vendor/brands/xorcore.brand.json h3c-bios-config/tests/test-xorcore-config.ps1
git commit -m "feat(brand): 开启中科可控 Redfish 账号写能力" -m "原因：中科可控真机新增账号被工具整段跳过（accountsWrite=false）。改动：canonical 品牌 profile 能力翻转为 accountsWrite=true / accountsCreate=post / passwordPolicyWrite=standard，Sync-Shared 物化；测试由「零账号请求」改为「真实 POST 建号 + 已存在账号 PATCH 改密」。影响：仅 XorcoreBMC 走账号写；aoto-dev-ops/vendor 同步物化。"
```

---

### Task 2: 复杂度路由移出 H3C 老路径 + 中科可控候选补强（D2 / D2a）

**Files:**
- Modify: `shared/powershell/H3C-Redfish-Lib.ps1:1988-2008`（老路径判定 + 注释）
- Modify: `shared/powershell/H3C-Redfish-Lib.ps1:1964`（在 `Invoke-RfStandardPasswordComplexityDisable` 第 3 步品牌钩子之前插入第 4 步）
- Modify: `h3c-bios-config/tests/test-xorcore-config.ps1`（文件末尾新增第 12 节，位于现有 `# ==== 9.` 段之后）
- Materialized by tool: `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`、`aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1`

**Interfaces:**
- Consumes: Task 1 的 `accountsWrite=true`（没有它 `Invoke-AccountWrites` 不会走到 `Disable-PasswordComplexity`）。
- Produces: `Disable-PasswordComplexity` 对 `XorcoreBMC` 返回 `Invoke-RfStandardPasswordComplexityDisable -Brand $brandName` 的结果；该函数新增第 4 步「XorcoreBMC 专用候选」，签名不变（`[string]$Brand`），副作用仍是 `$script:LastComplexityManualSteps`。

> **D2a 落地方式：** 无需新增 Mock 开关。现有 Mock 已提供两处可命中的复杂度字段——根 `GET/PATCH /redfish/v1/AccountService/PasswordPolicy`（默认含 `PasswordComplexityCheck`）与 `-OemPasswordRule` 时的 `Oem.Public.PassWordRule.PasswordComplexityCheckEnabled`；配合 `-NoComplexity`（PasswordPolicy→404）即可分别验证「标准候选命中」「OEM 补充候选命中」「全部不命中给人工步骤」三种情形。

- [ ] **Step 1: 写第一个失败用例（路由判别：标准路径先关 PasswordPolicy，而不是 PATCH AccountService）**

在 `h3c-bios-config/tests/test-xorcore-config.ps1` 末尾（现有 `# ==== 9.` 段结束之后）追加：

```powershell
# ==== 12. 复杂度关闭路由（-Brand Xorcore）：应走标准路径，不再走 H3C 老路径 ====
function Invoke-AccountOnlyApply {
    param([string]$AccCfgPath, [string]$SnapPath)
    return Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-ConfigPath', $AccCfgPath, '-BackupPath', $SnapPath, '-Yes'))
}

function New-AccountConfig {
    param([string]$Path, [string]$User, [string]$Pwd)
    $cfg = [ordered]@{ bios = @(); accounts = @([ordered]@{ username = $User; password = $Pwd; roleId = 'Administrator'; apply = $true }) }
    [IO.File]::WriteAllText($Path, ($cfg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
}

# 12.1 路由判别：Mock 同时暴露 PasswordPolicy 与 Oem.Public.PassWordRule。
#      老路径会 PATCH /redfish/v1/AccountService；标准路径先命中 PasswordPolicy 即返回。
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -OemPasswordRule
    $accP = Join-Path $env:TEMP ('xorcore-acc12-' + [Guid]::NewGuid().ToString('N') + '.json')
    $snapP = Join-Path $env:TEMP ('xorcore-snap12-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $null = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapP 2>&1 | Out-String)
        New-AccountConfig -Path $accP -User 'accroute' -Pwd 'Acc@123456'
        $logA = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $rA = Invoke-AccountOnlyApply -AccCfgPath $accP -SnapPath $snapP
        Assert-Equal $rA.ExitCode 0 ("12.1 Apply 应 exit 0（输出：{0}）" -f $rA.Output)
        $logA2 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logA)
        Assert-Equal (@($logA2 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/PasswordPolicy 200$' }).Count) 1 '标准路径应先成功关闭 PasswordPolicy 复杂度'
        Assert-Equal (@($logA2 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService 200$' }).Count) 0 '中科可控不应再走 H3C 老路径（不 PATCH AccountService 根）'
        $docA = ConvertFrom-JsonOutput $rA.Output
        if ($null -ne $docA) { Assert-True ((@($docA.warnings) -join '|') -notmatch '密码复杂度校验未关闭') '复杂度关闭成功时不应输出未关闭警告' }
    } finally {
        if (Test-Path -LiteralPath $accP) { Remove-Item -LiteralPath $accP -Force }
        if (Test-Path -LiteralPath $snapP) { Remove-Item -LiteralPath $snapP -Force }
    }
} finally { Stop-Mock }
```

- [ ] **Step 2: 跑用例 12.1 确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`
Expected: FAIL —— `中科可控不应再走 H3C 老路径（不 PATCH AccountService 根）` 失败（实际 1 次 `PATCH /redfish/v1/AccountService 200`）。

- [ ] **Step 3: 补两个用例（候选补强命中 + 全部不命中的负向）**

把下面内容追加到第 12 节末尾（`12.1` 段之后）：

```powershell
# 12.2 候选补强：PasswordPolicy 不可用（-NoComplexity→404），仅 Oem.Public.PassWordRule 可命中
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -OemPasswordRule -NoComplexity
    $accP2 = Join-Path $env:TEMP ('xorcore-acc12b-' + [Guid]::NewGuid().ToString('N') + '.json')
    $snapP2 = Join-Path $env:TEMP ('xorcore-snap12b-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $null = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapP2 2>&1 | Out-String)
        New-AccountConfig -Path $accP2 -User 'accoem' -Pwd 'Acc@123456'
        $logB = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $rB = Invoke-AccountOnlyApply -AccCfgPath $accP2 -SnapPath $snapP2
        Assert-Equal $rB.ExitCode 0 ("12.2 Apply 应 exit 0（输出：{0}）" -f $rB.Output)
        $logB2 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logB)
        Assert-True (@($logB2 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService 200$' }).Count -ge 1) '应通过 Oem.Public.PassWordRule 候选关闭复杂度'
        Assert-Equal (@($logB2 | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count) 1 '复杂度关闭后仍应建号成功'
        $docB = ConvertFrom-JsonOutput $rB.Output
        if ($null -ne $docB) { Assert-True ((@($docB.warnings) -join '|') -notmatch '密码复杂度校验未关闭') 'OEM 候选命中时不应输出未关闭警告' }
    } finally {
        if (Test-Path -LiteralPath $accP2) { Remove-Item -LiteralPath $accP2 -Force }
        if (Test-Path -LiteralPath $snapP2) { Remove-Item -LiteralPath $snapP2 -Force }
    }
} finally { Stop-Mock }

# 12.3 负向：所有候选都不存在（无 PasswordPolicy、无 Oem）→ 只给人工步骤，不阻断建号
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -NoComplexity
    $accP3 = Join-Path $env:TEMP ('xorcore-acc12c-' + [Guid]::NewGuid().ToString('N') + '.json')
    $snapP3 = Join-Path $env:TEMP ('xorcore-snap12c-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $null = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapP3 2>&1 | Out-String)
        New-AccountConfig -Path $accP3 -User 'accneg' -Pwd 'Acc@123456'
        $logC = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $rC = Invoke-AccountOnlyApply -AccCfgPath $accP3 -SnapPath $snapP3
        Assert-Equal $rC.ExitCode 0 ("12.3 Apply 应 exit 0（输出：{0}）" -f $rC.Output)
        $docC = ConvertFrom-JsonOutput $rC.Output
        Assert-True ($null -ne $docC) '12.3 应输出单个可解析 JSON 对象'
        if ($null -ne $docC) {
            Assert-True ((@($docC.warnings) -join '|') -match '密码复杂度校验未关闭') '候选全不命中时应输出未关闭警告'
            $accRowsC = @($docC.rows | Where-Object { [string]$_.type -eq 'account' })
            Assert-Equal $accRowsC.Count 1 '12.3 应输出 1 个账号行'
            if ($accRowsC.Count -eq 1) { Assert-Equal ([string]$accRowsC[0].verdict) '已写入' '复杂度失败不得阻断建号，账号行应为 已写入' }
        }
        $logC2 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logC)
        Assert-Equal (@($logC2 | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count) 1 '12.3 仍应 POST 建号成功'
    } finally {
        if (Test-Path -LiteralPath $accP3) { Remove-Item -LiteralPath $accP3 -Force }
        if (Test-Path -LiteralPath $snapP3) { Remove-Item -LiteralPath $snapP3 -Force }
    }
} finally { Stop-Mock }
```

- [ ] **Step 4: 跑测试确认 12.2 / 12.3 失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`
Expected: FAIL —— 12.2 的「应通过 Oem.Public.PassWordRule 候选关闭复杂度」失败；12.3 目前可能已通过（老路径取不到候选，同样给人工步骤），允许。

- [ ] **Step 5: 改老路径判定 + 追加中科可控候选**

5a. `shared/powershell/H3C-Redfish-Lib.ps1` 第 2005 行，把

```powershell
    $isLegacyPath = ($brandName -eq 'H3C' -or $brandName -eq 'XorcoreBMC' -or [string]::IsNullOrWhiteSpace($brandName))
```

改为

```powershell
    $isLegacyPath = ($brandName -eq 'H3C' -or [string]::IsNullOrWhiteSpace($brandName))
```

并把第 1988-1999 行注释中的「H3C/XorcoreBMC 走既有候选顺序」改为「H3C（及品牌未知）走既有候选顺序；XorcoreBMC 走标准路径 + 品牌专用补充候选（来源：2026-12-14 xorcore-account-write D2）」。

5b. 在 `Invoke-RfStandardPasswordComplexityDisable` 内、第 3 步品牌钩子（注释 `# 3) 品牌钩子`）之前插入第 4 步（品牌门控，只影响 `XorcoreBMC`；复用已定义的 `$fieldCandidates`、`$asPath`，补丁体与写后读回语义与第 1/2 步一致）：

```powershell
    # 4) XorcoreBMC 专用补充候选（来源：2026-12-14 xorcore-account-write D2；与子系统 B 的通用兜底候选合并时需去重）
    #    4a AccountService 顶层复杂度布尔（安全子集：仅 $fieldCandidates，不含 Enabled/PasswordPolicyEnabled）
    #    4b Oem.<节点>.PassWordRule.<字段>（OpenBMC 常见嵌套位置）
    if ($Brand -eq 'XorcoreBMC' -and -not [string]::IsNullOrWhiteSpace($asPath)) {
        $asX = $null
        try { $asX = Get-Rf $asPath } catch { $asX = $null }
        if ($null -ne $asX) {
            foreach ($f in $fieldCandidates) {
                if (($asX.PSObject.Properties.Name -contains $f) -and ($asX.$f -is [bool])) {
                    try {
                        $null = Patch-Rf -Path $asPath -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                        $back = $null
                        try { $back = Get-Rf $asPath } catch { $back = $null }
                        $present = ($null -ne $back -and ($back.PSObject.Properties.Name -contains $f))
                        if ($present -and $back.$f -eq $false) { return $true }
                        if (-not $present) { $script:LastComplexityError = "PATCH $asPath 返回成功，但读回未返回 $f，无法确认已关闭" }
                        else { $script:LastComplexityError = "PATCH $asPath 返回成功但读回 $f 仍为 $($back.$f)" }
                    } catch { $script:LastComplexityError = $_.Exception.Message }
                }
            }
            if ($null -ne $asX.Oem) {
                foreach ($pn in $asX.Oem.PSObject.Properties) {
                    $node = $pn.Value
                    if ($null -eq $node) { continue }
                    if (-not ($node.PSObject.Properties.Name -contains 'PassWordRule')) { continue }
                    $rule = $node.PassWordRule
                    if ($null -eq $rule) { continue }
                    foreach ($f in $fieldCandidates) {
                        if (($rule.PSObject.Properties.Name -contains $f) -and ($rule.$f -is [bool])) {
                            try {
                                $body = @{ Oem = @{ $pn.Name = @{ PassWordRule = @{ $f = $false } } } } | ConvertTo-Json -Compress -Depth 6
                                $null = Patch-Rf -Path $asPath -Json $body
                                $back = $null
                                try { $back = Get-Rf $asPath } catch { $back = $null }
                                $backRule = $null
                                if ($null -ne $back -and $null -ne $back.Oem -and $null -ne $back.Oem.$($pn.Name) -and
                                    ($back.Oem.$($pn.Name).PSObject.Properties.Name -contains 'PassWordRule')) {
                                    $backRule = $back.Oem.$($pn.Name).PassWordRule
                                }
                                $present = ($null -ne $backRule -and ($backRule.PSObject.Properties.Name -contains $f))
                                if ($present -and $backRule.$f -eq $false) { return $true }
                                if (-not $present) { $script:LastComplexityError = "PATCH $asPath 返回成功，但读回 Oem.$($pn.Name).PassWordRule.$f 缺失，无法确认已关闭" }
                                else { $script:LastComplexityError = "PATCH $asPath 返回成功但读回 Oem.$($pn.Name).PassWordRule.$f 仍为 $($backRule.$f)" }
                            } catch { $script:LastComplexityError = $_.Exception.Message }
                        }
                    }
                }
            }
        }
    }
```

- [ ] **Step 6: 物化 + 跑测试确认通过（含其它品牌不回归）**

Run（cwd=仓库根）:
```
powershell -NoProfile -ExecutionPolicy Bypass -File build/Sync-Shared.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File build/Test-SharedSync.ps1
```
Run（cwd=`h3c-bios-config`）:
```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-accounts.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-accounts.ps1
```
Expected: 全部 `失败 0`；`test-multibrand-accounts.ps1` 里 `-PolicyEnabledOnly` 用例仍通过（证明标准品牌不会关掉整个密码策略）。

另跑（cwd=仓库根，验收 spec A1）：`git grep -n "XorcoreBMC" -- shared/powershell/H3C-Redfish-Lib.ps1`
Expected: 命中仅剩新加的第 4 步品牌门控与注释；`$isLegacyPath` 行不再包含 `XorcoreBMC`。

- [ ] **Step 7: 提交**

```
git add shared/powershell/H3C-Redfish-Lib.ps1 h3c-bios-config/scripts/H3C-Redfish-Lib.ps1 aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1 h3c-bios-config/tests/test-xorcore-config.ps1
git commit -m "fix(account): 中科可控复杂度关闭改走标准探测并补强候选" -m "原因：XorcoreBMC 被硬编码进 H3C 老路径，Oem.Public.PassWordRule 等 HDM 字段探测不到，简单密码可能被设备 400 拒绝。改动：老路径判定移除 XorcoreBMC；标准探测为 XorcoreBMC 追加 AccountService 顶层复杂度布尔与 Oem.<节点>.PassWordRule.<字段> 候选（写后读回校验，不含 Enabled/PasswordPolicyEnabled）。影响：H3C/未知品牌行为不变；候选全不命中时仍只给人工步骤、不阻断建号。"
```

---

### Task 3: 读路径改用 ManagementInterface + Mock 暴露真实接口 id（D3 / D3a）

**Files:**
- Modify: `h3c-bios-config/tests/Mock-Redfish-Server.ps1:1130-1152`（成员 GET 分支）
- Modify: `h3c-bios-config/tests/test-xorcore-config.ps1:150-156`（第 2 节网络/管理口断言块内追加）
- Modify: `h3c-bios-config/scripts/H3C-Config.ps1:680-683`
- Modify: `h3c-bios-config/scripts/H3C-CheckAll.ps1:331-333`

**Interfaces:**
- Consumes: `$script:RfRes.ManagementInterface`（`shared/powershell/H3C-Brand-Lib.ps1:800`，值形如 `/redfish/v1/Managers/1/EthernetInterfaces/1`）。
- Produces: 无新函数；`Build-Catalog` 内 `$eth1` 变量语义不变（仍是「当前管理口文档对象」），`H3C-CheckAll.ps1` 的 `$eth1` 同理。

- [ ] **Step 1: 让 Mock 对 `-Brand Xorcore` 只暴露真实接口 id**

在 `h3c-bios-config/tests/Mock-Redfish-Server.ps1` 的成员 GET 分支（`if ($Method -eq 'GET' -and $lower -match ('^' + [regex]::Escape($eiBase.ToLowerInvariant()) + '/[^/]+$'))`）内，取到 `$id` 之后、构造 `$doc` 之前插入：

```powershell
            # D3a：Xorcore（OpenBMC）真机管理口 Id 为 MAC 派生，只有集合里声明的 id 存在；
            # 读 eth1 这类写死名字应 404，用于证伪「读到假的管理口」。
            if ($cfg.Brand -eq 'Xorcore' -and $id -ne '1') {
                return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
            }
```

- [ ] **Step 2: 写失败断言（Preview 不得出现 eth1 读取失败）**

在 `h3c-bios-config/tests/test-xorcore-config.ps1` 第 2 节网络断言块（现在第 150-155 行）之后追加：

```powershell
    # D3a：Xorcore 只有 /EthernetInterfaces/1，读 eth1 必 404；读当前值应走 ManagementInterface
    Assert-True ((@($doc1.warnings) -join '|') -notmatch 'eth1') '不应出现读取 eth1 失败的警告'
    Assert-Equal (@(Get-Content $script:MockLogFile -Encoding UTF8 | Where-Object { $_ -match '^GET /redfish/v1/Managers/1/EthernetInterfaces/eth1 404$' }).Count) 0 'Preview 不应请求不存在的 EthernetInterfaces/eth1'
```

- [ ] **Step 3: 跑测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`
Expected: FAIL —— 两条新断言均失败（警告含 `读取 eth1 失败`，日志出现 `GET .../EthernetInterfaces/eth1 404`）。

- [ ] **Step 4: 改 `H3C-Config.ps1` 读路径**

把 `h3c-bios-config/scripts/H3C-Config.ps1:680-683` 改为：

```powershell
    $eth1 = $null
    $ethPath = [string]$script:RfRes.ManagementInterface
    if ([string]::IsNullOrWhiteSpace($ethPath)) { $ethPath = Get-RfEthPath 'eth1' }
    try { $eth1 = Get-Rf $ethPath } catch {
        $null = $script:WarnList.Add("读取管理口失败：$($_.Exception.Message)")
    }
```

- [ ] **Step 5: 改 `H3C-CheckAll.ps1` 读路径（同一处解析）**

把 `h3c-bios-config/scripts/H3C-CheckAll.ps1:331-333` 改为：

```powershell
    if ($checkMgmtPort) {
        $ethPath = [string]$script:RfRes.ManagementInterface
        if ([string]::IsNullOrWhiteSpace($ethPath)) { $ethPath = Get-RfEthPath 'eth1' }
        try { $eth1 = Get-Rf $ethPath } catch { $eth1 = $null }
    }
```

- [ ] **Step 6: 跑测试确认通过（含网络语义与多品牌不回归）**

Run（cwd=`h3c-bios-config`）:
```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-network.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-config-preview.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-config-apply.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-check.ps1
```
Expected: 全部 `失败 0`；`test-xorcore-config.ps1` 里「网络行应仍只有 1 条（bmc_network[0]）」仍通过。

- [ ] **Step 7: 提交**

```
git add h3c-bios-config/scripts/H3C-Config.ps1 h3c-bios-config/scripts/H3C-CheckAll.ps1 h3c-bios-config/tests/Mock-Redfish-Server.ps1 h3c-bios-config/tests/test-xorcore-config.ps1
git commit -m "fix(network): 读当前管理口按 ManagementInterface 解析" -m "原因：读配置时写死 eth1，中科可控管理口 Id 为 MAC 派生，GET eth1 返回 404 并输出读取失败警告。改动：H3C-Config.ps1 与 H3C-CheckAll.ps1 读当前值优先用 RfRes.ManagementInterface、为空回退 eth1；Mock 对 -Brand Xorcore 只暴露集合中声明的接口 id。影响：网络行 interface 标识与 Apply 匹配逻辑不变；H3C 等品牌读到的仍是 eth1。"
```

---

### Task 4: 文档同步（能力矩阵 / 使用手册 / README）

**Files:**
- Modify: `h3c-bios-config/README.md:51`
- Modify: `h3c-bios-config/docs/使用手册-命令版.md:470`、`:610`
- Modify: `h3c-bios-config/docs/redfish-manual/vendors/多品牌能力矩阵.md:10`（XorcoreBMC 的「账号」单元格）、`:24`（§A.5 末句）、`:29`（备注）

> 注：`docs/使用手册-命令版.md` 在主工作区另有会话的未提交改动；本任务在隔离 worktree 内基于已提交版本改这两行，合并时冲突由后续整合处理，不要在主工作区直接改。

**Interfaces:**
- Consumes: Task 1 翻转后的真实能力（`accountsWrite=true` / `accountsCreate=post` / `passwordPolicyWrite=standard`）。
- Produces: 无代码接口。

- [ ] **Step 1: 改 README 能力矩阵行**

`h3c-bios-config/README.md:51` 改为：

```
- 能力矩阵：XorcoreBMC `accountsWrite=true`（标准 Redfish POST 建号 / PATCH 改密；复杂度无法关闭时给 Web 手动步骤但不阻断），BIOS 可写；H3C 走 Legacy 清单，行为与输出零差异。
```

- [ ] **Step 2: 改命令版手册两处**

`docs/使用手册-命令版.md:470` 中「XorcoreBMC 未开放账号写（`accountsWrite=false`）」改为「XorcoreBMC 已开放账号写（`accountsWrite=true`，标准 POST 建号 / PATCH 改密）」；
`:610` 表格行「账号写入 | 按 H3C 清单 | `accountsWrite=false`：Apply 不发任何账号请求…」改为「账号写入 | 按 H3C 清单 | `accountsWrite=true`：按标准 Redfish POST 建号、PATCH 改密；密码复杂度无法关闭时输出手动步骤且不阻断」。

- [ ] **Step 3: 改多品牌能力矩阵（保持「结论+出处」格式）**

- 第 10 行 XorcoreBMC 的「账号」单元格：`不支持（能力矩阵 accountsWrite=false，§A.5）` → `部分（标准 Redfish POST/PATCH 已实现并 Mock 验证，厂商手册无账号章节；§A.5、示例）`
- 第 10 行「已知限制」列：删掉「账号写未开放」，其余保留。
- 第 24 行 §A.5 末句：`账号写入能力来自 scripts/brands/xorcore.brand.json 的 capabilities.accountsWrite=false / accountsCreate=unsupported（Apply 不发账号请求）` → `账号写入能力来自 scripts/brands/xorcore.brand.json 的 capabilities.accountsWrite=true / accountsCreate=post（标准 Redfish POST 建号、PATCH 改密；见 docs/superpowers/specs/2026-12-14-xorcore-account-write-design.md §5-D1）`。
- 第 29 行备注：去掉「当前仅 XorcoreBMC 账号写，accountsWrite=false」这半句，改为「`不支持` 一档表示实现层面明确关闭（当前无品牌使用该档）；无证据的缺失能力仍按 `文档不足` / `待真机` 处理」。

- [ ] **Step 4: 验证文档一致（含 Review Focus 第 5 条）**

Run（cwd=仓库根）:
```
git grep -n "accountsWrite=false" -- h3c-bios-config README.md
powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config/tests/test-doc-coverage.ps1
```
Expected: `git grep` 仅允许命中 `h3c-bios-config/docs/superpowers/**`（历史设计/计划文档，不改）；`test-doc-coverage.ps1` 退出码 0（矩阵每格仍以 `支持/部分/不支持/文档不足/待真机` 开头且带出处）。

- [ ] **Step 5: 提交**

```
git add h3c-bios-config/README.md "h3c-bios-config/docs/使用手册-命令版.md" "h3c-bios-config/docs/redfish-manual/vendors/多品牌能力矩阵.md"
git commit -m "docs(xorcore): 账号能力由不支持改为支持" -m "原因：能力翻转后文档仍写 accountsWrite=false，现场会按文档弃用该功能。改动：README 能力矩阵、命令版手册两处、多品牌能力矩阵账号列与证据索引同步为 accountsWrite=true / accountsCreate=post。影响：仅文档，无代码行为变化。"
```

---

### 收尾（整支复查后执行）

- [ ] **Step 1: 全量测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1`（cwd=`h3c-bios-config`）
Expected: 全部通过（含 `build/Test-SharedSync.ps1` 段落退出码 0）。

- [ ] **Step 2: 与主分支的并发冲突检查**

Run（cwd=仓库根）: `git status --short`
Expected: 仅在 worktree 内有本计划的 4 次提交；主工作区其它会话的改动不受影响。

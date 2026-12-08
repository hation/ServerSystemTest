# scripts/H3C-Step.ps1
# H3C UniServer R4930 G5 单步修改脚本（菜单逐项人工修改，等价实现同一清单）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Step.ps1 `
#       -Base http://<hdm-ip> -User admin -Pass <pwd> `
#       [-AdminPassword <a> -TaobaoPassword <b>] [-ManifestPath <path>]
#
# 菜单（清单驱动，菜单号从 bios-targets.json 的 bios 数组顺序生成）：
#   1 测试连接；2 查看 BIOS 当前值；3 查看 BIOS 待生效值；4 查询允许值（注册表/参考表）；
#   5..N 逐项修改（每项显示 当前值→目标值，输入 Y 确认；含 prereq 自动先改前置）；
#   N+1 账号管理（admin/taobao 密码 + 复杂度校验）；N+2 BMC eth1→DHCP（强警告+安全建议+确认）；
#   N+3 重启服务器；0 退出。
#
# 行为：
#   - 逐项修改复用 New-BiosPlan 校验逻辑（change 行）；提交前跳过 Target==Current；单项失败记录提示不中止；
#   - mode=confirm 项默认只核对不写入（如需写入请用 H3C-Apply-All.ps1 -IncludeConfirm）；
#   - 确认一律走 Read-YesNo（env H3C_AUTO_YES 优先），测试可用 piped stdin / env 驱动，不挂起；
#   - 账号密码每台不同：-AdminPassword / -TaobaoPassword 参数，缺省交互式 Read-Host -AsSecureString 两次确认；
#   - 账号顺序：先 Disable-PasswordComplexity（false 时打印 HDM Web 手动步骤）再 Ensure-Account；
#   - DHCP 步骤：读取 eth1（当前地址/来源/速率 + eth0 状态 + eth1 MAC），打印安全建议
#     （MAC 地址保留 / eth0 静态保底 / 控制台兜底），Y 确认后 PATCH eth1
#     IPv4Addresses[0].AddressOrigin=DHCP（最小 body，不带地址字段，真机 IPMI 语义），打印断连提示。

[CmdletBinding()]
param(
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$AdminPassword,
    [string]$TaobaoPassword,
    [string]$PasswordFile,
    [string]$ManifestPath = 'scripts/bios-targets.json',
    [ValidateSet('Socket', 'Die')]
    [string]$MemoryInterleave,
    [string]$Brand,
    [string]$MapPath
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# 注意：lib 顶层 $script:Base 与脚本 param $Base 同名同作用域（dot-source 后会被重置为 $null），先保存后恢复
$paramBase = $Base
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"
$Base = $paramBase

# ---- 工具 ----

# SecureString → 明文（内存中即时使用，不落盘）
function Get-PlainText {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# 交互式两次输入密码（SecureString 读取，确认一致后返回明文）
function Read-PasswordTwice {
    param([string]$Prompt)
    $p1 = Get-PlainText (Read-Host -AsSecureString -Prompt "$Prompt（输入）")
    $p2 = Get-PlainText (Read-Host -AsSecureString -Prompt "$Prompt（再次输入确认）")
    if ($p1 -cne $p2) { throw "$Prompt 两次输入不一致" }
    return $p1
}

# Manager 资源基路径：优先统一资源解析的 ManagerId，缺失时回退 1。
function Get-RfManagerPath {
    $mgrId = [string]$script:RfRes.ManagerId
    if ([string]::IsNullOrWhiteSpace($mgrId)) { $mgrId = '1' }
    return ('/redfish/v1/Managers/' + $mgrId)
}

# 按接口 Id 取路径：优先统一资源解析结果（大小写不敏感），缺失时按 ManagerId 回退构造。
function Get-RfEthPath {
    param([string]$Id)
    foreach ($p in @($script:RfRes.EthernetInterfaces)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$p) -and (([string]$p -split '/')[-1] -ieq $Id)) { return [string]$p }
    }
    return ((Get-RfManagerPath) + '/EthernetInterfaces/' + $Id)
}

# 品牌钩子上下文：供 Invoke-RfBrandHook 使用（钩子不得直接读写核心全局变量）
function New-RfBiosHookContext {
    param([string]$EffectiveBrand)
    return [pscustomobject]@{
        Brand        = $EffectiveBrand
        Resources    = $script:RfRes
        Capabilities = $script:RfRes.Capabilities
        Base         = $script:Base
        User         = $script:BaseUser
        Pass         = $script:BasePass
        Get          = { param($p) Get-Rf -Path $p }
        Patch        = { param($p, $j) Patch-Rf -Path $p -Json $j }
        Post         = { param($p, $j) Post-Rf -Path $p -Json $j }
        PatchRaw     = { param($p, $j) Invoke-CurlRaw -Method 'PATCH' -Path $p -Json $j }
        Sleep        = { param($s) Start-Sleep -Seconds $s }
    }
}

# 默认 BIOS 写入实现：单行 PATCH；非 H3C 追加回读校验（H3C 请求序列/输出保持不变）
$script:DefaultBiosWrite = {
    param($Ctx, [hashtable]$Body)
    $json = @{ Attributes = $Body.Attributes } | ConvertTo-Json -Compress -Depth 5
    $null = Patch-Rf -Path $Body.Path -Json $json
    $warnings = @()
    if ($Body.ReadBack) {
        $readBack = $null
        try { $readBack = (Get-Rf -Path $Body.Path).Attributes } catch { $readBack = $null }
        foreach ($k in @($Body.Attributes.Keys)) {
            $want = [string]$Body.Attributes[$k]
            $got = $null
            if ($null -ne $readBack -and $readBack.PSObject.Properties.Name -contains $k) { $got = [string]$readBack.$k }
            if ($got -ne $want) { $warnings += ("回读 {0}={1}（目标 {2}），待重启生效" -f $k, $got, $want) }
        }
    }
    [pscustomobject]@{ Success = $true; Written = @($Body.Attributes.Keys); Skipped = @(); Warnings = @($warnings); Error = $null }
}

# 读取当前值/待生效值，装配允许值（注册表优先、参考表兜底；不做并集——并集会掩盖注册表更严的取值，如 RDSEEDandRDRANDControl），生成计划并按清单条目分组。
# 分组规则：New-BiosPlan 对每个清单条目恰产出一条主行，prereq 前置行紧随其前；
# 故"收集 pending 前置行 + 遇到主行即封组"即可把扁平计划切回逐条目。
function Get-StepContext {
    $biosDoc = Get-Rf $script:RfRes.Bios
    $current = $biosDoc.Attributes
    if ($null -eq $current) { throw '读取 BIOS 当前值失败（Attributes 缺失）' }
    # 预热注册表发现：复用刚读到的 Bios 文档（含 AttributeRegistry），避免重复读大文档；
    # 命中后 $script:BiosRegistryCache 缓存，后续 Get-AllowedValues 不再发起网络请求
    $null = Get-BiosRegistry -BiosDoc $biosDoc
    # 待生效值资源：真机无待生效变更时可能返回无 Attributes 的文档或 404 → 一律容错为 $null，
    # 由 New-BiosPlan（[AllowNull()]）按"无待生效值"处理，不中断菜单
    $settings = $null
    try {
        $settingsDoc = Get-Rf $script:RfRes.BiosSettings
        if ($null -ne $settingsDoc) { $settings = $settingsDoc.Attributes }
    } catch {
        $settings = $null
    }

    $allowed = @{}
    $needFields = [System.Collections.Generic.List[string]]::new()
    foreach ($item in @($manifest.bios)) {
        if (-not $needFields.Contains([string]$item.field)) { $needFields.Add([string]$item.field) }
        if ($null -ne $item.prereq -and -not $needFields.Contains([string]$item.prereq.field)) {
            $needFields.Add([string]$item.prereq.field)
        }
    }
    foreach ($f in $needFields) {
        $list = @(Get-AllowedValues -Name $f)
        if ($list.Count -eq 0) { $list = @(Get-ReferenceAllowed -Name $f) }
        $allowed[$f] = @($list)
    }

    $plan = New-BiosPlan -Manifest $manifest -Current $current -Settings $settings -Allowed $allowed

    $groups = @()
    $pending = @()
    foreach ($row in @($plan)) {
        if ([string]$row.Key -like 'prereq-*') { $pending += $row; continue }
        $groups += ,(@($pending) + $row)
        $pending = @()
    }
    return [pscustomobject]@{
        Current = $current; Settings = $settings; Allowed = $allowed
        Plan = $plan; Groups = $groups; NeedFields = $needFields
    }
}

# ---- 菜单项实现 ----

function Invoke-ConnTest {
    $root = Get-Rf '/redfish/v1/'
    $ver = if ($null -ne $root -and $null -ne $root.RedfishVersion) { $root.RedfishVersion } else { '（未知）' }
    Write-Host ("连接正常，Redfish 版本：{0}（认证方式：{1}）" -f $ver, $script:AuthMode)
}

function Invoke-ShowCurrent {
    $bios = Get-Rf $script:RfRes.Bios
    $bios.Attributes | ConvertTo-Json -Depth 5
}

function Invoke-ShowPending {
    try {
        $settings = Get-Rf $script:RfRes.BiosSettings
        if ($null -ne $settings -and $null -ne $settings.Attributes) {
            $settings.Attributes | ConvertTo-Json -Depth 5
        } else {
            Write-Host '（当前无待生效值）'
        }
    } catch {
        Write-Host ("读取待生效值失败：{0}" -f $_.Exception.Message)
    }
}

function Invoke-ShowAllowed {
    $ctx = Get-StepContext
    Write-Host ''
    Write-Host '=== 允许值（注册表优先，参考表补齐）==='
    foreach ($f in @($ctx.NeedFields)) {
        $vals = @($ctx.Allowed[$f])
        if ($vals.Count -eq 0) {
            Write-Host ("  {0}：允许值未知（注册表/参考表均无）" -f $f)
        } else {
            Write-Host ("  {0}：{1}" -f $f, ($vals -join ' | '))
        }
    }
}

# 逐项修改：展示该清单条目的全部计划行（当前值→目标值，前置行在前），Y 确认后逐行提交。
# 提交前跳过 Target==Current；单项失败记录提示，继续其余项，不中止。
function Invoke-BiosItem {
    param([int]$Index)
    $ctx = Get-StepContext
    if ($Index -ge @($ctx.Groups).Count) {
        Write-Host '内部错误：清单与计划行数不匹配，请检查清单格式'
        return
    }
    $rows = @($ctx.Groups[$Index])
    if ($rows.Count -eq 0) { Write-Host '内部错误：该清单项未生成任何计划行'; return }

    $writeRows = @($rows | Where-Object { $_.Action -eq 'change' -and $_.Mode -ne 'confirm' })
    $confirmRows = @($rows | Where-Object { $_.Action -eq 'change' -and $_.Mode -eq 'confirm' })

    Write-Host ''
    Write-Host '=== 修改项明细（当前值 → 目标值）==='
    foreach ($row in $rows) {
        $cur = if ($null -eq $row.Current) { '（未知）' } else { $row.Current }
        switch ($row.Action) {
            'change' {
                $note = if ($row.Note) { "（$($row.Note))" } else { '' }
                Write-Host ("  {0}：当前 {1} → 目标 {2}{3}" -f $row.Field, $cur, $row.Target, $note)
            }
            'skip-satisfied' {
                Write-Host ("  {0}：已满足（当前 {1} = 目标 {2}）" -f $row.Field, $cur, $row.Target)
            }
            'skip-unsupported' {
                Write-Host ("  {0}：字段不存在于当前 Attributes，无法判定（目标 {1}）" -f $row.Field, $row.Target)
            }
            'skip-invalid' {
                Write-Host ("  {0}：目标值不合法，已跳过" -f $row.Field)
            }
            default {
                Write-Host ("  {0}：当前 {1} → 目标 {2}" -f $row.Field, $cur, $row.Target)
            }
        }
    }

    if ($confirmRows.Count -gt 0 -and $writeRows.Count -eq 0) {
        Write-Host '该项为 mode=confirm 核对项，默认只核对不写入（如需写入请用 H3C-Apply-All.ps1 -IncludeConfirm）。'
        return
    }
    if ($writeRows.Count -eq 0) {
        Write-Host '无需修改，返回菜单。'
        return
    }
    if (-not (Read-YesNo -Prompt '确认修改以上项？(Y/N)')) {
        Write-Host '已取消。'
        return
    }
    foreach ($row in $writeRows) {
        $cur = if ($null -eq $row.Current) { '（未知）' } else { $row.Current }
        if ($null -ne $row.Current -and $row.Current -ieq $row.Target) {
            Write-Host ("  [{0}] 目标已等于当前值（{1}），跳过提交" -f $row.Field, $cur)
            continue
        }
        $attrs = @{}
        $attrs[$row.Field] = $row.Target
        $hookCtx = New-RfBiosHookContext -EffectiveBrand $effectiveBrand
        $hookResult = Invoke-RfBrandHook -Name 'InvokeBiosWrite' -Arguments @{
            Brand = $effectiveBrand
            Ctx   = $hookCtx
            Body  = @{ Path = $script:RfRes.BiosSettings; Attributes = $attrs; ReadBack = (-not $isH3C) }
        } -Default $script:DefaultBiosWrite
        if ($null -ne $hookResult -and $hookResult.Success -eq $true) {
            Write-Host ("  [{0}] {1} → {2} 已提交（重启后生效）" -f $row.Field, $cur, $row.Target)
        } else {
            $errText = '未知错误'
            if ($null -ne $hookResult -and -not [string]::IsNullOrWhiteSpace([string]$hookResult.Error)) { $errText = [string]$hookResult.Error }
            Write-Host ("  [{0}] 提交失败：{1}（继续后续项）" -f $row.Field, $errText)
        }
    }
}

# 账号管理：先关密码复杂度校验（false 时打印 HDM Web 手动步骤），再逐账号建号/重置密码
function Invoke-Accounts {
    Write-Host ''
    Write-Host '=== 账号管理 ==='
    if (-not $AdminPassword) { $AdminPassword = Get-LocalPassword -Username 'admin' -PasswordFile $PasswordFile }
    if (-not $AdminPassword) { $AdminPassword = Read-PasswordTwice -Prompt 'admin 密码' }
    if (-not $TaobaoPassword) { $TaobaoPassword = Get-LocalPassword -Username 'taobao' -PasswordFile $PasswordFile }
    if (-not $TaobaoPassword) { $TaobaoPassword = Read-PasswordTwice -Prompt 'taobao 密码' }

    $complexityOk = Disable-PasswordComplexity
    $complexityDetail = if ($script:LastComplexityError) { '；API 返回：' + $script:LastComplexityError } else { '' }
    if ($complexityDetail.Length -gt 400) { $complexityDetail = $complexityDetail.Substring(0, 400) + '…' }
    if ($complexityOk) {
        Write-Host '[账号] 密码复杂度校验已通过 API 关闭'
    } elseif (-not [string]::IsNullOrWhiteSpace($script:LastComplexityManualSteps)) {
        Write-Host ('[账号] 警告：' + $script:LastComplexityManualSteps)
    } else {
        Write-Host ('[账号] 警告：无法通过 API 关闭密码复杂度校验。' + $complexityDetail)
        Write-Host '        请先在 HDM Web 手动关闭：HDM Web → 设置/安全 → 密码策略 → 复杂度校验；'
        Write-Host '        关闭后重新执行本菜单项，否则简单密码可能被复杂度策略拒绝。'
    }
    $pwMin = Get-PasswordMinLength
    foreach ($acc in @($manifest.accounts)) {
        $uname = [string]$acc.username
        if ($uname -eq 'admin') { $pw = $AdminPassword }
        elseif ($uname -eq 'taobao') { $pw = $TaobaoPassword }
        else { throw "清单账号 '$uname' 无对应密码参数（仅支持 admin/taobao）" }
        if ($pw.Length -lt $pwMin) {
            Write-Host ("[账号] {0} 失败：密码长度不足（{1} 位 < 策略要求至少 {2} 位），未提交；请使用更长的密码" -f $uname, $pw.Length, $pwMin)
            continue
        }
        try {
            $action = Ensure-Account -Username $uname -Password $pw
            if ($action -eq 'manual') {
                $manualNote = $script:LastAccountManualSteps
                if ([string]::IsNullOrWhiteSpace($manualNote)) { $manualNote = ("请通过 BMC Web 手动创建用户 {0}" -f $uname) }
                Write-Host ("[账号] {0}：已跳过创建；{1}" -f $uname, $manualNote)
                continue
            }
            Write-Host ("[账号] {0}：{1} 成功" -f $uname, $action)
            # Basic 模式下 admin 改密成功 → 立即用新密码重连，避免后续账号/步骤仍带旧凭据 401
            if ($uname -eq 'admin' -and $script:AuthMode -eq 'Basic') {
                try {
                    Connect-HDM -Base $script:Base -User $script:BaseUser -Pass $AdminPassword
                    Write-Host ('[账号] admin 密码已重置，已用新密码重新连接（认证方式：' + $script:AuthMode + '）')
                } catch {
                    Write-Host ("[账号] 警告：admin 改密后重连失败（{0}）；后续操作可能 401" -f $_.Exception.Message)
                }
            }
        } catch {
            Write-Host ("[账号] {0} 失败：{1}" -f $uname, $_.Exception.Message)
        }
    }
}

# BMC eth1 → DHCP：独立步骤（强警告 + 安全建议 + 确认），行为与 H3C-SetBmcDhcp.ps1 等价
function Invoke-BmcDhcp {
    Write-Host ''
    Write-Host '=== BMC eth1 改为 DHCP（当前连接将断开！）==='
    $eth1Path = Get-RfEthPath 'eth1'
    $eth1 = Get-Rf $eth1Path
    $ip0 = $eth1.IPv4Addresses[0]
    Write-Host ("eth1 MAC：{0}" -f $eth1.MACAddress)
    Write-Host ("eth1 当前地址：{0}（来源：{1}）" -f $ip0.Address, $ip0.AddressOrigin)
    Write-Host ("eth1 速率：{0} Mbps（链路启用：{1}）" -f $eth1.SpeedMbps, $eth1.InterfaceEnabled)
    try {
        $eth0 = Get-Rf (Get-RfEthPath 'eth0')
        $e0 = $eth0.IPv4Addresses[0]
        Write-Host ("eth0（共享口）状态：地址 {0}（来源：{1}），链路启用：{2}" -f $e0.Address, $e0.AddressOrigin, $eth0.InterfaceEnabled)
    } catch {
        Write-Host ("eth0（共享口）状态：读取失败（{0}）——不影响本次操作" -f $_.Exception.Message)
    }
    Write-Host ''
    Write-Host '安全建议（改 DHCP 前请先做好以下保底）：'
    Write-Host ("  方案 A（推荐）：先在 DHCP 服务器上为该端口 MAC（{0}）做地址保留，DHCP 每次下发同一固定 IP，永远可访问。" -f $eth1.MACAddress)
    Write-Host '  方案 B（保底）：先给 eth0（共享口）配置一个静态 IP，再改 eth1 为 DHCP；断连后用 eth0 静态地址访问 BMC。'
    Write-Host '  方案 C（兜底）：保持一个 HDM Web 远程控制台 / 物理控制台连接，以备失联时恢复。'
    Write-Host ''
    if (-not (Read-YesNo -Prompt '确认将 eth1 改为 DHCP？当前连接将立即断开！(Y/N)')) {
        Write-Host '已取消。'
        return
    }
    # 真机 IPMI 语义：切换 DHCP 只带 AddressOrigin，携带地址字段会被拒 400（IPMI.1.0.DHCPEnabled）
    $body = @{ IPv4Addresses = @( @{ AddressOrigin = 'DHCP' } ) } | ConvertTo-Json -Compress -Depth 5
    try {
        $null = Patch-Rf -Path $eth1Path -Json $body
        Write-Host '已提交：eth1 已切换为 DHCP。'
        Write-Host '注意：连接即将断开！请到 DHCP 服务器查询 eth1 新地址（或查看地址保留记录）恢复访问；'
        Write-Host '如失联，请用 eth0 静态地址或 HDM 控制台兜底恢复。'
    } catch {
        Write-Host ("eth1 切换 DHCP 失败：{0}" -f $_.Exception.Message)
    }
}

# 重启服务器（ForceRestart）
function Invoke-Reboot {
    Write-Host ''
    Write-Host '将强制重启服务器（ForceRestart），业务会中断。'
    if (-not (Read-YesNo -Prompt '确认重启？(Y/N)')) {
        Write-Host '已取消。'
        return
    }
    try {
        $null = Post-Rf -Path $script:RfRes.ResetAction -Json '{"ResetType":"ForceRestart"}'
        Write-Host '已发送重启指令。重启完成后请用原静态地址核对；确认 BIOS 生效后再单独执行 H3C-SetBmcDhcp.ps1。'
    } catch {
        Write-Host ("重启指令发送失败：{0}" -f $_.Exception.Message)
    }
}

# ---- 主流程 ----
try {
    # 1. 参数补全 + 连接 HDM（Basic → Session）
    #    密码优先从本地 passwords.json 读取（-PasswordFile 可换路径），缺省才交互输入
    #    未传 -Base 时由 Connect-HDM 自动发现 BMC（不再交互询问地址）
    if (-not $User) { $User = Read-Host -Prompt 'HDM 用户名' }
    if (-not $Pass) { $Pass = Get-LocalPassword -Username $User -PasswordFile $PasswordFile }
    if (-not $Pass) { $Pass = Get-PlainText (Read-Host -AsSecureString -Prompt 'HDM 密码') }
    Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:$false

    # 1b. 品牌：显式 -Brand 优先，否则用统一资源解析结果
    $effectiveBrand = [string]$Brand
    if ([string]::IsNullOrWhiteSpace($effectiveBrand) -and $null -ne $script:RfRes) { $effectiveBrand = [string]$script:RfRes.Brand }
    if ([string]::IsNullOrWhiteSpace($effectiveBrand)) { $effectiveBrand = 'Unknown' }
    $isH3C = ($effectiveBrand -ieq 'H3C')

    # 2. 清单（菜单从 manifest 生成）：H3C 用 Legacy 清单，非 H3C 用语义映射编译行
    if ($isH3C) {
        if (-not (Test-Path -LiteralPath $ManifestPath)) {
            $cand = Join-Path $PSScriptRoot $ManifestPath
            if (Test-Path -LiteralPath $cand) { $ManifestPath = $cand }
            else { throw "清单文件不存在：$ManifestPath（也尝试过 $cand）" }
        }
    }
    $manifest = Get-ActiveManifest -Brand $effectiveBrand -ManifestPath $ManifestPath -MapPath $MapPath

    # 2b. 内存交错模式选择（先选择再执行）：Die（MongoDB）/ Socket（其他，默认）；仅 H3C 生效
    if ($isH3C) {
        if (-not $MemoryInterleave) {
            $miChoice = Read-Host '内存交错模式：1=Die（MongoDB） 2=Socket（其他，默认）'
            $MemoryInterleave = if ($miChoice -match '^1$') { 'Die' } else { 'Socket' }
        }
        $isDie = ($MemoryInterleave -ieq 'Die')
        if ($isDie) {
            $manifest.bios = @($manifest.bios | Where-Object {
                (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $true)
            })
        } else {
            $manifest.bios = @($manifest.bios | Where-Object {
                (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $false)
            })
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($MemoryInterleave)) {
        Write-Host '该品牌不支持内存交错快捷项，已忽略'
    }

    $biosCount = @($manifest.bios).Count
    $menuBase = 5
    # 固定尾项由品牌 profile 的 menuExtras 声明（H3C 声明账户/DHCP/重启；其他品牌未声明则不显示）
    $script:menuExtras = @()
    try {
        $script:menuExtras = @(Get-JsonPropertyValue -Object (Get-RfBrandProfile -Brand $effectiveBrand) -Name 'menuExtras')
    } catch { $script:menuExtras = @() }
    $extraLabels = @{
        accounts = '账号管理（admin/taobao 密码 + 复杂度校验）'
        bmc_dhcp = 'BMC eth1 → DHCP（强警告，连接将断开）'
        reboot   = '重启服务器'
    }
    $menuActions = @()
    $nextMenu = $menuBase + $biosCount
    foreach ($ex in @($script:menuExtras)) {
        $key = ([string]$ex).ToLowerInvariant()
        if (-not $extraLabels.ContainsKey($key)) { continue }
        $menuActions += [pscustomobject]@{ Number = $nextMenu; Key = $key; Label = $extraLabels[$key] }
        $nextMenu = $nextMenu + 1
    }

    $labels = @()
    for ($i = 0; $i -lt $biosCount; $i++) {
        $item = @($manifest.bios)[$i]
        $extra = if ([string]$item.mode -eq 'confirm') { '（confirm 核对项）' } else { '' }
        $labels += ("{0} 修改 {1} → {2}{3}" -f ($menuBase + $i), [string]$item.field, [string]$item.target, $extra)
    }

    Write-Host ''
    Write-Host ("已连接 $script:Base（认证方式：$script:AuthMode）")
    if ($isH3C) {
        Write-Host ("清单：$ManifestPath（bios 共 $biosCount 项）")
    } else {
        Write-Host ("品牌：$effectiveBrand（语义映射生成 bios 共 $biosCount 项）")
    }

    # 3. 菜单主循环
    while ($true) {
        Write-Host ''
        Write-Host ("============ {0} 单步修改 ============" -f $effectiveBrand)
        Write-Host ' 1  测试连接'
        Write-Host ' 2  查看 BIOS 当前值'
        Write-Host ' 3  查看 BIOS 待生效值'
        Write-Host ' 4  查询允许值（注册表/参考表）'
        for ($i = 0; $i -lt $biosCount; $i++) { Write-Host (" {0}" -f $labels[$i]) }
        foreach ($m in $menuActions) { Write-Host (" {0}  {1}" -f $m.Number, $m.Label) }
        Write-Host ' 0  退出'
        Write-Host '======================================'
        $choice = Read-Host '请选择'

        try {
            $choiceS = [string]$choice
            if ($choiceS -eq '0') { Write-Host '退出。'; break }
            if ($choiceS -eq '1') { Invoke-ConnTest; continue }
            if ($choiceS -eq '2') { Invoke-ShowCurrent; continue }
            if ($choiceS -eq '3') { Invoke-ShowPending; continue }
            if ($choiceS -eq '4') { Invoke-ShowAllowed; continue }
            $matchedMenu = $null
            foreach ($m in $menuActions) { if ($choiceS -eq "$($m.Number)") { $matchedMenu = $m; break } }
            if ($null -ne $matchedMenu) {
                switch ($matchedMenu.Key) {
                    'accounts' { Invoke-Accounts }
                    'bmc_dhcp' { Invoke-BmcDhcp }
                    'reboot' { Invoke-Reboot }
                }
                continue
            }
            $num = 0
            if ([int]::TryParse($choiceS, [ref]$num) -and $num -ge $menuBase -and $num -lt ($menuBase + $biosCount)) {
                Invoke-BiosItem -Index ($num - $menuBase)
                continue
            }
            Write-Host '无效选项，请重新输入。'
        } catch {
            Write-Host ("操作失败：{0}" -f $_.Exception.Message)
        }
    }
} catch {
    Write-Host "错误：$($_.Exception.Message)"
    exit 1
}

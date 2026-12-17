# scripts/H3C-Apply-All.ps1
# H3C UniServer R4930 G5 一键全改脚本（BIOS 修改项 + 账号管理 + 默认重启）
#
# 范围：仅 BIOS 修改项 + 账号管理 + 重启。不含 BMC 改 DHCP（独立脚本 H3C-SetBmcDhcp.ps1）。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Apply-All.ps1 `
#       -Base http://<hdm-ip> -User admin -Pass <pwd> `
#       -AdminPassword <a> -TaobaoPassword <b> [-Confirm] [-NoReboot] [-IncludeConfirm] [-OutCsv <path>]
#
# 行为：
#   - 默认直接改全部 mode=change 项、末尾 ForceRestart 重启；
#   - -Confirm：先列变更清单（字段 当前→目标）再 Read-YesNo 确认；N 则打印"已取消"退出，零 PATCH；
#   - -NoReboot：跳过重启，提示后续核对步骤；
#   - -IncludeConfirm：把 mode=confirm 项也写入（默认只处理 mode=change 项）；
#   - 账号密码每台不同：-AdminPassword / -TaobaoPassword 参数，缺省交互式 Read-Host -AsSecureString 两次确认；
#   - 账号密码写入结果 CSV（目标值列明文，便于核对，CSV 末尾含安全提醒）；不落清单、不落屏幕输出；
#   - 逐项单独 PATCH /Systems/1/Bios/Settings，单项失败（400/网络异常）记录该行失败原因并继续其余项；
#   - 不指定 -OutCsv 时默认 outputs/H3C-apply-YYYYMMDD-HHmmss.csv（脚本所在项目 outputs/ 目录，时间戳防覆盖）。

[CmdletBinding()]
param(
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$AdminPassword,
    [string]$TaobaoPassword,
    [string]$PasswordFile,
    [switch]$Confirm,
    [switch]$NoReboot,
    [switch]$IncludeConfirm,
    [string]$OutCsv,
    [string]$ManifestPath = 'scripts/bios-targets.json',
    [ValidateSet('Socket', 'Die')]
    [string]$MemoryInterleave,
    [string]$Brand,
    [string]$MapPath,
    [string]$TargetPath = '',
    [switch]$AllowNeedsConfirm
)

$ErrorActionPreference = 'Stop'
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

# 单行写入谓词：-Confirm 变更清单、三类跳过计数、写入循环共用同一口径（避免清单与汇总各算一套）
#   needs-confirm（品牌映射待确认）以 -AllowNeedsConfirm 为唯一门槛：传了就写，不再要求 -IncludeConfirm；
#   其余 mode=confirm 项仍只在 -IncludeConfirm 时写入。
function Test-BiosRowWritable {
    param($Row)
    if ($Row.Action -ne 'change') { return $false }
    if ([string]::IsNullOrWhiteSpace([string]$Row.Target)) { return $false }
    if ($null -ne $Row.Current -and $Row.Current -ieq $Row.Target) { return $false }
    if ([string]$Row.Status -eq 'needs-confirm') { return [bool]$AllowNeedsConfirm }
    if ($Row.Mode -eq 'confirm') { return [bool]$IncludeConfirm }
    return $true
}

# -AllowNeedsConfirm 放行后的文案改写：共享层对 needs-confirm 行的 Note 固定追加“品牌映射待确认，不写入”，
# 该行被放行写入后原语义相反 → 消费端剔除该段并注明已放行（共享层不改；未传开关时不经过此函数，输出零差异）
function Get-AllowedNeedsConfirmNote {
    param([string]$Note)
    if ([string]::IsNullOrWhiteSpace($Note)) { return '-AllowNeedsConfirm 已放行' }
    $rest = (@($Note -split '；' | Where-Object { $_ -ne '品牌映射待确认，不写入' }) -join '；')
    if ([string]::IsNullOrWhiteSpace($rest)) { return '-AllowNeedsConfirm 已放行' }
    return $rest + '；-AllowNeedsConfirm 已放行'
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
    Write-Host "已连接 $script:Base（认证方式：$script:AuthMode）"

    # 1b. 品牌：显式 -Brand 优先；与自动识别不同则按该品牌重新解析资源/能力（不静默回落）。
    #     H3C 走既有清单，其他品牌走语义映射。
    $effectiveBrand = Resolve-RfActiveBrand -Brand $Brand
    $isH3C = ($effectiveBrand -ieq 'H3C')

    # 2. 读当前值 / 待生效值
    #    待生效值资源：真机无待生效变更时可能返回无 Attributes 的文档或 404 → 一律容错为 $null，
    #    由 New-BiosPlan（[AllowNull()]）按"无待生效值"处理，不中断一键流程
    $biosDoc = Get-Rf $script:RfRes.Bios
    $current = $biosDoc.Attributes
    if ($null -eq $current) { throw '读取 BIOS 当前值失败（Attributes 缺失）' }
    # 预热注册表发现：复用刚读到的 Bios 文档（含 AttributeRegistry），避免重复读大文档
    $null = Get-BiosRegistry -BiosDoc $biosDoc
    $settings = $null
    try {
        $settingsDoc = Get-Rf $script:RfRes.BiosSettings
        if ($null -ne $settingsDoc) { $settings = $settingsDoc.Attributes }
    } catch {
        $settings = $null
    }

    # 2b. 服务器标识（写入 CSV 的"服务器SN"列，方便 37 台区分）：优先 ComputerSystem.SerialNumber，
    #     回退 Chassis/1.SerialNumber，再回退 FQDN/HostName，仍无则"未知"；读取失败不中止
    $serverSn = ''
    try {
        $sys = Get-Rf $script:RfRes.System
        if ($sys -and $sys.SerialNumber) { $serverSn = [string]$sys.SerialNumber }
    } catch { }
    if (-not $serverSn) {
        try {
            $ch = Get-Rf ('/redfish/v1/Chassis/' + [string]$script:RfRes.ChassisId)
            if ($ch -and $ch.SerialNumber) { $serverSn = [string]$ch.SerialNumber }
        } catch { }
    }
    if (-not $serverSn) { $serverSn = '未知' }
    Write-Host "服务器 SN：$serverSn"

    # 3. 清单 + 允许值装配（注册表优先、参考表兜底，设计 4.3）：
    #    注册表含该字段 → 只用注册表允许值；注册表缺失/字段不在注册表 → 回退内置参考表。
    #    不做并集：参考表对 RDSEEDandRDRANDControl 恒含 Enabled，并集会掩盖注册表更严的取值 → 盲 400。
    # H3C 保留默认清单的存在性校验；非 H3C 不读取/不校验该默认文件（设计 §7.2）
    if ($isH3C) {
        if (-not (Test-Path -LiteralPath $ManifestPath)) {
            $cand = Join-Path $PSScriptRoot $ManifestPath
            if (Test-Path -LiteralPath $cand) { $ManifestPath = $cand }
            else { throw "清单文件不存在：$ManifestPath（也尝试过 $cand）" }
        }
    }
    $manifest = Get-ActiveManifest -Brand $effectiveBrand -ManifestPath $ManifestPath -MapPath $MapPath -TargetPath $TargetPath

    # 3b. 内存交错模式选择（先选择再执行）：
    #     Die（MongoDB 机器，需 16/32 条内存，三字段配合）/ Socket（其他机器，默认）
    #     清单中 dieMode=true 的行 = Die 模式（Memoryinterleaving=Die + Channelinterleavinghash=Disabled + Memoryinterleavingsize=2KB）；
    #     dieMode=false 的行 = Socket 模式（Memoryinterleaving=Socket）；无 dieMode 标记的行两种模式都执行。
    #     仅 H3C 生效：其他品牌传 -MemoryInterleave 时提示已忽略，不交互询问。
    $isDie = $false
    if ($isH3C) {
        if (-not $MemoryInterleave) {
            $miChoice = Read-Host '内存交错模式：1=Die（MongoDB） 2=Socket（其他，默认）'
            $MemoryInterleave = if ($miChoice -match '^1$') { 'Die' } else { 'Socket' }
        }
        $isDie = ($MemoryInterleave -ieq 'Die')
        if ($isDie) {
            # Die 模式：保留 dieMode=true（Die+两配套）行与无标记行；排除 dieMode=false（Socket）行
            $manifest.bios = @($manifest.bios | Where-Object {
                (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $true)
            })
        } else {
            # Socket 模式：保留无标记行与 dieMode=false 行；排除 dieMode=true（Die 配套）行
            $manifest.bios = @($manifest.bios | Where-Object {
                (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $false)
            })
        }
        Write-Host ("内存交错模式：{0}" -f $(if ($isDie) { 'Die（MongoDB，三字段配合，需 16/32 条内存）' } else { 'Socket（其他机器）' }))
    } elseif (-not [string]::IsNullOrWhiteSpace($MemoryInterleave)) {
        Write-Host '该品牌不支持内存交错快捷项，已忽略'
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

    # 4. 变更计划
    $plan = New-BiosPlan -Manifest $manifest -Current $current -Settings $settings -Allowed $allowed

    # 4b. 目录 type 映射（仅非 H3C）：严格实现按 type 校验，Integer 以字符串下发 → 400
    $biosTypes = @{}
    if (-not $isH3C) {
        foreach ($item in @($manifest.bios)) {
            $typeField = [string]$item.field
            if ([string]::IsNullOrWhiteSpace($typeField)) { continue }
            $biosTypes[$typeField.ToLowerInvariant()] = [string]$item.type
        }
    }

    # 5. -Confirm：先列清单（字段 当前→目标）再确认
    #    写入集合 = Action=change 且 Target≠Current 且（非 confirm 或 -IncludeConfirm）；
    #    needs-confirm（品牌映射待确认）默认不写入（即便 -IncludeConfirm），只有显式 -AllowNeedsConfirm 才放行
    #    （放行即写，不再要求 -IncludeConfirm：目录会把 needs-confirm 编译成 mode=confirm）
    $writeRows = @($plan | Where-Object { Test-BiosRowWritable $_ })
    if ($Confirm -and $writeRows.Count -gt 0) {
        Write-Host ''
        Write-Host "=== 变更清单（共 $($writeRows.Count) 项）==="
        foreach ($row in $writeRows) {
            # 放行写入的 needs-confirm 行：Note 里的“品牌映射待确认，不写入”与本次写入矛盾 → 改写为已放行
            $noteText = [string]$row.Note
            if ($AllowNeedsConfirm -and [string]$row.Status -eq 'needs-confirm') {
                $noteText = Get-AllowedNeedsConfirmNote -Note $noteText
            }
            $noteSuffix = ''
            if ($noteText) { $noteSuffix = "（$noteText）" }
            Write-Host ("  {0}：{1} → {2}{3}" -f $row.Field, $row.Current, $row.Target, $noteSuffix)
        }
        # 三类"未写入"计数：与上面的写入谓词同口径、彼此互斥（一行只落一类，不会漏提示也不会重复计数）
        #   待确认：未传 -AllowNeedsConfirm 的 needs-confirm 行（含 target 为空的）
        #   无目标：target 为空且不属于上一条
        #   mode=confirm：非待确认行、target 非空、未传 -IncludeConfirm（needs-confirm 已放行时会被写入，故不计）
        $skipConfirmCount = @($plan | Where-Object {
            $_.Action -eq 'change' `
                -and [string]$_.Status -ne 'needs-confirm' `
                -and -not [string]::IsNullOrWhiteSpace([string]$_.Target) `
                -and $_.Mode -eq 'confirm' `
                -and -not $IncludeConfirm
        }).Count
        if ($skipConfirmCount -gt 0) {
            Write-Host ("（另有 {0} 项 mode=confirm 未启用 -IncludeConfirm，不写入）" -f $skipConfirmCount)
        }
        $needsConfirmCount = @($plan | Where-Object {
            $_.Action -eq 'change' -and [string]$_.Status -eq 'needs-confirm' -and -not $AllowNeedsConfirm
        }).Count
        if ($needsConfirmCount -gt 0) {
            Write-Host ("（另有 {0} 项品牌映射待确认（needs-confirm），无论 -IncludeConfirm 均不写入）" -f $needsConfirmCount)
        }
        $noTargetCount = @($plan | Where-Object {
            $_.Action -eq 'change' `
                -and [string]::IsNullOrWhiteSpace([string]$_.Target) `
                -and ([string]$_.Status -ne 'needs-confirm' -or $AllowNeedsConfirm)
        }).Count
        if ($noTargetCount -gt 0) {
            Write-Host ("（另有 {0} 项未配置目标值（target 为空），无论 -IncludeConfirm 均不写入）" -f $noTargetCount)
        }
        if (-not (Read-YesNo -Prompt '确认执行上述修改？(Y/N)')) {
            Write-Host '已取消'
            exit 0
        }
    }

    # 6. 逐项写 BIOS：统一经品牌钩子 InvokeBiosWrite（无钩子品牌走默认逐项 PATCH）；
    #    单项失败记录失败原因并继续其余项，不中止。
    $hookCtx = [pscustomobject]@{
        Brand        = $effectiveBrand
        Resources    = $script:RfRes
        Capabilities = $script:RfRes.Capabilities
        Base         = $script:Base
        User         = $script:BaseUser
        Pass         = $script:BasePass
        Get          = { param($p) Get-Rf -Path $p }
        GetNoMemo    = { param($p) Get-Rf -Path $p -NoMemo }
        Patch        = { param($p, $j) Patch-Rf -Path $p -Json $j }
        Post         = { param($p, $j) Post-Rf -Path $p -Json $j }
        PatchRaw     = { param($p, $j) Invoke-CurlRaw -Method 'PATCH' -Path $p -Json $j }
        Sleep        = { param($s) Start-Sleep -Seconds $s }
    }
    # 默认实现：单行 PATCH；非 H3C 追加 If-Match 条件写与回读校验（H3C 请求序列/输出保持不变）
    $defaultBiosWrite = {
        param($Ctx, [hashtable]$Body)
        # 类型转换容错：DataType 缺失/为空/非数值 → 原样下发
        $isInteger = ([string]$Body.DataType) -ieq 'Integer'
        $attrs = @{}
        foreach ($k in @($Body.Attributes.Keys)) {
            if ($null -eq $k) { continue }
            $v = $Body.Attributes[$k]
            if ($isInteger -and -not [string]::IsNullOrWhiteSpace([string]$v)) {
                $num = [long]0
                if ([long]::TryParse(([string]$v).Trim(), [ref]$num)) { $attrs[$k] = $num } else { $attrs[$k] = $v }
            } else {
                $attrs[$k] = $v
            }
        }
        $json = @{ Attributes = $attrs } | ConvertTo-Json -Compress -Depth 5
        # 条件写：需 If-Match 的实现先取 ETag；412（ETag 过期）时重读并重试一次
        $headers = @()
        if ($Body.UseIfMatch) {
            $etag = ''
            try { $etag = [string](Get-RfEtag -Path $Body.Path) } catch { $etag = '' }
            if (-not [string]::IsNullOrWhiteSpace($etag)) { $headers = @('If-Match: ' + $etag) }
        }
        $writeError = $null
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            try {
                if ($headers.Count -gt 0) { $null = Patch-Rf -Path $Body.Path -Json $json -Headers $headers }
                else { $null = Patch-Rf -Path $Body.Path -Json $json }
                $writeError = $null
                break
            } catch {
                $writeError = $_.Exception.Message
                if ($attempt -lt 2 -and $Body.UseIfMatch -and $writeError -match 'HTTP 412') {
                    # 先清空旧头：重取 ETag 失败/为空时不沿用已过期的 If-Match
                    $headers = @()
                    $etag = ''
                    try { $etag = [string](Get-RfEtag -Path $Body.Path) } catch { $etag = '' }
                    if (-not [string]::IsNullOrWhiteSpace($etag)) { $headers = @('If-Match: ' + $etag) }
                    continue
                }
                break
            }
        }
        if ($null -ne $writeError) {
            return [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = $writeError }
        }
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
    $results = @()
    foreach ($row in @($plan)) {
        if ($row.Action -ne 'change') {
            # skip-satisfied / skip-unsupported / skip-invalid
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '跳过'; 说明 = $row.Note
            }
            continue
        }
        if ([string]$row.Status -eq 'needs-confirm' -and -not $AllowNeedsConfirm) {
            # 品牌映射待确认：默认跳过（即便 -IncludeConfirm），不盲发 PATCH；显式 -AllowNeedsConfirm 才写入
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '跳过'; 说明 = '品牌映射待确认（needs-confirm），即使 -IncludeConfirm 也不写入'
            }
            Write-Host ("[BIOS] {0}：品牌映射待确认，跳过不写入" -f $row.Field)
            continue
        }
        if ([string]::IsNullOrWhiteSpace([string]$row.Target)) {
            # 目标表未点名/未给 target（目录合并出的空目标行）：无目标值，即便 -IncludeConfirm 也不写入
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '跳过'; 说明 = '未配置目标值（target 为空），即使 -IncludeConfirm 也不写入'
            }
            continue
        }
        # needs-confirm 行已由 -AllowNeedsConfirm 单独放行，不再受 mode=confirm / -IncludeConfirm 约束
        if ($row.Mode -eq 'confirm' -and -not $IncludeConfirm -and -not ($AllowNeedsConfirm -and [string]$row.Status -eq 'needs-confirm')) {
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '跳过'; 说明 = 'mode=confirm 项，未启用 -IncludeConfirm，不写入'
            }
            continue
        }
        if ($null -ne $row.Current -and $row.Current -ieq $row.Target) {
            # Target 已解析为 fallback 且与当前值相同 → 无操作，但仍计入结果
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '已满足'; 说明 = '目标值已解析为当前值（如 fallback），无需提交'
            }
            continue
        }
        $attrs = @{}
        $attrs[$row.Field] = $row.Target
        # 目录 type（仅非 H3C 有值）+ 条件写开关：H3C 不带这些键的语义（DataType 为空、UseIfMatch=false）
        $rowType = ''
        $rowTypeKey = ([string]$row.Field).ToLowerInvariant()
        if ($biosTypes.ContainsKey($rowTypeKey)) { $rowType = $biosTypes[$rowTypeKey] }
        $hookResult = Invoke-RfBrandHook -Name 'InvokeBiosWrite' -Arguments @{
            Brand = $effectiveBrand
            Ctx   = $hookCtx
            Body  = @{ Path = $script:RfRes.BiosSettings; Attributes = $attrs; ReadBack = (-not $isH3C); DataType = $rowType; UseIfMatch = (-not $isH3C) }
        } -Default $defaultBiosWrite
        $writeOk = ($null -ne $hookResult -and $hookResult.Success -eq $true)
        if ($writeOk) {
            foreach ($w in @($hookResult.Warnings)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$w)) { Write-Host ("[BIOS] {0}" -f [string]$w) }
            }
            # 放行写入的 needs-confirm 行：说明改为已放行（不能沿用共享层“不写入”表述）
            $successNote = [string]$row.Note
            if ($AllowNeedsConfirm -and [string]$row.Status -eq 'needs-confirm') {
                $successNote = '已按 -AllowNeedsConfirm 放行写入'
            }
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '成功'; 说明 = $successNote
            }
            Write-Host ("[BIOS] {0}：{1} → {2} 成功" -f $row.Field, $row.Current, $row.Target)
        } else {
            $errText = '未知错误'
            if ($null -ne $hookResult -and -not [string]::IsNullOrWhiteSpace([string]$hookResult.Error)) { $errText = [string]$hookResult.Error }
            $results += [pscustomobject]@{
                类型 = 'BIOS'; 字段 = $row.Field; 当前值 = $row.Current; 目标值 = $row.Target
                结果 = '失败'; 说明 = $errText
            }
            Write-Host ("[BIOS] {0}：{1} → {2} 失败：{3}" -f $row.Field, $row.Current, $row.Target, $errText)
        }
    }

    # 7. 账号管理：能力门控（profile capabilities.accountsWrite）。
    #    非 H3C 账号适配属 Task 10；未声明能力时整段跳过：不询问密码、不写账号/密码策略，
    #    避免“Check 隐藏账号段、Apply 却照写”的安全缺口。
    $accountsWriteCapable = $false
    if ($null -ne $script:RfRes -and $null -ne $script:RfRes.Capabilities) {
        $acctCap = Get-JsonPropertyValue -Object $script:RfRes.Capabilities -Name 'accountsWrite'
        if ($null -ne $acctCap) { $accountsWriteCapable = [bool]$acctCap }
    }
    if (-not $accountsWriteCapable) {
        $acctSkipNote = '当前品牌未声明账号写能力（accountsWrite=false），已跳过账号设置'
        $results += [pscustomobject]@{
            类型 = '账号'; 字段 = '账号设置'; 当前值 = ''; 目标值 = ''
            结果 = '跳过'; 说明 = $acctSkipNote
        }
        Write-Host ("[账号] {0}" -f $acctSkipNote)
    } else {
    #    先关密码复杂度校验，再逐账号建号/重置密码（密码运行期输入；
    #    优先从本地 passwords.json 读取，缺省才交互输入）
    if (-not $AdminPassword) { $AdminPassword = Get-LocalPassword -Username 'admin' -PasswordFile $PasswordFile }
    if (-not $AdminPassword) { $AdminPassword = Read-PasswordTwice -Prompt 'admin 密码' }
    if (-not $TaobaoPassword) { $TaobaoPassword = Get-LocalPassword -Username 'taobao' -PasswordFile $PasswordFile }
    if (-not $TaobaoPassword) { $TaobaoPassword = Read-PasswordTwice -Prompt 'taobao 密码' }

    $pwMin = Get-PasswordMinLength
    $complexityOk = Disable-PasswordComplexity
    $complexityDetail = if ($script:LastComplexityError) { '；API 返回：' + $script:LastComplexityError } else { '' }
    if ($complexityDetail.Length -gt 400) { $complexityDetail = $complexityDetail.Substring(0, 400) + '…' }
    if ($complexityOk) {
        $results += [pscustomobject]@{
            类型 = '账号'; 字段 = '密码复杂度校验'; 当前值 = ''; 目标值 = '关闭'
            结果 = '成功'; 说明 = '已通过 API 关闭'
        }
        Write-Host '[账号] 密码复杂度校验已关闭'
    } elseif (-not [string]::IsNullOrWhiteSpace($script:LastComplexityManualSteps)) {
        # 品牌化手动步骤（iDRAC/iLO 等）优先；不把它拼成“API 返回”
        $manualNote = $script:LastComplexityManualSteps
        $results += [pscustomobject]@{
            类型 = '账号'; 字段 = '密码复杂度校验'; 当前值 = ''; 目标值 = '关闭'
            结果 = '跳过'; 说明 = $manualNote
        }
        Write-Host ('[账号] 警告：' + $manualNote)
    } else {
        $results += [pscustomobject]@{
            类型 = '账号'; 字段 = '密码复杂度校验'; 当前值 = ''; 目标值 = '关闭'
            结果 = '跳过'; 说明 = '无法通过 API 关闭，请先在 HDM Web 手动关闭（HDM Web → 设置/安全 → 密码策略 → 复杂度校验），否则简单密码可能被拒' + $complexityDetail
        }
        Write-Host ('[账号] 警告：无法通过 API 关闭密码复杂度校验，请先在 HDM Web 手动关闭（HDM Web → 设置/安全 → 密码策略 → 复杂度校验）' + $complexityDetail)
    }
    # 7a. 逐账号建号/重置密码。改前按 HDM 密码策略最小长度预校验（过短直接记录失败，不发请求）；
    #     Basic 模式下 admin 改密成功 → 立即用新密码重连（后续账号与步骤 8/9 用新会话，避免旧凭据 401）；
    #     改密失败 → 不重连、保持原会话，运行不中断（CSV 照写、重启照发）。
    foreach ($acc in @($manifest.accounts)) {
        $uname = [string]$acc.username
        if ($uname -eq 'admin') { $pw = $AdminPassword }
        elseif ($uname -eq 'taobao') { $pw = $TaobaoPassword }
        else { throw "清单账号 '$uname' 无对应密码参数（仅支持 admin/taobao）" }
        if ($pw.Length -lt $pwMin) {
            $results += [pscustomobject]@{
                类型 = '账号'; 字段 = $uname; 当前值 = ''; 目标值 = $pw
                结果 = '失败'; 说明 = "密码长度不足（$($pw.Length) 位 < 策略要求至少 $pwMin 位），未提交；请使用更长的密码"
            }
            Write-Host ("[账号] {0} 失败：密码长度不足（{1} 位 < 至少 {2} 位），未提交" -f $uname, $pw.Length, $pwMin)
            continue
        }
        try {
            $action = Ensure-Account -Username $uname -Password $pw
            if ($action -eq 'manual') {
                $manualNote = $script:LastAccountManualSteps
                if ([string]::IsNullOrWhiteSpace($manualNote)) { $manualNote = ("请通过 BMC Web 手动创建用户 {0}" -f $uname) }
                $results += [pscustomobject]@{
                    类型 = '账号'; 字段 = $uname; 当前值 = ''; 目标值 = $pw
                    结果 = '跳过'; 说明 = $manualNote
                }
                Write-Host ("[账号] {0}：已跳过创建；{1}" -f $uname, $manualNote)
                continue
            }
            $results += [pscustomobject]@{
                类型 = '账号'; 字段 = $uname; 当前值 = ''; 目标值 = $pw
                结果 = '成功'; 说明 = $action
            }
            Write-Host ("[账号] {0}：{1} 成功" -f $uname, $action)
            if ($uname -eq 'admin' -and $script:AuthMode -eq 'Basic') {
                try {
                    Connect-HDM -Base $script:Base -User $script:BaseUser -Pass $AdminPassword
                    Write-Host ("[账号] admin 密码已重置，已用新密码重新连接（认证方式：{0}）" -f $script:AuthMode)
                } catch {
                    Write-Host ("[账号] 警告：admin 改密后重连失败（{0}）；后续步骤可能 401，请留意" -f $_.Exception.Message)
                }
            }
        } catch {
            $results += [pscustomobject]@{
                类型 = '账号'; 字段 = $uname; 当前值 = ''; 目标值 = $pw
                结果 = '失败'; 说明 = $_.Exception.Message
            }
            Write-Host ("[账号] {0} 失败：{1}" -f $uname, $_.Exception.Message)
        }
    }
    }

    # 7c. NetworkProtocol 协议开关（ikvm / ipmi_lan_access）：确保 IPMI / KVMIP ProtocolEnabled=true
    #     NetworkProtocol 路径由统一资源解析的 ManagerId 拼出（H3C 解析为 Managers/1）
    $mgrId = [string]$script:RfRes.ManagerId
    if ([string]::IsNullOrWhiteSpace($mgrId)) { $mgrId = '1' }
    $npPath = '/redfish/v1/Managers/' + $mgrId + '/NetworkProtocol'
    # 仅 H3C：NetworkProtocol 为 H3C 专属协议开关，非 H3C 不检查、不 PATCH
    if ($isH3C) {
        foreach ($np in @($manifest.network_protocol)) {
            $proto = [string]$np.protocol
            if ([string]::IsNullOrWhiteSpace($proto)) { continue }
            try {
                $npDoc = Get-Rf $npPath
                $cur = $null
                if ($npDoc -and $npDoc.$proto -and $null -ne $npDoc.$proto.ProtocolEnabled) { $cur = [bool]$npDoc.$proto.ProtocolEnabled }
                if ($cur -eq $true) {
                    $results += [pscustomobject]@{ 类型 = '协议'; 字段 = $proto; 当前值 = 'Enabled'; 目标值 = 'Enabled'; 结果 = '已满足'; 说明 = '无需改动' }
                } else {
                    $patch = @{}; $patch[$proto] = @{ ProtocolEnabled = $true }
                    $null = Patch-Rf -Path $npPath -Json ($patch | ConvertTo-Json -Compress)
                    $results += [pscustomobject]@{ 类型 = '协议'; 字段 = $proto; 当前值 = "$cur"; 目标值 = 'Enabled'; 结果 = '成功'; 说明 = '已启用' }
                    Write-Host ("[协议] {0}：已启用" -f $proto)
                }
            } catch {
                $results += [pscustomobject]@{ 类型 = '协议'; 字段 = $proto; 当前值 = ''; 目标值 = 'Enabled'; 结果 = '失败'; 说明 = $_.Exception.Message }
                Write-Host ("[协议] {0} 失败：{1}" -f $proto, $_.Exception.Message)
            }
        }
    }

    # 8. 重启前打印"待生效值汇总"（读取失败不中止：打印警告，继续执行重启与写 CSV，
    #    避免"已改未重启、无审计 CSV"的半应用状态）
    $settingsAfter = $null
    try {
        $settingsAfter = (Get-Rf $script:RfRes.BiosSettings).Attributes
    } catch {
        Write-Host ("[警告] 读取待生效值失败：{0}（继续执行重启与写 CSV）" -f $_.Exception.Message)
    }
    Write-Host ''
    Write-Host '=== 待生效值汇总（重启后生效）==='
    foreach ($row in $writeRows) {
        $pending = ''
        if ($null -ne $settingsAfter -and $settingsAfter.PSObject.Properties.Name -contains $row.Field) {
            $pending = $settingsAfter.$($row.Field)
        } else {
            $pending = '（无法读取）'
        }
        Write-Host ("  {0}：当前 {1} → 待生效 {2}（目标 {3}）" -f $row.Field, $row.Current, $pending, $row.Target)
    }

    # 9. 默认重启（ForceRestart）；-NoReboot 跳过并提示后续核对步骤；
    #    零 BIOS 变更（重复执行/只改账号）→ 跳过重启（账号改动立即生效无需重启）
    if ($writeRows.Count -eq 0) {
        $results += [pscustomobject]@{
            类型 = '重启'; 字段 = 'ComputerSystem.Reset'; 当前值 = ''; 目标值 = 'ForceRestart'
            结果 = '跳过'; 说明 = '本次无 BIOS 变更，跳过重启；账号改动立即生效无需重启'
        }
        Write-Host '[重启] 本次无 BIOS 变更，跳过重启；账号改动立即生效无需重启'
    } elseif ($NoReboot) {
        $results += [pscustomobject]@{
            类型 = '重启'; 字段 = 'ComputerSystem.Reset'; 当前值 = ''; 目标值 = 'ForceRestart'
            结果 = '跳过'; 说明 = '-NoReboot 已指定，跳过重启；请重启后用 H3C-CheckAll.ps1 核对"待生效值→生效值"，确认生效后再单独执行 H3C-SetBmcDhcp.ps1'
        }
        Write-Host '[重启] 已跳过（-NoReboot）。请重启后用 H3C-CheckAll.ps1 核对"待生效值→生效值"；确认生效后再单独执行 H3C-SetBmcDhcp.ps1'
    } else {
        try {
            $null = Post-Rf -Path $script:RfRes.ResetAction -Json '{"ResetType":"ForceRestart"}'
            $results += [pscustomobject]@{
                类型 = '重启'; 字段 = 'ComputerSystem.Reset'; 当前值 = ''; 目标值 = 'ForceRestart'
                结果 = '成功'; 说明 = 'ForceRestart 指令已发出'
            }
            Write-Host '[重启] ForceRestart 指令已发出。重启完成后请用原静态地址核对；确认生效后再单独执行 H3C-SetBmcDhcp.ps1'
        } catch {
            $results += [pscustomobject]@{
                类型 = '重启'; 字段 = 'ComputerSystem.Reset'; 当前值 = ''; 目标值 = 'ForceRestart'
                结果 = '失败'; 说明 = $_.Exception.Message
            }
            Write-Host ("[重启] 失败：{0}" -f $_.Exception.Message)
        }
    }

    # 10. 写 CSV（默认 outputs/H3C-apply-<时间戳>.csv，多台多次不覆盖；同名则追加序号）
    if (-not $OutCsv) {
        $outDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'outputs'
        if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
        $baseName = 'H3C-apply-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        $OutCsv = Join-Path $outDir ($baseName + '.csv')
        $i = 1
        while (Test-Path -LiteralPath $OutCsv) {
            $OutCsv = Join-Path $outDir ($baseName + '-' + $i + '.csv')
            $i++
        }
    }
    # 账号密码落盘提醒行：CSV 含 admin/taobao 明文密码，提醒妥善保管
    $results += [pscustomobject]@{
        类型 = '安全提醒'; 字段 = '密码明文'; 当前值 = ''; 目标值 = ''
        结果 = '注意'; 说明 = '本 CSV 的"目标值"列含 admin/taobao 明文密码，请妥善保管/加密存储，避免外泄'
    }
    # 服务器SN 列：每行标注所属服务器，37 台合并/筛选时一目了然
    $results | ForEach-Object {
        if (-not $_.PSObject.Properties.Name.Contains('服务器SN')) {
            $_ | Add-Member -MemberType NoteProperty -Name '服务器SN' -Value $serverSn -Force
        }
    }
    $results | Export-Csv -LiteralPath $OutCsv -NoTypeInformation -Encoding UTF8
    Write-Host "结果已写入 CSV：$OutCsv"
    Write-Host '注意：CSV 含 admin/taobao 明文密码（用于核对），请妥善保管。' -ForegroundColor Yellow

    # 11. 汇总
    $okCount = @($results | Where-Object { $_.结果 -eq '成功' }).Count
    $failCount = @($results | Where-Object { $_.结果 -eq '失败' }).Count
    Write-Host ("完成：成功 {0} 项，失败 {1} 项，其余跳过/已满足。详见 CSV。" -f $okCount, $failCount)
    if ($failCount -gt 0) { Write-Host '存在失败项，请查看 CSV 的"说明"列并排查。' }
} catch {
    Write-Host "错误：$($_.Exception.Message)"
    exit 1
}


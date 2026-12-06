# scripts/H3C-Step-Rev.ps1
# H3C UniServer R4930 G5 内存交错误配还原脚本（Die → Socket）
#
# 用途：
#   把误配为 Die 的内存交错三件套还原为 Socket 模式原值：
#     Memoryinterleaving     : Die      → Socket
#     Channelinterleavinghash: Disabled → Auto
#     Memoryinterleavingsize : 2 KB     → Auto
#   （Socket 模式不设置 Channelinterleavinghash / Memoryinterleavingsize，保持默认 Auto）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Step-Rev.ps1 `
#       -Base http://<hdm-ip> -User admin [-Confirm] [-NoReboot] [-OutCsv <path>] [-PasswordFile <path>]
#
# 行为：
#   - 还原值经允许值校验（注册表优先、参考表兜底），不在允许值内不发请求、记录失败行；
#   - -Confirm：先列"当前值→目标值"清单再确认（N 则取消，零 PATCH）；
#   - 默认改完 ForceRestart 重启；-NoReboot 跳过并提示后续核对；
#   - 逐项单独 PATCH，单项失败记录失败行继续其余项；
#   - 写结果 CSV（默认 outputs/H3C-rev-<时间戳>.csv，含服务器SN列）；
#   - 密码优先从本地 passwords.json 读取（-PasswordFile 可换路径），缺省才交互输入。
#
# 注意：本脚本只还原内存交错三件套；若该台机器还有其他字段需还原，请用 H3C-Step.ps1 逐项处理。

[CmdletBinding()]
param(
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [switch]$Confirm,
    [switch]$NoReboot,
    [string]$OutCsv
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# 注意：lib 顶层 $script:Base 与脚本 param $Base 同名同作用域（dot-source 后会被重置为 $null），先保存后恢复
$paramBase = $Base
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"
$Base = $paramBase

# 还原目标（Die → Socket 模式原值）
$script:revTargets = @(
    @{ Field = 'Memoryinterleaving';     Target = 'Socket' },
    @{ Field = 'Channelinterleavinghash'; Target = 'Auto' },
    @{ Field = 'Memoryinterleavingsize';  Target = 'Auto' }
)

# SecureString → 明文（内存中即时使用，不落盘）
function Get-PlainText {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# 安全取值：字段不存在 → $null
function Get-Attr {
    param($Obj, [string]$Name)
    if ($null -ne $Obj -and $Obj.PSObject.Properties.Name -contains $Name) { return $Obj.$Name }
    return $null
}

try {
    # 1. 参数补全 + 连接 HDM（Basic → Session）
    if (-not $Base) { $Base = Read-Host -Prompt 'HDM 地址（如 http://192.168.1.2）' }
    if (-not $User) { $User = Read-Host -Prompt 'HDM 用户名' }
    if (-not $Pass) { $Pass = Get-LocalPassword -Username 'admin' -PasswordFile $PasswordFile }
    if (-not $Pass) { $Pass = Get-PlainText (Read-Host -AsSecureString -Prompt 'HDM 密码') }
    Connect-HDM -Base $Base -User $User -Pass $Pass
    Write-Host "已连接 $script:Base（认证方式：$script:AuthMode）"

    # 2. 读当前值 / 待生效值 + 预热注册表（复用 Bios 文档避免重复读大文档）
    $biosDoc = Get-Rf '/redfish/v1/Systems/1/Bios'
    $current = $biosDoc.Attributes
    if ($null -eq $current) { throw '读取 BIOS 当前值失败（Attributes 缺失）' }
    $settings = $null
    try { $settings = (Get-Rf '/redfish/v1/Systems/1/Bios/Settings').Attributes } catch { $settings = $null }
    $null = Get-BiosRegistry -BiosDoc $biosDoc

    # 2b. 服务器标识（写 CSV"服务器SN"列）：优先 ComputerSystem.SerialNumber，回退 Chassis/1
    $serverSn = ''
    try {
        $sys = Get-Rf '/redfish/v1/Systems/1'
        if ($sys -and $sys.SerialNumber) { $serverSn = [string]$sys.SerialNumber }
    } catch { }
    if (-not $serverSn) {
        try {
            $ch = Get-Rf '/redfish/v1/Chassis/1'
            if ($ch -and $ch.SerialNumber) { $serverSn = [string]$ch.SerialNumber }
        } catch { }
    }
    if (-not $serverSn) { $serverSn = '未知' }
    Write-Host "服务器 SN：$serverSn"

    # 3. 逐项判定：当前值 / 待生效值 vs 还原目标
    $results = @()
    $writeRows = @()
    foreach ($t in $script:revTargets) {
        $field = [string]$t.Field
        $target = [string]$t.Target
        $curVal = Get-Attr $current $field
        $penVal = Get-Attr $settings $field

        # 允许值校验（注册表优先、参考表兜底）
        $allowed = @(Get-AllowedValues -Name $field)
        if ($allowed.Count -eq 0) { $allowed = @(Get-ReferenceAllowed -Name $field) }
        $legal = ($allowed.Count -eq 0) -or (@($allowed) -contains $target)

        $curShow = if ($null -eq $curVal) { '（未知）' } else { $curVal }
        $penShow = if ($null -eq $penVal) { '' } else { $penVal }
        $note = ''
        $action = $null

        if (-not $legal) {
            $action = 'skip-invalid'
            $note = "目标值 $target 不在允许值内（" + (@($allowed) -join ' | ') + "），跳过"
        } elseif ($null -ne $curVal -and ([string]$curVal) -ieq $target) {
            $action = 'skip-satisfied'
            $note = "当前值已还原（$curShow = $target）"
        } elseif ($null -ne $penVal -and ([string]$penVal) -ieq $target) {
            $action = 'skip-pending'
            $note = "待生效值已还原（$penShow = $target），等待重启生效"
        } else {
            $action = 'change'
        }

        $results += [pscustomobject]@{
            类型 = 'BIOS'; 字段 = $field; 当前值 = $curShow; 待生效值 = $penShow; 目标值 = $target
            结果 = $action; 说明 = $note
        }
        if ($action -eq 'change') {
            $writeRows += [pscustomobject]@{ Field = $field; Current = $curShow; Target = $target; Note = $note }
        }
    }

    # 4. 展示还原清单
    Write-Host ''
    Write-Host '=== Die → Socket 还原清单 ==='
    foreach ($row in $results) {
        switch ($row.结果) {
            'change'         { Write-Host ("  {0}：当前 {1} → 目标 {2}" -f $row.字段, $row.当前值, $row.目标值) }
            'skip-satisfied' { Write-Host ("  {0}：已还原（当前 {1} = 目标 {2}）" -f $row.字段, $row.当前值, $row.目标值) }
            'skip-pending'   { Write-Host ("  {0}：待生效值已还原（{1} = 目标 {2}），等待重启生效" -f $row.字段, $row.待生效值, $row.目标值) }
            'skip-invalid'   { Write-Host ("  {0}：目标值不合法已跳过（{1}）" -f $row.字段, $row.说明) }
        }
    }

    if ($writeRows.Count -eq 0) {
        Write-Host ''
        Write-Host '无需还原（已全部还原或待生效值已还原）。'
        if ($results | Where-Object { $_.结果 -eq 'skip-pending' }) {
            Write-Host '待生效值已为目标值，重启后生效。如尚未重启，请重启服务器。'
        }
        exit 0
    }

    if ($Confirm -and -not (Read-YesNo -Prompt '确认执行上述还原？(Y/N)')) {
        Write-Host '已取消'
        exit 0
    }

    # 5. 逐项 PATCH（单项失败记录失败行，继续其余项）
    foreach ($row in $writeRows) {
        $attrs = @{}
        $attrs[$row.Field] = $row.Target
        $body = @{ Attributes = $attrs } | ConvertTo-Json -Compress -Depth 5
        try {
            $null = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json $body
            Write-Host ("[还原] {0}：{1} → {2} 已提交（重启后生效）" -f $row.Field, $row.Current, $row.Target)
            ($results | Where-Object { $_.字段 -eq $row.Field }) | ForEach-Object {
                $_.结果 = '成功'; $_.说明 = '已提交，重启后生效'
            }
        } catch {
            Write-Host ("[还原] {0}：{1} → {2} 失败：{3}（继续其余项）" -f $row.Field, $row.Current, $row.Target, $_.Exception.Message)
            ($results | Where-Object { $_.字段 -eq $row.Field }) | ForEach-Object {
                $_.结果 = '失败'; $_.说明 = $_.Exception.Message
            }
        }
    }

    # 6. 重启（默认）；-NoReboot 跳过
    if ($NoReboot) {
        Write-Host '[还原] 已跳过重启（-NoReboot）。请重启后核对：Memoryinterleaving=Socket、Channelinterleavinghash=Auto、Memoryinterleavingsize=Auto'
    } else {
        try {
            $null = Post-Rf -Path '/redfish/v1/Systems/1/Actions/ComputerSystem.Reset' -Json '{"ResetType":"ForceRestart"}'
            Write-Host '[还原] ForceRestart 指令已发出。重启完成后请核对三项是否还原。'
        } catch {
            Write-Host ("[还原] 重启失败：{0}" -f $_.Exception.Message)
        }
    }

    # 7. 写 CSV（默认 outputs/H3C-rev-<时间戳>.csv）
    if (-not $OutCsv) {
        $outDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'outputs'
        if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
        $baseName = 'H3C-rev-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        $OutCsv = Join-Path $outDir ($baseName + '.csv')
        $i = 1
        while (Test-Path -LiteralPath $OutCsv) {
            $OutCsv = Join-Path $outDir ($baseName + '-' + $i + '.csv')
            $i++
        }
    }
    $results | ForEach-Object {
        if (-not $_.PSObject.Properties.Name.Contains('服务器SN')) {
            $_ | Add-Member -MemberType NoteProperty -Name '服务器SN' -Value $serverSn -Force
        }
    }
    $results | Export-Csv -LiteralPath $OutCsv -NoTypeInformation -Encoding UTF8
    Write-Host "结果已写入 CSV：$OutCsv"
    Write-Host '核对命令：powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-CheckAll.ps1 -Base <地址> -User admin -MemoryInterleave Socket'
} catch {
    Write-Host "错误：$($_.Exception.Message)"
    exit 1
}

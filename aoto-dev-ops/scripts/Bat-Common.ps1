# scripts/Bat-Common.ps1
# 公共库：路径解析、版本、日志、JSON 读写、vendor 加载与帮助输出。
# 入口脚本与测试均可 dot-source 本文件。

$script:BatScriptsDir = $PSScriptRoot
$script:BatRoot = Split-Path -Parent $PSScriptRoot

function Resolve-BatRoot {
    if (-not [string]::IsNullOrWhiteSpace($script:BatRoot)) { return $script:BatRoot }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { return (Split-Path -Parent $PSScriptRoot) }
    return (Get-Location).Path
}

function Get-BatVersion {
    $file = Join-Path (Resolve-BatRoot) 'VERSION'
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "缺少 VERSION 文件：$file"
    }
    $lines = @(Get-Content -LiteralPath $file -Encoding UTF8)
    if ($lines.Count -eq 0) { throw 'VERSION 文件为空' }
    return ([string]$lines[0]).Trim()
}

function Write-BatLog {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [string]$Level = 'INFO',
        [string]$HostIp = '',
        [string]$LogFile = ''
    )
    $lvl = $Level.ToUpperInvariant()
    # 兜底脱敏：即使调用方忘记处理，也不让 cifs/smb URI 中的口令写入控制台或日志文件。
    if (-not [string]::IsNullOrEmpty($Message)) {
        $Message = [regex]::Replace($Message, '(?i)((?:cifs|smb)://[^:/@]+:)[^@/\s]+@', '$1***@')
    }
    $ipPart = if ([string]::IsNullOrWhiteSpace($HostIp)) { '' } else { " [$HostIp]" }
    $text = "[$lvl]$ipPart $Message"
    if ($lvl -eq 'WARN' -or $lvl -eq 'WARNING' -or $lvl -eq 'ERROR') {
        [Console]::Error.WriteLine($text)
    } else {
        Write-Host $text
    }
    if (-not [string]::IsNullOrWhiteSpace($LogFile)) {
        $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $dir = Split-Path -Parent $LogFile
        if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        Add-Content -LiteralPath $LogFile -Value ("{0} {1}" -f $ts, $text) -Encoding UTF8
    }
}

function Read-BatJson {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "缺少 JSON 文件：$Path" }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return ($raw | ConvertFrom-Json)
}

function Write-BatJson {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowNull()]$Object
    )
    $dir = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $tmp = "$Path.tmp"
    $json = $Object | ConvertTo-Json -Depth 12
    Set-Content -LiteralPath $tmp -Value $json -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Import-BatVendorLib {
    param([Parameter(Mandatory = $true)][string]$Root)
    $lib = Join-Path $Root 'vendor/H3C-Redfish-Lib.ps1'
    if (-not (Test-Path -LiteralPath $lib -PathType Leaf)) {
        throw '缺少 vendor/H3C-Redfish-Lib.ps1'
    }
    # 函数内 dot-source 只会把新函数定义到局部作用域，返回后即失效；这里显式导出到调用方 script 作用域。
    $before = @(Get-ChildItem function: | ForEach-Object { $_.Name })
    . $lib
    foreach ($fn in @(Get-ChildItem function:)) {
        if ($before -notcontains $fn.Name) {
            Set-Item -Path ('function:script:' + $fn.Name) -Value $fn.ScriptBlock
        }
    }
}

function Import-BatCommon {
    param([Parameter(Mandatory = $true)][string]$Root)
    $dir = Join-Path $Root 'scripts'
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
    $self = Join-Path $dir 'Bat-Common.ps1'
    # 与 Import-BatVendorLib 一致：函数内 dot-source 后显式导出到调用方 script 作用域。
    $before = @(Get-ChildItem function: | ForEach-Object { $_.Name })
    Get-ChildItem -LiteralPath $dir -Filter 'Bat-*.ps1' -File | ForEach-Object {
        if ($_.FullName -ne $self) { . $_.FullName }
    }
    foreach ($fn in @(Get-ChildItem function:)) {
        if ($before -notcontains $fn.Name) {
            Set-Item -Path ('function:script:' + $fn.Name) -Value $fn.ScriptBlock
        }
    }
}

function Show-BatHelp {
    $version = Get-BatVersion
    Write-Output "Batch-OSDeploy $version"
    Write-Output ''
    Write-Output '用法: powershell -NoProfile -ExecutionPolicy Bypass -File Batch-OSDeploy.ps1 -Command <命令> [参数...]'
    Write-Output ''
    Write-Output '子命令:'
    Write-Output '  help         显示本帮助'
    Write-Output '  discover     发现 BMC 与主机'
    Write-Output '  prepare      生成安装计划与应答盘'
    Write-Output '  install      执行无人值守安装'
    Write-Output '  status       查询安装状态'
    Write-Output '  retry        重试失败主机'
    Write-Output '  cleanup      清理介质与临时共享'
    Write-Output '  bmc-account  BMC 账号批量管理'
}

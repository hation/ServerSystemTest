# scripts/Bat-Common.ps1
# 公共库：路径解析、版本、日志、JSON 读写、vendor 加载与帮助输出。
# 入口脚本与测试均可 dot-source 本文件。

$script:BatScriptsDir = $PSScriptRoot
$script:BatRoot = Split-Path -Parent $PSScriptRoot
# 全局日志静默开关：-Json 模式下把 INFO 也改走 stderr，避免污染 stdout 的 JSON。
$script:BatLogQuiet = $false

function Set-BatLogQuiet {
    param([bool]$Quiet = $true)
    $script:BatLogQuiet = $Quiet
}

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
    } elseif ($script:BatLogQuiet) {
        # -Json 模式下 stdout 只能有 JSON，所有日志统一走 stderr。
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
    Write-Output '  discover     发现 BMC 与主机（只输出候选，不生成计划）'
    Write-Output '  prepare      校验输入并生成安装计划（不生成应答盘、不创建共享）'
    Write-Output '  install      执行无人值守安装'
    Write-Output '  status       查询安装状态（读取计划与 journal.jsonl）'
    Write-Output '  retry        只重试失败主机（等价 install -OnlyFailed）'
    Write-Output '  cleanup      卸载虚拟介质并删除临时应答盘'
    Write-Output '  bmc-account  BMC 账号批量管理'
    Write-Output '  bios-apply   批量下发 BIOS 设置项（-Plan -User -ConfigPath [-OutputDir] [-Json]）'
    Write-Output '  fru-set      批量下发 FRU 字段（-Plan -User -FruSet "k=v,..." [-OutputDir] [-Json]）'
    Write-Output ''
    Write-Output '常用参数:'
    Write-Output '  discover    [-User <账号>] [-Pass <口令>] [-Brands h3c,sugon] [-Subnets <范围>] [-Ports 443,80] [-TimeoutSec <秒>] [-Json]'
    Write-Output '  prepare     -Os <kylin|windows> -Iso <ISO路径> -Hosts <hosts.csv> -OutputDir <目录>'
    Write-Output '              [-Profile <deploy.json>] [-CredentialsFile <credentials.json>] [-Template <模板ID|模板文件路径>] [-Json]'
    Write-Output '              模板：templates/<os>-<名称>.template；默认 kylin=kylin-v10sp3-desktop、windows=windows-server2022'
    Write-Output '  install     -Plan <plan-*.json> [-Concurrency 8] [-InstallTimeoutSec 3600]'
    Write-Output '              [-NfsHostExe <Aoto-DevOps-Gui.exe>] [-Yes] [-OnlyFailed] [-StopOnError] [-Json]'
    Write-Output '  status      -Plan <plan-*.json> [-Json]'
    Write-Output '  retry       -Plan <plan-*.json> [-Concurrency 8] [-NfsHostExe <Aoto-DevOps-Gui.exe>] [-Yes] [-StopOnError] [-Json]'
    Write-Output '              -NfsHostExe 为 XorcoreBMC NFS 宿主程序；未传时自动在脚本目录/scripts/当前目录查找 Aoto-DevOps-Gui.exe'
    Write-Output '  cleanup     -Plan <plan-*.json> [-Yes] [-Json]'
    Write-Output '  bmc-account -Plan <plan-*.json> -Action EnsureOps -User <账号> -NewPass <新口令>'
    Write-Output '              [-Role Administrator] [-Concurrency 1] [-StopOnError] [-Yes] [-Json]'
    Write-Output ''
    Write-Output '退出码: 0 成功；1 有主机失败；2 用法/参数/前置条件错误'
    Write-Output '测试开关（仅自动化测试，生产环境禁止使用）:'
    Write-Output '  -Mock          discover/prepare/cleanup/bmc-account 走离线模拟'
    Write-Output '  -Mock          在 install/retry 上等价 -MockRuntime（仅测试）'
    Write-Output '  -MockRuntime   仅 install/retry 支持，注入模拟完成结果、不触达 BMC'
}

# 解析 -Name value 形式的 CLI 参数（大小写不敏感）。
# 返回哈希表：键为规范参数名，开关类参数值为 $true，数值类参数值为 [int]。
# 未知参数、缺值、非法数值均抛出"未知参数/缺少参数"错误，由入口转换为退出码 2。
function ConvertFrom-BatCliArgs {
    param([AllowNull()]$Arguments)

    $stringNames = @('Os', 'Iso', 'Hosts', 'Profile', 'CredentialsFile', 'OutputDir', 'Plan', 'User', 'Pass', 'NewPass', 'Role', 'Action', 'Brands', 'Subnets', 'Ports', 'ConfigPath', 'FruSet', 'NfsHostExe', 'Template')
    $numberNames = @('Concurrency', 'InstallTimeoutSec', 'TimeoutSec')
    $switchNames = @('Yes', 'Json', 'Mock', 'MockRuntime', 'OnlyFailed', 'StopOnError')

    $known = @{}
    foreach ($name in @($stringNames + $numberNames + $switchNames)) {
        $known[$name.ToLowerInvariant()] = $name
    }

    $list = @()
    foreach ($item in @($Arguments)) {
        if ($null -eq $item) { continue }
        $list += [string]$item
    }

    $result = @{}
    $index = 0
    while ($index -lt $list.Count) {
        $token = $list[$index]
        if ([string]::IsNullOrWhiteSpace($token)) { $index++; continue }
        if (-not $token.StartsWith('-')) {
            throw ("未知参数：{0}" -f $token)
        }
        $body = $token.Substring(1)
        if ([string]::IsNullOrWhiteSpace($body) -or $body.Contains('=')) {
            throw ("未知参数：{0}" -f $token)
        }
        $key = $body.ToLowerInvariant()
        if (-not $known.ContainsKey($key)) {
            throw ("未知参数：{0}" -f $token)
        }
        $name = $known[$key]
        if ($switchNames -contains $name) {
            $result[$name] = $true
            $index++
            continue
        }
        if ($index + 1 -ge $list.Count) {
            throw ("缺少参数：{0} 需要值" -f $token)
        }
        $value = $list[$index + 1]
        if ($numberNames -contains $name) {
            $parsed = 0
            if (-not [int]::TryParse([string]$value, [ref]$parsed)) {
                throw ("参数 {0} 需要整数：{1}" -f $token, $value)
            }
            $result[$name] = $parsed
        } else {
            $result[$name] = [string]$value
        }
        $index += 2
    }
    return $result
}

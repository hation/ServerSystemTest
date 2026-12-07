# tools/mock/start-mock.ps1
# 一键启动独立 HDM Redfish Mock（后台进程）并执行自检 curl 断言。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 [-Port 19080]
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19081 -Stop
#
# 自检断言（对齐真机行为）：
#   GET  /redfish/v1/                                  200（根不鉴权）
#   GET  /redfish/v1/Systems/1/Bios                    200 且含 Memoryinterleaving
#   PATCH Bios/Settings 合法值（IOMMU=Enabled）        200
#   PATCH Bios/Settings 非法值（IOMMU=Bogus）          400 PropertyValueNotInList
#   POST Accounts 缺 Locked                           400 PropertyValueTypeError
#   PATCH Accounts/2 改密缺 RoleId                    400 PropertyMissing
#   PATCH eth1 切 DHCP 带地址字段                     400 IPMI.1.0.DHCPEnabled
# 全部通过输出“自检通过”，退出码 0，并保持 mock 运行（供用户 curl 调试）。
# -Stop 关闭已运行的 mock。

[CmdletBinding()]
param(
    [int]$Port = 19080,
    [switch]$Stop
)
$ErrorActionPreference = 'Stop'
$script:base = "http://127.0.0.1:$Port"
$script:pidFile = Join-Path $env:TEMP "h3c-hdm-mock-$Port.pid"
$script:failed = @()

function Invoke-MockCurl {
    param(
        [string]$Method,
        [string]$Path,
        [string]$Json = '',
        [string]$OutFile = ''
    )
    $url = $script:base + $Path
    $tmpIn = $null
    try {
        $args = @('-sk', '--noproxy', '*', '--connect-timeout', '2', '--max-time', '5', '-X', $Method, '-w', '%{http_code}')
        if ($OutFile) { $args += @('-o', $OutFile) } else { $args += @('-o', 'NUL') }
        if ($Json) {
            # PowerShell 5.1 原生参数传递会把 JSON 里的双引号剥掉（curl 收到 {a:b}），
            # 故 JSON 写临时文件用 --data-binary @file 传入（同 H3C-Redfish-Lib.ps1 的规避方式）
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, $Json, (New-Object System.Text.UTF8Encoding($false)))
            $args += @('-H', 'Content-Type: application/json', '--data-binary', "@$tmpIn")
        }
        $args += $url
        $code = (& curl.exe @args) 2>$null
        return ([string]($code -join '')).Trim()
    } finally {
        if ($tmpIn) { Remove-Item $tmpIn -Force -ErrorAction SilentlyContinue }
    }
}

function Test-MockCheck {
    param([string]$Name, [scriptblock]$Assert)
    $ok = $false
    try {
        $ok = & $Assert
    } catch {
        $ok = $false
        Write-Output "  （断言异常：$($_.Exception.Message)）"
    }
    if ($ok) {
        Write-Output "[PASS] $Name"
    } else {
        $script:failed += $Name
        Write-Output "[FAIL] $Name"
    }
}

# ---- -Stop：关闭已运行的 mock ----
if ($Stop) {
    if (Test-Path -LiteralPath $script:pidFile) {
        $procId = [int]([IO.File]::ReadAllText($script:pidFile).Trim())
        Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $script:pidFile -Force -ErrorAction SilentlyContinue
        Write-Output "Mock 已停止（port $Port，pid $procId）"
    } else {
        Write-Output "没有运行中的 mock（port $Port）"
    }
    exit 0
}

# ---- 启动：先清理同端口的旧实例 ----
if (Test-Path -LiteralPath $script:pidFile) {
    $oldPid = [int]([IO.File]::ReadAllText($script:pidFile).Trim())
    Stop-Process -Id $oldPid -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:pidFile -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
}

$serverScript = Join-Path $PSScriptRoot 'HDM-Mock-Server.ps1'
$stdOut = Join-Path $env:TEMP "h3c-hdm-mock-$Port-out.txt"
$stdErr = Join-Path $env:TEMP "h3c-hdm-mock-$Port-err.txt"
$logFile = Join-Path $env:TEMP "h3c-hdm-mock-$Port.log"
$argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $serverScript, '-Port', "$Port", '-LogFile', $logFile)
$p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $stdOut -RedirectStandardError $stdErr
[IO.File]::WriteAllText($script:pidFile, "$($p.Id)")

# 等待就绪（GET 根 200）
$deadline = (Get-Date).AddSeconds(15)
$ready = $false
while ((Get-Date) -lt $deadline) {
    if ($p.HasExited) { break }
    $code = (& curl.exe -sk --noproxy * --connect-timeout 2 --max-time 3 -o NUL -w '%{http_code}' "$script:base/redfish/v1/") 2>$null
    if (([string]($code -join '')).Trim() -eq '200') { $ready = $true; break }
    Start-Sleep -Milliseconds 300
}
if (-not $ready) {
    $diag = ''
    if (Test-Path $stdErr) { $diag += [IO.File]::ReadAllText($stdErr) }
    if (Test-Path $stdOut) { $diag += [IO.File]::ReadAllText($stdOut) }
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:pidFile -Force -ErrorAction SilentlyContinue
    Write-Output "MOCK 启动失败（port $Port）。诊断：$diag"
    exit 1
}
Write-Output "Mock 已启动（$script:base，PID $($p.Id)）"
Write-Output "自检中……"

# ---- 自检断言 ----
Test-MockCheck 'GET /redfish/v1/ 根 200' {
    (Invoke-MockCurl -Method 'GET' -Path '/redfish/v1/') -eq '200'
}

Test-MockCheck 'GET /redfish/v1/Systems/1/Bios 200 且含 Memoryinterleaving' {
    $tmp = [IO.Path]::GetTempFileName()
    $code = Invoke-MockCurl -Method 'GET' -Path '/redfish/v1/Systems/1/Bios' -OutFile $tmp
    $text = [IO.File]::ReadAllText($tmp)
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    ($code -eq '200') -and ($text -match 'Memoryinterleaving')
}

Test-MockCheck 'PATCH Bios/Settings 合法值 200' {
    (Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}') -eq '200'
}

Test-MockCheck 'PATCH Bios/Settings 非法值 400 PropertyValueNotInList' {
    $tmp = [IO.Path]::GetTempFileName()
    $code = Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Bogus"}}' -OutFile $tmp
    $text = [IO.File]::ReadAllText($tmp)
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    ($code -eq '400') -and ($text -match 'PropertyValueNotInList')
}

Test-MockCheck 'POST Accounts 缺 Locked 400 PropertyValueTypeError' {
    $tmp = [IO.Path]::GetTempFileName()
    $code = Invoke-MockCurl -Method 'POST' -Path '/redfish/v1/AccountService/Accounts' -Json '{"UserName":"tester","Password":"Passw0rd@_","RoleId":"Administrator","Enabled":true}' -OutFile $tmp
    $text = [IO.File]::ReadAllText($tmp)
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    ($code -eq '400') -and ($text -match 'PropertyValueTypeError')
}

Test-MockCheck 'PATCH Accounts/2 改密缺 RoleId 400 PropertyMissing' {
    $tmp = [IO.Path]::GetTempFileName()
    $code = Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/AccountService/Accounts/2' -Json '{"Password":"NewPass@_1"}' -OutFile $tmp
    $text = [IO.File]::ReadAllText($tmp)
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    ($code -eq '400') -and ($text -match 'PropertyMissing')
}

Test-MockCheck 'PATCH eth1 切 DHCP 带地址字段 400 IPMI.1.0.DHCPEnabled' {
    $tmp = [IO.Path]::GetTempFileName()
    $code = Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/Managers/1/EthernetInterfaces/eth1' -Json '{"IPv4Addresses":[{"AddressOrigin":"DHCP","Address":"192.168.1.2"}]}' -OutFile $tmp
    $text = [IO.File]::ReadAllText($tmp)
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    ($code -eq '400') -and ($text -match 'DHCPEnabled')
}

# ---- 结果 ----
Write-Output ''
if ($script:failed.Count -eq 0) {
    Write-Output "自检通过"
    Write-Output "Mock 保持运行：$script:base（日志：$logFile）"
    Write-Output "停止：powershell -NoProfile -ExecutionPolicy Bypass -File $PSScriptRoot\start-mock.ps1 -Port $Port -Stop"
    exit 0
} else {
    Write-Output "自检失败：$($script:failed -join '；')"
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:pidFile -Force -ErrorAction SilentlyContinue
    exit 1
}

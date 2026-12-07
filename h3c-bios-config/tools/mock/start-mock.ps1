# tools/mock/start-mock.ps1
# 一键启动独立 HDM Redfish Mock（后台进程）并执行自检 curl 断言。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 [-Port 19080] [-AuthMode Basic|Session401] [-StateFile <json>] [-BasicUser admin] [-BasicPass PASS]
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19081 -Stop
#
# -AuthMode：默认 Basic（受保护资源校验 Basic 凭据 admin:PASS，错误 → 401；根不鉴权）；
#            Session401（Basic 探测 401 → Session 登录拿 token → X-Auth-Token 访问）。
# -StateFile：默认生成临时文件（每次启动干净样本）；显式指定则复用该文件（重启保留上次改动）。
# -BasicUser/-BasicPass：覆盖默认凭据 admin:PASS（Basic 校验与 Session 登录均用）。
#
# 自检断言（Basic 模式，对齐真机行为）：
#   GET  /redfish/v1/                                  200（根不鉴权）
#   GET  /redfish/v1/Systems/1/Bios                    200 且含 Memoryinterleaving（Basic 凭据）
#   PATCH Bios/Settings 合法值（IOMMU=Enabled）        200
#   PATCH Bios/Settings 非法值（IOMMU=Bogus）          400 PropertyValueNotInList
#   POST Accounts 缺 Locked                           400 PropertyValueTypeError
#   PATCH Accounts/2 改密缺 RoleId                    400 PropertyMissing
#   PATCH eth1 切 DHCP 带地址字段                     400 IPMI.1.0.DHCPEnabled
#   GET  /redfish/v1/Systems/1 错误密码               401（鉴权生效）
#   StateFile 持久化：PATCH 后 state 文件含 IOMMU=Enabled
# 自检断言（Session401 模式）：
#   GET  /redfish/v1/                                  401（Basic 探测被拒）
#   Session 登录（Basic 凭据）→ 201 + 取 X-Auth-Token
#   带 token GET /Systems/1/Bios                       200 且含 Memoryinterleaving
#   无 token GET /Systems/1                            401
#   其余 400 校验断言（PATCH 合法/非法、缺 Locked、缺 RoleId、eth1 DHCP）与 StateFile 同 Basic
# 全部通过输出“自检通过”，退出码 0，并保持 mock 运行（供用户 curl 调试）。
# -Stop 关闭已运行的 mock。

[CmdletBinding()]
param(
    [int]$Port = 19080,
    [switch]$Stop,
    [ValidateSet('Basic', 'Session401')][string]$AuthMode = 'Basic',
    [string]$StateFile = '',
    [string]$BasicUser = 'admin',
    [string]$BasicPass = 'PASS'
)
$ErrorActionPreference = 'Stop'
$script:base = "http://127.0.0.1:$Port"
$script:pidFile = Join-Path $env:TEMP "h3c-hdm-mock-$Port.pid"
$script:failed = @()
$script:credUser = $BasicUser
$script:credPass = $BasicPass

function Invoke-MockCurl {
    param(
        [string]$Method,
        [string]$Path,
        [string]$Json = '',
        [string]$OutFile = '',
        [switch]$NoAuth,
        [string]$CredUser = '',
        [string]$CredPass = '',
        [string]$Token = '',
        [string]$DumpHeaderFile = ''
    )
    $url = $script:base + $Path
    $tmpIn = $null
    try {
        $args = @('-sk', '--noproxy', '*', '--connect-timeout', '2', '--max-time', '5', '-X', $Method, '-w', '%{http_code}')
        if ($OutFile) { $args += @('-o', $OutFile) } else { $args += @('-o', 'NUL') }
        if ($DumpHeaderFile) { $args += @('-D', $DumpHeaderFile) }
        if ($Json) {
            # PowerShell 5.1 原生参数传递会把 JSON 里的双引号剥掉（curl 收到 {a:b}），
            # 故 JSON 写临时文件用 --data-binary @file 传入（同 H3C-Redfish-Lib.ps1 的规避方式）
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, $Json, (New-Object System.Text.UTF8Encoding($false)))
            $args += @('-H', 'Content-Type: application/json', '--data-binary', "@$tmpIn")
        }
        if ($Token) {
            $args += @('-H', "X-Auth-Token: $Token")
        } elseif (-not $NoAuth) {
            $u = if ($CredUser) { $CredUser } else { $script:credUser }
            $p = if ($CredPass) { $CredPass } else { $script:credPass }
            $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$u`:$p"))
            $args += @('-H', "Authorization: Basic $b64")
        }
        $args += $url
        $code = (& curl.exe @args) 2>$null
        return ([string]($code -join '')).Trim()
    } finally {
        if ($tmpIn) { Remove-Item $tmpIn -Force -ErrorAction SilentlyContinue }
    }
}

# Session 登录（Session401 模式）：POST /Sessions 带 Basic 凭据 → 201，从响应头取 X-Auth-Token。
# 登录失败返回空串（由断言判定）。
function Get-MockSessionToken {
    $tmpHdr = [IO.Path]::GetTempFileName()
    try {
        $json = @{ UserName = $script:credUser; Password = $script:credPass } | ConvertTo-Json -Compress
        $code = Invoke-MockCurl -Method 'POST' -Path '/redfish/v1/SessionService/Sessions' -Json $json -DumpHeaderFile $tmpHdr
        if ($code -ne '201') { return '' }
        foreach ($line in [IO.File]::ReadAllLines($tmpHdr)) {
            if ($line -match '^X-Auth-Token:\s*(.+)$') { return $Matches[1].Trim() }
        }
        return ''
    } finally {
        Remove-Item $tmpHdr -Force -ErrorAction SilentlyContinue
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
# StateFile：未显式指定 → 临时文件并删除旧的（干净启动）；显式指定 → 复用（保留上次改动）
if (-not $StateFile) {
    $script:stateFile = Join-Path $env:TEMP "h3c-hdm-mock-$Port-state.json"
    Remove-Item -LiteralPath $script:stateFile -Force -ErrorAction SilentlyContinue
} else {
    $script:stateFile = $StateFile
}
$argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $serverScript,
              '-Port', "$Port", '-LogFile', $logFile, '-StateFile', $script:stateFile, '-AuthMode', $AuthMode,
              '-BasicUser', $script:credUser, '-BasicPass', $script:credPass)
$p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $stdOut -RedirectStandardError $stdErr
[IO.File]::WriteAllText($script:pidFile, "$($p.Id)")

# 等待就绪（AuthMode 感知：Basic 期望根 200；Session401 期望根 401；200/401 任一即服务可达）
$deadline = (Get-Date).AddSeconds(15)
$ready = $false
while ((Get-Date) -lt $deadline) {
    if ($p.HasExited) { break }
    $code = (& curl.exe -sk --noproxy * --connect-timeout 2 --max-time 3 -o NUL -w '%{http_code}' "$script:base/redfish/v1/") 2>$null
    $c = ([string]($code -join '')).Trim()
    if ($c -eq '200' -or $c -eq '401') { $ready = $true; break }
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

# ---- 自检断言（按 AuthMode 分流）----
if ($AuthMode -eq 'Session401') {
    # Session401 模式：根 401 → Session 登录拿 token → token 访问；400 校验断言与 StateFile 同 Basic
    Test-MockCheck 'GET /redfish/v1/ 根 401（Session401 模式，Basic 探测被拒）' {
        (Invoke-MockCurl -Method 'GET' -Path '/redfish/v1/' -NoAuth) -eq '401'
    }

    $script:mockToken = $null
    Test-MockCheck 'Session 登录（Basic 凭据）→ 201 + 取 X-Auth-Token' {
        $script:mockToken = Get-MockSessionToken
        ($null -ne $script:mockToken -and $script:mockToken.Length -gt 0)
    }

    Test-MockCheck '带 token GET /Systems/1/Bios 200 且含 Memoryinterleaving' {
        $tmp = [IO.Path]::GetTempFileName()
        $code = Invoke-MockCurl -Method 'GET' -Path '/redfish/v1/Systems/1/Bios' -OutFile $tmp -Token $script:mockToken
        $text = [IO.File]::ReadAllText($tmp)
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        ($code -eq '200') -and ($text -match 'Memoryinterleaving')
    }

    Test-MockCheck '无 token GET /Systems/1 401' {
        (Invoke-MockCurl -Method 'GET' -Path '/redfish/v1/Systems/1' -NoAuth) -eq '401'
    }

    Test-MockCheck 'PATCH Bios/Settings 合法值 200（token）' {
        (Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}' -Token $script:mockToken) -eq '200'
    }

    Test-MockCheck 'PATCH Bios/Settings 非法值 400 PropertyValueNotInList（token）' {
        $tmp = [IO.Path]::GetTempFileName()
        $code = Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Bogus"}}' -OutFile $tmp -Token $script:mockToken
        $text = [IO.File]::ReadAllText($tmp)
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        ($code -eq '400') -and ($text -match 'PropertyValueNotInList')
    }

    Test-MockCheck 'POST Accounts 缺 Locked 400 PropertyValueTypeError（token）' {
        $tmp = [IO.Path]::GetTempFileName()
        $code = Invoke-MockCurl -Method 'POST' -Path '/redfish/v1/AccountService/Accounts' -Json '{"UserName":"tester","Password":"Passw0rd@_","RoleId":"Administrator","Enabled":true}' -OutFile $tmp -Token $script:mockToken
        $text = [IO.File]::ReadAllText($tmp)
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        ($code -eq '400') -and ($text -match 'PropertyValueTypeError')
    }

    Test-MockCheck 'PATCH Accounts/2 改密缺 RoleId 400 PropertyMissing（token）' {
        $tmp = [IO.Path]::GetTempFileName()
        $code = Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/AccountService/Accounts/2' -Json '{"Password":"NewPass@_1"}' -OutFile $tmp -Token $script:mockToken
        $text = [IO.File]::ReadAllText($tmp)
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        ($code -eq '400') -and ($text -match 'PropertyMissing')
    }

    Test-MockCheck 'PATCH eth1 切 DHCP 带地址字段 400 IPMI.1.0.DHCPEnabled（token）' {
        $tmp = [IO.Path]::GetTempFileName()
        $code = Invoke-MockCurl -Method 'PATCH' -Path '/redfish/v1/Managers/1/EthernetInterfaces/eth1' -Json '{"IPv4Addresses":[{"AddressOrigin":"DHCP","Address":"192.168.1.2"}]}' -OutFile $tmp -Token $script:mockToken
        $text = [IO.File]::ReadAllText($tmp)
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        ($code -eq '400') -and ($text -match 'DHCPEnabled')
    }

    Test-MockCheck 'StateFile 持久化：PATCH 后 state 文件含 IOMMU=Enabled（token）' {
        $text = [IO.File]::ReadAllText($script:stateFile)
        ($text -match '"IOMMU"\s*:\s*"Enabled"')
    }
} else {
    # Basic 模式：根 200 + 受保护资源 Basic 凭据校验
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

    Test-MockCheck '错误密码 GET /Systems/1 401（Basic 鉴权生效）' {
        (Invoke-MockCurl -Method 'GET' -Path '/redfish/v1/Systems/1' -CredUser $script:credUser -CredPass ($script:credPass + 'x')) -eq '401'
    }

    Test-MockCheck 'StateFile 持久化：PATCH 后 state 文件含 IOMMU=Enabled' {
        $text = [IO.File]::ReadAllText($script:stateFile)
        ($text -match '"IOMMU"\s*:\s*"Enabled"')
    }
}

# ---- 结果 ----
Write-Output ''
if ($script:failed.Count -eq 0) {
    Write-Output "自检通过"
    Write-Output "Mock 保持运行：$script:base（AuthMode=$AuthMode，日志：$logFile，状态：$script:stateFile）"
    Write-Output "停止：powershell -NoProfile -ExecutionPolicy Bypass -File $PSScriptRoot\start-mock.ps1 -Port $Port -Stop"
    exit 0
} else {
    Write-Output "自检失败：$($script:failed -join '；')"
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:pidFile -Force -ErrorAction SilentlyContinue
    exit 1
}

# tests/test-http-retry.ps1
# 共享层 HTTP 稳健性契约测试（XorcoreBMC 安装适配 Task 4）：
#   1) Invoke-Rf 仅对 GET 且 Status=-1 有限重试（最多共 3 次尝试，每次重试前等待 500ms）；
#   2) 非 GET（POST/PATCH/DELETE）与其它状态码不重试；
#   3) Invoke-CurlRawLegacy 的 curl 参数包含 --ssl-no-revoke。
# 网络层用同名桩覆盖 Invoke-CurlRaw，不连接真实 BMC。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-retry.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$vendorLib = Join-Path $root 'vendor\H3C-Redfish-Lib.ps1'
Assert-True (Test-Path -LiteralPath $vendorLib -PathType Leaf) ("缺少 vendor/H3C-Redfish-Lib.ps1：" + $vendorLib)

. $vendorLib

# 桩：按队列依次返回响应，记录每次调用；队列耗尽时返回 200 空响应。
$script:CurlCalls = New-Object System.Collections.Generic.List[object]
$script:CurlResponses = New-Object System.Collections.Generic.Queue[object]

function Invoke-CurlRaw {
    param(
        [string]$Method,
        [string]$Path,
        [string]$Json = '',
        [string]$BasicCred = '',
        [string[]]$Headers = @(),
        [switch]$NoMemo
    )
    $script:CurlCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path; Json = $Json; NoMemo = [bool]$NoMemo })
    if ($script:CurlResponses.Count -gt 0) { return $script:CurlResponses.Dequeue() }
    return [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
}

# 桩：记录重试间隔，避免测试真的等待。
$script:SleepCalls = New-Object System.Collections.Generic.List[int]
function Start-Sleep {
    param([int]$Seconds = 0, [int]$Milliseconds = 0)
    if ($Milliseconds -gt 0) { $script:SleepCalls.Add($Milliseconds) } else { $script:SleepCalls.Add($Seconds * 1000) }
}

function Reset-Stubs {
    $script:CurlCalls.Clear()
    $script:CurlResponses.Clear()
    $script:SleepCalls.Clear()
}

function Add-CurlResponse {
    param([int]$Status, [string]$Body = '', [string]$Headers = '')
    $script:CurlResponses.Enqueue([pscustomobject]@{ Status = $Status; Body = $Body; Headers = $Headers })
}

function Invoke-RfCatch {
    param([scriptblock]$Action)
    try {
        $null = & $Action
        return [pscustomobject]@{ Threw = $false; Message = '' }
    } catch {
        return [pscustomobject]@{ Threw = $true; Message = $_.Exception.Message }
    }
}

# ===== 1) GET：前两次 Status=-1，第三次 200 → 共 3 次调用并返回对象 =====
Reset-Stubs
Add-CurlResponse -Status (-1) -Body 'timeout 1'
Add-CurlResponse -Status (-1) -Body 'timeout 2'
Add-CurlResponse -Status 200 -Body '{"ok":true}'
$r = Invoke-Rf -Method 'GET' -Path '/redfish/v1/Systems/1'
Assert-Equal 3 $script:CurlCalls.Count 'GET 两次连接失败后应共尝试 3 次'
Assert-Equal 2 $script:SleepCalls.Count '两次重试前各等待一次'
Assert-True (@($script:SleepCalls | Where-Object { $_ -eq 500 }).Count -eq 2) '重试间隔应为 500ms'
Assert-True ($null -ne $r -and $r.ok -eq $true) '第三次成功应返回解析后的对象'
Assert-Equal 'GET' $script:CurlCalls[0].Method '应使用 GET'
Assert-Equal '/redfish/v1/Systems/1' $script:CurlCalls[0].Path '请求路径应原样传递'

# ===== 2) GET：三次均 Status=-1 → 共 3 次调用并抛错（保留原错误文案） =====
Reset-Stubs
Add-CurlResponse -Status (-1) -Body 'conn refused'
Add-CurlResponse -Status (-1) -Body 'conn refused'
Add-CurlResponse -Status (-1) -Body 'conn refused'
$failed = Invoke-RfCatch { Invoke-Rf -Method 'GET' -Path '/redfish/v1/Systems/1' }
Assert-Equal 3 $script:CurlCalls.Count 'GET 三次连接失败应最多尝试 3 次（不无限重试）'
Assert-Equal 2 $script:SleepCalls.Count '两次重试各等待一次'
Assert-True $failed.Threw 'GET 三次均 -1 应抛错'
Assert-True ($failed.Message -match '无法连接') 'GET 最终失败应保留原错误文案'
Assert-True ($failed.Message -match 'conn refused') '错误文案应包含最后一次响应体'

# ===== 3) POST：Status=-1 不重试 → 只调用 1 次并抛错 =====
Reset-Stubs
Add-CurlResponse -Status (-1) -Body 'conn refused'
Add-CurlResponse -Status 200 -Body '{"ok":true}'
$failed = Invoke-RfCatch { Invoke-Rf -Method 'POST' -Path '/redfish/v1/Systems/1/Actions/Reset' -Json '{}' }
Assert-Equal 1 $script:CurlCalls.Count 'POST 连接失败不得重试'
Assert-Equal 0 $script:SleepCalls.Count 'POST 不重试就不应等待'
Assert-True $failed.Threw 'POST 连接失败应抛错'
Assert-True ($failed.Message -match '无法连接') 'POST 错误文案应保持原语义'

# ===== 4) PATCH / DELETE：Status=-1 不重试 =====
Reset-Stubs
Add-CurlResponse -Status (-1) -Body 'conn refused'
$failed = Invoke-RfCatch { Invoke-Rf -Method 'PATCH' -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{}' }
Assert-Equal 1 $script:CurlCalls.Count 'PATCH 连接失败不得重试'
Assert-True $failed.Threw 'PATCH 连接失败应抛错'

Reset-Stubs
Add-CurlResponse -Status (-1) -Body 'conn refused'
$failed = Invoke-RfCatch { Invoke-Rf -Method 'DELETE' -Path '/redfish/v1/Sessions/1' }
Assert-Equal 1 $script:CurlCalls.Count 'DELETE 连接失败不得重试'
Assert-True $failed.Threw 'DELETE 连接失败应抛错'

# ===== 5) GET：其它状态码（非 -1）不重试 =====
Reset-Stubs
Add-CurlResponse -Status 404 -Body '{"error":"not found"}'
$failed = Invoke-RfCatch { Invoke-Rf -Method 'GET' -Path '/redfish/v1/Missing' }
Assert-Equal 1 $script:CurlCalls.Count 'GET 404 不得重试'
Assert-Equal 0 $script:SleepCalls.Count 'GET 404 不应等待'
Assert-True $failed.Threw 'GET 404 应抛错'
Assert-True ($failed.Message -match 'HTTP 404') 'GET 404 错误文案应保持原语义'

# ===== 6) GET 首次即成功：只调用 1 次，不等待 =====
Reset-Stubs
Add-CurlResponse -Status 200 -Body '{"ok":true}'
$r = Invoke-Rf -Method 'GET' -Path '/redfish/v1/'
Assert-Equal 1 $script:CurlCalls.Count 'GET 首次成功应只调用 1 次'
Assert-Equal 0 $script:SleepCalls.Count 'GET 首次成功不应等待'
Assert-True ($null -ne $r -and $r.ok -eq $true) 'GET 首次成功应返回解析后的对象'

# ===== 7) 静态断言：Invoke-CurlRawLegacy 的 curl 参数包含 --ssl-no-revoke =====
$libText = Get-Content -LiteralPath $vendorLib -Raw
$legacyMatch = [regex]::Match($libText, '(?s)function\s+Invoke-CurlRawLegacy\s*\{.*?(?=\r?\nfunction\s+[A-Za-z_])')
Assert-True $legacyMatch.Success '应能在 vendor/H3C-Redfish-Lib.ps1 中定位 Invoke-CurlRawLegacy'
$legacyBody = $legacyMatch.Value
Assert-True ($legacyBody -match '(?s)\$curlArgs\s*=\s*@\([^\)]*--ssl-no-revoke') 'Invoke-CurlRawLegacy 的 $curlArgs 首段应包含 --ssl-no-revoke'
Assert-True ($legacyBody -match "'--ssl-no-revoke'") 'Invoke-CurlRawLegacy 的 curl 参数应以字符串形式包含 --ssl-no-revoke'

Write-Output 'test-http-retry: PASS'

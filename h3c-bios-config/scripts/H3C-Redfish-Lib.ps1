# scripts/H3C-Redfish-Lib.ps1
# HDM Redfish 公共库：连接与 HTTP 请求层（PowerShell 5.1 + curl.exe）
# 加载方式：被脚本 dot-source（. "$PSScriptRoot\H3C-Redfish-Lib.ps1"）
#
# 提供函数：
#   Connect-HDM -Base <string> -User <string> -Pass <string>
#   Invoke-Rf -Method <string> -Path <string> [-Json <string>]
#   Get-Rf -Path <string> / Patch-Rf -Path -Json / Post-Rf -Path [-Json]
#   Read-YesNo [-Prompt]
#
# 约束：HTTP 一律 curl.exe，参数固定 -sk --http1.1 --noproxy *，
#       超时 connect 10 / max 30；响应 >=400 时 throw（含响应体）。

$script:Base = $null
$script:BaseUser = $null
$script:BasePass = $null
$script:Token = $null
$script:AuthMode = $null

# 内部：执行一次 curl，返回 { Status; Body; Headers }，不 throw。
# Status = -1 表示连接失败（Body 为 curl 错误信息）。
function Invoke-CurlRaw {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = '',
        [string]$BasicCred = ''
    )
    $url = $script:Base + $Path
    $tmpBody = [IO.Path]::GetTempFileName()
    $tmpHdr = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    $tmpIn = $null
    try {
        $curlArgs = @('-sk', '--http1.1', '--noproxy', '*',
                      '--connect-timeout', '10', '--max-time', '30',
                      '-X', $Method, '-o', $tmpBody, '-D', $tmpHdr, '-w', '%{http_code}',
                      '--stderr', $tmpErr)
        if ($Json) {
            # JSON 写临时文件用 --data-binary @file 传入，规避 PS5.1 原生参数引号问题
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, $Json, (New-Object System.Text.UTF8Encoding($false)))
            $curlArgs += @('-H', 'Content-Type: application/json', '--data-binary', "@$tmpIn")
        }
        if ($script:Token) {
            $curlArgs += @('-H', "X-Auth-Token: $script:Token")
        } elseif ($BasicCred) {
            $curlArgs += @('-H', "Authorization: Basic $BasicCred")
        } elseif ($script:AuthMode -eq 'Basic' -and $script:BaseUser) {
            $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$($script:BaseUser):$($script:BasePass)"))
            $curlArgs += @('-H', "Authorization: Basic $b64")
        }
        $curlArgs += $url
        $statusText = (& curl.exe @curlArgs) 2>$null
        if ($LASTEXITCODE -ne 0) {
            $errMsg = if (Test-Path $tmpErr) { [IO.File]::ReadAllText($tmpErr) } else { "curl 退出码 $LASTEXITCODE" }
            return [pscustomobject]@{ Status = -1; Body = $errMsg.Trim(); Headers = '' }
        }
        $status = [int](([string]($statusText -join '')).Trim())
        $body = if (Test-Path $tmpBody) { [IO.File]::ReadAllText($tmpBody, [Text.Encoding]::UTF8) } else { '' }
        $headers = if (Test-Path $tmpHdr) { [IO.File]::ReadAllText($tmpHdr, [Text.Encoding]::UTF8) } else { '' }
        return [pscustomobject]@{ Status = $status; Body = $body; Headers = $headers }
    } finally {
        Remove-Item -Force $tmpBody, $tmpHdr, $tmpErr -ErrorAction SilentlyContinue
        if ($tmpIn) { Remove-Item -Force $tmpIn -ErrorAction SilentlyContinue }
    }
}

# 连接 HDM：Basic 探测 /redfish/v1/ → 200 即 Basic；401 则走 Session 登录。
# 设置 $script:Base / $script:Token / $script:AuthMode；失败 throw。
function Connect-HDM {
    param(
        [Parameter(Mandatory = $true)][string]$Base,
        [Parameter(Mandatory = $true)][string]$User,
        [Parameter(Mandatory = $true)][string]$Pass
    )
    $script:Base = $Base.TrimEnd('/')
    $script:BaseUser = $User
    $script:BasePass = $Pass
    $script:Token = $null
    $script:AuthMode = $null

    $cred = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${User}:${Pass}"))
    $probe = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/' -BasicCred $cred
    if ($probe.Status -eq 200) {
        $script:AuthMode = 'Basic'
        return
    }
    if ($probe.Status -eq 401) {
        $loginJson = @{ UserName = $User; Password = $Pass } | ConvertTo-Json -Compress
        $login = Invoke-CurlRaw -Method 'POST' -Path '/redfish/v1/SessionService/Sessions' -Json $loginJson -BasicCred $cred
        if ($login.Status -eq 201) {
            $token = $null
            foreach ($line in ($login.Headers -split "\r?\n")) {
                if ($line -match '^X-Auth-Token:\s*(.+)$') { $token = $Matches[1].Trim(); break }
            }
            if ($token) {
                $script:Token = $token
                $script:AuthMode = 'Session'
                return
            }
            throw "HDM 登录失败：Session 响应缺少 X-Auth-Token（HTTP 201）"
        }
        throw "HDM 登录失败：Basic 探测 401，Session 登录 HTTP $($login.Status)。响应：$($login.Body)"
    }
    if ($probe.Status -eq -1) {
        throw "HDM 连接失败：$($probe.Body)"
    }
    throw "HDM 连接失败：GET /redfish/v1/ 返回 HTTP $($probe.Status)"
}

# 通用请求：返回解析后对象或 $null；>=400 时 throw（含响应体）。
function Invoke-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = ''
    )
    $resp = Invoke-CurlRaw -Method $Method -Path $Path -Json $Json
    if ($resp.Status -eq -1) {
        throw "无法连接 $($script:Base)$Path：$($resp.Body)"
    }
    if ($resp.Status -ge 400) {
        throw "Redfish 请求失败：$Method $Path -> HTTP $($resp.Status)。响应：$($resp.Body)"
    }
    if ($resp.Status -eq 204) { return $null }
    if ($resp.Body) {
        try { return ($resp.Body | ConvertFrom-Json) } catch { return $resp.Body }
    }
    return $null
}

function Get-Rf {
    param([Parameter(Mandatory = $true)][string]$Path)
    Invoke-Rf -Method 'GET' -Path $Path
}

function Patch-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Json
    )
    Invoke-Rf -Method 'PATCH' -Path $Path -Json $Json
}

function Post-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = ''
    )
    Invoke-Rf -Method 'POST' -Path $Path -Json $Json
}

# 布尔确认：优先读 $env:H3C_AUTO_YES（Y/N），否则 Read-Host 交互输入。
function Read-YesNo {
    param([string]$Prompt = '确认？(Y/N)')
    $auto = $env:H3C_AUTO_YES
    if ($auto) {
        $auto = $auto.Trim()
        if ($auto -eq 'Y') { return $true }
        if ($auto -eq 'N') { return $false }
    }
    $answer = Read-Host -Prompt $Prompt
    return ($answer -match '^(?i:Y|YES)$')
}

# scripts/H3C-Redfish-Lib.ps1
# HDM Redfish 公共库：连接与 HTTP 请求层（PowerShell 5.1 + curl.exe）
# 加载方式：被脚本 dot-source（. "$PSScriptRoot\H3C-Redfish-Lib.ps1"）
#
# 提供函数：
#   Connect-HDM -Base <string> -User <string> -Pass <string>
#   Invoke-Rf -Method <string> -Path <string> [-Json <string>]
#   Get-Rf -Path <string> / Patch-Rf -Path -Json / Post-Rf -Path [-Json]
#   Get-BiosRegistry / Get-AllowedValues -Name / Test-ValueAllowed -Name -Value / Get-ReferenceAllowed -Name
#   Read-YesNo [-Prompt]
#
# 约束：HTTP 一律 curl.exe，参数固定 -sk --http1.1 --noproxy *，
#       超时 connect 10 / max 30；响应 >=400 时 throw（含响应体）。

$script:Base = $null
$script:BaseUser = $null
$script:BasePass = $null
$script:Token = $null
$script:AuthMode = $null
$script:BiosRegistryCache = $null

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
    $script:BiosRegistryCache = $null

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

# BIOS 属性注册表动态发现。
# 策略：1) 枚举 /redfish/v1/Registries 集合成员；2) 读 /Systems/1/Bios 的 AttributeRegistry 字段取 id；
#       3) 对每个候选 id 按候选 URI 列表逐个 GET，判定为 BIOS 注册表（RegistryEntries.Attributes
#          非空且含 IOMMU/BootMode/BootOrder1 任一属性）即返回。
# 全部失败 → 返回 $null（绝不 throw），由调用方回退内置参考表。成功后缓存本次会话。
function Get-BiosRegistry {
    if ($null -ne $script:BiosRegistryCache) { return $script:BiosRegistryCache }
    try {
        $ids = [System.Collections.Generic.List[string]]::new()

        # 1) 枚举集合（失败容错，继续下一步，绝不因此中止）
        try {
            $coll = Get-Rf '/redfish/v1/Registries'
            if ($null -ne $coll) {
                foreach ($m in @($coll.Members)) {
                    $oid = $m.'@odata.id'
                    if ($oid) { $ids.Add(([string]$oid -split '/')[-1]) }
                }
            }
        } catch { }

        # 2) 从 /Systems/1/Bios 的 AttributeRegistry 字段取 id
        try {
            $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
            if ($null -ne $bios -and $bios.AttributeRegistry) {
                $ids.Add([string]$bios.AttributeRegistry)
            }
        } catch { }

        # 3) 候选 URI 逐个 GET（含尾斜杠、.json、en/ 子目录变体）
        $templates = @(
            '/redfish/v1/Registries/{0}',
            '/redfish/v1/Registries/{0}/',
            '/redfish/v1/RegistryStore/registries/{0}',
            '/redfish/v1/RegistryStore/registries/{0}.json',
            '/redfish/v1/RegistryStore/registries/en/{0}',
            '/redfish/v1/RegistryStore/registries/en/{0}.json',
            '/redfish/v1/schemas/registries/{0}.json'
        )
        foreach ($id in @($ids | Where-Object { $_ } | Select-Object -Unique)) {
            foreach ($tpl in $templates) {
                try {
                    $reg = Get-Rf -Path ($tpl -f $id)
                } catch {
                    continue
                }
                if ($null -ne $reg -and $null -ne $reg.RegistryEntries -and $null -ne $reg.RegistryEntries.Attributes) {
                    $names = @($reg.RegistryEntries.Attributes.PSObject.Properties.Name)
                    if ($names -contains 'IOMMU' -or $names -contains 'BootMode' -or $names -contains 'BootOrder1') {
                        $script:BiosRegistryCache = $reg
                        return $reg
                    }
                }
            }
        }
        return $null
    } catch {
        # 任何意外失败都不 throw
        return $null
    }
}

# 返回 BIOS 属性允许值：注册表命中返回该属性 Value.ValueName 列表；未知/注册表缺失返回 @()。
function Get-AllowedValues {
    param([Parameter(Mandatory = $true)][string]$Name)
    $reg = Get-BiosRegistry
    if ($null -eq $reg -or $null -eq $reg.RegistryEntries -or $null -eq $reg.RegistryEntries.Attributes) {
        return @()
    }
    $attrs = $reg.RegistryEntries.Attributes
    $prop = $attrs.PSObject.Properties | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if ($null -eq $prop) { return @() }
    return @($prop.Value | ForEach-Object { $_.ValueName } | Where-Object { $null -ne $_ })
}

# 内置参考表（H3C 文档核实值）：注册表发现失败时回退用。未知属性返回 @()。
function Get-ReferenceAllowed {
    param([Parameter(Mandatory = $true)][string]$Name)
    if ($Name -like 'BootOrder[1-4]') {
        return @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
    }
    if ($Name -like 'XHCI*') {
        return @('Auto', 'Enabled', 'Disabled')
    }
    switch ($Name) {
        'CorePerformanceBoost'   { return @('Auto', 'Disabled') }
        'Memoryinterleaving'     { return @('Auto', 'Socket', 'Die', 'Channel', 'None') }
        'DeterminismSlider'      { return @('Auto', 'Power', 'Performance') }
        'TerminalType'           { return @('AUTO', 'VT100', 'ANSI', 'VT-UTF8') }
        'IOMMU'                  { return @('Auto', 'Enabled', 'Disabled') }
        'RDSEEDandRDRANDControl' { return @('Auto', 'Enabled', 'Disabled') }
        default                  { return @() }
    }
}

# 改前校验：值在允许值内（大小写不敏感）→ $true。
# 允许值来源：注册表优先；注册表缺失或属性不在注册表中 → 回退内置参考表；两者皆无 → $false。
function Test-ValueAllowed {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Value
    )
    $allowed = Get-AllowedValues -Name $Name
    if (@($allowed).Count -eq 0) {
        $allowed = Get-ReferenceAllowed -Name $Name
    }
    return (@($allowed) -contains $Value)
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

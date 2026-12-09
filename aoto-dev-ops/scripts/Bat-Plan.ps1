# scripts/Bat-Plan.ps1
# 计划、白名单与逐台凭据仓库：hosts.csv 白名单读入、凭据库、plan.json 生成与状态维护。

function Test-BatIpv4Address {
    param([string]$Ip)
    if ([string]::IsNullOrWhiteSpace($Ip)) { return $false }
    if ($Ip -notmatch '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$') { return $false }
    foreach ($seg in $Ip.Split('.')) {
        $n = [int]$seg
        if ($n -lt 0 -or $n -gt 255) { return $false }
    }
    return $true
}

function Import-BatHostsCsv {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "缺少 hosts.csv：$Path" }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { throw 'hosts.csv 为空或缺少表头' }

    $header = Get-Content -LiteralPath $Path -Encoding UTF8 -TotalCount 1
    if ([string]::IsNullOrWhiteSpace($header)) { throw 'hosts.csv 为空或缺少表头' }
    $cols = @($header.Split(',') | ForEach-Object { $_.Trim().Trim('"').ToLowerInvariant() })
    if ($cols -notcontains 'ip') { throw 'hosts.csv 为空或缺少表头' }

    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    if ($rows.Count -eq 0) { throw 'hosts.csv 为空或缺少表头' }

    $seen = @{}
    $result = New-Object System.Collections.Generic.List[object]
    $line = 1
    foreach ($row in $rows) {
        $line++
        $ip = ([string]$row.ip).Trim()
        if (-not (Test-BatIpv4Address $ip)) { throw "hosts.csv 第 $line 行非法 IP：$ip" }
        if ($seen.ContainsKey($ip)) { throw "hosts.csv 存在重复 IP：$ip" }
        $seen[$ip] = $true

        $diskRaw = ([string]$row.diskIndex).Trim()
        if ([string]::IsNullOrWhiteSpace($diskRaw)) {
            $diskIndex = 0
        } else {
            try { $diskIndex = [int]$diskRaw } catch { throw "hosts.csv 第 $line 行非法 diskIndex：$diskRaw" }
        }

        $allowRaw = ([string]$row.allowReinstall).Trim()
        $allowReinstall = ($allowRaw -match '^(?i:true|1|yes)$')

        [void]$result.Add([pscustomobject]@{
            ip             = $ip
            brand          = ([string]$row.brand).Trim()
            hostname       = ([string]$row.hostname).Trim()
            diskIndex      = $diskIndex
            allowReinstall = $allowReinstall
            note           = ([string]$row.note).Trim()
        })
    }
    return $result.ToArray()
}

function Read-BatCredentials {
    param([Parameter(Mandatory = $true)][string]$Path)

    $json = Read-BatJson -Path $Path
    $table = @{}
    if ($null -eq $json) { return $table }

    Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
    foreach ($prop in $json.PSObject.Properties) {
        $ref = [string]$prop.Name
        $user = [string]$prop.Value.user
        $pass = [string]$prop.Value.pass
        if ($pass.StartsWith('dpapi:')) {
            $b64 = $pass.Substring(6)
            try {
                $bytes = [Convert]::FromBase64String($b64)
                $plain = [System.Security.Cryptography.ProtectedData]::Unprotect(
                    $bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
                $pass = [System.Text.Encoding]::UTF8.GetString($plain)
            } catch {
                throw "凭据条目 $ref 解密失败"
            }
        }
        $table[$ref] = [pscustomobject]@{ user = $user; pass = $pass }
    }
    return $table
}

function Get-BatCredential {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Credentials,
        [Parameter(Mandatory = $true)][string]$Ref
    )
    if (-not $Credentials.ContainsKey($Ref)) { throw "凭据文件缺少条目：$Ref" }
    return $Credentials[$Ref]
}

function New-BatPlan {
    param(
        [Parameter(Mandatory = $true)][string]$Os,
        [Parameter(Mandatory = $true)][string]$Iso,
        [Parameter(Mandatory = $true)][string]$HostsCsv,
        [string]$Profile = '',
        [string]$CredentialsFile = '',
        [Parameter(Mandatory = $true)][string]$OutputDir
    )

    $hosts = @(Import-BatHostsCsv -Path $HostsCsv)

    $raid = [ordered]@{ mode = 'auto'; level = 'RAID1'; createIfAbsent = $true }
    $firmware = [ordered]@{ minHdm = '3.31'; onUnsupported = 'gate' }
    $share = [ordered]@{ path = ''; unc = ''; credentialRef = 'share' }
    $callback = $null

    if (-not [string]::IsNullOrWhiteSpace($Profile)) {
        $p = Read-BatJson -Path $Profile
        if ($null -ne $p) {
            if ($null -ne $p.raid) {
                foreach ($k in @('mode', 'level', 'createIfAbsent')) {
                    if ($p.raid.PSObject.Properties.Name -contains $k) { $raid[$k] = $p.raid.$k }
                }
            }
            if ($null -ne $p.firmware) {
                foreach ($k in @('minHdm', 'onUnsupported')) {
                    if ($p.firmware.PSObject.Properties.Name -contains $k) { $firmware[$k] = $p.firmware.$k }
                }
            }
            if ($null -ne $p.share) {
                foreach ($k in @('path', 'unc', 'credentialRef')) {
                    if ($p.share.PSObject.Properties.Name -contains $k) { $share[$k] = $p.share.$k }
                }
            }
            if ($p.PSObject.Properties.Name -contains 'callback') { $callback = $p.callback }
        }
    }

    $planHosts = @()
    foreach ($h in $hosts) {
        $planHosts += [pscustomobject]@{
            ip             = $h.ip
            brand          = $h.brand
            hostname       = $h.hostname
            bmcCredRef     = $h.ip
            diskIndex      = $h.diskIndex
            allowReinstall = $h.allowReinstall
            allowed        = $true
            state          = 'DISCOVERED'
            attempts       = 0
        }
    }

    $planId = Get-Date -Format 'yyyyMMdd-HHmmss'
    $plan = [pscustomobject][ordered]@{
        planId          = $planId
        os              = $Os
        iso             = $Iso
        share           = [pscustomobject]$share
        credentialsFile = $CredentialsFile
        raid            = [pscustomobject]$raid
        firmware        = [pscustomobject]$firmware
        hosts           = $planHosts
    }
    if ($null -ne $callback) {
        $plan | Add-Member -NotePropertyName callback -NotePropertyValue $callback
    }

    if (-not (Test-Path -LiteralPath $OutputDir -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }
    $planFile = Join-Path $OutputDir ("plan-$planId.json")
    Write-BatJson -Path $planFile -Object $plan
    return $plan
}

function Get-BatPlan {
    param([Parameter(Mandatory = $true)][string]$Path)
    return (Read-BatJson -Path $Path)
}

function Save-BatPlan {
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [Parameter(Mandatory = $true)][string]$Path
    )
    Write-BatJson -Path $Path -Object $Plan
}

function Set-BatHostState {
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [Parameter(Mandatory = $true)][string]$Ip,
        [Parameter(Mandatory = $true)][string]$State,
        [string]$Reason = ''
    )
    $entry = @($Plan.hosts | Where-Object { $_.ip -eq $Ip })[0]
    if ($null -eq $entry) { throw "计划中不存在主机：$Ip" }
    $entry.state = $State
    if ($entry.PSObject.Properties.Name -contains 'reason') {
        $entry.reason = $Reason
    } else {
        $entry | Add-Member -NotePropertyName reason -NotePropertyValue $Reason
    }
}

function Test-BatHostAllowed {
    param([Parameter(Mandatory = $true)]$HostEntry)
    if ($null -eq $HostEntry) { return $false }
    return ($HostEntry.allowed -eq $true)
}

function Get-BatHostsToRun {
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [switch]$OnlyFailed
    )
    $hosts = @($Plan.hosts)
    if ($OnlyFailed) {
        return @($hosts | Where-Object { $_.state -like 'FAILED*' })
    }
    return @($hosts | Where-Object { $_.allowed -eq $true -and $_.state -ne 'DONE_UNVERIFIED' })
}

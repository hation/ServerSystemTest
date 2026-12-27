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
            template       = ([string]$row.template).Trim()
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
        [Parameter(Mandatory = $true)][string]$OutputDir,
        [string]$Template = ''
    )

    $hosts = @(Import-BatHostsCsv -Path $HostsCsv)

    $raid = [ordered]@{ mode = 'auto'; level = 'RAID1'; createIfAbsent = $true }
    $firmware = [ordered]@{ minHdm = '3.31'; onUnsupported = 'gate' }
    $share = [ordered]@{ path = ''; unc = ''; credentialRef = 'share' }
    $windows = [ordered]@{ imageName = 'Windows Server 2022 SERVERSTANDARD' }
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
            if ($null -ne $p.windows) {
                foreach ($k in @('imageName')) {
                    if ($p.windows.PSObject.Properties.Name -contains $k) { $windows[$k] = $p.windows.$k }
                }
            }
            if ($p.PSObject.Properties.Name -contains 'callback') { $callback = $p.callback }
        }
    }

    # 计划级模板（Spec 4.3.4）：-Template > profile.templates.<os> > OS 默认（'' 由 Resolve-BatTemplate 取默认）。
    $planTemplateName = ''
    if (-not [string]::IsNullOrWhiteSpace($Template)) {
        $planTemplateName = $Template.Trim()
    } elseif ($null -ne $p -and ($p.PSObject.Properties.Name -contains 'templates') -and $null -ne $p.templates) {
        $osKey = $Os.ToLowerInvariant()
        foreach ($prop in @($p.templates.PSObject.Properties)) {
            if ($prop.Name -ieq $osKey) {
                $propValue = ([string]$prop.Value).Trim()
                if (-not [string]::IsNullOrWhiteSpace($propValue)) { $planTemplateName = $propValue }
                break
            }
        }
    }
    $planTemplate = Resolve-BatTemplate -Os $Os -Name $planTemplateName

    $isWindows = ($Os -ieq 'windows')
    $planHosts = @()
    for ($i = 0; $i -lt $hosts.Count; $i++) {
        $h = $hosts[$i]
        $entry = [ordered]@{
            ip             = $h.ip
            brand          = $h.brand
            hostname       = $h.hostname
            bmcCredRef     = $h.ip
            diskIndex      = $h.diskIndex
            allowReinstall = $h.allowReinstall
        }
        # hosts.csv 行 template 覆盖（Spec 4.3.3）：非空才写 template/templateFile，插在 allowReinstall 之后。
        if (-not [string]::IsNullOrWhiteSpace(([string]$h.template))) {
            try {
                $hostTemplate = Resolve-BatTemplate -Os $Os -Name ([string]$h.template)
            } catch {
                throw "hosts.csv 第 $($i + 2) 行（$($h.ip)）模板无效：$($_.Exception.Message)"
            }
            $entry['template'] = $hostTemplate.Id
            $entry['templateFile'] = $hostTemplate.Path
        }
        $entry['allowed'] = $true
        $entry['state'] = 'DISCOVERED'
        $entry['attempts'] = 0
        if ($isWindows) { $entry['imageName'] = [string]$windows.imageName }
        $planHosts += [pscustomobject]$entry
    }

    $planId = Get-Date -Format 'yyyyMMdd-HHmmss'
    $plan = [pscustomobject][ordered]@{
        planId          = $planId
        os              = $Os
        iso             = $Iso
        template        = $planTemplate.Id
        templateFile    = $planTemplate.Path
        share           = [pscustomobject]$share
        credentialsFile = $CredentialsFile
        raid            = [pscustomobject]$raid
        firmware        = [pscustomobject]$firmware
        windows         = [pscustomobject]$windows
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

function Assert-BatIsoInSharePath {
    # Spec 5.5：ISO 必须位于 SMB 共享目录内，且保持原文件名（部署时仅用文件名拼 cifs URI）。
    param(
        [Parameter(Mandatory = $true)][string]$IsoPath,
        [string]$SharePath = ''
    )
    if ([string]::IsNullOrWhiteSpace($SharePath)) {
        throw '前置条件不满足：deploy.json 未配置 share.path'
    }
    $isoFull = [System.IO.Path]::GetFullPath($IsoPath)
    $shareFull = [System.IO.Path]::GetFullPath($SharePath).TrimEnd('\', '/')
    $isoDir = [System.IO.Path]::GetDirectoryName($isoFull).TrimEnd('\', '/')
    if (-not [string]::Equals($isoDir, $shareFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw ('前置条件不满足：ISO 不在共享目录内（ISO 父目录：{0}；share.path：{1}）；请把 ISO 放入共享目录内并保持原文件名' -f $isoDir, $shareFull)
    }
}

function ConvertFrom-BatWimInfoText {
    # 解析 dism /Get-WimInfo 输出中的镜像名称行，兼容英文 Name 与中文 名称。
    param([AllowEmptyString()][string]$Text = '')
    $names = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    foreach ($line in ($Text -split "\r?\n")) {
        if ($line -match '^\s*(?:Name|名称)\s*:\s*(.+?)\s*$') {
            $names.Add($Matches[1])
        }
    }
    return $names.ToArray()
}

function Assert-BatWindowsImageName {
    param(
        [string[]]$Names = @(),
        [Parameter(Mandatory = $true)][string]$ImageName
    )
    $available = @($Names)
    foreach ($name in $available) {
        if ([string]::Equals([string]$name, $ImageName, [System.StringComparison]::OrdinalIgnoreCase)) { return }
    }
    throw ('Windows 镜像索引不存在：{0}；可用索引：{1}' -f $ImageName, (($available | ForEach-Object { [string]$_ }) -join '；'))
}

function Get-BatWindowsImageNames {
    # 挂载 ISO，读取 sources\install.wim 的镜像索引名；无论成功失败都卸载。
    param([Parameter(Mandatory = $true)][string]$IsoPath)
    if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) {
        throw ('前置条件不满足：ISO 不存在：{0}' -f $IsoPath)
    }
    $dism = Get-Command dism.exe -ErrorAction SilentlyContinue
    if ($null -eq $dism) {
        throw '前置条件不满足：未找到 dism.exe，无法读取 Windows 镜像索引（需在管理员 PowerShell 中运行）'
    }
    $image = $null
    try {
        try {
            $image = Mount-DiskImage -ImagePath $IsoPath -PassThru -ErrorAction Stop
        } catch {
            throw ('前置条件不满足：无法挂载 ISO {0}（{1}）；读取 install.wim 索引需管理员权限' -f $IsoPath, $_.Exception.Message)
        }
        $volume = @($image | Get-Volume -ErrorAction Stop) |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.DriveLetter) } |
            Select-Object -First 1
        if ($null -eq $volume) {
            throw ('前置条件不满足：ISO 已挂载但未分配盘符：{0}' -f $IsoPath)
        }
        $wim = Join-Path ([string]$volume.DriveLetter + ':') 'sources\install.wim'
        if (-not (Test-Path -LiteralPath $wim -PathType Leaf)) {
            throw ('前置条件不满足：ISO 中未找到 sources\install.wim：{0}' -f $IsoPath)
        }
        $output = & $dism.Path /English /Get-WimInfo ('/WimFile:' + $wim)
        if ($LASTEXITCODE -ne 0) {
            throw ('前置条件不满足：dism 读取镜像索引失败（exit {0}）：{1}' -f $LASTEXITCODE, $wim)
        }
        $names = @(ConvertFrom-BatWimInfoText -Text (($output | Out-String)))
        if ($names.Count -eq 0) {
            throw ('前置条件不满足：未能解析 Windows 镜像索引名：{0}' -f $wim)
        }
        return $names
    } finally {
        if ($null -ne $image) {
            try { Dismount-DiskImage -ImagePath $IsoPath -ErrorAction Stop } catch {
                Write-BatLog -Level 'WARN' -Message ('卸载 ISO 失败：{0}（{1}）' -f $IsoPath, $_.Exception.Message)
            }
        }
    }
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

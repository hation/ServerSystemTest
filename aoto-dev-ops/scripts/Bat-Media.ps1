# scripts/Bat-Media.ps1
# 介质托管与虚拟介质挂载：cifs URI 生成/脱敏、Windows SMB 只读共享、
# Redfish 虚拟介质挂载/卸载与任务等待。
# 依赖 vendor 库的 Get-Rf / Invoke-CurlRaw 与 Bat-Common 的 Write-BatLog（真实运行时）。

# 把 scheme://user:pass@host/... 中的口令段替换为 ***，用于所有日志与错误信息。
function ConvertTo-BatRedactedUri {
    param([AllowEmptyString()][string]$Uri)
    if ([string]::IsNullOrEmpty($Uri)) { return $Uri }
    return [regex]::Replace($Uri, '([A-Za-z][A-Za-z0-9+.\-]*://[^:/@]+:)[^@/\s]+@', '$1***@')
}

# 生成 H3C 虚拟介质使用的 cifs URI；user/password 分别做 URL 编码。
function New-BatCifsUri {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$User,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Password,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Server,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Share,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$FileName
    )
    if ([string]::IsNullOrEmpty($User)) { throw 'cifs URI 缺少用户名' }
    if ([string]::IsNullOrEmpty($Password)) { throw 'cifs URI 缺少口令' }
    if ([string]::IsNullOrEmpty($Server)) { throw 'cifs URI 缺少服务地址' }
    if ([string]::IsNullOrEmpty($Share)) { throw 'cifs URI 缺少共享名' }
    if ([string]::IsNullOrEmpty($FileName)) { throw 'cifs URI 缺少文件名' }

    $encUser = [Uri]::EscapeDataString($User)
    $encPass = [Uri]::EscapeDataString($Password)
    $srv = $Server.Trim().Trim('/')
    $sh = $Share.Trim().Trim('/')
    $file = $FileName.Trim().Trim('/')
    return 'cifs://{0}:{1}@{2}/{3}/{4}' -f $encUser, $encPass, $srv, $sh, $file
}

# 生成 XorcoreBMC 虚拟介质使用的 nfs URI：nfs://<ip>/<export>/<fileName>。
# Export/FileName 仅允许字母、数字、点、下划线、短横线，避免路径穿越或空格导致 BMC 拒绝。
function New-BatNfsUri {
    param(
        [Parameter(Mandatory = $true)][string]$Server,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Export,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$FileName
    )
    $srv = ([string]$Server).Trim().TrimEnd('/')
    $exp = ([string]$Export).Trim()
    $file = ([string]$FileName).Trim()
    if ([string]::IsNullOrEmpty($srv)) { throw 'NFS URI 缺少服务地址' }
    if ([string]::IsNullOrEmpty($exp)) { throw 'NFS URI 缺少导出名' }
    if ([string]::IsNullOrEmpty($file)) { throw 'NFS URI 缺少文件名' }
    if ($srv -match '\s' -or $srv.Contains(':') -or $srv.Contains('..') -or $srv.StartsWith('.')) {
        throw ("NFS 服务地址不合法（不能含冒号、空白、..，且不能以点开头）：{0}" -f $Server)
    }
    if ($srv -notmatch '^[A-Za-z0-9._-]+$') {
        throw ("NFS 服务地址不合法：{0}" -f $Server)
    }
    if ($exp -eq '.' -or $exp.Contains('..') -or $exp.StartsWith('.')) {
        throw ("NFS 导出名不合法（不能为 .、含 .. 或以点开头）：{0}" -f $Export)
    }
    if ($exp -notmatch '^[A-Za-z0-9._-]+$') {
        throw ("NFS 导出名不合法（仅允许字母、数字、点、下划线、短横线）：{0}" -f $Export)
    }
    if ($file -eq '.' -or $file.Contains('..') -or $file.StartsWith('.')) {
        throw ("NFS 文件名不合法（不能为 .、含 .. 或以点开头）：{0}" -f $FileName)
    }
    if ($file -notmatch '^[A-Za-z0-9._-]+$') {
        throw ("NFS 文件名不合法（仅允许字母、数字、点、下划线、短横线）：{0}" -f $FileName)
    }
    return 'nfs://{0}/{1}/{2}' -f $srv, $exp, $file
}

# 探测与控制机通信的 IPv4 地址：优先默认路由网卡，排除回环/APIPA。
function Get-BatShareServerAddress {
    $defaultIndex = $null
    try {
        $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
            Sort-Object RouteMetric | Select-Object -First 1
        if ($null -ne $route) { $defaultIndex = $route.InterfaceIndex }
    } catch { }

    $addresses = @()
    try {
        $addresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object {
                $_.IPAddress -ne '127.0.0.1' -and
                $_.IPAddress -notmatch '^169\.254\.' -and
                [string]$_.AddressState -eq 'Preferred'
            })
    } catch { }

    if ($null -ne $defaultIndex) {
        $preferred = @($addresses | Where-Object { $_.InterfaceIndex -eq $defaultIndex })
        if ($preferred.Count -gt 0) { return [string]$preferred[0].IPAddress }
    }
    if ($addresses.Count -gt 0) { return [string]$addresses[0].IPAddress }
    throw '无法探测控制机 IP，请用 -ServerIp 指定与 BMC 同网段的网卡地址'
}

# 创建或复用只读 SMB 共享，返回 \\<控制机IP>\<共享名>。
# Password 仅为对齐计划接口保留：SMB 使用 Windows 账号权限，不由本函数创建或修改账号口令。
function Initialize-BatShare {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ShareName,
        [Parameter(Mandatory = $true)][string]$User,
        [string]$Password = '',
        [string]$ServerIp = ''
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "共享目录不存在：$Path"
    }
    if ([string]::IsNullOrWhiteSpace($ShareName)) { throw '共享名不能为空' }
    if ($ShareName -notmatch '^[A-Za-z0-9._-]{1,80}$') {
        throw "共享名不合法（仅允许字母、数字、点、下划线、短横线，长度 1-80）：$ShareName"
    }
    if ([string]::IsNullOrWhiteSpace($User)) { throw '共享访问用户不能为空' }

    $fullPath = (Resolve-Path -LiteralPath $Path).Path.TrimEnd('\')

    $existing = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
    if ($null -ne $existing) {
        $existingPath = ([string]$existing.Path).TrimEnd('\')
        if ($existingPath -ne $fullPath) {
            throw "已存在同名共享 '$ShareName'，但其路径为 '$existingPath'，与请求路径 '$fullPath' 不一致"
        }
    } else {
        try {
            New-SmbShare -Name $ShareName -Path $fullPath -ReadAccess $User -ErrorAction Stop | Out-Null
        } catch {
            throw ("创建 SMB 共享失败（需要管理员权限）：{0}" -f $_.Exception.Message)
        }
    }

    $ip = $ServerIp
    if ([string]::IsNullOrWhiteSpace($ip)) { $ip = Get-BatShareServerAddress }
    return '\\{0}\{1}' -f $ip.Trim(), $ShareName
}

# 从响应头文本中取 Location 值；缺失返回空字符串。
function Get-BatHeaderLocation {
    param([string]$Headers)
    if ([string]::IsNullOrWhiteSpace($Headers)) { return '' }
    $match = [regex]::Match($Headers, '(?im)^\s*Location:\s*([^\r\n]+)')
    if ($match.Success) { return $match.Groups[1].Value.Trim() }
    return ''
}

# 校验槽位并返回标准大写值（H3C 固定 CD/HD 两槽）。
function Assert-BatVirtualMediaSlot {
    param([string]$Slot)
    if ([string]::IsNullOrWhiteSpace($Slot)) { throw '虚拟介质槽位不能为空（应为 CD 或 HD）' }
    $normalized = $Slot.Trim().ToUpperInvariant()
    if ($normalized -ne 'CD' -and $normalized -ne 'HD') {
        throw "不支持的虚拟介质槽位：$Slot（应为 CD 或 HD）"
    }
    return $normalized
}

# 根据显式 SlotPath/SlotId 或标准 CD/HD 槽位推导槽位资源路径。
function Resolve-BatVirtualMediaSlotPath {
    param(
        [string]$NormalizedSlot,
        [string]$SlotId = '',
        [string]$SlotPath = ''
    )
    if (-not [string]::IsNullOrWhiteSpace($SlotPath)) { return $SlotPath }
    if (-not [string]::IsNullOrWhiteSpace($SlotId)) { return "/redfish/v1/Managers/1/VirtualMedia/$SlotId" }
    return "/redfish/v1/Managers/1/VirtualMedia/$NormalizedSlot"
}

# 挂载虚拟介质：
# - Backend='smb'（默认）保持 H3C 原有逻辑：POST Connect + 任务/槽位轮询 + 复核 Connected。
# - Backend='nfs'：先 Eject 复位残留状态（忽略错误），再 POST 仅含 Image 的 InsertMedia，轮询槽位并复核。
function Mount-BatVirtualMedia {
    param(
        [Parameter(Mandatory = $true)][string]$Slot,
        [Parameter(Mandatory = $true)][string]$ImageUri,
        [string]$MediaType = '',
        [string]$SlotId = '',
        [string]$SlotPath = '',
        [string]$ActionPath = '',
        [string]$EjectActionPath = '',
        [string]$Backend = 'smb',
        [int]$PollAttempts = 30,
        [int]$PollIntervalSec = 1
    )
    $normalized = Assert-BatVirtualMediaSlot -Slot $Slot
    $backendMode = 'smb'
    if (-not [string]::IsNullOrWhiteSpace($Backend)) { $backendMode = $Backend.Trim().ToLowerInvariant() }
    if ($backendMode -ne 'smb' -and $backendMode -ne 'nfs') {
        throw ("不支持的介质后端：{0}（应为 smb 或 nfs）" -f $Backend)
    }
    $safeUri = ConvertTo-BatRedactedUri $ImageUri

    if ($backendMode -eq 'nfs') {
        if ([string]::IsNullOrWhiteSpace($ImageUri) -or $ImageUri -notmatch '(?i)^nfs://') {
            throw "NFS 虚拟介质 URI 必须以 nfs:// 开头：$safeUri"
        }
        if ([string]::IsNullOrWhiteSpace($SlotPath) -and [string]::IsNullOrWhiteSpace($SlotId)) {
            throw ("NFS 挂载必须提供 -SlotPath 或 -SlotId（槽位 {0}）；不会回退到 H3C 固定 /VirtualMedia/CD|HD 路径" -f $normalized)
        }
        $slotPath = Resolve-BatVirtualMediaSlotPath -NormalizedSlot $normalized -SlotId $SlotId -SlotPath $SlotPath
        $insertPath = $slotPath
        if (-not [string]::IsNullOrWhiteSpace($ActionPath)) { $insertPath = $ActionPath }

        # NFS 挂载前先 Eject 复位槽位（Xorcore 可能残留 status 3）；失败只告警不阻断。
        if ([string]::IsNullOrWhiteSpace($EjectActionPath)) {
            Write-BatLog -Level 'WARN' -Message ("NFS 挂载前未提供 EjectActionPath，跳过复位：槽位 {0}" -f $normalized)
        } else {
            try {
                $ejectResp = Invoke-CurlRaw -Method POST -Path $EjectActionPath -Json '{}'
                if ($ejectResp.Status -eq -1 -or $ejectResp.Status -lt 200 -or $ejectResp.Status -ge 300) {
                    Write-BatLog -Level 'WARN' -Message ("NFS 挂载前复位槽位失败（忽略）：槽位 {0}，HTTP {1}" -f $normalized, $ejectResp.Status)
                }
            } catch {
                Write-BatLog -Level 'WARN' -Message ("NFS 挂载前复位槽位异常（忽略）：槽位 {0}，{1}" -f $normalized, (ConvertTo-BatRedactedUri $_.Exception.Message))
            }
        }

        $nfsBody = [pscustomobject]@{ Image = $ImageUri } | ConvertTo-Json -Compress
        Write-BatLog -Message ("挂载虚拟介质（NFS）：槽位 {0}，Image={1}" -f $normalized, $safeUri)
        $nfsResp = Invoke-CurlRaw -Method POST -Path $insertPath -Json $nfsBody
        if ($nfsResp.Status -eq -1) {
            throw ("虚拟介质挂载失败：槽位 {0}，URI={1}，无法连接 BMC：{2}" -f $normalized, $safeUri, $nfsResp.Body)
        }
        if ($nfsResp.Status -lt 200 -or $nfsResp.Status -ge 300) {
            throw ("虚拟介质挂载失败：槽位 {0}，HTTP {1}，URI={2}。响应：{3}" -f `
                    $normalized, $nfsResp.Status, $safeUri, $nfsResp.Body)
        }

        # 轮询槽位（默认 30×1s，-NoMemo 避免旧缓存）：
        # 真机 XorcoreBMC 3.30 的 Connected 可能持续为 false，但 Inserted=true 且 Image 与请求一致（或为空）时已实际挂载。
        $attempts = $PollAttempts
        if ($attempts -lt 1) { $attempts = 1 }
        $lastDoc = $null
        $matchedBy = ''
        for ($i = 0; $i -lt $attempts; $i++) {
            $doc = Get-Rf -Path $slotPath -NoMemo
            $lastDoc = $doc
            if ($null -ne $doc) {
                $isConnected = $false
                $connectedProp = $doc.PSObject.Properties['Connected']
                if ($null -ne $connectedProp -and $null -ne $connectedProp.Value) { $isConnected = [bool]$connectedProp.Value }
                $isInserted = $false
                $insertedProp = $doc.PSObject.Properties['Inserted']
                if ($null -ne $insertedProp -and $null -ne $insertedProp.Value) { $isInserted = [bool]$insertedProp.Value }
                $docImage = ''
                $imageProp = $doc.PSObject.Properties['Image']
                if ($null -ne $imageProp -and $null -ne $imageProp.Value) { $docImage = [string]$imageProp.Value }
                if ($isConnected) {
                    $matchedBy = 'Connected=true'
                    break
                }
                if ($isInserted) {
                    $trimmedImage = $docImage.Trim()
                    if ([string]::IsNullOrWhiteSpace($trimmedImage)) {
                        $matchedBy = 'Inserted=true+Image为空'
                        break
                    }
                    if ($trimmedImage -ieq $ImageUri) {
                        $matchedBy = 'Inserted=true+Image匹配'
                        break
                    }
                }
            }
            if ($i -lt ($attempts - 1) -and $PollIntervalSec -gt 0) {
                Start-Sleep -Seconds $PollIntervalSec
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($matchedBy)) {
            if ($matchedBy -like 'Connected*') {
                Write-BatLog -Message ("虚拟介质已连接：槽位 {0}（判据 Connected=true）" -f $normalized)
            } else {
                Write-BatLog -Message ("虚拟介质已挂载：槽位 {0}（判据 {1}，Image={2}）" -f $normalized, $matchedBy, $safeUri)
            }
            return
        }
        $lastConnected = 'false'
        $lastInserted = 'false'
        $lastImage = ''
        if ($null -ne $lastDoc) {
            $connectedProp = $lastDoc.PSObject.Properties['Connected']
            if ($null -ne $connectedProp -and $null -ne $connectedProp.Value) { $lastConnected = ([bool]$connectedProp.Value).ToString().ToLowerInvariant() }
            $insertedProp = $lastDoc.PSObject.Properties['Inserted']
            if ($null -ne $insertedProp -and $null -ne $insertedProp.Value) { $lastInserted = ([bool]$insertedProp.Value).ToString().ToLowerInvariant() }
            $imageProp = $lastDoc.PSObject.Properties['Image']
            if ($null -ne $imageProp -and $null -ne $imageProp.Value) { $lastImage = [string]$imageProp.Value }
        }
        if ([string]::IsNullOrWhiteSpace($lastImage)) {
            $lastImage = '（空）'
        } else {
            $lastImage = ConvertTo-BatRedactedUri $lastImage
        }
        throw ("虚拟介质未挂载成功：槽位 {0}，URI={1}；最后状态 Connected={2}，Inserted={3}，Image={4}" -f `
                $normalized, $safeUri, $lastConnected, $lastInserted, $lastImage)
    }

    if ([string]::IsNullOrWhiteSpace($ImageUri) -or $ImageUri -notmatch '(?i)^(cifs|nfs)://') {
        throw "虚拟介质 URI 必须以 cifs:// 或 nfs:// 开头：$safeUri"
    }
    if ([string]::IsNullOrWhiteSpace($MediaType)) {
        $MediaType = $normalized
    }

    $slotPath = "/redfish/v1/Managers/1/VirtualMedia/$normalized"
    $body = [pscustomobject]@{
        Image          = $ImageUri
        MediaType      = $MediaType
        VmmControlType = 'Connect'
        Inserted       = $true
        WriteProtected = $true
    } | ConvertTo-Json -Compress

    Write-BatLog -Message ("挂载虚拟介质：槽位 {0}，Image={1}" -f $normalized, $safeUri)
    $resp = Invoke-CurlRaw -Method POST -Path $slotPath -Json $body
    if ($resp.Status -eq -1) {
        throw ("虚拟介质挂载失败：槽位 {0}，URI={1}，无法连接 BMC：{2}" -f $normalized, $safeUri, $resp.Body)
    }
    if ($resp.Status -lt 200 -or $resp.Status -ge 300) {
        throw ("虚拟介质挂载失败：槽位 {0}，HTTP {1}，URI={2}。响应：{3}" -f `
                $normalized, $resp.Status, $safeUri, $resp.Body)
    }

    $location = Get-BatHeaderLocation -Headers $resp.Headers
    if (-not [string]::IsNullOrWhiteSpace($location)) {
        if (-not (Wait-BatTask -TaskPath $location -TimeoutSec 300)) {
            throw ("虚拟介质挂载任务失败：槽位 {0}，URI={1}" -f $normalized, $safeUri)
        }
    } else {
        # 无任务链接时轮询槽位，最多 30 次、每次 1s。
        # -NoMemo：挂载是设备侧异步生效，进程内没有写操作能触发清缓存，走缓存会一直看到 Connected=false。
        for ($i = 0; $i -lt 30; $i++) {
            $doc = Get-Rf -Path $slotPath -NoMemo
            if ($null -ne $doc -and [bool]$doc.Connected) { break }
            Start-Sleep -Seconds 1
        }
    }

    $confirm = Get-Rf -Path $slotPath -NoMemo
    if ($null -eq $confirm -or -not [bool]$confirm.Connected) {
        throw ("虚拟介质未连接成功：槽位 {0}，URI={1}" -f $normalized, $safeUri)
    }
    Write-BatLog -Message ("虚拟介质已连接：槽位 {0}" -f $normalized)
}

# 卸载虚拟介质：
# - Backend='smb'（默认）保持原有逻辑：已断开幂等返回；POST Disconnect；2xx 且含 Location 时等待任务。
# - Backend='nfs'：Connected 与 Inserted 均为 false 视为已断开直接返回；向 EjectAction POST {}；
#   400/404/409 时重读 Connected/Inserted，仅两者均为 false 才判幂等成功。
function Dismount-BatVirtualMedia {
    param(
        [Parameter(Mandatory = $true)][string]$Slot,
        [string]$SlotId = '',
        [string]$SlotPath = '',
        [string]$ActionPath = '',
        [string]$Backend = 'smb'
    )
    $normalized = Assert-BatVirtualMediaSlot -Slot $Slot
    $backendMode = 'smb'
    if (-not [string]::IsNullOrWhiteSpace($Backend)) { $backendMode = $Backend.Trim().ToLowerInvariant() }
    if ($backendMode -ne 'smb' -and $backendMode -ne 'nfs') {
        throw ("不支持的介质后端：{0}（应为 smb 或 nfs）" -f $Backend)
    }

    if ($backendMode -eq 'nfs') {
        if ([string]::IsNullOrWhiteSpace($SlotPath) -and [string]::IsNullOrWhiteSpace($SlotId)) {
            throw ("NFS 卸载必须提供 -SlotPath 或 -SlotId（槽位 {0}）；不会回退到 H3C 固定 /VirtualMedia/CD|HD 路径" -f $normalized)
        }
        $slotPath = Resolve-BatVirtualMediaSlotPath -NormalizedSlot $normalized -SlotId $SlotId -SlotPath $SlotPath
        $ejectPath = $slotPath
        if (-not [string]::IsNullOrWhiteSpace($ActionPath)) { $ejectPath = $ActionPath }

        $before = $null
        try { $before = Get-Rf -Path $slotPath -NoMemo } catch { $before = $null }
        $beforeConnected = $false
        $beforeInserted = $false
        if ($null -ne $before) {
            $connectedProp = $before.PSObject.Properties['Connected']
            if ($null -ne $connectedProp -and $null -ne $connectedProp.Value) { $beforeConnected = [bool]$connectedProp.Value }
            $insertedProp = $before.PSObject.Properties['Inserted']
            if ($null -ne $insertedProp -and $null -ne $insertedProp.Value) { $beforeInserted = [bool]$insertedProp.Value }
        }
        $beforeState = 'Connected=unknown，Inserted=unknown'
        if ($null -ne $before) {
            $beforeState = 'Connected={0}，Inserted={1}' -f $beforeConnected.ToString().ToLowerInvariant(), $beforeInserted.ToString().ToLowerInvariant()
        }
        # 真机 XorcoreBMC 3.30 挂载后 Connected 可能持续 false 但 Inserted=true，两者均为 false 才算已断开。
        if ($null -ne $before -and -not $beforeConnected -and -not $beforeInserted) {
            Write-BatLog -Message ("虚拟介质已断开：槽位 {0}" -f $normalized)
            return
        }

        Write-BatLog -Message ("断开虚拟介质（NFS）：槽位 {0}" -f $normalized)
        $nfsResp = Invoke-CurlRaw -Method POST -Path $ejectPath -Json '{}'
        if ($nfsResp.Status -eq -1) {
            throw ("断开虚拟介质失败：槽位 {0}，无法连接 BMC：{1}" -f $normalized, $nfsResp.Body)
        }
        if ($nfsResp.Status -eq 400 -or $nfsResp.Status -eq 404 -or $nfsResp.Status -eq 409) {
            $after = $null
            try { $after = Get-Rf -Path $slotPath -NoMemo } catch { $after = $null }
            $afterConnected = $false
            $afterInserted = $false
            if ($null -ne $after) {
                $connectedProp = $after.PSObject.Properties['Connected']
                if ($null -ne $connectedProp -and $null -ne $connectedProp.Value) { $afterConnected = [bool]$connectedProp.Value }
                $insertedProp = $after.PSObject.Properties['Inserted']
                if ($null -ne $insertedProp -and $null -ne $insertedProp.Value) { $afterInserted = [bool]$insertedProp.Value }
            }
            if ($null -ne $after -and -not $afterConnected -and -not $afterInserted) {
                Write-BatLog -Message ("虚拟介质已断开：槽位 {0}" -f $normalized)
                return
            }
            $afterState = 'Connected=unknown，Inserted=unknown'
            if ($null -ne $after) {
                $afterState = 'Connected={0}，Inserted={1}' -f $afterConnected.ToString().ToLowerInvariant(), $afterInserted.ToString().ToLowerInvariant()
            }
            throw ("断开虚拟介质失败：槽位 {0}，HTTP {1}；最后状态 {2}。响应：{3}" -f $normalized, $nfsResp.Status, $afterState, $nfsResp.Body)
        }
        if ($nfsResp.Status -lt 200 -or $nfsResp.Status -ge 300) {
            throw ("断开虚拟介质失败：槽位 {0}，HTTP {1}；最后状态 {2}。响应：{3}" -f $normalized, $nfsResp.Status, $beforeState, $nfsResp.Body)
        }
        Write-BatLog -Message ("虚拟介质已断开：槽位 {0}" -f $normalized)
        return
    }

    $slotPath = "/redfish/v1/Managers/1/VirtualMedia/$normalized"

    $before = Get-Rf -Path $slotPath
    if ($null -ne $before -and -not [bool]$before.Connected) {
        Write-BatLog -Message ("虚拟介质已断开：槽位 {0}" -f $normalized)
        return
    }

    $body = [pscustomobject]@{ VmmControlType = 'Disconnect' } | ConvertTo-Json -Compress
    Write-BatLog -Message ("断开虚拟介质：槽位 {0}" -f $normalized)
    $resp = Invoke-CurlRaw -Method POST -Path $slotPath -Json $body

    if ($resp.Status -eq -1) {
        throw ("断开虚拟介质失败：槽位 {0}，无法连接 BMC：{1}" -f $normalized, $resp.Body)
    }

    if ($resp.Status -eq 400 -or $resp.Status -eq 404 -or $resp.Status -eq 409) {
        # -NoMemo：POST 失败不会触发送缓存清空，若设备其实已断开，读缓存会保留 before 的旧值并误判为失败。
        $after = Get-Rf -Path $slotPath -NoMemo
        if ($null -ne $after -and -not [bool]$after.Connected) {
            Write-BatLog -Message ("虚拟介质已断开：槽位 {0}" -f $normalized)
            return
        }
        throw ("断开虚拟介质失败：槽位 {0}，HTTP {1}。响应：{2}" -f $normalized, $resp.Status, $resp.Body)
    }

    if ($resp.Status -lt 200 -or $resp.Status -ge 300) {
        throw ("断开虚拟介质失败：槽位 {0}，HTTP {1}。响应：{2}" -f $normalized, $resp.Status, $resp.Body)
    }

    $location = Get-BatHeaderLocation -Headers $resp.Headers
    if (-not [string]::IsNullOrWhiteSpace($location)) {
        if (-not (Wait-BatTask -TaskPath $location -TimeoutSec 300)) {
            throw ("断开虚拟介质任务失败：槽位 {0}" -f $normalized)
        }
    }
    Write-BatLog -Message ("虚拟介质已断开：槽位 {0}" -f $normalized)
}

# NFS 宿主固定占用 111/2049/20048 端口：进程级命名互斥，保证同一时刻只有一个 NFS 宿主实例。
# 用脚本作用域变量保存持有的 Mutex 对象，避免被 GC 回收导致提前释放。
$script:BatNfsHostMutex = $null
$script:BatNfsHostMutexName = ''

# 获取 NFS 宿主互斥体：优先 Global，无权限时回退 Local；上一个持有者异常退出时接管。
function Enter-BatNfsHostMutex {
    $names = @('Global\AotoDevOpsNfsHost', 'Local\AotoDevOpsNfsHost')
    $lastError = $null
    foreach ($name in $names) {
        if ($name -like 'Local\*' -and $null -ne $lastError) {
            if (Get-Command Write-BatLog -ErrorAction SilentlyContinue) {
                Write-BatLog -Level 'WARN' -Message ("无法使用 Global NFS 宿主互斥体（{0}），已回退 Local：{1}" -f $lastError.Exception.Message, $name)
            }
        }
        $mutex = $null
        try {
            $mutex = New-Object System.Threading.Mutex($false, $name)
            if (Get-Command Write-BatLog -ErrorAction SilentlyContinue) {
                Write-BatLog -Message ("等待 NFS 宿主互斥体（固定端口 111/2049/20048）：{0}" -f $name)
            }
            $acquired = $false
            try {
                $acquired = $mutex.WaitOne()
            } catch [System.Threading.AbandonedMutexException] {
                # 上一个持有线程异常退出：当前线程已接管该互斥体。
                $acquired = $true
            }
            if (-not $acquired) {
                try { $mutex.Dispose() } catch { }
                throw ("获取 NFS 宿主互斥体失败：{0}" -f $name)
            }
            $script:BatNfsHostMutex = $mutex
            $script:BatNfsHostMutexName = $name
            return $mutex
        } catch {
            $ex = $_.Exception
            $isAccessDenied = $false
            while ($null -ne $ex) {
                if ($ex -is [System.UnauthorizedAccessException] -or $ex -is [System.Security.SecurityException]) {
                    $isAccessDenied = $true
                    break
                }
                $ex = $ex.InnerException
            }
            if ($null -ne $mutex) { try { $mutex.Dispose() } catch { } }
            if ($isAccessDenied) {
                $lastError = $_
                continue
            }
            throw
        }
    }
    if ($null -ne $lastError) {
        throw ("无法创建 NFS 宿主互斥体：{0}" -f $lastError.Exception.Message)
    }
    throw '无法创建 NFS 宿主互斥体'
}

# 释放 NFS 宿主互斥体（仅 Stop-BatNfsHost 或启动失败回滚时调用）。
function Exit-BatNfsHostMutex {
    $mutex = $script:BatNfsHostMutex
    $script:BatNfsHostMutex = $null
    $script:BatNfsHostMutexName = ''
    if ($null -eq $mutex) { return }
    try { [void]$mutex.ReleaseMutex() } catch { }
    try { $mutex.Dispose() } catch { }
}

# 失败详情：带 ready 文件与日志路径，日志存在时附最后若干行便于定位端口占用。
function Get-BatNfsHostFailureDetail {
    param(
        [string]$ReadyFile = '',
        [string]$LogFile = '',
        [int]$TailLines = 10
    )
    $parts = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($ReadyFile)) { $parts.Add(("ready={0}" -f $ReadyFile)) }
    if (-not [string]::IsNullOrWhiteSpace($LogFile)) {
        $parts.Add(("log={0}" -f $LogFile))
        try {
            if (Test-Path -LiteralPath $LogFile -PathType Leaf) {
                $lines = @(Get-Content -LiteralPath $LogFile -Tail $TailLines -ErrorAction Stop)
                if ($lines.Count -gt 0) { $parts.Add(("日志末尾：{0}" -f (($lines -join ' | ')))) }
            }
        } catch { }
    }
    return ($parts -join '；')
}

# 启动 NFS 宿主子进程（AotoDevOpsGui.exe --nfs-server ...），轮询 ready 文件直到就绪。
# 任一路径失败（status=error、进程提前退出、超时）都会先终止子进程、释放互斥体再抛错，不遗留孤儿进程。
function Start-BatNfsHost {
    param(
        [Parameter(Mandatory = $true)][string]$ExePath,
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$Export,
        [Parameter(Mandatory = $true)][string]$AllowIp,
        [string]$BindIp = '',
        [Parameter(Mandatory = $true)][string]$ReadyFile,
        [string]$LogFile = '',
        [int]$TimeoutSec = 15
    )
    $validationDetail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
    if ([string]::IsNullOrWhiteSpace($ExePath) -or -not (Test-Path -LiteralPath $ExePath -PathType Leaf)) {
        throw ("NFS 宿主程序不存在：{0}（{1}）" -f $ExePath, $validationDetail)
    }
    if ([string]::IsNullOrWhiteSpace($Root)) { throw ("NFS 导出根目录不能为空（{0}）" -f $validationDetail) }
    if ([string]::IsNullOrWhiteSpace($Export) -or $Export -notmatch '^[A-Za-z0-9._-]+$') {
        throw ("NFS 导出名不合法：{0}（{1}）" -f $Export, $validationDetail)
    }
    if ([string]::IsNullOrWhiteSpace($AllowIp)) { throw ("NFS 允许来源 IP 不能为空（{0}）" -f $validationDetail) }
    if ([string]::IsNullOrWhiteSpace($ReadyFile)) { throw 'NFS ready 文件路径不能为空' }

    $readyDir = Split-Path -Parent $ReadyFile
    if (-not [string]::IsNullOrWhiteSpace($readyDir) -and -not (Test-Path -LiteralPath $readyDir)) {
        New-Item -ItemType Directory -Path $readyDir -Force | Out-Null
    }

    $rootArg = $Root
    if ($rootArg.Length -gt 3) { $rootArg = $rootArg.TrimEnd('\') }
    $argList = @(
        '--nfs-server',
        ('--root="{0}"' -f $rootArg),
        ('--export="{0}"' -f $Export),
        ('--allow="{0}"' -f $AllowIp),
        ('--ready-file="{0}"' -f $ReadyFile)
    )
    if (-not [string]::IsNullOrWhiteSpace($BindIp)) { $argList += ('--bind="{0}"' -f $BindIp) }
    if (-not [string]::IsNullOrWhiteSpace($LogFile)) { $argList += ('--log-file="{0}"' -f $LogFile) }

    $process = $null
    try {
        # 先获取进程级互斥体再启动子进程：多台 Xorcore 并发时固定端口不会冲突。
        [void](Enter-BatNfsHostMutex)
        # 拿到互斥后再清理旧 ready，避免并发等待期间误删其他实例正在使用的 ready 文件。
        if (Test-Path -LiteralPath $ReadyFile) {
            Remove-Item -LiteralPath $ReadyFile -Force -ErrorAction SilentlyContinue
        }
        try {
            $process = Start-Process -FilePath $ExePath -ArgumentList $argList -PassThru -WindowStyle Hidden
        } catch {
            $detail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
            throw ("启动 NFS 宿主进程失败：{0}（{1}）" -f $_.Exception.Message, $detail)
        }
        if ($null -eq $process) {
            $detail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
            throw ("启动 NFS 宿主进程失败（未返回进程对象）（{0}）" -f $detail)
        }

        $deadline = (Get-Date).AddSeconds([Math]::Max(1, $TimeoutSec))
        while ($true) {
            if (Test-Path -LiteralPath $ReadyFile -PathType Leaf) {
                # ready 文件出现后先检查子进程是否已退出：退出即按失败处理并带日志详情。
                if ($process.HasExited) {
                    $exitCode = ''
                    try { $exitCode = [string]$process.ExitCode } catch { $exitCode = '?' }
                    $detail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
                    Stop-BatNfsHost -Process $process
                    throw ("NFS 服务端进程提前退出（exit={0}）（{1}）" -f $exitCode, $detail)
                }
                $doc = $null
                try {
                    $raw = Get-Content -LiteralPath $ReadyFile -Raw -Encoding UTF8
                    if (-not [string]::IsNullOrWhiteSpace($raw)) { $doc = $raw | ConvertFrom-Json }
                } catch {
                    $doc = $null
                }
                if ($null -ne $doc) {
                    $statusProp = $doc.PSObject.Properties['status']
                    $status = ''
                    if ($null -ne $statusProp -and $null -ne $statusProp.Value) { $status = [string]$statusProp.Value }
                    if ($status -ieq 'ready') {
                        return [pscustomobject]@{ Process = $process; ReadyFile = $ReadyFile }
                    }
                    if ($status -ieq 'error') {
                        $messageProp = $doc.PSObject.Properties['message']
                        $message = ''
                        if ($null -ne $messageProp -and $null -ne $messageProp.Value) { $message = [string]$messageProp.Value }
                        if ([string]::IsNullOrWhiteSpace($message)) { $message = '未知错误' }
                        $detail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
                        Stop-BatNfsHost -Process $process
                        throw ("NFS 服务端启动失败：{0}（{1}）" -f $message, $detail)
                    }
                }
            }
            if ($process.HasExited) {
                $exitCode = ''
                try { $exitCode = [string]$process.ExitCode } catch { $exitCode = '?' }
                $detail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
                Stop-BatNfsHost -Process $process
                throw ("NFS 服务端进程提前退出（exit={0}）（{1}）" -f $exitCode, $detail)
            }
            if ((Get-Date) -ge $deadline) {
                $detail = Get-BatNfsHostFailureDetail -ReadyFile $ReadyFile -LogFile $LogFile
                Stop-BatNfsHost -Process $process
                throw ("等待 NFS 服务端就绪超时（{0}s）（{1}）" -f $TimeoutSec, $detail)
            }
            Start-Sleep -Milliseconds 250
        }
    } catch {
        if ($null -ne $process) { Stop-BatNfsHost -Process $process }
        Exit-BatNfsHostMutex
        throw
    }
}

# 停止 NFS 宿主子进程：存在则 Kill 并等待退出，随后释放命名互斥体；吞掉清理异常。
function Stop-BatNfsHost {
    param($Process)
    try {
        if ($null -ne $Process) {
            try {
                if (-not $Process.HasExited) {
                    try { $Process.Kill() } catch { }
                    try { [void]$Process.WaitForExit(5000) } catch { }
                }
            } catch { }
        }
    } finally {
        Exit-BatNfsHostMutex
    }
}

# 轮询 Redfish 任务：Completed/OK|Warning 返回 true；失败态或超时返回 false（不抛）。
function Wait-BatTask {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$TaskPath,
        [int]$TimeoutSec = 300
    )
    if ([string]::IsNullOrWhiteSpace($TaskPath) -or -not $TaskPath.StartsWith('/')) {
        throw '任务路径不能为空且必须以 / 开头'
    }

    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ($true) {
        $doc = $null
        try {
            # -NoMemo：任务状态是设备侧异步推进，缓存会让轮询永远停在第一次读到的 TaskState。
            $doc = Get-Rf -Path $TaskPath -NoMemo
        } catch {
            # 任务资源可能尚未就绪（短暂 404/连接抖动），继续轮询直到超时。
            $doc = $null
        }

        if ($null -ne $doc) {
            $names = @($doc.PSObject.Properties.Name)
            if ($names -notcontains 'TaskState') {
                # 简易实现只返回 2xx 文档，视为任务完成。
                return $true
            }
            $state = [string]$doc.TaskState
            $status = if ($names -contains 'TaskStatus') { [string]$doc.TaskStatus } else { '' }
            if ($state -eq 'Completed') {
                return ($status -eq 'OK' -or $status -eq 'Warning')
            }
            if ($state -eq 'Exception' -or $state -eq 'Killed' -or
                $state -eq 'Cancelled' -or $state -eq 'Interrupted' -or
                $status -eq 'Critical') {
                return $false
            }
        }

        if ((Get-Date) -ge $deadline) { return $false }
        Start-Sleep -Seconds 2
    }
}

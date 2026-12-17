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

# 挂载虚拟介质：POST Connect，等待任务或轮询槽位，最后复核 Connected=true。
function Mount-BatVirtualMedia {
    param(
        [Parameter(Mandatory = $true)][string]$Slot,
        [Parameter(Mandatory = $true)][string]$ImageUri,
        [string]$MediaType = ''
    )
    $normalized = Assert-BatVirtualMediaSlot -Slot $Slot
    if ([string]::IsNullOrWhiteSpace($ImageUri) -or $ImageUri -notmatch '(?i)^(cifs|nfs)://') {
        throw "虚拟介质 URI 必须以 cifs:// 或 nfs:// 开头：$(ConvertTo-BatRedactedUri $ImageUri)"
    }
    if ([string]::IsNullOrWhiteSpace($MediaType)) {
        $MediaType = $normalized
    }

    $safeUri = ConvertTo-BatRedactedUri $ImageUri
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

# 卸载虚拟介质：已断开时幂等返回；2xx 且含 Location 时等待任务。
function Dismount-BatVirtualMedia {
    param([Parameter(Mandatory = $true)][string]$Slot)
    $normalized = Assert-BatVirtualMediaSlot -Slot $Slot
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

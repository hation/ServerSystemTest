# tests/test-media.ps1
# SMB 共享、cifs URI 与虚拟介质挂载（Bat-Media.ps1）契约测试。
# 网络函数用本文件内的同名桩覆盖，不连接真实 BMC、不修改 Mock 服务。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-media.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-Media.ps1"

# 断言指定脚本块抛错；可选用 -Pattern 校验错误信息。
function Test-Throws {
    param(
        [scriptblock]$Action,
        [string]$Pattern = ''
    )
    try {
        & $Action | Out-Null
        return $false
    } catch {
        if ([string]::IsNullOrEmpty($Pattern)) { return $true }
        return ($_.Exception.Message -match $Pattern)
    }
}

# 桩：拦截 Redfish 原始请求，记录调用供断言。
$script:CurlCalls = New-Object System.Collections.Generic.List[object]
$script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }

function Invoke-CurlRaw {
    param(
        [string]$Method,
        [string]$Path,
        [string]$Json = '',
        [string]$BasicCred = '',
        [string[]]$Headers = @()
    )
    $script:CurlCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path; Json = $Json })
    return $script:CurlResponse
}

# 桩：按调用方设置的 handler 返回文档或抛错。
$script:GetHandler = { param([string]$Path) $null }
function Get-Rf {
    param([string]$Path)
    return (& $script:GetHandler $Path)
}

# 桩：测试中不真的等待。
function Start-Sleep {
    param([int]$Seconds = 0, [int]$Milliseconds = 0)
}

function Test-BatAdmin {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ===== 1) New-BatCifsUri =====
$uri = New-BatCifsUri -User 'osdeploy' -Password 'p@ss:/?#[]' -Server '192.168.1.50' -Share 'OSDEPLOY' -FileName 'kylin.iso'
Assert-True ($uri -like 'cifs://osdeploy:p%40ss*@192.168.1.50/OSDEPLOY/kylin.iso') '口令必须 URL 编码'
Assert-True ($uri.Contains('p%40ss%3A%2F%3F%23%5B%5D')) '口令中的 @ : / ? # [ ] 必须全部编码'
Assert-True ($uri -notmatch 'p@ss') 'URI 不应出现未编码口令'
Assert-True ($uri.EndsWith('/kylin.iso')) '文件名保留'

$uri2 = New-BatCifsUri -User 'u' -Password 'p' -Server '192.168.1.50/' -Share '/OSDEPLOY/' -FileName '/kylin.iso'
Assert-Equal 'cifs://u:p@192.168.1.50/OSDEPLOY/kylin.iso' $uri2 '服务地址/共享/文件名的多余斜杠应去掉'
Assert-True (Test-Throws { New-BatCifsUri -User '' -Password 'p' -Server 'h' -Share 's' -FileName 'f' }) '空用户名应抛错'
Assert-True (Test-Throws { New-BatCifsUri -User 'u' -Password 'p' -Server '' -Share 's' -FileName 'f' }) '空服务地址应抛错'

# ===== 2) 日志与 ConvertTo-BatRedactedUri 脱敏 =====
$plain = 'cifs://osdeploy:p%40ss@192.168.1.50/OSDEPLOY/kylin.iso'
Assert-Equal 'cifs://osdeploy:***@192.168.1.50/OSDEPLOY/kylin.iso' (ConvertTo-BatRedactedUri $plain) '应替换口令段'
Assert-Equal 'smb://u:***@host/share' (ConvertTo-BatRedactedUri 'smb://u:secret@host/share') '应兼容 smb scheme'
Assert-Equal 'cifs://user@host/share' (ConvertTo-BatRedactedUri 'cifs://user@host/share') '无口令时保持不变'

$log = Join-Path $env:TEMP ("media-" + [guid]::NewGuid().ToString('N') + '.log')
try {
    Write-BatLog "连接 $plain" 'INFO' '' $log
    $logText = Get-Content -LiteralPath $log -Raw
    Assert-True ($logText -notmatch 'p%40ss') '日志不得泄漏口令'
    Assert-True ($logText -match '\*\*\*') '日志应出现脱敏标记'
    Assert-True ($logText -match 'osdeploy') '日志应保留用户名'
} finally {
    Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
}

# ===== 3) Mount-BatVirtualMedia =====
$slotPath = '/redfish/v1/Managers/1/VirtualMedia/CD'
$taskPath = '/redfish/v1/TaskService/Tasks/1'
$image = 'cifs://osdeploy:p%40ss@192.168.1.50/OSDEPLOY/kylin.iso'

# 3a) 202 + Location：任务先 Running 后 Completed/OK，槽位已连接
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 202; Body = ''; Headers = "HTTP/1.1 202 Accepted`r`nLocation: $taskPath`r`n" }
$script:TaskReads = 0
$script:GetHandler = {
    param([string]$Path)
    if ($Path -eq $taskPath) {
        $script:TaskReads++
        if ($script:TaskReads -le 1) { return [pscustomobject]@{ TaskState = 'Running'; TaskStatus = 'OK' } }
        return [pscustomobject]@{ TaskState = 'Completed'; TaskStatus = 'OK' }
    }
    if ($Path -eq $slotPath) { return [pscustomobject]@{ Id = 'CD'; Connected = $true } }
    return $null
}
Mount-BatVirtualMedia -Slot 'cd' -ImageUri $image -MediaType ''
Assert-Equal 1 $script:CurlCalls.Count '挂载应只发一次 POST'
Assert-Equal 'POST' $script:CurlCalls[0].Method '挂载应使用 POST'
Assert-Equal $slotPath $script:CurlCalls[0].Path '挂载路径应为 CD 槽位'
Assert-True ($script:CurlCalls[0].Json -match '"VmmControlType":"Connect"') 'body 应含 Connect'
Assert-True ($script:CurlCalls[0].Json -match ('"Image":"' + [regex]::Escape($image) + '"')) 'body 应含镜像 URI'
Assert-True ($script:CurlCalls[0].Json -match '"WriteProtected":true') 'body 应写保护'
Assert-True ($script:CurlCalls[0].Json -match '"MediaType":"CD"') 'CD 槽默认 MediaType 应为 CD'
Assert-True ($script:TaskReads -ge 2) '应轮询任务直至完成'

# 3b) 202 无 Location：轮询槽位 Connected 直到 true
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 202; Body = ''; Headers = '' }
$script:SlotReads = 0
$script:GetHandler = {
    param([string]$Path)
    if ($Path -eq $slotPath) {
        $script:SlotReads++
        if ($script:SlotReads -le 1) { return [pscustomobject]@{ Id = 'CD'; Connected = $false } }
        return [pscustomobject]@{ Id = 'CD'; Connected = $true }
    }
    return $null
}
Mount-BatVirtualMedia -Slot 'CD' -ImageUri $image -MediaType 'CD'
Assert-True ($script:SlotReads -ge 3) '无 Location 时应轮询槽位并最终复核'

# 3c) 非 2xx：抛错且消息脱敏
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 400; Body = '{"error":"bad request"}'; Headers = '' }
$mountError = ''
try {
    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $image -MediaType 'CD'
} catch {
    $mountError = $_.Exception.Message
}
Assert-True (-not [string]::IsNullOrEmpty($mountError)) '非 2xx 应抛错'
Assert-True ($mountError -notmatch 'p%40ss') '错误信息不得含明文口令'
Assert-True ($mountError -match '\*\*\*') '错误信息中的 URI 应脱敏'

# ===== 4) Dismount-BatVirtualMedia =====
# 4a) 已断开：幂等，零 POST
$script:CurlCalls.Clear()
$script:GetHandler = { param([string]$Path) [pscustomobject]@{ Id = 'CD'; Connected = $false } }
Dismount-BatVirtualMedia -Slot 'CD'
Assert-Equal 0 $script:CurlCalls.Count '已断开时不应发 POST'

# 4b) 正常断开：2xx + Location 并等待任务
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 202; Body = ''; Headers = "Location: $taskPath`r`n" }
$script:GetHandler = {
    param([string]$Path)
    if ($Path -eq $slotPath) { return [pscustomobject]@{ Id = 'CD'; Connected = $true } }
    if ($Path -eq $taskPath) { return [pscustomobject]@{ TaskState = 'Completed'; TaskStatus = 'OK' } }
    return $null
}
Dismount-BatVirtualMedia -Slot 'cd'
Assert-Equal 1 $script:CurlCalls.Count '正常断开应发一次 POST'
Assert-Equal 'POST' $script:CurlCalls[0].Method '断开应使用 POST'
Assert-True ($script:CurlCalls[0].Json -match '"VmmControlType":"Disconnect"') 'body 应为 Disconnect'

# 4c) POST 400 后复查已断开：视为成功
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 400; Body = 'already disconnected'; Headers = '' }
$script:SlotReads = 0
$script:GetHandler = {
    param([string]$Path)
    if ($Path -eq $slotPath) {
        $script:SlotReads++
        if ($script:SlotReads -eq 1) { return [pscustomobject]@{ Id = 'CD'; Connected = $true } }
        return [pscustomobject]@{ Id = 'CD'; Connected = $false }
    }
    return $null
}
$dismountError = ''
try {
    Dismount-BatVirtualMedia -Slot 'CD'
} catch {
    $dismountError = $_.Exception.Message
}
Assert-Equal '' $dismountError '400 后复查已断开应视为成功'
Assert-True ($script:SlotReads -ge 2) '400 后应复查槽位'

# ===== 5) Wait-BatTask =====
$script:GetHandler = { param([string]$Path) [pscustomobject]@{ TaskState = 'Completed'; TaskStatus = 'OK' } }
Assert-True (Wait-BatTask $taskPath 5) 'Completed/OK 应返回 true'

$script:GetHandler = { param([string]$Path) [pscustomobject]@{ TaskState = 'Exception'; TaskStatus = 'Critical' } }
Assert-True (-not (Wait-BatTask $taskPath 5)) 'Exception/Critical 应返回 false'

$script:GetHandler = { param([string]$Path) [pscustomobject]@{ TaskState = 'Running'; TaskStatus = 'OK' } }
Assert-True (-not (Wait-BatTask $taskPath 1)) '超时应返回 false'

$script:GetHandler = { param([string]$Path) [pscustomobject]@{ Id = '1' } }
Assert-True (Wait-BatTask '/' 5) '无 TaskState 的 2xx 响应应视为完成'

Assert-True (Test-Throws { Wait-BatTask '' 5 }) '空任务路径应抛错'
Assert-True (Test-Throws { Wait-BatTask 'redfish/v1/TaskService/Tasks/1' 5 }) '非 / 开头的任务路径应抛错'

# ===== 6) Initialize-BatShare =====
Assert-True (Test-Throws { Initialize-BatShare -Path (Join-Path $env:TEMP ("no-" + [guid]::NewGuid().ToString('N'))) -ShareName 'OK' -User 'x' -Password '' }) '路径不存在应抛错'
Assert-True (Test-Throws { Initialize-BatShare -Path $env:TEMP -ShareName 'bad name!' -User 'x' -Password '' }) '非法共享名应抛错'
Assert-True (Test-Throws { Initialize-BatShare -Path $env:TEMP -ShareName 'OK' -User '' -Password '' }) '空用户应抛错'

if (-not (Test-BatAdmin)) {
    Write-Host 'SKIP SMB 共享创建（需管理员权限）'
} else {
    $shareDir = Join-Path $env:TEMP ("batshare-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $shareDir -Force | Out-Null
    $shareName = 'BAT-TEST-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    try {
        $unc = Initialize-BatShare -Path $shareDir -ShareName $shareName -User $env:USERNAME -Password 'ignored' -ServerIp '127.0.0.1'
        Assert-Equal ("\\127.0.0.1\$shareName") $unc '应返回 UNC 路径'
        $share = Get-SmbShare -Name $shareName -ErrorAction Stop
        Assert-Equal ($shareDir.TrimEnd('\')) ([string]$share.Path).TrimEnd('\') '共享路径应与请求一致'

        # 同名同路径应复用而不是报错
        $unc2 = Initialize-BatShare -Path $shareDir -ShareName $shareName -User $env:USERNAME -Password 'ignored' -ServerIp '127.0.0.1'
        Assert-Equal $unc $unc2 '同名同路径共享应复用'
    } finally {
        Remove-SmbShare -Name $shareName -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $shareDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host 'test-media PASS'
exit 0

# tests/test-xorcore-adapt.ps1
# 中科可控（XorcoreBMC）适配契约测试：品牌能力、动态槽位、NFS URI、NFS 挂载/卸载、
# 固件门槛豁免、NFS 宿主进程生命周期与主流程接入。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-adapt.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
$root = Split-Path -Parent $PSScriptRoot
. "$root/scripts/Bat-Common.ps1"
. "$root/scripts/Bat-Monitor.ps1"
. "$root/scripts/Bat-Precheck.ps1"
. "$root/scripts/Bat-Media.ps1"
. "$root/scripts/Bat-Deploy-Lib.ps1"
. "$root/scripts/Bat-Report.ps1"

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

# ===== 桩：Redfish / 日志 / 休眠 =====
$script:CurlCalls = New-Object System.Collections.Generic.List[object]
$script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
$script:CurlHandler = $null
function Invoke-CurlRaw {
    param(
        [string]$Method,
        [string]$Path,
        [string]$Json = '',
        [string]$BasicCred = '',
        [string[]]$Headers = @(),
        [switch]$NoMemo
    )
    $call = [pscustomobject]@{ Method = $Method; Path = $Path; Json = $Json }
    $script:CurlCalls.Add($call)
    if ($null -ne $script:CurlHandler) { return (& $script:CurlHandler $call) }
    return $script:CurlResponse
}

$script:GetRfCalls = New-Object System.Collections.Generic.List[object]
$script:GetRfHandler = $null
function Get-Rf {
    param([string]$Path, [switch]$NoMemo)
    $script:GetRfCalls.Add([pscustomobject]@{ Path = $Path; NoMemo = [bool]$NoMemo })
    if ($null -ne $script:GetRfHandler) { return (& $script:GetRfHandler $Path ([bool]$NoMemo)) }
    return $null
}

$script:BrandName = ''
function Get-RfCurrentBrandName { return $script:BrandName }

$script:ConnectCalls = New-Object System.Collections.Generic.List[object]
function Connect-HDM {
    param(
        [string]$Base,
        [string]$User,
        [string]$Pass,
        [switch]$NoSessionCache,
        [switch]$NonInteractive,
        [switch]$Quiet
    )
    $script:ConnectCalls.Add([pscustomobject]@{ Base = $Base; User = $User })
}

function Start-Sleep {
    param([int]$Seconds = 0, [int]$Milliseconds = 0)
}

# ===== 1) 品牌能力 =====
$cap = Get-BatBrandCapabilities -BrandName 'XorcoreBMC'
Assert-Equal 'XorcoreBMC' $cap.Brand 'Xorcore 品牌名应保留'
Assert-Equal 'nfs' $cap.MediaBackend 'Xorcore 应使用 NFS 介质后端'
Assert-Equal '' $cap.MinHdm 'Xorcore 不设固件门槛'
Assert-Equal 'mediaTypes' $cap.SlotMatch 'Xorcore 应按 MediaTypes 匹配槽位'

$capLower = Get-BatBrandCapabilities -BrandName 'xorcorebmc'
Assert-Equal 'nfs' $capLower.MediaBackend '品牌匹配应大小写不敏感'
Assert-Equal 'mediaTypes' $capLower.SlotMatch '品牌匹配应大小写不敏感（槽位）'

$capH3c = Get-BatBrandCapabilities -BrandName 'H3C'
Assert-Equal 'H3C' $capH3c.Brand 'H3C 品牌名应保留'
Assert-Equal 'smb' $capH3c.MediaBackend 'H3C 保持 SMB 后端'
Assert-Equal '3.31' $capH3c.MinHdm 'H3C 保持 3.31 固件门槛'
Assert-Equal 'id' $capH3c.SlotMatch 'H3C 保持按 Id 匹配槽位'

$capUnknown = Get-BatBrandCapabilities -BrandName ''
Assert-Equal 'smb' $capUnknown.MediaBackend '空品牌应默认 SMB'
Assert-Equal '3.31' $capUnknown.MinHdm '空品牌应默认 3.31 门槛'
Assert-Equal 'id' $capUnknown.SlotMatch '空品牌应默认按 Id 匹配'

$capDell = Get-BatBrandCapabilities -BrandName 'Dell'
Assert-Equal 'smb' $capDell.MediaBackend '其他品牌应默认 SMB'
Assert-Equal 'id' $capDell.SlotMatch '其他品牌应默认按 Id 匹配'

# ===== 2) 动态槽位（mediaTypes / id）=====
function New-XorcoreVmDoc {
    param(
        [string]$Id,
        [string[]]$MediaTypes,
        [string]$Path,
        [bool]$Connected = $false,
        [bool]$Inserted = $false,
        [switch]$NoActions
    )
    $doc = [ordered]@{
        '@odata.id' = $Path
        Id          = $Id
        MediaTypes  = @($MediaTypes)
        Connected   = $Connected
        Inserted    = $Inserted
    }
    if (-not $NoActions) {
        $doc['Actions'] = [ordered]@{
            '#VirtualMedia.InsertMedia' = [ordered]@{ target = ($Path + '/Actions/VirtualMedia.InsertMedia') }
            '#VirtualMedia.EjectMedia'  = [ordered]@{ target = ($Path + '/Actions/VirtualMedia.EjectMedia') }
        }
    }
    return ($doc | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
}

$vmCollectionPath = '/redfish/v1/Managers/1/VirtualMedia'
$cdPath = '/redfish/v1/Managers/1/VirtualMedia/CD1'
$hdPath = '/redfish/v1/Managers/1/VirtualMedia/HD1'
$cdInsert = $cdPath + '/Actions/VirtualMedia.InsertMedia'
$cdEject = $cdPath + '/Actions/VirtualMedia.EjectMedia'
$hdInsert = $hdPath + '/Actions/VirtualMedia.InsertMedia'
$hdEject = $hdPath + '/Actions/VirtualMedia.EjectMedia'

$script:XorcoreDocs = @{}
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
    return $null
}

$script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
        '@odata.id' = $vmCollectionPath
        Members     = @(
            [ordered]@{ '@odata.id' = $cdPath },
            [ordered]@{ '@odata.id' = $hdPath }
        )
    } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
$script:XorcoreDocs[$cdPath] = New-XorcoreVmDoc -Id 'CD1' -MediaTypes @('CD') -Path $cdPath -Connected $true -Inserted $true
$script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath

$slots = @(Get-BatVirtualMediaSlots -SlotMatch 'mediaTypes')
Assert-Equal 2 $slots.Count 'mediaTypes 应命中 CD1/HD1 两个槽位'
$cdSlot = @($slots | Where-Object { $_.Role -eq 'CD' })
Assert-Equal 1 $cdSlot.Count '应存在 Role=CD 的槽位'
$cdSlot = $cdSlot[0]
Assert-Equal 'CD1' $cdSlot.Id 'CD 槽 Id 应为 CD1'
Assert-Equal $cdPath $cdSlot.Path 'CD 槽 Path 应为资源路径'
Assert-True ($cdSlot.Connected -eq $true) 'CD 槽 Connected 应保留'
Assert-True ($cdSlot.Inserted -eq $true) 'CD 槽 Inserted 应保留'
Assert-True (@($cdSlot.MediaTypes) -contains 'CD') 'CD 槽 MediaTypes 应保留'
Assert-Equal $cdInsert $cdSlot.InsertAction 'InsertAction 应取 Actions 中 target'
Assert-Equal $cdEject $cdSlot.EjectAction 'EjectAction 应取 Actions 中 target'

$hdSlot = @($slots | Where-Object { $_.Role -eq 'HD' })
Assert-Equal 1 $hdSlot.Count '应存在 Role=HD 的槽位'
$hdSlot = $hdSlot[0]
Assert-Equal 'HD1' $hdSlot.Id 'HD 槽 Id 应为 HD1'
Assert-True (@($hdSlot.MediaTypes) -contains 'USBStick') 'HD 槽 MediaTypes 应保留 USBStick'
Assert-Equal $hdInsert $hdSlot.InsertAction 'HD InsertAction 正确'
Assert-Equal $hdEject $hdSlot.EjectAction 'HD EjectAction 正确'

# Actions 缺失时回退到标准动作路径
$script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath -NoActions
$slotsFallback = @(Get-BatVirtualMediaSlots -SlotMatch 'mediaTypes')
$hdFallback = @($slotsFallback | Where-Object { $_.Role -eq 'HD' })[0]
Assert-Equal ($hdPath + '/Actions/VirtualMedia.InsertMedia') $hdFallback.InsertAction '缺 Actions 时 InsertAction 应回退'
Assert-Equal ($hdPath + '/Actions/VirtualMedia.EjectMedia') $hdFallback.EjectAction '缺 Actions 时 EjectAction 应回退'
$script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath

# 两角色缺一返回空数组
$script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
        '@odata.id' = $vmCollectionPath
        Members     = @([ordered]@{ '@odata.id' = $cdPath })
    } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
$missingSlots = @(Get-BatVirtualMediaSlots -SlotMatch 'mediaTypes')
Assert-Equal 0 $missingSlots.Count '缺少 HD 角色时应返回空数组'
$script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
        '@odata.id' = $vmCollectionPath
        Members     = @(
            [ordered]@{ '@odata.id' = $cdPath },
            [ordered]@{ '@odata.id' = $hdPath }
        )
    } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)

# H3C 旧形态（Id=CD/HD，无 Actions）仍按 id 命中
$h3cCdPath = '/redfish/v1/Managers/1/VirtualMedia/CD'
$h3cHdPath = '/redfish/v1/Managers/1/VirtualMedia/HD'
$h3cDocs = @{}
$h3cDocs[$vmCollectionPath] = ([ordered]@{
        '@odata.id' = $vmCollectionPath
        Members     = @(
            [ordered]@{ '@odata.id' = $h3cCdPath },
            [ordered]@{ '@odata.id' = $h3cHdPath }
        )
    } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
$h3cDocs[$h3cCdPath] = New-XorcoreVmDoc -Id 'CD' -MediaTypes @('CD') -Path $h3cCdPath -NoActions
$h3cDocs[$h3cHdPath] = New-XorcoreVmDoc -Id 'HD' -MediaTypes @('HD') -Path $h3cHdPath -NoActions
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($h3cDocs.ContainsKey($Path)) { return $h3cDocs[$Path] }
    return $null
}
$h3cSlots = @(Get-BatVirtualMediaSlots)
Assert-Equal 2 $h3cSlots.Count 'H3C 默认 id 模式应命中 CD/HD'
Assert-True (@($h3cSlots | Where-Object { $_.Role -eq 'CD' -and $_.Id -eq 'CD' }).Count -eq 1) 'H3C CD 槽 Role 应为 CD'
Assert-True (@($h3cSlots | Where-Object { $_.Role -eq 'HD' -and $_.Id -eq 'HD' }).Count -eq 1) 'H3C HD 槽 Role 应为 HD'
$h3cCd = @($h3cSlots | Where-Object { $_.Role -eq 'CD' })[0]
Assert-Equal ($h3cCdPath + '/Actions/VirtualMedia.InsertMedia') $h3cCd.InsertAction 'H3C 缺 Actions 时回退动作路径'

# 恢复 Xorcore 文档供后续用例使用
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
    return $null
}

# ===== 3) New-BatNfsUri =====
Assert-Equal 'nfs://10.0.0.110/OSDEPLOY/Kylin-Server-V10-SP3-x86_64.iso' `
    (New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName 'Kylin-Server-V10-SP3-x86_64.iso') `
    'NFS URI 格式应为 nfs://<ip>/<export>/<fileName>'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OS DEPLOY' -FileName 'a.iso' }) '导出名含空格应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName 'a b.iso' }) '文件名含空格应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName 'a/b.iso' }) '文件名含斜杠应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName '../x.iso' }) '文件名含 .. 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName '' }) '空文件名应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export '' -FileName 'a.iso' }) '空导出名应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110/evil' -Export 'OSDEPLOY' -FileName 'a.iso' }) '服务地址含斜杠应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export '.' -FileName 'a.iso' }) '导出名为 . 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export '..' -FileName 'a.iso' }) '导出名为 .. 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export '.hidden' -FileName 'a.iso' }) '导出名以点开头应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName '.' }) '文件名为 . 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName '..' }) '文件名为 .. 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OS..DEPLOY' -FileName 'a.iso' }) '导出名包含 .. 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName 'a..iso' }) '文件名包含 .. 应抛错'
Assert-Equal 'nfs://10.0.0.110/OSDEPLOY/a.b.iso' (New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName 'a.b.iso') '单个点仍应允许'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110' -Export 'OSDEPLOY' -FileName '.hidden' }) '文件名以点开头应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.110:2049' -Export 'OSDEPLOY' -FileName 'a.iso' }) '服务地址含冒号应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10..0.0.1' -Export 'OSDEPLOY' -FileName 'a.iso' }) '服务地址含 .. 应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '10.0.0.1 0' -Export 'OSDEPLOY' -FileName 'a.iso' }) '服务地址含空白应抛错'
Assert-True (Test-Throws { New-BatNfsUri -Server '' -Export 'OSDEPLOY' -FileName 'a.iso' }) '空服务地址应抛错'

# ===== 4) Mount-BatVirtualMedia（NFS 分支）=====
$nfsUri = 'nfs://10.0.0.110/OSDEPLOY/kylin.iso'

# 4a) 请求顺序：先 Eject（空 body），再 Insert（仅 Image）
$script:CurlCalls.Clear()
$script:GetRfCalls.Clear()
$script:CurlHandler = $null
$script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($Path -eq $cdPath) { return [pscustomobject]@{ Id = 'CD1'; Connected = $true } }
    return $null
}
Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotId 'CD1' -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs'
Assert-Equal 2 $script:CurlCalls.Count 'NFS 挂载应先 Eject 再 Insert 两次 POST'
Assert-Equal 'POST' $script:CurlCalls[0].Method 'Eject 应使用 POST'
Assert-Equal $cdEject $script:CurlCalls[0].Path '第一次 POST 应发往 EjectAction'
Assert-Equal '{}' ([string]$script:CurlCalls[0].Json).Trim() 'Eject body 应为 {}'
Assert-Equal 'POST' $script:CurlCalls[1].Method 'Insert 应使用 POST'
Assert-Equal $cdInsert $script:CurlCalls[1].Path '第二次 POST 应发往 InsertMedia 动作路径'
Assert-True ($script:CurlCalls[1].Json -match '"Image":"nfs://10\.0\.0\.110/OSDEPLOY/kylin\.iso"') 'Insert body 应仅含 Image'
Assert-True ($script:CurlCalls[1].Json -notmatch 'VmmControlType') 'NFS body 不得含 VmmControlType'
Assert-True ($script:CurlCalls[1].Json -notmatch 'TransferProtocolType') 'NFS body 不得含 TransferProtocolType'
Assert-True ($script:CurlCalls[1].Json -notmatch 'WriteProtected') 'NFS body 不得含 WriteProtected'
Assert-True ($script:CurlCalls[1].Json -notmatch 'MediaType') 'NFS body 不得含 MediaType'
Assert-True (@($script:GetRfCalls | Where-Object { $_.Path -eq $cdPath -and $_.NoMemo }).Count -ge 1) 'NFS 轮询应使用 -NoMemo'

# 4b) Eject 非 2xx 忽略，继续 Insert
$script:CurlCalls.Clear()
$script:CurlHandler = {
    param($call)
    if ($call.Path -eq $cdEject) { return [pscustomobject]@{ Status = 500; Body = 'eject failed'; Headers = '' } }
    return [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
}
Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs'
Assert-Equal 2 $script:CurlCalls.Count 'Eject 失败不应阻断 Insert'
Assert-Equal $cdInsert $script:CurlCalls[1].Path 'Eject 失败后仍应发 Insert'

# 4c) Eject 抛异常忽略，继续 Insert
$script:CurlCalls.Clear()
$script:CurlHandler = {
    param($call)
    if ($call.Path -eq $cdEject) { throw '连接抖动' }
    return [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
}
Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs'
Assert-Equal 2 $script:CurlCalls.Count 'Eject 异常不应阻断 Insert'

# 4d) Insert 非 2xx 抛错
$script:CurlCalls.Clear()
$script:CurlHandler = {
    param($call)
    return [pscustomobject]@{ Status = 400; Body = '{"error":"bad"}'; Headers = '' }
}
Assert-True (Test-Throws { Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' } 'HTTP 400') 'Insert 非 2xx 应抛错'

# 4e) NFS 后端拒绝非 nfs:// URI
$script:CurlCalls.Clear()
Assert-True (Test-Throws { Mount-BatVirtualMedia -Slot 'CD' -ImageUri 'cifs://u:p@10.0.0.110/OSDEPLOY/kylin.iso' -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' }) 'NFS 后端应拒绝 cifs URI'
Assert-True (Test-Throws { Mount-BatVirtualMedia -Slot 'CD' -ImageUri 'http://10.0.0.110/kylin.iso' -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' }) 'NFS 后端应拒绝 http URI'
Assert-Equal 0 $script:CurlCalls.Count 'URI 校验失败不得发请求'

# 4f) 轮询 Connected 由 false 变 true：Connected 判据成功，INFO 说明命中条件
$script:CurlCalls.Clear()
$script:GetRfCalls.Clear()
$script:CurlHandler = $null
$script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
$script:SlotPolls = 0
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($Path -eq $cdPath) {
        $script:SlotPolls++
        if ($script:SlotPolls -le 1) { return [pscustomobject]@{ Id = 'CD1'; Connected = $false } }
        return [pscustomobject]@{ Id = 'CD1'; Connected = $true }
    }
    return $null
}
$script:CapturedLogs = New-Object System.Collections.Generic.List[object]
$script:SavedWriteBatLog = (Get-Item Function:\Write-BatLog).ScriptBlock
function Write-BatLog {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [string]$Level = 'INFO',
        [string]$HostIp = '',
        [string]$LogFile = ''
    )
    $script:CapturedLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
}
try {
    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' -PollAttempts 3 -PollIntervalSec 0
} finally {
    Set-Item -Path Function:\Write-BatLog -Value $script:SavedWriteBatLog
}
Assert-True ($script:SlotPolls -ge 2) 'NFS 挂载应在 Connected=true 后停止轮询'
Assert-True (@($script:CapturedLogs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -match 'Connected=true' }).Count -ge 1) 'Connected 判据成功应记 INFO 说明命中条件'

# 4g) 始终未满足判据：超时抛错并附带最后槽位状态
$script:CurlCalls.Clear()
$script:GetRfCalls.Clear()
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($Path -eq $cdPath) { return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $false; Image = '' } }
    return $null
}
$timeoutMessage = ''
try {
    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' -PollAttempts 3 -PollIntervalSec 0
} catch {
    $timeoutMessage = $_.Exception.Message
}
Assert-True ($timeoutMessage -match '未挂载成功') 'NFS 槽位始终未满足判据应抛错'
Assert-True ($timeoutMessage -match 'Connected=false') '超时错误应带最后 Connected 状态'
Assert-True ($timeoutMessage -match 'Inserted=false') '超时错误应带最后 Inserted 状态'
Assert-True ($timeoutMessage -match 'Image=') '超时错误应带最后 Image 状态'
Assert-Equal 3 @($script:GetRfCalls | Where-Object { $_.Path -eq $cdPath }).Count '未满足判据应轮询到 PollAttempts 上限'

# 4j) 真机形态：Connected 持续 false，但 Inserted=true 且 Image 与请求一致 → 成功，INFO 说明 Inserted+Image
$script:CurlCalls.Clear()
$script:GetRfCalls.Clear()
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($Path -eq $cdPath) { return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $true; Image = $nfsUri } }
    return $null
}
$script:CapturedLogs = New-Object System.Collections.Generic.List[object]
$script:SavedWriteBatLog = (Get-Item Function:\Write-BatLog).ScriptBlock
function Write-BatLog {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [string]$Level = 'INFO',
        [string]$HostIp = '',
        [string]$LogFile = ''
    )
    $script:CapturedLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
}
$insertedImageError = ''
try {
    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' -PollAttempts 3 -PollIntervalSec 0
} catch {
    $insertedImageError = $_.Exception.Message
} finally {
    Set-Item -Path Function:\Write-BatLog -Value $script:SavedWriteBatLog
}
Assert-Equal '' $insertedImageError 'Connected=false 但 Inserted=true 且 Image 匹配应视为成功'
Assert-True (@($script:CapturedLogs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -match 'Inserted=true' -and $_.Message -match 'Image' }).Count -ge 1) 'Inserted+Image 判据成功应记 INFO 说明命中条件'

# 4k) Inserted=true 且 Image 大小写不同或为空：均视为成功
foreach ($imageVariant in @('NFS://10.0.0.110/osdeploy/KYLIN.ISO', '')) {
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($Path -eq $cdPath) { return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $true; Image = $imageVariant } }
        return $null
    }
    $variantError = ''
    try {
        Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' -PollAttempts 2 -PollIntervalSec 0
    } catch {
        $variantError = $_.Exception.Message
    }
    Assert-Equal '' $variantError ("Image='{0}' 时 Inserted=true 应视为成功" -f $imageVariant)
}

# 4l) Inserted=true 但 Image 与请求不一致：不算成功，超时抛错并带最后 Image
$script:CurlCalls.Clear()
$script:GetRfCalls.Clear()
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($Path -eq $cdPath) { return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $true; Image = 'nfs://10.0.0.110/OSDEPLOY/other.iso' } }
    return $null
}
$mismatchMessage = ''
try {
    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' -PollAttempts 3 -PollIntervalSec 0
} catch {
    $mismatchMessage = $_.Exception.Message
}
Assert-True ($mismatchMessage -match '未挂载成功') 'Inserted=true 但 Image 不匹配不应算成功'
Assert-True ($mismatchMessage -match 'Inserted=true') '不匹配错误应带最后 Inserted 状态'
Assert-True ($mismatchMessage -match 'other\.iso') '不匹配错误应带最后 Image'
Assert-Equal 3 @($script:GetRfCalls | Where-Object { $_.Path -eq $cdPath }).Count 'Image 不匹配应轮询到 PollAttempts 上限'

# 4h) NFS 挂载未传 SlotPath/SlotId：报参数错误，不得回退 H3C 固定路径
$script:CurlCalls.Clear()
Assert-True (Test-Throws { Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -ActionPath $cdInsert -EjectActionPath $cdEject -Backend 'nfs' } 'SlotPath') 'NFS 挂载未传 SlotPath/SlotId 应报参数错误'
Assert-Equal 0 $script:CurlCalls.Count '缺少槽位路径不得发请求'

# 4i) NFS 挂载未传 EjectActionPath：跳过复位并记录 WARN
$script:CurlCalls.Clear()
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($Path -eq $cdPath) { return [pscustomobject]@{ Id = 'CD1'; Connected = $true } }
    return $null
}
$script:CapturedLogs = New-Object System.Collections.Generic.List[object]
$script:SavedWriteBatLog = (Get-Item Function:\Write-BatLog).ScriptBlock
function Write-BatLog {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [string]$Level = 'INFO',
        [string]$HostIp = '',
        [string]$LogFile = ''
    )
    $script:CapturedLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
}
try {
    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $nfsUri -SlotPath $cdPath -ActionPath $cdInsert -Backend 'nfs'
} finally {
    Set-Item -Path Function:\Write-BatLog -Value $script:SavedWriteBatLog
}
Assert-Equal 1 $script:CurlCalls.Count '未传 EjectActionPath 时只应发 Insert'
Assert-Equal $cdInsert $script:CurlCalls[0].Path '未传 EjectActionPath 时直接发 Insert'
Assert-True (@($script:CapturedLogs | Where-Object { $_.Level -eq 'WARN' -and $_.Message -match '跳过复位' }).Count -ge 1) '未传 EjectActionPath 应记录跳过复位 WARN'

# ===== 5) Dismount-BatVirtualMedia（NFS 分支）=====
# 5a) 已断开：Connected=false 且 Inserted=false，幂等，零 POST
$script:CurlCalls.Clear()
$script:CurlHandler = $null
$script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $false }
}
Dismount-BatVirtualMedia -Slot 'CD' -SlotId 'CD1' -SlotPath $cdPath -ActionPath $cdEject -Backend 'nfs'
Assert-Equal 0 $script:CurlCalls.Count 'NFS 已断开（Connected=false 且 Inserted=false）时不应发 POST'

# 5b) 正常断开：Connected=true 时 POST EjectAction，body {}
$script:CurlCalls.Clear()
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    return [pscustomobject]@{ Id = 'HD1'; Connected = $true }
}
Dismount-BatVirtualMedia -Slot 'HD' -SlotId 'HD1' -SlotPath $hdPath -ActionPath $hdEject -Backend 'nfs'
Assert-Equal 1 $script:CurlCalls.Count 'NFS 断开应发一次 POST'
Assert-Equal 'POST' $script:CurlCalls[0].Method 'NFS 断开应使用 POST'
Assert-Equal $hdEject $script:CurlCalls[0].Path 'NFS 断开应发往 EjectAction'
Assert-Equal '{}' ([string]$script:CurlCalls[0].Json).Trim() 'NFS 断开 body 应为 {}'

# 5b2) 真机形态：Connected=false 但 Inserted=true 仍视为已挂载，必须发 EjectMedia POST {}
$script:CurlCalls.Clear()
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $true; Image = 'nfs://10.0.0.110/OSDEPLOY/kylin.iso' }
}
$insertedDismountError = ''
try {
    Dismount-BatVirtualMedia -Slot 'CD' -SlotId 'CD1' -SlotPath $cdPath -ActionPath $cdEject -Backend 'nfs'
} catch {
    $insertedDismountError = $_.Exception.Message
}
Assert-Equal '' $insertedDismountError 'Connected=false 且 Inserted=true 卸载应成功'
Assert-Equal 1 $script:CurlCalls.Count 'Connected=false 且 Inserted=true 时必须发 Eject POST'
Assert-Equal 'POST' $script:CurlCalls[0].Method 'Inserted=true 卸载应使用 POST'
Assert-Equal $cdEject $script:CurlCalls[0].Path 'Inserted=true 卸载应发往 EjectAction'
Assert-Equal '{}' ([string]$script:CurlCalls[0].Json).Trim() 'Inserted=true 卸载 body 应为 {}'

# 5c) 400/404/409 后复查 Connected/Inserted 均为 false：幂等成功
foreach ($code in @(400, 404, 409)) {
    $script:CurlCalls.Clear()
    $script:CurlResponse = [pscustomobject]@{ Status = $code; Body = 'already ejected'; Headers = '' }
    $script:ReadCount = 0
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        $script:ReadCount++
        if ($script:ReadCount -eq 1) { return [pscustomobject]@{ Id = 'CD1'; Connected = $true; Inserted = $true } }
        return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $false }
    }
    $dismountError = ''
    try {
        Dismount-BatVirtualMedia -Slot 'CD' -SlotPath $cdPath -ActionPath $cdEject -Backend 'nfs'
    } catch {
        $dismountError = $_.Exception.Message
    }
    Assert-Equal '' $dismountError ("HTTP {0} 后复查 Connected/Inserted 均 false 应视为成功" -f $code)
    Assert-Equal 1 $script:CurlCalls.Count ("HTTP {0} 应发一次 POST" -f $code)
    Assert-True ($script:ReadCount -ge 2) '400/404/409 后应重读 Connected/Inserted'
}

# 5c2) 真机形态 400 后复查仍 Inserted=true：不得误判幂等成功
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 400; Body = 'still inserted'; Headers = '' }
$script:ReadCount = 0
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    $script:ReadCount++
    if ($script:ReadCount -eq 1) { return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $true } }
    return [pscustomobject]@{ Id = 'CD1'; Connected = $false; Inserted = $true }
}
$stillInsertedError = ''
try {
    Dismount-BatVirtualMedia -Slot 'CD' -SlotPath $cdPath -ActionPath $cdEject -Backend 'nfs'
} catch {
    $stillInsertedError = $_.Exception.Message
}
Assert-True ($stillInsertedError -match '断开虚拟介质失败') '400 后仍 Inserted=true 应判失败'
Assert-True ($stillInsertedError -match 'HTTP 400') '失败信息应带 HTTP 状态'
Assert-True ($stillInsertedError -match 'Connected=false') '失败信息应带最后 Connected 状态'
Assert-True ($stillInsertedError -match 'Inserted=true') '失败信息应带最后 Inserted 状态'
Assert-Equal 1 $script:CurlCalls.Count '仍 Inserted=true 时也应发过一次 POST'
Assert-True ($script:ReadCount -ge 2) '400 后应重读槽位状态'

# 5d) 其余非 2xx 抛错
$script:CurlCalls.Clear()
$script:CurlResponse = [pscustomobject]@{ Status = 500; Body = 'server error'; Headers = '' }
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    return [pscustomobject]@{ Id = 'CD1'; Connected = $true }
}
Assert-True (Test-Throws { Dismount-BatVirtualMedia -Slot 'CD' -SlotPath $cdPath -ActionPath $cdEject -Backend 'nfs' } 'HTTP 500') 'NFS 断开非 2xx 应抛错'

# 5e) NFS 卸载未传 SlotPath/SlotId：报参数错误
Assert-True (Test-Throws { Dismount-BatVirtualMedia -Slot 'CD' -ActionPath $cdEject -Backend 'nfs' } 'SlotPath') 'NFS 卸载未传 SlotPath/SlotId 应报参数错误'

# ===== 6) Invoke-BatPrecheck：Xorcore 固件 3.30 不拦截，H3C 仍拦截 =====
$script:BrandName = 'XorcoreBMC'
$script:ConnectCalls.Clear()
$script:XorcoreDocs['/redfish/v1/Managers/1'] = ([ordered]@{ Id = '1'; FirmwareVersion = '3.30' } | ConvertTo-Json | ConvertFrom-Json)
$script:XorcoreDocs['/redfish/v1/Systems/1'] = ([ordered]@{ Id = '1'; PowerState = 'On' } | ConvertTo-Json | ConvertFrom-Json)
$script:XorcoreDocs['/redfish/v1/Systems/1/Storage'] = ([ordered]@{ Members = @() } | ConvertTo-Json -Depth 5 | ConvertFrom-Json)
$script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
        '@odata.id' = $vmCollectionPath
        Members     = @(
            [ordered]@{ '@odata.id' = $cdPath },
            [ordered]@{ '@odata.id' = $hdPath }
        )
    } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
$script:XorcoreDocs[$cdPath] = New-XorcoreVmDoc -Id 'CD1' -MediaTypes @('CD') -Path $cdPath
$script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath
$script:GetRfHandler = {
    param([string]$Path, [bool]$NoMemo)
    if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
    return $null
}

$preXor = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ ip = '10.0.0.10' }) `
    -Credential @{ user = 'admin'; pass = 'pw' } `
    -FirmwareConfig @{ minHdm = '3.31'; onUnsupported = 'gate' }
Assert-True $preXor.Ok ("Xorcore 固件 3.30 不应被门槛拦截：{0}" -f $preXor.Reason)
Assert-Equal '' $preXor.Reason 'Xorcore 预检成功时 Reason 应为空'
Assert-Equal '3.30' $preXor.Firmware '仍应记录实际固件版本'
Assert-Equal 'XorcoreBMC' $preXor.Brand '预检应带 Brand'
Assert-Equal 'nfs' $preXor.MediaBackend '预检应带 MediaBackend=nfs'
Assert-Equal 'mediaTypes' $preXor.SlotMatch '预检应带 SlotMatch=mediaTypes'
Assert-Equal 2 @($preXor.Slots).Count '预检应按 mediaTypes 命中 CD1/HD1'
Assert-True (@($preXor.Slots | Where-Object { $_.Role -eq 'CD' -and $_.Id -eq 'CD1' }).Count -eq 1) '预检 CD 槽应为 CD1'
Assert-True (@($preXor.Slots | Where-Object { $_.Role -eq 'HD' -and $_.Id -eq 'HD1' }).Count -eq 1) '预检 HD 槽应为 HD1'
Assert-True (@($script:ConnectCalls | Where-Object { $_.Base -eq 'https://10.0.0.10' }).Count -eq 1) '预检应连接 https://<ip>'

$script:BrandName = 'H3C'
$preH3c = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ ip = '10.0.0.10' }) `
    -Credential @{ user = 'admin'; pass = 'pw' } `
    -FirmwareConfig @{ minHdm = '3.31'; onUnsupported = 'gate' }
Assert-True (-not $preH3c.Ok) 'H3C 固件 3.30 仍应被门槛拦截'
Assert-True ($preH3c.Reason -match '^FIRMWARE_TOO_OLD:') 'H3C 应报 FIRMWARE_TOO_OLD'
Assert-Equal 'H3C' $preH3c.Brand 'H3C 预检应带 Brand=H3C'
Assert-Equal 'smb' $preH3c.MediaBackend 'H3C 预检应带 MediaBackend=smb'
Assert-Equal 'id' $preH3c.SlotMatch 'H3C 预检应带 SlotMatch=id'
Assert-Equal 0 @($preH3c.Slots).Count 'id 模式不应命中 CD1/HD1'

# ===== 7) Start-BatNfsHost / Stop-BatNfsHost =====
$script:StartProcessCalls = New-Object System.Collections.Generic.List[object]
$script:StartProcessHandler = $null
function Start-Process {
    param(
        [string]$FilePath,
        [object]$ArgumentList = $null,
        [switch]$PassThru,
        [string]$WindowStyle = ''
    )
    $argItems = @()
    if ($null -ne $ArgumentList) { $argItems = @($ArgumentList) }
    $script:StartProcessCalls.Add([pscustomobject]@{
            FilePath   = $FilePath
            Arguments  = $argItems
            WindowStyle = $WindowStyle
            PassThru   = [bool]$PassThru
        })
    if ($null -ne $script:StartProcessHandler) { return (& $script:StartProcessHandler $FilePath $argItems) }
    return $null
}

function New-FakeProcess {
    param(
        [bool]$HasExited = $false,
        [int]$ExitCode = 0,
        [switch]$KillThrows
    )
    $obj = New-Object psobject
    $obj | Add-Member -MemberType NoteProperty -Name HasExited -Value $HasExited
    $obj | Add-Member -MemberType NoteProperty -Name ExitCode -Value $ExitCode
    $obj | Add-Member -MemberType NoteProperty -Name KillCount -Value 0
    if ($KillThrows) {
        $obj | Add-Member -MemberType ScriptMethod -Name Kill -Value { throw 'kill failed' }
    } else {
        $obj | Add-Member -MemberType ScriptMethod -Name Kill -Value { $this.HasExited = $true; $this.KillCount = [int]$this.KillCount + 1 }
    }
    $obj | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param([int]$Milliseconds = 0) return $true }
    return $obj
}

$tmp = Join-Path $env:TEMP ('batxor-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    $exePath = Join-Path $tmp 'Aoto-DevOps-Gui.exe'
    Set-Content -LiteralPath $exePath -Value 'dummy' -Encoding ASCII
    $rootDir = Join-Path $tmp 'share root'
    New-Item -ItemType Directory -Path $rootDir -Force | Out-Null
    $readyFile = Join-Path $tmp 'nfs-ready-10.0.0.10.json'
    $logFile = Join-Path $tmp 'nfs-10.0.0.10.log'

    # 7a) 成功：参数形式 --key="value"，返回 Process/ReadyFile
    $script:StartProcessCalls.Clear()
    $script:FakeProcess = New-FakeProcess
    $script:StartProcessHandler = {
        param($FilePath, $Arguments)
        $readyArg = @($Arguments | Where-Object { $_ -like '--ready-file=*' })[0]
        $readyPath = ([string]$readyArg).Substring('--ready-file='.Length).Trim('"')
        [System.IO.File]::WriteAllText($readyPath, '{"status":"ready","port":2049,"mountPort":20048,"rpcbindPort":111,"export":"OSDEPLOY"}', (New-Object System.Text.UTF8Encoding($false)))
        return $script:FakeProcess
    }
    $hostResult = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
        -BindIp '10.0.0.110' -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    Assert-Equal $readyFile $hostResult.ReadyFile '应返回 ReadyFile'
    Assert-True ($null -ne $hostResult.Process) '应返回 Process'
    Assert-Equal 1 $script:StartProcessCalls.Count '应启动一次子进程'
    $spCall = $script:StartProcessCalls[0]
    Assert-Equal $exePath $spCall.FilePath '应启动指定 exe'
    $argsText = @($spCall.Arguments) -join ' '
    Assert-True ($argsText -match '(^|\s)--nfs-server(\s|$)') '参数应包含 --nfs-server'
    Assert-True ($argsText.Contains('--root="' + $rootDir + '"')) '--root 参数应带引号（兼容空格路径）'
    Assert-True ($argsText.Contains('--export="OSDEPLOY"')) '应传 --export'
    Assert-True ($argsText.Contains('--allow="10.0.0.10"')) '应传 --allow'
    Assert-True ($argsText.Contains('--bind="10.0.0.110"')) '应传 --bind'
    Assert-True ($argsText.Contains('--ready-file="' + $readyFile + '"')) '应传 --ready-file'
    Assert-True ($argsText.Contains('--log-file="' + $logFile + '"')) '应传 --log-file'
    Assert-Equal 0 $script:FakeProcess.KillCount '成功路径不应终止子进程'
    Stop-BatNfsHost -Process $hostResult.Process
    Assert-Equal 1 $script:FakeProcess.KillCount 'Stop-BatNfsHost 应终止进程'

    # 7b) ready 文件 status=error：抛错含 message、ready/日志路径与日志末尾，且终止子进程
    'line-1' | Set-Content -LiteralPath $logFile -Encoding UTF8
    'bind port 2049 failed: address in use' | Add-Content -LiteralPath $logFile -Encoding UTF8
    $script:FakeProcess = New-FakeProcess
    $script:StartProcessHandler = {
        param($FilePath, $Arguments)
        $readyArg = @($Arguments | Where-Object { $_ -like '--ready-file=*' })[0]
        $readyPath = ([string]$readyArg).Substring('--ready-file='.Length).Trim('"')
        [System.IO.File]::WriteAllText($readyPath, '{"status":"error","message":"端口 2049 被占用"}', (New-Object System.Text.UTF8Encoding($false)))
        return $script:FakeProcess
    }
    $errorMessage = ''
    try {
        $null = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
            -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    } catch {
        $errorMessage = $_.Exception.Message
    }
    Assert-True ($errorMessage -match '端口 2049 被占用') 'status=error 应抛出 message'
    Assert-True ($errorMessage.Contains($readyFile)) '失败信息应包含 ready 文件路径'
    Assert-True ($errorMessage.Contains($logFile)) '失败信息应包含日志文件路径'
    Assert-True ($errorMessage -match 'bind port 2049 failed') '失败信息应附日志末尾若干行'
    Assert-True ($script:FakeProcess.KillCount -ge 1) 'status=error 必须终止子进程'

    # 7c) 进程提前退出：抛错且含退出码
    $script:FakeProcess = New-FakeProcess -HasExited $true -ExitCode 7
    $script:StartProcessHandler = { param($FilePath, $Arguments) return $script:FakeProcess }
    $exitMessage = ''
    try {
        $null = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
            -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    } catch {
        $exitMessage = $_.Exception.Message
    }
    Assert-True ($exitMessage -match '提前退出') '进程提前退出应抛错'
    Assert-True ($exitMessage -match '7') '错误信息应包含退出码'

    # 7c2) ready 文件出现但子进程已退出：按失败处理并带日志详情
    'ready-but-exited marker' | Add-Content -LiteralPath $logFile -Encoding UTF8
    $script:FakeProcess = New-FakeProcess -HasExited $true -ExitCode 9
    $script:StartProcessHandler = {
        param($FilePath, $Arguments)
        $readyArg = @($Arguments | Where-Object { $_ -like '--ready-file=*' })[0]
        $readyPath = ([string]$readyArg).Substring('--ready-file='.Length).Trim('"')
        [System.IO.File]::WriteAllText($readyPath, '{"status":"ready","port":2049}', (New-Object System.Text.UTF8Encoding($false)))
        return $script:FakeProcess
    }
    $readyExitMessage = ''
    try {
        $null = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
            -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    } catch {
        $readyExitMessage = $_.Exception.Message
    }
    Assert-True ($readyExitMessage -match '提前退出') 'ready 出现但进程已退出应按失败处理'
    Assert-True ($readyExitMessage -match '9') '错误应带退出码'
    Assert-True ($readyExitMessage.Contains($readyFile)) '失败信息应带 ready 路径'
    Assert-True ($readyExitMessage.Contains($logFile)) '失败信息应带日志路径'
    Assert-True ($readyExitMessage -match 'ready-but-exited marker') '失败信息应附日志末尾'

    # 7d) 旧 ready 文件不得误判；超时必须终止子进程
    [System.IO.File]::WriteAllText($readyFile, '{"status":"ready","port":2049}', (New-Object System.Text.UTF8Encoding($false)))
    $script:FakeProcess = New-FakeProcess
    $script:StartProcessHandler = { param($FilePath, $Arguments) return $script:FakeProcess }
    $timeoutMessage = ''
    try {
        $null = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
            -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 1
    } catch {
        $timeoutMessage = $_.Exception.Message
    }
    Assert-True ($timeoutMessage -match '超时') '等待就绪超时应抛错（旧 ready 文件不得误判）'
    Assert-True ($script:FakeProcess.KillCount -ge 1) '超时必须终止子进程'

    # 7e) 缺少宿主程序：不发 Start-Process
    $script:StartProcessCalls.Clear()
    Assert-True (Test-Throws { Start-BatNfsHost -ExePath (Join-Path $tmp 'missing.exe') -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' -ReadyFile $readyFile }) '缺少宿主程序应抛错'
    Assert-Equal 0 $script:StartProcessCalls.Count '缺少宿主程序不得启动进程'

    # 7f) Stop-BatNfsHost：已退出不 Kill；Kill 异常吞掉
    $exitedProcess = New-FakeProcess -HasExited $true
    Stop-BatNfsHost -Process $exitedProcess
    Assert-Equal 0 $exitedProcess.KillCount '已退出进程不应再 Kill'
    Stop-BatNfsHost -Process $null
    $faultyProcess = New-FakeProcess -KillThrows
    Stop-BatNfsHost -Process $faultyProcess
    Assert-True $true 'Stop-BatNfsHost 应吞掉 Kill 异常'

    # 7g) NFS 宿主命名互斥：Start→Stop→Start 可成功；后台进程在 Stop 前阻塞等待
    $script:StartProcessCalls.Clear()
    $script:FakeProcess = New-FakeProcess
    $script:StartProcessHandler = {
        param($FilePath, $Arguments)
        $readyArg = @($Arguments | Where-Object { $_ -like '--ready-file=*' })[0]
        $readyPath = ([string]$readyArg).Substring('--ready-file='.Length).Trim('"')
        [System.IO.File]::WriteAllText($readyPath, '{"status":"ready","port":2049}', (New-Object System.Text.UTF8Encoding($false)))
        return $script:FakeProcess
    }
    $script:CapturedLogs = New-Object System.Collections.Generic.List[object]
    $script:SavedWriteBatLog = (Get-Item Function:\Write-BatLog).ScriptBlock
    function Write-BatLog {
        param(
            [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
            [string]$Level = 'INFO',
            [string]$HostIp = '',
            [string]$LogFile = ''
        )
        $script:CapturedLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
    }
    try {
        $hold1 = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
            -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    } finally {
        Set-Item -Path Function:\Write-BatLog -Value $script:SavedWriteBatLog
    }
    Assert-True (@($script:CapturedLogs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -match '等待 NFS 宿主互斥体' }).Count -ge 1) '阻塞等待互斥体前应记 INFO'
    Assert-True ($null -ne $script:BatNfsHostMutex) '启动成功后应持有 NFS 宿主互斥体'
    Stop-BatNfsHost -Process $hold1.Process
    Assert-True ($null -eq $script:BatNfsHostMutex) 'Stop 后应释放 NFS 宿主互斥体'
    $script:FakeProcess = New-FakeProcess
    $hold2 = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
        -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    Assert-True ($null -ne $hold2.Process) '释放互斥体后应可再次启动 NFS 宿主'
    Stop-BatNfsHost -Process $hold2.Process
    Assert-Equal 2 $script:StartProcessCalls.Count 'Start→Stop→Start 应启动两次'

    $script:FakeProcess = New-FakeProcess
    $script:StartProcessHandler = {
        param($FilePath, $Arguments)
        $readyArg = @($Arguments | Where-Object { $_ -like '--ready-file=*' })[0]
        $readyPath = ([string]$readyArg).Substring('--ready-file='.Length).Trim('"')
        [System.IO.File]::WriteAllText($readyPath, '{"status":"ready","port":2049}', (New-Object System.Text.UTF8Encoding($false)))
        return $script:FakeProcess
    }
    $holder = Start-BatNfsHost -ExePath $exePath -Root $rootDir -Export 'OSDEPLOY' -AllowIp '10.0.0.10' `
        -ReadyFile $readyFile -LogFile $logFile -TimeoutSec 5
    $job = $null
    $jobMarker = Join-Path $tmp 'nfs-job-started.txt'
    $batCommonPath = Join-Path $root 'scripts\Bat-Common.ps1'
    $batMediaPath = Join-Path $root 'scripts\Bat-Media.ps1'
    try {
        $job = Start-Job -ScriptBlock {
            param($Common, $Lib, $Exe, $ShareRoot, $Ready, $Marker)
            . $Common
            . $Lib
            [System.IO.File]::WriteAllText($Marker, 'started')
            try {
                $r = Start-BatNfsHost -ExePath $Exe -Root $ShareRoot -Export 'OSDEPLOY' -AllowIp '10.0.0.10' -ReadyFile $Ready -TimeoutSec 5
                return 'STARTED'
            } catch {
                return ('ERR:' + $_.Exception.Message)
            }
        } -ArgumentList $batCommonPath, $batMediaPath, $exePath, $rootDir, $readyFile, $jobMarker
        $waitDeadline = (Get-Date).AddSeconds(10)
        while (-not (Test-Path -LiteralPath $jobMarker) -and (Get-Date) -lt $waitDeadline) {
            [System.Threading.Thread]::Sleep(100)
        }
        Assert-True (Test-Path -LiteralPath $jobMarker) '后台 job 应已开始执行'
        [System.Threading.Thread]::Sleep(500)
        Assert-Equal 'Running' ([string]$job.State) '持有互斥体期间第二个 Start 应阻塞等待'
        Assert-True (Test-Path -LiteralPath $readyFile) '等待互斥期间不得删除持有者的 ready 文件'
        Stop-BatNfsHost -Process $holder.Process
        $null = $job | Wait-Job -Timeout 15
        Assert-True ([string]$job.State -ne 'Running') '释放互斥体后后台 Start 应继续执行'
        $jobOut = @(Receive-Job -Job $job -ErrorAction SilentlyContinue) -join "`n"
        Assert-True ($jobOut -match '启动 NFS 宿主进程失败') ("后台 Start 获取互斥体后应尝试启动 exe 并报错，实际：{0}" -f $jobOut)
    } finally {
        Stop-BatNfsHost -Process $holder.Process
        if ($null -ne $job) {
            try { Stop-Job -Job $job -ErrorAction SilentlyContinue } catch { }
            try { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue } catch { }
        }
    }
    Assert-Equal 0 @(Get-Job -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ }).Count '互斥测试后不应残留后台 Job'

    # 7.5) Resolve-BatNfsHostExe：显式路径、脚本目录、scripts 目录、当前目录与帮助文案
    $resolveRoot = Join-Path $tmp 'resolve-root'
    New-Item -ItemType Directory -Path (Join-Path $resolveRoot 'scripts') -Force | Out-Null
    $autoExeRoot = Join-Path $resolveRoot 'Aoto-DevOps-Gui.exe'
    Set-Content -LiteralPath $autoExeRoot -Value 'dummy' -Encoding ASCII
    Assert-Equal ([System.IO.Path]::GetFullPath($autoExeRoot)) (Resolve-BatNfsHostExe -ProjectRoot $resolveRoot) '应优先在脚本目录找到 Aoto-DevOps-Gui.exe'

    $resolveRoot2 = Join-Path $tmp 'resolve-root2'
    New-Item -ItemType Directory -Path (Join-Path $resolveRoot2 'scripts') -Force | Out-Null
    $autoExeScripts = Join-Path $resolveRoot2 'scripts\AotoDevOpsGui.exe'
    Set-Content -LiteralPath $autoExeScripts -Value 'dummy' -Encoding ASCII
    Assert-Equal ([System.IO.Path]::GetFullPath($autoExeScripts)) (Resolve-BatNfsHostExe -ProjectRoot $resolveRoot2) '脚本目录无 exe 时应在 scripts 目录找到兼容名'

    $explicitDir = Join-Path $tmp 'explicit-exe'
    New-Item -ItemType Directory -Path $explicitDir -Force | Out-Null
    $explicitExe = Join-Path $explicitDir 'custom-nfs-host.exe'
    Set-Content -LiteralPath $explicitExe -Value 'dummy' -Encoding ASCII
    Assert-Equal ([System.IO.Path]::GetFullPath($explicitExe)) (Resolve-BatNfsHostExe -ExplicitPath $explicitExe -ProjectRoot $resolveRoot) '显式路径存在时应优先使用'
    Assert-Equal ([System.IO.Path]::GetFullPath($autoExeRoot)) (Resolve-BatNfsHostExe -ExplicitPath (Join-Path $tmp 'missing.exe') -ProjectRoot $resolveRoot) '显式路径不存在时应回退自动查找'

    $emptyRoot = Join-Path $tmp 'empty-root'
    New-Item -ItemType Directory -Path $emptyRoot -Force | Out-Null
    $cwdDir = Join-Path $tmp 'cwd-root'
    New-Item -ItemType Directory -Path $cwdDir -Force | Out-Null
    $savedCwd = (Get-Location).Path
    Set-Location -LiteralPath $cwdDir
    try {
        Assert-Equal '' (Resolve-BatNfsHostExe -ProjectRoot $emptyRoot) '脚本目录与 scripts 目录都找不到时应返回空'
        $cwdExe = Join-Path $cwdDir 'Aoto-DevOps-Gui.exe'
        Set-Content -LiteralPath $cwdExe -Value 'dummy' -Encoding ASCII
        Assert-Equal ([System.IO.Path]::GetFullPath($cwdExe)) (Resolve-BatNfsHostExe -ProjectRoot $emptyRoot) '脚本目录无 exe 时应回退当前目录'
    } finally {
        Set-Location -LiteralPath $savedCwd
    }

    $helpText = (Show-BatHelp | Out-String)
    Assert-True ($helpText -match '-NfsHostExe') '帮助应列出 -NfsHostExe'
    Assert-True ($helpText -match 'Aoto-DevOps-Gui\.exe') '帮助应说明 NFS 宿主 exe 名称'

    # 7.6) Invoke-BatCleanup：Xorcore 走 NFS 槽位卸载，单槽失败不阻断其余槽位与引导回落；SMB 保持原逻辑
    $cleanupShare = Join-Path $tmp 'cleanup-share'
    New-Item -ItemType Directory -Path $cleanupShare -Force | Out-Null
    $cleanupPlan = [pscustomobject]@{
        planId          = 'xorcore-plan'
        credentialsFile = (Join-Path $tmp 'cleanup-cred.json')
        share           = [pscustomobject]@{ path = $cleanupShare }
        path            = (Join-Path $tmp 'cleanup-plan.json')
        hosts           = @([pscustomobject]@{
                ip             = '10.0.0.10'
                allowed        = $true
                allowReinstall = $true
                bmcCredRef     = '10.0.0.10'
                state          = 'DISCOVERED'
                attempts       = 0
                reason         = ''
            })
    }
    function Read-BatCredentials {
        param([string]$Path)
        return @{ '10.0.0.10' = @{ user = 'bu'; pass = 'bp' } }
    }
    function Disconnect-HDM { }
    $script:CleanupResetCount = 0
    function Invoke-BatBootOverrideReset {
        param([string]$SystemPath = '/redfish/v1/Systems/1')
        $script:CleanupResetCount++
        return $true
    }
    $script:BrandName = 'XorcoreBMC'
    # 真机形态：Connected 持续 false，但 Inserted=true；cleanup 必须仍真正发 Eject
    $script:XorcoreDocs[$cdPath] = New-XorcoreVmDoc -Id 'CD1' -MediaTypes @('CD') -Path $cdPath -Connected $false -Inserted $true
    $script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath -Connected $false -Inserted $true
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
        return $null
    }
    $answerFile = Join-Path $cleanupShare 'answer-xorcore-plan-10.0.0.10.img'
    'dummy' | Set-Content -LiteralPath $answerFile -Encoding UTF8
    $script:CurlCalls.Clear()
    $script:CurlHandler = $null
    $script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
    $script:CleanupResetCount = 0
    $cleanupNfs = Invoke-BatCleanup -Plan $cleanupPlan
    Assert-Equal 1 $cleanupNfs.Cleaned 'Xorcore cleanup 应清理成功 1 台'
    Assert-Equal 0 $cleanupNfs.Failed 'Xorcore cleanup 不应有失败'
    Assert-True (-not (Test-Path -LiteralPath $answerFile)) 'cleanup 应删除应答盘'
    Assert-Equal 2 $script:CurlCalls.Count 'Xorcore cleanup 应对 CD/HD 各发一次 Eject'
    Assert-Equal $cdEject $script:CurlCalls[0].Path 'Xorcore cleanup 应先 Eject CD1'
    Assert-Equal $hdEject $script:CurlCalls[1].Path 'Xorcore cleanup 应再 Eject HD1'
    Assert-Equal '{}' ([string]$script:CurlCalls[0].Json).Trim() 'Xorcore cleanup Eject body 应为 {}'
    Assert-Equal 1 $script:CleanupResetCount 'Xorcore cleanup 应清理引导回落'

    'dummy' | Set-Content -LiteralPath $answerFile -Encoding UTF8
    $script:CurlCalls.Clear()
    $script:CurlHandler = {
        param($call)
        if ($call.Path -eq $cdEject) { return [pscustomobject]@{ Status = 500; Body = 'cd fail'; Headers = '' } }
        return [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
    }
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
        return $null
    }
    $script:CleanupResetCount = 0
    $cleanupPartial = Invoke-BatCleanup -Plan $cleanupPlan
    Assert-Equal 0 $cleanupPartial.Cleaned '单槽失败不应计为清理成功'
    Assert-Equal 1 $cleanupPartial.Failed '单槽失败应计入 Failed'
    Assert-Equal 2 $script:CurlCalls.Count 'CD 失败后仍应尝试 HD'
    Assert-Equal $cdEject $script:CurlCalls[0].Path '先尝试 CD'
    Assert-Equal $hdEject $script:CurlCalls[1].Path 'CD 失败不阻断 HD'
    Assert-Equal 1 $script:CleanupResetCount '单槽失败仍应清理引导回落'
    $cleanupPartialResult = @($cleanupPartial.Results)[0]
    Assert-Equal 'FAILED(CLEANUP_FAILED)' ([string]$cleanupPartialResult.State) '单槽失败状态应为 FAILED(CLEANUP_FAILED)'
    Assert-True ([string]$cleanupPartialResult.Reason -match '收尾卸载失败') '失败原因应汇总槽位错误'

    $script:BrandName = 'H3C'
    'dummy' | Set-Content -LiteralPath $answerFile -Encoding UTF8
    $script:CurlCalls.Clear()
    $script:CurlHandler = $null
    $script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($Path -eq '/redfish/v1/Managers/1/VirtualMedia/CD' -or $Path -eq '/redfish/v1/Managers/1/VirtualMedia/HD') {
            return [pscustomobject]@{ Id = 'X'; Connected = $true }
        }
        return $null
    }
    $script:CleanupResetCount = 0
    $cleanupSmb = Invoke-BatCleanup -Plan $cleanupPlan
    Assert-Equal 1 $cleanupSmb.Cleaned 'SMB cleanup 回归应成功'
    Assert-Equal 0 $cleanupSmb.Failed 'SMB cleanup 回归不应失败'
    Assert-Equal 2 $script:CurlCalls.Count 'SMB cleanup 应发 CD/HD 两次 Disconnect'
    Assert-Equal '/redfish/v1/Managers/1/VirtualMedia/CD' $script:CurlCalls[0].Path 'SMB cleanup 保持固定 CD 路径'
    Assert-Equal '/redfish/v1/Managers/1/VirtualMedia/HD' $script:CurlCalls[1].Path 'SMB cleanup 保持固定 HD 路径'
    Assert-True ($script:CurlCalls[0].Json -match 'VmmControlType') 'SMB cleanup 保持 VmmControlType 请求体'
    Assert-Equal 1 $script:CleanupResetCount 'SMB cleanup 应清理引导回落'

    # 7.6b) 清理容错：只有一个槽位存在（严格模式返回 @()）时仍逐个 Eject 已存在槽位（真机形态 Connected=false + Inserted=true）
    $script:BrandName = 'XorcoreBMC'
    $script:XorcoreDocs[$cdPath] = New-XorcoreVmDoc -Id 'CD1' -MediaTypes @('CD') -Path $cdPath -Connected $false -Inserted $true
    $script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath -Connected $false -Inserted $true
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
        return $null
    }
    $script:CurlHandler = $null
    $script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }

    # 只有 CD1
    $script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
            '@odata.id' = $vmCollectionPath
            Members     = @([ordered]@{ '@odata.id' = $cdPath })
        } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    Assert-Equal 0 @(Get-BatVirtualMediaSlots -SlotMatch 'mediaTypes').Count '缺 HD 时严格模式应返回空数组'
    $script:CurlCalls.Clear()
    $script:CleanupResetCount = 0
    $cleanupOnlyCd = Invoke-BatCleanup -Plan $cleanupPlan
    Assert-Equal 1 $cleanupOnlyCd.Cleaned '仅 CD1 存在时 cleanup 应成功'
    Assert-Equal 0 $cleanupOnlyCd.Failed '仅 CD1 存在时 cleanup 不应失败'
    Assert-Equal 1 $script:CurlCalls.Count '仅 CD1 存在时应只 Eject CD1'
    Assert-Equal $cdEject $script:CurlCalls[0].Path '仅 CD1 存在时应 Eject CD1 动作'
    Assert-Equal 1 $script:CleanupResetCount '仅 CD1 存在时仍应清理引导回落'

    # 只有 HD1
    $script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
            '@odata.id' = $vmCollectionPath
            Members     = @([ordered]@{ '@odata.id' = $hdPath })
        } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    Assert-Equal 0 @(Get-BatVirtualMediaSlots -SlotMatch 'mediaTypes').Count '缺 CD 时严格模式应返回空数组'
    $script:CurlCalls.Clear()
    $script:CleanupResetCount = 0
    $cleanupOnlyHd = Invoke-BatCleanup -Plan $cleanupPlan
    Assert-Equal 1 $cleanupOnlyHd.Cleaned '仅 HD1 存在时 cleanup 应成功'
    Assert-Equal 0 $cleanupOnlyHd.Failed '仅 HD1 存在时 cleanup 不应失败'
    Assert-Equal 1 $script:CurlCalls.Count '仅 HD1 存在时应只 Eject HD1'
    Assert-Equal $hdEject $script:CurlCalls[0].Path '仅 HD1 存在时应 Eject HD1 动作'
    Assert-Equal 1 $script:CleanupResetCount '仅 HD1 存在时仍应清理引导回落'

    # 无任何槽位：仍清理引导回落并报告失败
    $script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
            '@odata.id' = $vmCollectionPath
            Members     = @()
        } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    $script:CurlCalls.Clear()
    $script:CleanupResetCount = 0
    $cleanupNoSlots = Invoke-BatCleanup -Plan $cleanupPlan
    Assert-Equal 0 $cleanupNoSlots.Cleaned '无槽位时 cleanup 不应成功'
    Assert-Equal 1 $cleanupNoSlots.Failed '无槽位时 cleanup 应失败'
    Assert-Equal 0 $script:CurlCalls.Count '无槽位时不应发 Eject 请求'
    Assert-Equal 1 $script:CleanupResetCount '无槽位时仍应清理引导回落'
    Assert-Equal 'FAILED(CLEANUP_FAILED)' ([string]@($cleanupNoSlots.Results)[0].State) '无槽位时状态应为 FAILED(CLEANUP_FAILED)'
    Assert-True ([string]@($cleanupNoSlots.Results)[0].Reason -match '未发现 CD/HD 虚拟介质槽位') '无槽位失败原因应说明缺少槽位'

    # 恢复双槽位供后续用例
    $script:XorcoreDocs[$vmCollectionPath] = ([ordered]@{
            '@odata.id' = $vmCollectionPath
            Members     = @(
                [ordered]@{ '@odata.id' = $cdPath },
                [ordered]@{ '@odata.id' = $hdPath }
            )
        } | ConvertTo-Json -Depth 8 | ConvertFrom-Json)

    # ===== 7.7) Wait-BatInstallComplete：无 BootProgress 回退判定（XorcoreBMC）=====
    # 真机事实：XorcoreBMC 3.30 的 /redfish/v1/Systems/1 不返回 BootProgress；
    # AuditLog 条目只有 EventTimestamp 稳定（Created 每次读取都变，严禁使用）。
    $script:WaitLogs = New-Object System.Collections.Generic.List[object]
    $script:SavedWaitWriteBatLog = (Get-Item Function:\Write-BatLog).ScriptBlock
    function Write-BatLog {
        param(
            [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
            [string]$Level = 'INFO',
            [string]$HostIp = '',
            [string]$LogFile = ''
        )
        $script:WaitLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
    }

    function New-WaitAuditEntry {
        param(
            [string]$EventTimestamp,
            [string]$Message = 'BIOS POST complete',
            [string]$Created = '2026-12-27T10:00:00Z',
            [string]$Severity = 'OK'
        )
        return [pscustomobject]@{
            EventTimestamp = $EventTimestamp
            Message        = $Message
            Severity       = $Severity
            Created        = $Created
        }
    }

    function New-WaitSystemDoc {
        param(
            [string]$PowerState = 'On',
            [string]$Override = 'Disabled',
            [switch]$NoBoot,
            [switch]$WithBootProgress,
            [string]$BootProgressLastState = 'OSRunning'
        )
        $doc = [ordered]@{ PowerState = $PowerState }
        if (-not $NoBoot) {
            $doc['Boot'] = [ordered]@{
                BootSourceOverrideEnabled = $Override
                BootSourceOverrideTarget  = 'Cd'
            }
        }
        if ($WithBootProgress) {
            $doc['BootProgress'] = [ordered]@{ LastState = $BootProgressLastState }
        }
        return ($doc | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
    }

    $script:WaitAuditCollectionPath = '/redfish/v1/Managers/1/LogServices/AuditLog/Entries'
    $script:WaitSystemDoc = $null
    $script:WaitSnapshots = @()
    $script:WaitCollectionReads = 0
    $script:WaitSnapshotIndex = -1
    $script:WaitFailCollectionReads = 0
    $script:WaitFailEntryPath = ''

    $script:WaitGetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($Path -eq '/redfish/v1/Systems/1') { return $script:WaitSystemDoc }
        if ($Path -eq $script:WaitAuditCollectionPath) {
            $script:WaitCollectionReads++
            if ($script:WaitCollectionReads -le $script:WaitFailCollectionReads) { throw '模拟 AuditLog 集合读取失败' }
            if (@($script:WaitSnapshots).Count -eq 0) { return [pscustomobject]@{ Members = @() } }
            $script:WaitSnapshotIndex++
            $idx = [Math]::Min($script:WaitSnapshotIndex, @($script:WaitSnapshots).Count - 1)
            $snap = @($script:WaitSnapshots[$idx].Entries)
            $members = @()
            for ($i = 0; $i -lt $snap.Count; $i++) {
                $members += [pscustomobject]@{ '@odata.id' = ("/redfish/v1/Managers/1/LogServices/AuditLog/Entries/s{0}e{1}" -f $idx, $i) }
            }
            return [pscustomobject]@{ Members = $members }
        }
        if ($Path -match '/AuditLog/Entries/s(\d+)e(\d+)$') {
            if (-not [string]::IsNullOrEmpty($script:WaitFailEntryPath) -and $Path -eq $script:WaitFailEntryPath) {
                throw '模拟 AuditLog 条目 404'
            }
            $sIdx = [int]$Matches[1]
            $eIdx = [int]$Matches[2]
            $snap = @($script:WaitSnapshots[$sIdx].Entries)
            if ($eIdx -lt $snap.Count) { return $snap[$eIdx] }
            return $null
        }
        return $null
    }

    try {
        $t0 = '2026-12-27T10:00:00.000000+08:00'
        $t1 = '2026-12-27T10:02:00.000000+08:00'
        $t2 = '2026-12-27T10:05:00.000000+08:00'

        # 7.7a) XorcoreBMC + Systems/1 无 BootProgress：基线 1 条旧 POST complete(T0)，
        # 第 1 次轮询新增 T1（未完成），第 2 次轮询新增 T2（共 2 条）+ PowerState=On + BootOverride=Disabled → 成功
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t0),
                    (New-WaitAuditEntry -EventTimestamp '2026-12-27T09:59:00.000000+08:00' -Message 'User login')
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w1 = Wait-BatInstallComplete -TimeoutSec 30 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w1.Ok 'XorcoreBMC 无 BootProgress 时新增 2 条 BIOS POST complete 应判完成'
        Assert-Equal 'OK' $w1.Reason '回退判据成功应返回 OK'
        # 读取次数 = 等待开始内部预读基线 1 次 + 2 次轮询；验证“等待开始预读基线”的意图。
        Assert-Equal 3 $script:WaitCollectionReads '应读取 AuditLog 3 次（等待开始预读基线 + 2 次轮询）'
        Assert-Equal 'On' ([string]$w1.Evidence.PowerState) '证据应含 PowerState=On'
        Assert-Equal 'Disabled' ([string]$w1.Evidence.BootOverrideEnabled) '证据应含 BootOverrideEnabled=Disabled'
        Assert-Equal '' ([string]$w1.Evidence.BootProgressLastState) '证据应显示 BootProgressLastState 为空'
        Assert-Equal $false ([bool]$w1.Evidence.HasBootProgress) '证据应标记未返回 BootProgress'
        Assert-Equal 2 ([int]$w1.Evidence.AuditLogPostCompleteCount) '证据应记录新增 POST complete 次数=2'
        Assert-Equal $t2 ([string]$w1.Evidence.AuditLogLatestPostCompleteTimestamp) '证据应记录最新 EventTimestamp=T2'
        Assert-True ([string]$w1.Evidence.CompletionCriterion -match 'XorcoreBMC 无 BootProgress') '证据判定说明应说明 XorcoreBMC 无 BootProgress'
        Assert-True ([string]$w1.Evidence.CompletionCriterion -match 'AuditLog BIOS POST complete 新增 2 次判定') '证据判定说明应说明 AuditLog 新增 2 次判定'
        Assert-True (@($script:WaitLogs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -match 'XorcoreBMC 无 BootProgress' -and $_.Message -match 'AuditLog BIOS POST complete 新增 2 次判定' }).Count -ge 1) '日志应含判定说明'
        Assert-True (@($script:WaitLogs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -match 'AuditLog 基线已建立' }).Count -ge 1) '日志应记录 AuditLog 基线已建立'

        # 7.7b) 超时：只出现 1 条新 POST complete → TIMEOUT，证据与日志含最后状态
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w2 = Wait-BatInstallComplete -TimeoutSec 2 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(100) }
        Assert-True (-not $w2.Ok) '仅新增 1 条 POST complete 不得判完成'
        Assert-Equal 'TIMEOUT' $w2.Reason '仅新增 1 条应返回 TIMEOUT'
        Assert-Equal 'On' ([string]$w2.Evidence.PowerState) '超时证据应含 PowerState=On'
        Assert-Equal 'Disabled' ([string]$w2.Evidence.BootOverrideEnabled) '超时证据应含 BootOverrideEnabled=Disabled'
        Assert-Equal '' ([string]$w2.Evidence.BootProgressLastState) '超时证据应含 BootProgressLastState 为空'
        Assert-Equal $false ([bool]$w2.Evidence.HasBootProgress) '超时证据应标记未返回 BootProgress'
        Assert-Equal 1 ([int]$w2.Evidence.AuditLogPostCompleteCount) '超时证据应记录新增 POST complete 次数=1'
        Assert-Equal $t1 ([string]$w2.Evidence.AuditLogLatestPostCompleteTimestamp) '超时证据应记录最新 EventTimestamp=T1'
        $timeoutLog = @($script:WaitLogs | Where-Object { $_.Level -eq 'WARN' -and $_.Message -match '等待安装完成超时' })
        Assert-True ($timeoutLog.Count -ge 1) '超时应记录 WARN 日志'
        Assert-True ([string]$timeoutLog[0].Message -match 'PowerState=On') '超时日志应含 PowerState'
        Assert-True ([string]$timeoutLog[0].Message -match 'BootOverrideEnabled=Disabled') '超时日志应含 BootOverrideEnabled'
        Assert-True ([string]$timeoutLog[0].Message -match 'BootProgressLastState=') '超时日志应含 BootProgressLastState'
        Assert-True ([string]$timeoutLog[0].Message -match '新增 POST complete 次数=1') '超时日志应含新增 POST complete 次数'
        Assert-True ([string]$timeoutLog[0].Message -match '最新 EventTimestamp=') '超时日志应含最新 EventTimestamp'
        Assert-True ([string]$timeoutLog[0].Message.Contains($t1)) '超时日志应含最新 EventTimestamp 值'

        # 7.7c) EventTimestamp 去重：同一时间戳事件重复返回/同快照内重复且 Created 变化，只计 1 次
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t1 -Created '2026-12-27T10:02:01Z'),
                    (New-WaitAuditEntry -EventTimestamp $t1 -Created '2026-12-27T10:02:02Z'),
                    (New-WaitAuditEntry -EventTimestamp $t0 -Created '2026-12-27T10:02:03Z')
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w3 = Wait-BatInstallComplete -TimeoutSec 2 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(100) }
        Assert-True (-not $w3.Ok) '同 EventTimestamp 事件（Created 变化）不得重复计数'
        Assert-Equal 'TIMEOUT' $w3.Reason '去重后仅 1 条应超时'
        Assert-Equal 1 ([int]$w3.Evidence.AuditLogPostCompleteCount) '重复/同时间戳事件去重后应计 1 次'
        Assert-Equal $t1 ([string]$w3.Evidence.AuditLogLatestPostCompleteTimestamp) '去重后最新 EventTimestamp 应为 T1'

        # 7.7d) GET 容错：AuditLog 集合首次读取失败 + 条目 GET 404 → 继续轮询，恢复后仍可判完成
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t0),
                    (New-WaitAuditEntry -EventTimestamp '2026-12-27T09:58:00.000000+08:00' -Message 'BMC ready')
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 1
        $script:WaitFailEntryPath = '/redfish/v1/Managers/1/LogServices/AuditLog/Entries/s0e1'
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w4 = Wait-BatInstallComplete -TimeoutSec 30 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w4.Ok 'AuditLog 首次失败/条目 404 后应继续轮询并完成'
        Assert-Equal 2 ([int]$w4.Evidence.AuditLogPostCompleteCount) '容错恢复后新增 POST complete 次数应为 2'
        Assert-Equal $t2 ([string]$w4.Evidence.AuditLogLatestPostCompleteTimestamp) '容错恢复后最新 EventTimestamp 应为 T2'
        Assert-True (@($script:WaitLogs | Where-Object { $_.Level -eq 'WARN' -and $_.Message -match '读取 AuditLog 建立基线失败' }).Count -eq 1) '基线读取失败应只记一次 WARN'

        # 7.7e) 回归：H3C 品牌且 BootProgress 正常时仍走原判据，不读取 AuditLog
        $script:WaitSystemDoc = $null
        $script:WaitSnapshots = @()
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $script:WaitH3cSeq = @(
            [pscustomobject]@{ PowerState = 'Off'; BootProgress = [pscustomobject]@{ LastState = 'CDBoot' }; BootProgressLastState = 'CDBoot'; BootOverrideEnabled = 'Enabled'; HasBootProgress = $true },
            [pscustomobject]@{ PowerState = 'On'; BootProgress = [pscustomobject]@{ LastState = 'OSRunning' }; BootProgressLastState = 'OSRunning'; BootOverrideEnabled = 'Disabled'; HasBootProgress = $true }
        )
        $script:WaitH3cIdx = 0
        $w5 = Wait-BatInstallComplete -TimeoutSec 10 -Brand 'H3C' -Probe { $script:WaitH3cSeq[[Math]::Min($script:WaitH3cIdx++, $script:WaitH3cSeq.Count - 1)] } -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w5.Ok 'H3C 且 BootProgress 正常应沿用原判据'
        Assert-Equal 'OK' $w5.Reason 'H3C 原判据成功应返回 OK'
        Assert-Equal 'OSRunning' ([string]$w5.Evidence.BootProgressLastState) 'H3C 成功证据应保留 BootProgressLastState'
        Assert-Equal 0 $script:WaitCollectionReads 'H3C 走原判据时不得读取 AuditLog'
        Assert-True (@($script:WaitLogs | Where-Object { $_.Message -match 'BootProgress 进入 OS 阶段' }).Count -ge 1) 'H3C 成功应记录原判定日志'

        $w6 = Wait-BatInstallComplete -TimeoutSec 1 -Brand 'H3C' -Probe {
            [pscustomobject]@{ PowerState = 'On'; BootProgressLastState = 'CDBoot'; BootOverrideEnabled = 'Disabled'; HasBootProgress = $true }
        } -Sleep { [System.Threading.Thread]::Sleep(50) }
        Assert-True (-not $w6.Ok) 'H3C BootProgress 停在 CDBoot 时不得判完成'
        Assert-Equal 'TIMEOUT' $w6.Reason 'H3C 原判据超时应返回 TIMEOUT'
        Assert-Equal 0 $script:WaitCollectionReads 'H3C BootProgress 存在但未进入 OS 阶段时不得回退 AuditLog'

        # 7.7f) 无 BootProgress 但非 Xorcore 品牌：行为固定为同样走 AuditLog 回退判据
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w7 = Wait-BatInstallComplete -TimeoutSec 30 -Brand 'H3C' -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w7.Ok '非 Xorcore 品牌缺失 BootProgress 时应同样回退 AuditLog 判据'
        Assert-Equal 2 ([int]$w7.Evidence.AuditLogPostCompleteCount) '非 Xorcore 回退后新增 POST complete 次数应为 2'
        Assert-True ([string]$w7.Evidence.CompletionCriterion -match 'H3C') '非 Xorcore 判定说明应带品牌名'
        Assert-True ([string]$w7.Evidence.CompletionCriterion -match '未返回 BootProgress') '非 Xorcore 判定说明应说明未返回 BootProgress'
        Assert-True ([string]$w7.Evidence.CompletionCriterion -match 'AuditLog BIOS POST complete 新增 2 次判定') '非 Xorcore 判定说明应说明 AuditLog 新增 2 次判定'

        # 7.7g) BootSourceOverrideEnabled 字段缺失视为满足回退条件
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -NoBoot
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w8 = Wait-BatInstallComplete -TimeoutSec 30 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w8.Ok 'BootSourceOverrideEnabled 字段缺失应视为满足回退条件'
        Assert-Equal '' ([string]$w8.Evidence.BootOverrideEnabled) '缺失时证据 BootOverrideEnabled 应为空'
        Assert-Equal 2 ([int]$w8.Evidence.AuditLogPostCompleteCount) '字段缺失时仍应按新增 2 条判完成'

        # 7.7i) 新增计数 >= 2 但 PowerState=Off（非 On）→ 必须 TIMEOUT
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'Off' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w9 = Wait-BatInstallComplete -TimeoutSec 2 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(100) }
        Assert-True (-not $w9.Ok) '新增 2 条 POST complete 但 PowerState=Off 不得判完成'
        Assert-Equal 'TIMEOUT' $w9.Reason 'PowerState=Off 应返回 TIMEOUT'
        Assert-Equal 2 ([int]$w9.Evidence.AuditLogPostCompleteCount) 'PowerState=Off 超时证据应保留新增 POST complete 次数=2'

        # 7.7j) 新增计数 >= 2 但 BootSourceOverrideEnabled=Enabled → 必须 TIMEOUT
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Enabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w10 = Wait-BatInstallComplete -TimeoutSec 2 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(100) }
        Assert-True (-not $w10.Ok) '新增 2 条 POST complete 但 BootSourceOverrideEnabled=Enabled 不得判完成'
        Assert-Equal 'TIMEOUT' $w10.Reason 'BootSourceOverrideEnabled=Enabled 应返回 TIMEOUT'
        Assert-Equal 2 ([int]$w10.Evidence.AuditLogPostCompleteCount) 'BootOverride=Enabled 超时证据应保留新增 POST complete 次数=2'

        # 7.7k) 早于基线最大时间且不在基线集合的旧 POST complete 不计入新增
        # 基线含 10:00 与 10:05（10:05 为基线最大时间）；轮询返回 10:03 的 POST complete（不在基线集合但早于最大时间）
        $tMid = '2026-12-27T10:03:00.000000+08:00'
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $tMid),
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w11 = Wait-BatInstallComplete -TimeoutSec 2 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(100) }
        Assert-True (-not $w11.Ok) '早于基线最大时间且不在基线集合的旧 POST complete 不得计入新增'
        Assert-Equal 'TIMEOUT' $w11.Reason '旧事件不计入后新增不足 2 条应返回 TIMEOUT'
        Assert-Equal 0 ([int]$w11.Evidence.AuditLogPostCompleteCount) '旧事件不计入新增时计数应为 0'
        Assert-Equal '' ([string]$w11.Evidence.AuditLogLatestPostCompleteTimestamp) '无新增事件时最新 EventTimestamp 应为空'

        # 7.7l) Message='BIOS POST begin' 不计数（只有 'BIOS POST complete' 计数）
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2 -Message 'BIOS POST begin'),
                    (New-WaitAuditEntry -EventTimestamp $t1 -Message 'BIOS POST begin'),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w12 = Wait-BatInstallComplete -TimeoutSec 2 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(100) }
        Assert-True (-not $w12.Ok) 'BIOS POST begin 不得计入新增 POST complete'
        Assert-Equal 'TIMEOUT' $w12.Reason '仅 BIOS POST begin 时应返回 TIMEOUT'
        Assert-Equal 0 ([int]$w12.Evidence.AuditLogPostCompleteCount) 'BIOS POST begin 计数应为 0'

        # 7.7m) 单次快照内同时出现 2 条不同 EventTimestamp 的 BIOS POST complete 且 PowerState=On、Override=Disabled → 直接成功
        # 其中一条 Message 带首尾空白，同时验证 Trim 后精确比较。
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) },
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2 -Message '  BIOS POST complete  '),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $w13 = Wait-BatInstallComplete -TimeoutSec 10 -Brand 'XorcoreBMC' -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w13.Ok '单次快照内 2 条不同时间戳的新 POST complete 应直接判完成'
        Assert-Equal 2 ([int]$w13.Evidence.AuditLogPostCompleteCount) '单次快照新增 POST complete 次数应为 2'
        Assert-Equal $t2 ([string]$w13.Evidence.AuditLogLatestPostCompleteTimestamp) '单次快照最新 EventTimestamp 应为 T2'
        Assert-Equal 2 $script:WaitCollectionReads '单次快照成功应只读取 AuditLog 2 次（等待开始预读基线 + 1 次轮询）'

        # 7.7n) 传入 -AuditBaseline 时不再执行内部预读（集合读取次数=1），且能正常完成判定
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @(
            [pscustomobject]@{ Entries = @(
                    (New-WaitAuditEntry -EventTimestamp $t2),
                    (New-WaitAuditEntry -EventTimestamp $t1),
                    (New-WaitAuditEntry -EventTimestamp $t0)
                ) }
        )
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $providedBaseline = New-BatAuditLogBaseline -Snapshot ([pscustomobject]@{ Entries = @( (New-WaitAuditEntry -EventTimestamp $t0) ) })
        $w14 = Wait-BatInstallComplete -TimeoutSec 10 -Brand 'XorcoreBMC' -AuditBaseline $providedBaseline -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w14.Ok '传入 -AuditBaseline 后仍应正常完成判定'
        Assert-Equal 1 $script:WaitCollectionReads '传入 -AuditBaseline 时不得内部预读基线（仅 1 次轮询读取）'
        Assert-Equal 2 ([int]$w14.Evidence.AuditLogPostCompleteCount) '外部基线下新增 POST complete 次数应为 2'
        Assert-Equal $t2 ([string]$w14.Evidence.AuditLogLatestPostCompleteTimestamp) '外部基线下最新 EventTimestamp 应为 T2'
        Assert-True (@($script:WaitLogs | Where-Object { $_.Message -match 'AuditLog 基线已建立' }).Count -eq 0) '传入 -AuditBaseline 时不得记录内部基线建立日志'

        # 7.7o) H3C 回归：PowerState=Off 的那帧 BootProgress 缺失/为空时仍无条件累计 sawOff，后续 On+OSRunning 帧判完成
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $script:WaitSnapshots = @()
        $script:WaitCollectionReads = 0
        $script:WaitSnapshotIndex = -1
        $script:WaitFailCollectionReads = 0
        $script:WaitFailEntryPath = ''
        $script:GetRfHandler = $script:WaitGetRfHandler
        $script:WaitLogs.Clear()
        $script:WaitOffNoBpSeq = @(
            [pscustomobject]@{ PowerState = 'Off'; BootProgress = ''; BootProgressLastState = ''; BootOverrideEnabled = 'Enabled'; HasBootProgress = $false },
            [pscustomobject]@{ PowerState = 'On'; BootProgress = [pscustomobject]@{ LastState = 'OSRunning' }; BootProgressLastState = 'OSRunning'; BootOverrideEnabled = 'Disabled'; HasBootProgress = $true }
        )
        $script:WaitOffNoBpIdx = 0
        $w15 = Wait-BatInstallComplete -TimeoutSec 10 -Brand 'H3C' -Probe { $script:WaitOffNoBpSeq[[Math]::Min($script:WaitOffNoBpIdx++, $script:WaitOffNoBpSeq.Count - 1)] } -Sleep { [System.Threading.Thread]::Sleep(1) }
        Assert-True $w15.Ok 'H3C 在 PowerState=Off 帧缺 BootProgress 时仍应累计 sawOff，后续 On+OSRunning 应判完成'
        Assert-Equal 'OK' $w15.Reason 'Off 帧缺 BootProgress 的 H3C 回归应返回 OK'
        Assert-Equal 'OSRunning' ([string]$w15.Evidence.BootProgressLastState) 'H3C 回归成功证据应保留 BootProgressLastState'

        # 7.7h) Get-BatInstallEvidence：HasBootProgress 反映 Systems/1 是否返回非空 BootProgress
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled'
        $evXor = Get-BatInstallEvidence
        Assert-Equal $false ([bool]$evXor.HasBootProgress) 'Xorcore 形态（无 BootProgress）HasBootProgress 应为 false'
        Assert-Equal '' ([string]$evXor.BootProgressLastState) 'Xorcore 形态 BootProgressLastState 应为空'
        $script:WaitSystemDoc = New-WaitSystemDoc -PowerState 'On' -Override 'Disabled' -WithBootProgress -BootProgressLastState 'OSRunning'
        $evH3c = Get-BatInstallEvidence
        Assert-Equal $true ([bool]$evH3c.HasBootProgress) 'H3C 形态（有 BootProgress）HasBootProgress 应为 true'
        Assert-Equal 'OSRunning' ([string]$evH3c.BootProgressLastState) 'H3C 形态应取 BootProgress.LastState'
    } finally {
        Set-Item -Path Function:\Write-BatLog -Value $script:SavedWaitWriteBatLog
    }

    # ===== 8) 主流程接入（NFS / SMB 分支与 finally 生命周期）=====
    $shareDir = Join-Path $tmp 'share'
    New-Item -ItemType Directory -Path $shareDir -Force | Out-Null

    function New-PipePlan {
        param([string]$PlanDir)
        return [pscustomobject]@{
            planId          = 'xorcore-plan'
            os              = 'kylin'
            iso             = 'D:\iso\Kylin-Server.iso'
            credentialsFile = (Join-Path $PlanDir 'credentials.json')
            share           = [pscustomobject]@{ path = (Join-Path $PlanDir 'share'); unc = '\\10.0.0.110\OSDEPLOY' }
            raid            = [pscustomobject]@{ level = 'RAID0' }
            firmware        = [pscustomobject]@{ minHdm = '3.31'; onUnsupported = 'gate' }
            path            = (Join-Path $PlanDir 'plan.json')
            hosts           = @([pscustomobject]@{
                    ip             = '10.0.0.10'
                    brand          = 'XorcoreBMC'
                    hostname       = 'node-010'
                    diskIndex      = 0
                    allowReinstall = $true
                    allowed        = $true
                    bmcCredRef     = '10.0.0.10'
                    state          = 'DISCOVERED'
                    reason         = ''
                    attempts       = 0
                })
        }
    }

    $script:PipeBackend = 'nfs'
    $script:PipeSlots = @()
    $script:PipeCreds = @{ '10.0.0.10' = @{ user = 'bu'; pass = 'bp' } }
    $script:PipeStartCount = 0
    $script:PipeShareInitCount = 0
    $script:PipeStartArgs = $null
    $script:PipeMountCalls = New-Object System.Collections.Generic.List[object]
    $script:PipeDismountCalls = New-Object System.Collections.Generic.List[object]
    $script:PipeMountFailAt = ''
    $script:PipeDismountFail = $false
    $script:PipeWaitOk = $true
    $script:PipeWaitBrand = 'NOT_CALLED'
    $script:PipeWaitHasAuditBaseline = $false
    $script:PipeWaitAuditBaseline = $null
    $script:PipeCallOrder = New-Object System.Collections.Generic.List[string]
    $script:PipeNfsProcess = $null
    $script:PipeStartInstallFail = $false
    $script:PipeStartFail = $false
    $script:PipeDismountUseReal = $false

    function Read-BatCredentials {
        param([string]$Path)
        return $script:PipeCreds
    }
    function Invoke-BatPrecheck {
        param($HostEntry, $Credential, $FirmwareConfig)
        $brand = 'H3C'
        $slotMatch = 'id'
        if ($script:PipeBackend -eq 'nfs') { $brand = 'XorcoreBMC'; $slotMatch = 'mediaTypes' }
        return [pscustomobject]@{
            Ok           = $true
            Reason       = ''
            Firmware     = '3.30'
            Brand        = $brand
            MediaBackend = $script:PipeBackend
            SlotMatch    = $slotMatch
            Slots        = $script:PipeSlots
            Storage      = [pscustomobject]@{ Controllers = @() }
        }
    }
    function Invoke-BatRaidPrepare {
        param($Inventory, $Config, [int]$DiskIndex = 0)
        return [pscustomobject]@{ Action = 'UseExisting'; VolumeId = 'LogicalDrive0'; Level = 'RAID0' }
    }
    function Read-BatSystemSecrets {
        param([string]$Path)
        return [pscustomobject]@{ sysUser = 'root'; sysPassword = 'x'; rootPassword = 'x'; sshPublicKey = '' }
    }
    function New-BatAnswerImage {
        param($Os, $Path, $HostConfig, $Secrets)
        return $null
    }
    function Initialize-BatShare {
        param($Path, $ShareName, $User, $Password, $ServerIp)
        $script:PipeShareInitCount++
        return '\\10.0.0.110\OSDEPLOY'
    }
    function Mount-BatVirtualMedia {
        param(
            [string]$Slot,
            [string]$ImageUri,
            [string]$MediaType = '',
            [string]$SlotId = '',
            [string]$SlotPath = '',
            [string]$ActionPath = '',
            [string]$EjectActionPath = '',
            [string]$Backend = 'smb'
        )
        $script:PipeMountCalls.Add([pscustomobject]@{
                Slot            = $Slot
                ImageUri        = $ImageUri
                SlotId          = $SlotId
                SlotPath        = $SlotPath
                ActionPath      = $ActionPath
                EjectActionPath = $EjectActionPath
                Backend         = $Backend
            })
        if ($script:PipeMountFailAt -eq $Slot) { throw '模拟挂载失败' }
    }
    $script:RealDismountBlock = (Get-Item Function:\Dismount-BatVirtualMedia).ScriptBlock
    function Dismount-BatVirtualMedia {
        param(
            [string]$Slot,
            [string]$SlotId = '',
            [string]$SlotPath = '',
            [string]$ActionPath = '',
            [string]$Backend = 'smb'
        )
        $script:PipeDismountCalls.Add([pscustomobject]@{
                Slot       = $Slot
                SlotId     = $SlotId
                SlotPath   = $SlotPath
                ActionPath = $ActionPath
                Backend    = $Backend
            })
        if ($script:PipeDismountUseReal) {
            & $script:RealDismountBlock -Slot $Slot -SlotId $SlotId -SlotPath $SlotPath -ActionPath $ActionPath -Backend $Backend
        }
        if ($script:PipeDismountFail) { throw '模拟卸载失败' }
    }
    function Start-BatNfsHost {
        param(
            [string]$ExePath,
            [string]$Root,
            [string]$Export,
            [string]$AllowIp,
            [string]$BindIp = '',
            [string]$ReadyFile,
            [string]$LogFile = '',
            [int]$TimeoutSec = 15
        )
        $script:PipeStartCount++
        if ($script:PipeStartFail) {
            throw ("NFS 服务端启动失败：端口 2049 已被占用（ready={0}）" -f $ReadyFile)
        }
        $script:PipeStartArgs = [pscustomobject]@{
            ExePath   = $ExePath
            Root      = $Root
            Export    = $Export
            AllowIp   = $AllowIp
            BindIp    = $BindIp
            ReadyFile = $ReadyFile
            LogFile   = $LogFile
        }
        if ($null -eq $script:PipeNfsProcess) { $script:PipeNfsProcess = New-FakeProcess }
        return [pscustomobject]@{ Process = $script:PipeNfsProcess; ReadyFile = $ReadyFile }
    }
    function Start-BatInstall {
        param([string]$BootMode = 'UEFI')
        $script:PipeCallOrder.Add('Start-BatInstall')
        if ($script:PipeStartInstallFail) { throw '模拟启动安装失败' }
    }
    function Wait-BatInstallComplete {
        param([int]$TimeoutSec = 3600, [AllowEmptyString()][string]$Brand = '', [AllowNull()]$AuditBaseline = $null)
        $script:PipeCallOrder.Add('Wait-BatInstallComplete')
        $script:PipeWaitBrand = $Brand
        $script:PipeWaitHasAuditBaseline = ($null -ne $AuditBaseline)
        $script:PipeWaitAuditBaseline = $AuditBaseline
        if ($script:PipeWaitOk) {
            return [pscustomobject]@{ Ok = $true; Reason = ''; Evidence = 'mock-wait' }
        }
        return [pscustomobject]@{ Ok = $false; Reason = 'TIMEOUT'; Evidence = 'mock-timeout' }
    }
    function Invoke-BatBootOverrideReset {
        param([string]$SystemPath = '/redfish/v1/Systems/1')
        return $true
    }

    $pipeSlots = @(
        [pscustomobject]@{ Role = 'CD'; Id = 'CD1'; Path = $cdPath; Connected = $false; Inserted = $false; MediaTypes = @('CD'); InsertAction = $cdInsert; EjectAction = $cdEject },
        [pscustomobject]@{ Role = 'HD'; Id = 'HD1'; Path = $hdPath; Connected = $false; Inserted = $false; MediaTypes = @('USBStick'); InsertAction = $hdInsert; EjectAction = $hdEject }
    )

    # 真机形态槽位文档：Connected 持续 false，但 Inserted=true；用于验证收尾/回滚的真实 Dismount 会发 Eject
    $script:XorcoreDocs[$cdPath] = New-XorcoreVmDoc -Id 'CD1' -MediaTypes @('CD') -Path $cdPath -Connected $false -Inserted $true
    $script:XorcoreDocs[$hdPath] = New-XorcoreVmDoc -Id 'HD1' -MediaTypes @('USBStick') -Path $hdPath -Connected $false -Inserted $true
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
        return $null
    }
    $script:CurlHandler = $null
    $script:CurlResponse = [pscustomobject]@{ Status = 200; Body = ''; Headers = '' }

    # 8a) NFS 成功路径：启动宿主、CD1/HD1 动态槽挂载、收尾卸载（真机形态真实 Eject）、finally 停止宿主
    $plan = New-PipePlan -PlanDir $tmp
    $script:PipeBackend = 'nfs'
    $script:PipeSlots = $pipeSlots
    $script:PipeCreds = @{ '10.0.0.10' = @{ user = 'bu'; pass = 'bp' } }
    $script:PipeStartCount = 0
    $script:PipeShareInitCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeMountFailAt = ''
    $script:PipeDismountFail = $false
    $script:PipeDismountUseReal = $true
    $script:PipeWaitOk = $true
    $script:PipeWaitBrand = 'NOT_CALLED'
    $script:PipeNfsProcess = New-FakeProcess
    $script:CurlCalls.Clear()
    $pipeResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    Assert-Equal 'DONE_UNVERIFIED' $pipeResult.State ("NFS 流水线应成功：{0}" -f $pipeResult.Reason)
    Assert-Equal 'XorcoreBMC' $script:PipeWaitBrand '流水线应把预检品牌 XorcoreBMC 传给 Wait-BatInstallComplete'
    Assert-Equal 1 $script:PipeStartCount 'NFS 模式应启动一次 NFS 宿主'
    Assert-Equal ([System.IO.Path]::GetFullPath($exePath)) $script:PipeStartArgs.ExePath '显式 NfsHostExe 存在时应使用该路径'
    Assert-Equal 0 $script:PipeShareInitCount 'NFS 模式不得调用 Initialize-BatShare'
    Assert-Equal $plan.share.path $script:PipeStartArgs.Root 'NFS 导出根应为 share.path'
    Assert-Equal 'OSDEPLOY' $script:PipeStartArgs.Export '导出名应取 share.unc 末段'
    Assert-Equal '10.0.0.10' $script:PipeStartArgs.AllowIp 'AllowIp 应为主机 IP'
    Assert-Equal '10.0.0.110' $script:PipeStartArgs.BindIp 'BindIp 应取控制机地址'
    Assert-Equal (Join-Path $tmp 'nfs-ready-10.0.0.10.json') $script:PipeStartArgs.ReadyFile 'ReadyFile 应在计划目录'
    Assert-Equal (Join-Path $tmp 'nfs-10.0.0.10.log') $script:PipeStartArgs.LogFile 'LogFile 应在计划目录'
    Assert-Equal 2 $script:PipeMountCalls.Count 'NFS 模式应挂载 CD/HD 两次'
    Assert-Equal 'CD' $script:PipeMountCalls[0].Slot '先挂 CD'
    Assert-Equal 'nfs' $script:PipeMountCalls[0].Backend 'CD 应使用 nfs 后端'
    Assert-Equal 'nfs://10.0.0.110/OSDEPLOY/Kylin-Server.iso' $script:PipeMountCalls[0].ImageUri 'CD URI 应为 nfs://'
    Assert-Equal $cdPath $script:PipeMountCalls[0].SlotPath 'CD 槽位路径应取 precheck.Slots'
    Assert-Equal 'CD1' $script:PipeMountCalls[0].SlotId 'CD 槽 Id 应取 precheck.Slots'
    Assert-Equal $cdInsert $script:PipeMountCalls[0].ActionPath 'CD Insert 动作应取 precheck.Slots'
    Assert-Equal $cdEject $script:PipeMountCalls[0].EjectActionPath 'CD Eject 动作应取 precheck.Slots'
    Assert-Equal 'HD' $script:PipeMountCalls[1].Slot '再挂 HD'
    Assert-Equal 'nfs' $script:PipeMountCalls[1].Backend 'HD 应使用 nfs 后端'
    Assert-Equal 'nfs://10.0.0.110/OSDEPLOY/answer-xorcore-plan-10.0.0.10.img' $script:PipeMountCalls[1].ImageUri 'HD URI 应为 nfs:// 应答镜像'
    Assert-Equal $hdPath $script:PipeMountCalls[1].SlotPath 'HD 槽位路径应取 precheck.Slots'
    Assert-Equal $hdInsert $script:PipeMountCalls[1].ActionPath 'HD Insert 动作应取 precheck.Slots'
    Assert-Equal $hdEject $script:PipeMountCalls[1].EjectActionPath 'HD Eject 动作应取 precheck.Slots'
    Assert-Equal 2 $script:PipeDismountCalls.Count 'NFS 收尾应卸载 CD/HD'
    Assert-Equal 'CD' $script:PipeDismountCalls[0].Slot '收尾先卸 CD'
    Assert-Equal 'nfs' $script:PipeDismountCalls[0].Backend '收尾 CD 应使用 nfs 后端'
    Assert-Equal $cdEject $script:PipeDismountCalls[0].ActionPath '收尾 CD 应使用 EjectAction'
    Assert-Equal 'HD' $script:PipeDismountCalls[1].Slot '收尾再卸 HD'
    Assert-Equal 'nfs' $script:PipeDismountCalls[1].Backend '收尾 HD 应使用 nfs 后端'
    Assert-Equal $hdEject $script:PipeDismountCalls[1].ActionPath '收尾 HD 应使用 EjectAction'
    Assert-Equal 1 $script:PipeNfsProcess.KillCount '流水线结束必须停止 NFS 子进程'
    Assert-Equal 2 $script:CurlCalls.Count '真机形态收尾应真实发出 CD/HD 两次 Eject'
    Assert-Equal $cdEject $script:CurlCalls[0].Path '真机形态收尾先真实 Eject CD1'
    Assert-Equal $hdEject $script:CurlCalls[1].Path '真机形态收尾再真实 Eject HD1'
    Assert-Equal '{}' ([string]$script:CurlCalls[0].Json).Trim() '真机形态收尾 Eject body 应为 {}'

    # 8b) 挂载失败：回滚已挂槽位（真机形态真实 Eject）、返回 MEDIA_MOUNT_FAILED、finally 停止子进程
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeMountFailAt = 'HD'
    $script:PipeDismountFail = $false
    $script:PipeDismountUseReal = $true
    $script:PipeNfsProcess = New-FakeProcess
    $script:CurlCalls.Clear()
    $failMountResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    Assert-Equal 'FAILED(MEDIA_MOUNT_FAILED)' $failMountResult.State 'HD 挂载失败应返回 MEDIA_MOUNT_FAILED'
    Assert-True ($failMountResult.Reason -match '模拟挂载失败') '应保留挂载失败原因'
    Assert-Equal 1 $script:PipeStartCount '挂载失败前已启动 NFS 宿主'
    Assert-Equal 2 $script:PipeMountCalls.Count '应尝试 CD 与 HD 两次挂载'
    Assert-Equal 1 $script:PipeDismountCalls.Count '挂载失败应回滚已挂载的 CD'
    Assert-Equal 'CD' $script:PipeDismountCalls[0].Slot '回滚应卸载 CD'
    Assert-Equal 'nfs' $script:PipeDismountCalls[0].Backend '回滚应使用 nfs 后端'
    Assert-Equal 1 $script:PipeNfsProcess.KillCount '挂载失败路径也必须停止 NFS 子进程'
    Assert-Equal 1 $script:CurlCalls.Count '真机形态挂载失败回滚应真实发出 CD Eject'
    Assert-Equal $cdEject $script:CurlCalls[0].Path '真机形态回滚 Eject 应发往 CD1 EjectAction'

    # 8c) 等待失败：保留介质但 finally 停止子进程
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeMountFailAt = ''
    $script:PipeDismountUseReal = $true
    $script:PipeWaitOk = $false
    $script:PipeNfsProcess = New-FakeProcess
    $script:CurlCalls.Clear()
    $waitFailResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    Assert-Equal 'FAILED(TIMEOUT)' $waitFailResult.State '等待超时应返回 FAILED(TIMEOUT)'
    Assert-Equal 2 $script:PipeMountCalls.Count '等待前应完成挂载'
    Assert-Equal 0 $script:PipeDismountCalls.Count '超时保留介质不自动卸载'
    Assert-Equal 0 $script:CurlCalls.Count '超时保留介质不得发 Eject'
    Assert-Equal 1 $script:PipeNfsProcess.KillCount '等待失败路径也必须停止 NFS 子进程'

    # 8d) 收尾卸载失败：仅告警，仍返回 DONE_UNVERIFIED，finally 停止子进程
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeDismountUseReal = $false
    $script:PipeWaitOk = $true
    $script:PipeDismountFail = $true
    $script:PipeNfsProcess = New-FakeProcess
    $cleanupFailResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    Assert-Equal 'DONE_UNVERIFIED' $cleanupFailResult.State '收尾卸载失败不应改变安装结果'
    Assert-Equal 2 $script:PipeDismountCalls.Count '收尾失败仍应尝试卸载两个槽位'
    Assert-Equal 1 $script:PipeNfsProcess.KillCount '收尾失败路径也必须停止 NFS 子进程'

    # 8e) NfsHostExe 解析：未传/显式不存在时自动查找；都没有才 FAILED(NFS_HOST_MISSING)
    $savedProjectRoot = $script:BatDeployProjectRoot
    try {
        $script:PipeStartCount = 0
        $script:PipeMountCalls.Clear()
        $script:PipeDismountCalls.Clear()
        $script:PipeDismountFail = $false
        $script:PipeDismountUseReal = $false
        $script:PipeNfsProcess = $null
        $script:BatDeployProjectRoot = $emptyRoot
        $missingHostResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe ''
        Assert-Equal 'FAILED(NFS_HOST_MISSING)' $missingHostResult.State '缺少 NfsHostExe 且自动查找无果应返回 NFS_HOST_MISSING'
        Assert-Equal 0 $script:PipeStartCount '缺少 NfsHostExe 不得启动宿主'
        Assert-Equal 0 $script:PipeMountCalls.Count '缺少 NfsHostExe 不得挂载介质'
        $missingHostResult2 = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe (Join-Path $tmp 'missing.exe')
        Assert-Equal 'FAILED(NFS_HOST_MISSING)' $missingHostResult2.State 'NfsHostExe 不存在且自动查找无果应返回 NFS_HOST_MISSING'
        Assert-Equal 0 $script:PipeStartCount 'NfsHostExe 不存在不得启动宿主'

        # 自动查找：未传 -NfsHostExe 时按脚本目录找到 Aoto-DevOps-Gui.exe
        $script:BatDeployProjectRoot = $resolveRoot
        $script:PipeStartCount = 0
        $script:PipeMountCalls.Clear()
        $script:PipeDismountCalls.Clear()
        $script:PipeWaitOk = $true
        $script:PipeDismountFail = $false
        $script:PipeNfsProcess = New-FakeProcess
        $autoHostResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp
        Assert-Equal 'DONE_UNVERIFIED' $autoHostResult.State ("自动查找 NfsHostExe 后流水线应成功：{0}" -f $autoHostResult.Reason)
        Assert-Equal 1 $script:PipeStartCount '自动查找成功后应启动宿主'
        Assert-Equal ([System.IO.Path]::GetFullPath($autoExeRoot)) $script:PipeStartArgs.ExePath '未传 NfsHostExe 时应自动使用脚本目录下的 Aoto-DevOps-Gui.exe'
        Assert-Equal 1 $script:PipeNfsProcess.KillCount '自动查找路径也应在 finally 停止子进程'
    } finally {
        $script:BatDeployProjectRoot = $savedProjectRoot
    }

    # 8g) 挂载成功后 Start-BatInstall 抛错：finally 回滚已挂载槽位（真机形态真实 Eject）并停止 NFS 子进程
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeMountFailAt = ''
    $script:PipeDismountFail = $false
    $script:PipeDismountUseReal = $true
    $script:PipeWaitOk = $true
    $script:PipeStartInstallFail = $true
    $script:PipeNfsProcess = New-FakeProcess
    $script:CurlCalls.Clear()
    $startFailResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    $script:PipeStartInstallFail = $false
    Assert-True ([string]$startFailResult.State -like 'FAILED*') 'Start-BatInstall 抛错应返回 FAILED*'
    Assert-True ($startFailResult.Reason -match '模拟启动安装失败') '应保留 Start-BatInstall 异常原因'
    Assert-Equal 2 $script:PipeMountCalls.Count '抛错前应已完成 CD/HD 挂载'
    Assert-Equal 2 $script:PipeDismountCalls.Count 'finally 应回滚两个已挂载槽位'
    Assert-True (@($script:PipeDismountCalls | Where-Object { $_.Backend -eq 'nfs' }).Count -eq 2) '回滚应使用 nfs 后端'
    Assert-True (@($script:PipeDismountCalls | Where-Object { $_.Slot -eq 'CD' }).Count -eq 1) '回滚应包含 CD'
    Assert-True (@($script:PipeDismountCalls | Where-Object { $_.Slot -eq 'HD' }).Count -eq 1) '回滚应包含 HD'
    Assert-Equal 2 $script:CurlCalls.Count '真机形态 finally 回滚应真实发出 CD/HD 两次 Eject'
    Assert-True (@($script:CurlCalls | Where-Object { $_.Path -eq $cdEject }).Count -eq 1) '真机形态回滚应真实 Eject CD1'
    Assert-True (@($script:CurlCalls | Where-Object { $_.Path -eq $hdEject }).Count -eq 1) '真机形态回滚应真实 Eject HD1'
    Assert-Equal 1 $script:PipeNfsProcess.KillCount 'Start-BatInstall 抛错也必须停止 NFS 子进程'

    # 8h) NFS URI 构造失败：返回 MEDIA_MOUNT_FAILED（不是空码 FAILED()），finally 停止子进程
    $badPlan = New-PipePlan -PlanDir $tmp
    $badPlan.iso = 'D:\iso\bad name.iso'
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeNfsProcess = New-FakeProcess
    $badUriResult = Invoke-BatHostPipeline -Plan $badPlan -HostEntry $badPlan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    Assert-Equal 'FAILED(MEDIA_MOUNT_FAILED)' $badUriResult.State 'NFS URI 构造失败应返回 FAILED(MEDIA_MOUNT_FAILED)'
    Assert-True ($badUriResult.Reason -match 'NFS 文件名不合法') '应保留 URI 构造失败原因'
    Assert-Equal 1 $script:PipeStartCount 'URI 构造前已启动 NFS 宿主'
    Assert-Equal 0 $script:PipeMountCalls.Count 'URI 构造失败不得挂载介质'
    Assert-Equal 1 $script:PipeNfsProcess.KillCount 'URI 构造失败路径也必须停止 NFS 子进程'

    # 8i) NFS 宿主启动失败：返回 FAILED(NFS_HOST_START_FAILED)，不挂载/卸载，保留原因
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeNfsProcess = $null
    $script:PipeStartFail = $true
    $startHostFailResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    $script:PipeStartFail = $false
    Assert-Equal 'FAILED(NFS_HOST_START_FAILED)' $startHostFailResult.State 'NFS 宿主启动失败应返回 FAILED(NFS_HOST_START_FAILED)'
    Assert-True ($startHostFailResult.Reason -match '端口 2049 已被占用') '应保留 NFS 宿主启动失败原因'
    Assert-Equal 1 $script:PipeStartCount '应尝试启动一次 NFS 宿主'
    Assert-Equal 0 $script:PipeMountCalls.Count 'NFS 宿主启动失败不得挂载介质'
    Assert-Equal 0 $script:PipeDismountCalls.Count 'NFS 宿主启动失败不得卸载介质'

    # 8f) SMB 回归：非 Xorcore 品牌仍走 Initialize-BatShare + cifs:// + 原挂载/卸载调用
    $script:PipeBackend = 'smb'
    $script:PipeDismountUseReal = $false
    $script:PipeSlots = @()
    $script:PipeCreds = @{
        '10.0.0.10' = @{ user = 'bu'; pass = 'bp' }
        'share'     = @{ user = 'su'; pass = 'sp' }
    }
    $script:PipeStartCount = 0
    $script:PipeShareInitCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeMountFailAt = ''
    $script:PipeDismountFail = $false
    $script:PipeWaitOk = $true
    $script:PipeWaitBrand = 'NOT_CALLED'
    $script:PipeNfsProcess = $null
    $smbResult = Invoke-BatHostPipeline -Plan $plan -HostEntry $plan.hosts[0] -PlanDir $tmp
    Assert-Equal 'DONE_UNVERIFIED' $smbResult.State ("SMB 流水线应成功：{0}" -f $smbResult.Reason)
    Assert-Equal 'H3C' $script:PipeWaitBrand 'SMB 流水线应把预检品牌 H3C 传给 Wait-BatInstallComplete'
    Assert-Equal 1 $script:PipeShareInitCount 'SMB 模式必须调用 Initialize-BatShare'
    Assert-Equal 0 $script:PipeStartCount 'SMB 模式不得启动 NFS 宿主'
    Assert-Equal 2 $script:PipeMountCalls.Count 'SMB 模式应挂载 CD/HD 两次'
    Assert-Equal 'smb' $script:PipeMountCalls[0].Backend 'SMB 挂载保持默认 smb 后端'
    Assert-Equal 'CD' $script:PipeMountCalls[0].Slot 'SMB 先挂 CD'
    Assert-True ($script:PipeMountCalls[0].ImageUri.StartsWith('cifs://su:sp@10.0.0.110/OSDEPLOY/')) 'SMB CD 应使用 cifs URI'
    Assert-Equal 'smb' $script:PipeMountCalls[1].Backend 'SMB HD 挂载保持默认 smb 后端'
    Assert-True ($script:PipeMountCalls[1].ImageUri.StartsWith('cifs://su:sp@10.0.0.110/OSDEPLOY/')) 'SMB HD 应使用 cifs URI'
    Assert-Equal 2 $script:PipeDismountCalls.Count 'SMB 收尾应卸载 CD/HD'
    Assert-Equal 'smb' $script:PipeDismountCalls[0].Backend 'SMB 收尾保持默认 smb 后端'
    Assert-Equal 'smb' $script:PipeDismountCalls[1].Backend 'SMB 收尾保持默认 smb 后端'

    # 8j) 基线时序：XorcoreBMC 在 Start-BatInstall 启动主机之前预读 AuditLog 建立基线，
    # 并通过 -AuditBaseline 传给 Wait-BatInstallComplete（避免第 1 次启动的 POST complete 被并入基线）
    $pipeBaselineTs = '2026-12-27T10:00:00.000000+08:00'
    $script:PipeBackend = 'nfs'
    # 注意：脚本作用域下 $script:PipeSlots 与 $pipeSlots 是同一变量，8f 已清空，这里需重新构造槽位。
    $script:PipeSlots = @(
        [pscustomobject]@{ Role = 'CD'; Id = 'CD1'; Path = $cdPath; Connected = $false; Inserted = $false; MediaTypes = @('CD'); InsertAction = $cdInsert; EjectAction = $cdEject },
        [pscustomobject]@{ Role = 'HD'; Id = 'HD1'; Path = $hdPath; Connected = $false; Inserted = $false; MediaTypes = @('USBStick'); InsertAction = $hdInsert; EjectAction = $hdEject }
    )
    $script:PipeCreds = @{ '10.0.0.10' = @{ user = 'bu'; pass = 'bp' } }
    $script:PipeStartCount = 0
    $script:PipeMountCalls.Clear()
    $script:PipeDismountCalls.Clear()
    $script:PipeMountFailAt = ''
    $script:PipeDismountFail = $false
    $script:PipeDismountUseReal = $false
    $script:PipeWaitOk = $true
    $script:PipeWaitBrand = 'NOT_CALLED'
    $script:PipeWaitHasAuditBaseline = $false
    $script:PipeWaitAuditBaseline = $null
    $script:PipeCallOrder.Clear()
    $script:PipeNfsProcess = New-FakeProcess
    $script:CurlCalls.Clear()
    $script:PipeAuditCollectionPath = '/redfish/v1/Managers/1/LogServices/AuditLog/Entries'
    $script:PipeAuditEntryPath = $script:PipeAuditCollectionPath + '/e1'
    $script:PipeAuditDocs = @{}
    $script:PipeAuditDocs[$script:PipeAuditCollectionPath] = ([ordered]@{ Members = @([ordered]@{ '@odata.id' = $script:PipeAuditEntryPath }) } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
    $script:PipeAuditDocs[$script:PipeAuditEntryPath] = ([ordered]@{ EventTimestamp = $pipeBaselineTs; Message = 'BIOS POST complete'; Severity = 'OK' } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
    $savedPipeGetRf = $script:GetRfHandler
    $script:GetRfHandler = {
        param([string]$Path, [bool]$NoMemo)
        if ($Path -eq $script:PipeAuditCollectionPath) {
            $script:PipeCallOrder.Add('AuditLogRead')
            return $script:PipeAuditDocs[$Path]
        }
        if ($script:PipeAuditDocs.ContainsKey($Path)) { return $script:PipeAuditDocs[$Path] }
        if ($script:XorcoreDocs.ContainsKey($Path)) { return $script:XorcoreDocs[$Path] }
        return $null
    }
    $script:CapturedPipeLogs = New-Object System.Collections.Generic.List[object]
    $savedPipeWriteBatLog = (Get-Item Function:\Write-BatLog).ScriptBlock
    function Write-BatLog {
        param(
            [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
            [string]$Level = 'INFO',
            [string]$HostIp = '',
            [string]$LogFile = ''
        )
        $script:CapturedPipeLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
    }
    try {
        $baselinePlan = New-PipePlan -PlanDir $tmp
        $baselineResult = Invoke-BatHostPipeline -Plan $baselinePlan -HostEntry $baselinePlan.hosts[0] -PlanDir $tmp -NfsHostExe $exePath
    } finally {
        Set-Item -Path Function:\Write-BatLog -Value $savedPipeWriteBatLog
        $script:GetRfHandler = $savedPipeGetRf
    }
    Assert-Equal 'DONE_UNVERIFIED' $baselineResult.State ("基线时序用例应成功：{0}" -f $baselineResult.Reason)
    $auditReadIdx = $script:PipeCallOrder.IndexOf('AuditLogRead')
    $startInstallIdx = $script:PipeCallOrder.IndexOf('Start-BatInstall')
    $waitCallIdx = $script:PipeCallOrder.IndexOf('Wait-BatInstallComplete')
    Assert-True ($auditReadIdx -ge 0) 'XorcoreBMC 流水线应在等待前读取 AuditLog'
    Assert-True ($startInstallIdx -gt $auditReadIdx) 'AuditLog 基线必须在 Start-BatInstall 之前建立'
    Assert-True ($waitCallIdx -gt $startInstallIdx) 'Start-BatInstall 应在 Wait-BatInstallComplete 之前'
    Assert-True $script:PipeWaitHasAuditBaseline '流水线应把 AuditLog 基线传给 Wait-BatInstallComplete'
    Assert-True ($script:PipeWaitAuditBaseline.Timestamps.Contains($pipeBaselineTs)) '传入基线的 Timestamps 应包含启动前读取到的 EventTimestamp'
    Assert-Equal $pipeBaselineTs ([string]$script:PipeWaitAuditBaseline.MaxTimestamp) '传入基线的 MaxTimestamp 应为启动前读取到的最大 EventTimestamp'
    Assert-True (@($script:CapturedPipeLogs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -match '安装启动前 AuditLog 基线已建立：1 条' }).Count -ge 1) '应记录安装启动前 AuditLog 基线已建立日志'

    # ===== 9) NfsHostExe 透传（Worker / Install）=====
    $script:WorkerSeenNfs = 'NOT_CALLED'
    function Invoke-BatHostPipeline {
        param($Plan, $HostEntry, [string]$PlanDir = '', [switch]$Yes, [int]$InstallTimeoutSec = 3600, [string]$NfsHostExe = '')
        $script:WorkerSeenNfs = $NfsHostExe
        return [pscustomobject]@{ Ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default ''); State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }
    $null = Invoke-BatHostWorker -Plan $plan -HostEntry $plan.hosts[0] -NfsHostExe 'C:\tools\Aoto-DevOps-Gui.exe'
    Assert-Equal 'C:\tools\Aoto-DevOps-Gui.exe' $script:WorkerSeenNfs 'Invoke-BatHostWorker 应透传 NfsHostExe'
    $null = Invoke-BatHostWorker -Plan $plan -HostEntry $plan.hosts[0]
    Assert-Equal '' $script:WorkerSeenNfs '未传 NfsHostExe 时应为空'

    $script:InstallWorkerSeenNfs = 'NOT_CALLED'
    function Invoke-BatHostWorker {
        param($Plan, $HostEntry, [string]$PlanDir = '', [switch]$Yes, [int]$InstallTimeoutSec = 3600, [string]$NfsHostExe = '')
        $script:InstallWorkerSeenNfs = $NfsHostExe
        return [pscustomobject]@{ Ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default ''); State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }
    $installPlan = New-PipePlan -PlanDir $tmp
    $installResult = Invoke-BatInstall -Plan $installPlan -Concurrency 1 -Yes -PlanDir $tmp -NfsHostExe 'C:\tools\Aoto-DevOps-Gui.exe'
    Assert-Equal 1 @($installResult.Results).Count 'Invoke-BatInstall 顺序路径应返回 1 条结果'
    Assert-Equal 'C:\tools\Aoto-DevOps-Gui.exe' $script:InstallWorkerSeenNfs 'Invoke-BatInstall 应把 NfsHostExe 透传给 worker'

    # 9b) 并发路径（Invoke-BatParallelWork）下 NfsHostExe 透传：用临时 ProjectRoot 桩验证 worker 实收参数
    $concRoot = Join-Path $tmp 'conc-root'
    $concScripts = Join-Path $concRoot 'scripts'
    New-Item -ItemType Directory -Path $concScripts -Force | Out-Null
    $stubLines = @(
        'function Import-BatCommon { param([string]$Root) }',
        'function Invoke-BatHostWorker {',
        '    param($Plan, $HostEntry, [string]$PlanDir = '''', [switch]$Yes, [int]$InstallTimeoutSec = 3600, [string]$NfsHostExe = '''')',
        '    $marker = Join-Path $PlanDir ("worker-{0}.txt" -f $HostEntry.ip)',
        '    [System.IO.File]::WriteAllText($marker, ("{0}|{1}|{2}" -f $NfsHostExe, $HostEntry.ip, [bool]$Yes))',
        '    return [pscustomobject]@{ State = ''DONE_UNVERIFIED''; Reason = ''''; Evidence = $NfsHostExe; StartedAt = (Get-Date).ToString(''o''); FinishedAt = (Get-Date).ToString(''o'') }',
        '}'
    )
    Set-Content -LiteralPath (Join-Path $concScripts 'Bat-Common.ps1') -Value $stubLines -Encoding UTF8
    $concPlan = New-PipePlan -PlanDir $tmp
    $concPlan.planId = 'xorcore-conc'
    $concPlan.path = Join-Path $tmp 'conc-plan.json'
    $concPlan.hosts = @(
        [pscustomobject]@{ ip = '10.0.0.10'; allowed = $true; allowReinstall = $true; bmcCredRef = '10.0.0.10'; state = 'DISCOVERED'; attempts = 0; reason = '' },
        [pscustomobject]@{ ip = '10.0.0.11'; allowed = $true; allowReinstall = $true; bmcCredRef = '10.0.0.11'; state = 'DISCOVERED'; attempts = 0; reason = '' }
    )
    $savedRootForConc = $script:BatDeployProjectRoot
    try {
        $script:BatDeployProjectRoot = $concRoot
        $concResult = Invoke-BatInstall -Plan $concPlan -Concurrency 2 -Yes -PlanDir $tmp -NfsHostExe 'C:\tools\Aoto-DevOps-Gui.exe'
    } finally {
        $script:BatDeployProjectRoot = $savedRootForConc
    }
    Assert-Equal 2 @($concResult.Results).Count '并发路径应返回 2 条结果'
    Assert-Equal 2 @($concResult.Results | Where-Object { $_.State -eq 'DONE_UNVERIFIED' }).Count '并发结果应均为 DONE_UNVERIFIED'
    foreach ($ip in @('10.0.0.10', '10.0.0.11')) {
        $marker = Join-Path $tmp ("worker-{0}.txt" -f $ip)
        Assert-True (Test-Path -LiteralPath $marker) ("并发 worker 应写入标记：{0}" -f $ip)
        $markerText = [System.IO.File]::ReadAllText($marker)
        Assert-True ($markerText.StartsWith('C:\tools\Aoto-DevOps-Gui.exe|' + $ip + '|')) ("并发 worker 应收到 NfsHostExe，实际：{0}" -f $markerText)
    }

    # ===== 10) CLI 参数解析接受 -NfsHostExe =====
    $parsed = ConvertFrom-BatCliArgs -Arguments @('-Plan', 'p.json', '-NfsHostExe', 'C:\Program Files\Aoto-DevOps-Gui.exe')
    Assert-Equal 'p.json' $parsed['Plan'] 'CLI 应解析 -Plan'
    Assert-Equal 'C:\Program Files\Aoto-DevOps-Gui.exe' $parsed['NfsHostExe'] 'CLI 应解析 -NfsHostExe'

    $entry = Join-Path $root 'Batch-OSDeploy.ps1'
    $missingPlan = Join-Path $tmp 'no-such-plan.json'
    $previousEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $cliCode = 0
    try {
        $cliOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $entry -Command install -Plan $missingPlan -NfsHostExe 'C:\tools\Aoto-DevOps-Gui.exe' 2>&1 | Out-String
        $cliCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousEap
    }
    Assert-Equal 2 $cliCode '缺计划文件应返回退出码 2'
    Assert-True ($cliOut -notmatch '未知参数') '入口应接受 -NfsHostExe 参数'
    Assert-True ($cliOut -match '计划文件不存在') '入口应继续执行到计划读取'

    # ===== 11) 失败提示映射（Bat-Report.ps1）：NFS/Xorcore 相关 =====
    $mediaAction = [string](Get-BatFailureAction -State 'FAILED(MEDIA_MOUNT_FAILED)')
    Assert-True ($mediaAction -match 'SMB') 'MEDIA_MOUNT_FAILED 提示应保留 SMB 说明'
    Assert-True ($mediaAction -match '445') 'MEDIA_MOUNT_FAILED 提示应保留 445 端口'
    Assert-True ($mediaAction -match 'cifs') 'MEDIA_MOUNT_FAILED 提示应保留 cifs URI 说明'
    Assert-True ($mediaAction -match 'NFS') 'MEDIA_MOUNT_FAILED 提示应说明 NFS'
    Assert-True ($mediaAction -match '111') 'MEDIA_MOUNT_FAILED 提示应包含端口 111'
    Assert-True ($mediaAction -match '2049') 'MEDIA_MOUNT_FAILED 提示应包含端口 2049'
    Assert-True ($mediaAction -match '20048') 'MEDIA_MOUNT_FAILED 提示应包含端口 20048'
    Assert-True ($mediaAction -match '防火墙') 'MEDIA_MOUNT_FAILED 提示应包含防火墙'
    Assert-True ($mediaAction -match '导出名') 'MEDIA_MOUNT_FAILED 提示应包含导出名'
    Assert-True ($mediaAction -match '绑定 IP') 'MEDIA_MOUNT_FAILED 提示应包含绑定 IP'
    Assert-True ($mediaAction -match 'share\.unc') 'MEDIA_MOUNT_FAILED 提示应包含 share.unc'
    Assert-True ($mediaAction -match '控制机 IP') 'MEDIA_MOUNT_FAILED 提示应说明 share.unc 用控制机 IP'

    $missingAction = [string](Get-BatFailureAction -State 'FAILED(NFS_HOST_MISSING)')
    Assert-True ($missingAction -match 'NfsHostExe') 'NFS_HOST_MISSING 提示应说明 -NfsHostExe'
    Assert-True ($missingAction -match 'Aoto-DevOps-Gui\.exe') 'NFS_HOST_MISSING 提示应说明宿主程序名'

    $startFailAction = [string](Get-BatFailureAction -State 'FAILED(NFS_HOST_START_FAILED)')
    Assert-True ($startFailAction -match '111') 'NFS_HOST_START_FAILED 提示应包含端口 111'
    Assert-True ($startFailAction -match '2049') 'NFS_HOST_START_FAILED 提示应包含端口 2049'
    Assert-True ($startFailAction -match '20048') 'NFS_HOST_START_FAILED 提示应包含端口 20048'
    Assert-True ($startFailAction -match '占用|防火墙') 'NFS_HOST_START_FAILED 提示应说明端口占用/防火墙排查'
    Assert-True ($startFailAction -match 'nfs-<ip>\.log') 'NFS_HOST_START_FAILED 提示应指向 NFS 宿主日志'

    Assert-True ([string](Get-BatFailureAction -State 'FAILED(TIMEOUT)') -match '介质') '既有 TIMEOUT 提示应保持'
    Assert-True ([string](Get-BatFailureAction -State 'FAILED(RAID_RAID0)') -match 'RAID') '既有 RAID_* 提示应保持'
    Assert-True ([string](Get-BatFailureAction -State 'FAILED(CREDENTIAL_MISSING)') -match 'credentialsFile') '既有 CREDENTIAL_MISSING 提示应保持'

    # summary.md 的失败项应带出 NFS 宿主启动失败建议
    $reportPlan = [pscustomobject]@{
        planId = 'xorcore-report'
        os     = 'kylin'
        iso    = 'Kylin-Server.iso'
        hosts  = @([pscustomobject]@{
                ip       = '10.0.0.10'
                brand    = 'XorcoreBMC'
                hostname = 'node-010'
                state    = 'FAILED(NFS_HOST_START_FAILED)'
                reason   = '端口 2049 已被占用'
            })
    }
    $reportPaths = @(Write-BatSummary -Plan $reportPlan -OutputDir (Join-Path $tmp 'report'))
    $reportMd = Get-Content -LiteralPath ([string]$reportPaths[1]) -Raw -Encoding UTF8
    Assert-True ($reportMd -match 'NFS_HOST_START_FAILED') 'summary.md 应记录 NFS_HOST_START_FAILED'
    Assert-True ($reportMd -match '111/2049/20048') 'summary.md 失败建议应包含 NFS 端口'
    Assert-True ($reportMd -match 'nfs-&lt;ip&gt;\.log') 'summary.md 应转义 NFS 日志路径中的尖括号'
    Assert-True ($reportMd -match 'nfs-ready-&lt;ip&gt;\.json') 'summary.md 应转义 NFS ready 路径中的尖括号'
    Assert-True ($reportMd -notmatch 'nfs-<ip>\.log') 'summary.md 不得包含未转义的 nfs-<ip>.log'
    Assert-Equal 'nfs-&lt;ip&gt;.log' (ConvertTo-BatMarkdownCell 'nfs-<ip>.log') 'Markdown 单元格应转义 < 与 >'

    # 10.1) 清理断言：无残留后台 Job，临时目录在 finally 中删除后不存在
    Assert-Equal 0 @(Get-Job -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ }).Count '测试结束时不应残留后台 Job'
    Write-Output 'test-xorcore-adapt PASS'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    $script:TempDirRemoved = -not (Test-Path -LiteralPath $tmp)
}
Assert-True $script:TempDirRemoved '测试临时目录应已清理'
Assert-Equal 0 @(Get-Job -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ }).Count '测试清理后不应残留后台 Job'
Write-Output 'test-xorcore-adapt CLEANUP OK'
exit 0

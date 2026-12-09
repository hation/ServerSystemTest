# tests/test-raid.ps1
# RAID 决策与建卷（Bat-Raid.ps1）契约测试：纯内存对象，无 Mock 服务、无网络。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-raid.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"

# 桩：拦截网络函数与日志，使建卷/等待/编排可离线断言
$script:RaidPostPath = ''
$script:RaidPostJson = ''
$script:RaidPostResponse = $null
$script:RaidPostError = ''
$script:RaidGetResponse = $null
$script:RaidGetThrows = 0
$script:RaidGetCalls = 0
$script:RaidGetPath = ''

function Post-Rf {
    param([string]$Path, [string]$Json = '')
    $script:RaidPostPath = $Path
    $script:RaidPostJson = $Json
    if (-not [string]::IsNullOrWhiteSpace($script:RaidPostError)) { throw $script:RaidPostError }
    return $script:RaidPostResponse
}

function Get-Rf {
    param([string]$Path)
    $script:RaidGetPath = $Path
    $script:RaidGetCalls++
    if ($script:RaidGetThrows -gt 0) {
        $script:RaidGetThrows--
        throw '模拟读取失败'
    }
    return $script:RaidGetResponse
}

function Write-BatLog {
    param(
        [string]$Message,
        [string]$Level = 'INFO',
        [string]$HostIp = '',
        [string]$LogFile = ''
    )
}

. "$PSScriptRoot/../scripts/Bat-Raid.ps1"

# 1) 已有可用卷 → 直接使用
$hasVol = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @([pscustomobject]@{ Id = '1'; CapacityBytes = 1099511627776; Status = 'OK' })
            Drives  = @()
        }) }
Assert-Equal (Resolve-BatRaidAction $hasVol @{ level = 'RAID1'; createIfAbsent = $true } 0).Action 'UseExisting' '已有卷直接使用'
Assert-Equal @((Resolve-BatRaidAction $hasVol @{ level = 'RAID1'; createIfAbsent = $true } 0).DriveIds).Count 0 '使用已有卷时不选盘'

# 2) 无卷且允许创建 → Create
$noVol = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @()
            Drives  = @([pscustomobject]@{ Id = '0'; Serial = 'A' }, [pscustomobject]@{ Id = '1'; Serial = 'B' })
        }) }
$d = Resolve-BatRaidAction $noVol @{ level = 'RAID1'; createIfAbsent = $true } 0
Assert-Equal $d.Action 'Create' '无卷且允许创建'
Assert-Equal $d.Level 'RAID1' '应保留配置级别'
Assert-Equal $d.DriveIds.Count 2 'RAID1 选两块盘'
Assert-Equal $d.ControllerId '1' '应带控制器 Id'

# 3) 单盘无卷 → DirectInstall（HBA 直通）
$hba = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @()
            Drives  = @([pscustomobject]@{ Id = '0'; Serial = 'A' })
        }) }
$direct = Resolve-BatRaidAction $hba @{ level = 'RAID1'; createIfAbsent = $true } 0
Assert-Equal $direct.Action 'DirectInstall' '单盘无卷应直装'
Assert-Equal $direct.DriveIds.Count 1 '直装应选一块盘'
Assert-Equal $direct.DriveIds[0] '0' '直装盘 Id 应保留'

# 4) 多盘且未允许创建 → Blocked
$multi = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @()
            Drives  = @([pscustomobject]@{ Id = '0' }, [pscustomobject]@{ Id = '1' })
        }) }
$blocked = Resolve-BatRaidAction $multi @{ level = 'JBOD'; createIfAbsent = $false } 0
Assert-Equal $blocked.Action 'Blocked' '多盘未允许创建应阻断'
Assert-Equal $blocked.Reason '无可用卷且未允许自动创建' '阻断原因应明确'

# 5) 无控制器 / 无盘 → Blocked
$empty = [pscustomobject]@{ Controllers = @() }
Assert-Equal (Resolve-BatRaidAction $empty @{ level = 'RAID1' } 0).Reason '未发现可用磁盘' '无控制器应阻断'
$noDrive = [pscustomobject]@{ Controllers = @([pscustomobject]@{ Id = '1'; Volumes = @(); Drives = @() }) }
Assert-Equal (Resolve-BatRaidAction $noDrive @{} 0).Action 'Blocked' '控制器无盘应阻断'

# 6) 级别归一化、@odata.id 兜底、RAID5 取 3 块、盘数不足阻断
$links3 = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @()
            Drives  = @(
                [pscustomobject]@{ '@odata.id' = '/redfish/v1/Chassis/1/Drives/DiskA' },
                [pscustomobject]@{ '@odata.id' = '/redfish/v1/Chassis/1/Drives/DiskB' },
                [pscustomobject]@{ '@odata.id' = '/redfish/v1/Chassis/1/Drives/DiskC' }
            )
        }) }
$d5 = Resolve-BatRaidAction $links3 @{ level = 'raid5'; createIfAbsent = $true } 0
Assert-Equal $d5.Level 'RAID5' '级别应归一化为大写'
Assert-Equal $d5.DriveIds.Count 3 'RAID5 选三块盘'
Assert-Equal $d5.DriveIds[0] 'DiskA' '@odata.id 兜底应取路径末段'

$links2 = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @()
            Drives  = @(
                [pscustomobject]@{ '@odata.id' = '/redfish/v1/Chassis/1/Drives/DiskA' },
                [pscustomobject]@{ '@odata.id' = '/redfish/v1/Chassis/1/Drives/DiskB' }
            )
        }) }
$short = Resolve-BatRaidAction $links2 @{ level = 'RAID5'; createIfAbsent = $true } 0
Assert-Equal $short.Action 'Blocked' 'RAID5 两盘应阻断'
Assert-Equal $short.Reason '盘数不足以创建 RAID5' '盘数不足原因应含级别'

# 7) 无控制器多盘直装由 diskIndex 指定；越界阻断
$noCtrl = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = ''
            Volumes = @()
            Drives  = @([pscustomobject]@{ Id = 'A' }, [pscustomobject]@{ Id = 'B' })
        }) }
$picked = Resolve-BatRaidAction $noCtrl @{ level = 'JBOD'; createIfAbsent = $false } 1
Assert-Equal $picked.Action 'DirectInstall' '无控制器多盘应直装'
Assert-Equal $picked.DriveIds[0] 'B' 'diskIndex 应指定目标盘'
Assert-Equal $picked.ControllerId '' '无控制器时 ControllerId 应为空'
Assert-Equal (Resolve-BatRaidAction $noCtrl @{ level = 'JBOD' } 5).Reason 'diskIndex 越界' '越界应阻断'

# 8) New-BatRaidVolume：POST 路径/报文与卷 Id 解析
$script:RaidPostResponse = [pscustomobject]@{ Id = '7'; '@odata.id' = '/redfish/v1/Systems/1/Storage/1/Volumes/7' }
$volId = New-BatRaidVolume -ControllerId '1' -Level 'raid1' -DriveIds @('DiskA', '/redfish/v1/Chassis/1/Drives/DiskB')
Assert-Equal $volId '7' '应返回响应中的卷 Id'
Assert-Equal $script:RaidPostPath '/redfish/v1/Systems/1/Storage/1/Volumes' '建卷 POST 路径应正确'
$body = $script:RaidPostJson | ConvertFrom-Json
Assert-Equal $body.RAIDType 'RAID1' '报文 RAIDType 应为大写级别'
Assert-True ($body.Name -like 'bat-*') '报文 Name 应为 bat- 前缀'
Assert-Equal @($body.Drives).Count 2 '报文应包含两块盘'
Assert-Equal $body.Drives[0].'@odata.id' '/redfish/v1/Chassis/1/Drives/DiskA' '盘 Id 应拼成 H3C 链接'
Assert-Equal $body.Drives[1].'@odata.id' '/redfish/v1/Chassis/1/Drives/DiskB' '完整链接应原样使用'

$script:RaidPostResponse = [pscustomobject]@{ '@odata.id' = '/redfish/v1/Systems/1/Storage/1/Volumes/9' }
Assert-Equal (New-BatRaidVolume '1' 'RAID1' @('A', 'B')) '9' '响应缺 Id 时应取 @odata.id 末段'

$script:RaidPostResponse = $null
$noIdMsg = ''
try { $null = New-BatRaidVolume '1' 'RAID1' @('A') } catch { $noIdMsg = $_.Exception.Message }
Assert-True ($noIdMsg -match '无法获取新建卷 Id') '响应无 Id 时应抛明确错误'

# 9) Wait-BatRaidVolume：就绪/超时/单次失败继续
$env:BAT_RAID_POLL_SECONDS = '0'
$script:RaidGetThrows = 0
$script:RaidGetResponse = [pscustomobject]@{ Status = [pscustomobject]@{ State = 'Enabled'; Health = 'OK' } }
Assert-True (Wait-BatRaidVolume '1' '7' 2) 'Status.State=Enabled 应视为就绪'

$script:RaidGetResponse = [pscustomobject]@{ VolumeState = 'Creating' }
Assert-True (-not (Wait-BatRaidVolume '1' '7' 1)) '卷未就绪应超时返回 false'

$script:RaidGetCalls = 0
$script:RaidGetThrows = 1
$script:RaidGetResponse = [pscustomobject]@{ Status = 'OK' }
Assert-True (Wait-BatRaidVolume '1' '7' 2) '单次读取失败后应继续轮询至就绪'
Assert-Equal $script:RaidGetCalls 2 '应先失败一次再成功一次'

# 10) Invoke-BatRaidPrepare：阻断抛错、建卷返回卷 Id、POST 异常包装
$blockedMsg = ''
try { $null = Invoke-BatRaidPrepare $empty @{ level = 'RAID1' } 0 } catch { $blockedMsg = $_.Exception.Message }
Assert-True ($blockedMsg -like 'RAID_BLOCKED:*') 'Blocked 应抛 RAID_BLOCKED'

$script:RaidPostError = ''
$script:RaidPostResponse = [pscustomobject]@{ Id = '9' }
$script:RaidGetThrows = 0
$script:RaidGetResponse = [pscustomobject]@{ Status = 'OK' }
$prep = Invoke-BatRaidPrepare $noVol @{ level = 'RAID1'; createIfAbsent = $true } 0
Assert-Equal $prep.Action 'Create' '编排应返回 Create'
Assert-Equal $prep.VolumeId '9' '编排应带新建卷 Id'
Assert-Equal $prep.DriveIds.Count 2 '编排应保留选盘结果'

$directPrep = Invoke-BatRaidPrepare $hba @{ level = 'RAID1' } 0
Assert-Equal $directPrep.Action 'DirectInstall' '单盘编排应直装'
Assert-Equal $directPrep.VolumeId '' '直装不应有卷 Id'

$script:RaidPostError = 'boom'
$createMsg = ''
try { $null = Invoke-BatRaidPrepare $noVol @{ level = 'RAID1'; createIfAbsent = $true } 0 } catch { $createMsg = $_.Exception.Message }
Assert-True ($createMsg -like 'RAID_CREATE_FAILED: *boom*') '建卷异常应包装为 RAID_CREATE_FAILED'

# 11) Storages 路径：决策/建卷/等待均使用控制器 Path；无 StoragePath 时回退旧路径
$storagesInv = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Path    = '/redfish/v1/Systems/1/Storages/1'
            Volumes = @()
            Drives  = @([pscustomobject]@{ Id = 'A' }, [pscustomobject]@{ Id = 'B' })
        }) }
$storagesDecision = Resolve-BatRaidAction $storagesInv @{ level = 'RAID1'; createIfAbsent = $true } 0
Assert-Equal $storagesDecision.StoragePath '/redfish/v1/Systems/1/Storages/1' '决策应带控制器 Path'

$script:RaidPostError = ''
$script:RaidPostResponse = [pscustomobject]@{ Id = '7' }
$null = New-BatRaidVolume -ControllerId '1' -Level 'RAID1' -DriveIds @('A', 'B') -StoragePath '/redfish/v1/Systems/1/Storages/1'
Assert-Equal $script:RaidPostPath '/redfish/v1/Systems/1/Storages/1/Volumes' '建卷 POST 应使用 Storages 路径'

$script:RaidGetResponse = [pscustomobject]@{ Status = 'OK' }
$script:RaidGetCalls = 0
Assert-True (Wait-BatRaidVolume '1' '7' 1 -StoragePath '/redfish/v1/Systems/1/Storages/1') 'Storages 路径应轮询到就绪'
Assert-Equal $script:RaidGetPath '/redfish/v1/Systems/1/Storages/1/Volumes/7' '等待 GET 应使用 Storages 路径'

$script:RaidPostResponse = [pscustomobject]@{ Id = '7' }
$null = New-BatRaidVolume -ControllerId '1' -Level 'RAID1' -DriveIds @('A', 'B')
Assert-Equal $script:RaidPostPath '/redfish/v1/Systems/1/Storage/1/Volumes' '无 StoragePath 时应回退旧路径'
$script:RaidGetCalls = 0
$null = Wait-BatRaidVolume '1' '7' 1
Assert-Equal $script:RaidGetPath '/redfish/v1/Systems/1/Storage/1/Volumes/7' '无 StoragePath 时等待应回退旧路径'

# 12) createIfAbsent 字符串容错：'true' 允许、'false' 阻断
Assert-Equal (Resolve-BatRaidAction $multi @{ level = 'JBOD'; createIfAbsent = 'true' } 0).Action 'Create' 'createIfAbsent 字符串 true 应允许创建'
Assert-Equal (Resolve-BatRaidAction $multi @{ level = 'JBOD'; createIfAbsent = 'false' } 0).Action 'Blocked' 'createIfAbsent 字符串 false 应阻断'

# 13) 单盘报文仍为 JSON 数组（JBOD 多盘只选一块）
$script:RaidPostResponse = [pscustomobject]@{ Id = '5' }
$null = New-BatRaidVolume -ControllerId '1' -Level 'JBOD' -DriveIds @('A')
$body1 = $script:RaidPostJson | ConvertFrom-Json
Assert-True ($script:RaidPostJson -match '"Drives":\[\{') '单盘报文 Drives 应为 JSON 数组'
Assert-Equal @($body1.Drives).Count 1 '单盘报文 Drives 应含一块盘'

# 14) SerialNumber 兜底：无 Id/@odata.id 时取序列号
$serialInv = [pscustomobject]@{ Controllers = @([pscustomobject]@{
            Id      = '1'
            Volumes = @()
            Drives  = @([pscustomobject]@{ SerialNumber = 'SN1' }, [pscustomobject]@{ SerialNumber = 'SN2' })
        }) }
$serialDecision = Resolve-BatRaidAction $serialInv @{ level = 'RAID1'; createIfAbsent = $true } 0
Assert-Equal $serialDecision.DriveIds[0] 'SN1' '无 Id/@odata.id 时应回退 SerialNumber'

Write-Output 'test-raid: PASS'

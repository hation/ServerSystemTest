# tests/test-precheck.ps1
# 预检、固件门槛与能力探测（Bat-Precheck.ps1）契约测试，走本地 Mock Redfish。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-precheck.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
$root = Split-Path -Parent $PSScriptRoot
. "$root/scripts/Bat-Common.ps1"
Import-BatVendorLib -Root $root
. "$root/scripts/Bat-Precheck.ps1"
# dot-source 仅导出 Set-MockDb/Start-Mock，不启动服务器
. "$PSScriptRoot/Mock-Redfish-Server.ps1"

# Mock 服务只监听明文 HTTP，测试用 http:// 连接；生产路径由 Invoke-BatPrecheck 补 https://。
function Get-TestMockPort {
    param([int]$Preferred = 19280)
    foreach ($p in (@($Preferred) + (19281..19300))) {
        $listener = $null
        try {
            $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
            $listener.Start()
            $listener.Stop()
            return $p
        } catch {
            if ($null -ne $listener) { try { $listener.Stop() } catch { } }
        }
    }
    throw '找不到可用的 Mock 端口'
}

$mockPort = Get-TestMockPort
$state = Join-Path $env:TEMP ("mock-" + [guid]::NewGuid().ToString('N') + '.json')
$log = Join-Path $env:TEMP ("mock-" + [guid]::NewGuid().ToString('N') + '.log')
Set-MockDb -Path $state

$p = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$PSScriptRoot/Mock-Redfish-Server.ps1",
    '-Port', "$mockPort", '-StateFile', $state, '-LogFile', $log
)
try {
    $ready = $false
    for ($i = 0; $i -lt 100; $i++) {
        if ($p.HasExited) { break }
        try {
            $client = New-Object System.Net.Sockets.TcpClient
            $client.Connect('127.0.0.1', $mockPort)
            $client.Close()
            $ready = $true
            break
        } catch {
            Start-Sleep -Milliseconds 200
        }
    }
    if (-not $ready) { throw "Mock 启动失败（port=$mockPort）" }
    Start-Sleep -Milliseconds 300

    $mockBase = "http://127.0.0.1:$mockPort"
    Connect-HDM -Base $mockBase -User admin -Pass admin -NoSessionCache -NonInteractive -Quiet

    # 固件版本与门槛
    Assert-Equal '3.40' (Get-BatFirmwareVersion) '应读到固件版本'
    Assert-True (Test-BatFirmwareGate '3.40' '3.31') '3.40 应通过'
    Assert-True (-not (Test-BatFirmwareGate '3.20' '3.31')) '3.20 应拦截'
    Assert-True (-not (Test-BatFirmwareGate 'not-a-version' '3.31')) '无法解析的版本应保守拦截'

    # 虚拟介质槽位
    $slots = @(Get-BatVirtualMediaSlots)
    Assert-Equal $slots.Count 2 '应有 CD/HD 两个槽'
    Assert-True (@($slots | Where-Object { $_.Id -eq 'CD' }).Count -eq 1) '应包含 CD 槽'
    Assert-True (@($slots | Where-Object { $_.Id -eq 'HD' }).Count -eq 1) '应包含 HD 槽'
    Assert-True (@($slots | Where-Object { $_.Connected -eq $true }).Count -eq 0) '初始应均未连接'

    # 存储清单：Mock 只有 Storages（复数），验证 404 回退；Drives 为链接数组
    $inventory = Get-BatStorageInventory
    Assert-True ($inventory.Controllers.Count -ge 1) '应发现存储控制器'
    Assert-Equal '1' $inventory.Controllers[0].Id '控制器 Id 应为路径末段'
    Assert-True ($inventory.Controllers[0].Volumes -is [System.Array]) 'Volumes 应为数组'
    Assert-True ($inventory.Controllers[0].Drives -is [System.Array]) 'Drives 应为数组'
    Assert-Equal @($inventory.Controllers[0].Drives).Count 2 '应展开 Drives 链接数组为 2 个硬盘'
    Assert-Equal 'DiskFront1' $inventory.Controllers[0].Drives[0].Id '首个硬盘 Id 应为 DiskFront1'
    Assert-Equal 'DiskFront2' $inventory.Controllers[0].Drives[1].Id '次个硬盘 Id 应为 DiskFront2'

    # 完整预检（HostEntry.ip 可带协议头，供 Mock 明文连接）
    $r = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ ip = $mockBase; brand = 'H3C' }) `
        -Credential @{ user = 'admin'; pass = 'admin' } `
        -FirmwareConfig @{ minHdm = '3.31'; onUnsupported = 'gate' }
    Assert-True $r.Ok '预检应通过'
    Assert-Equal '' $r.Reason '成功时 Reason 应为空'
    Assert-Equal '3.40' $r.Firmware '预检应带固件版本'
    Assert-Equal @($r.Slots).Count 2 '预检应带两个虚拟介质槽'
    Assert-True ($r.Storage.Controllers.Count -ge 1) '预检应发现存储控制器'
    Assert-Equal @($r.Storage.Controllers[0].Drives).Count 2 '预检结果应带 2 个硬盘'
    Assert-True ($r.PSObject.Properties.Name -contains 'PowerState') '预检结果应含 PowerState'
    Assert-True ($r.PSObject.Properties.Name -contains 'Brand') '预检结果应含 Brand'
    Assert-Equal 'smb' $r.MediaBackend '非 Xorcore 品牌默认 MediaBackend=smb'
    Assert-Equal 'id' $r.SlotMatch '非 Xorcore 品牌默认 SlotMatch=id'
    Assert-True (@($r.Slots | Where-Object { $_.Role -eq 'CD' }).Count -eq 1) '预检槽位应带 Role=CD'
    Assert-True (@($r.Slots | Where-Object { $_.Role -eq 'HD' }).Count -eq 1) '预检槽位应带 Role=HD'

    # 固件门槛：低于门槛时 gate 拦截 / fallback 继续
    $gate = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ ip = $mockBase; brand = 'H3C' }) `
        -Credential @{ user = 'admin'; pass = 'admin' } `
        -FirmwareConfig @{ minHdm = '3.99'; onUnsupported = 'gate' }
    Assert-True (-not $gate.Ok) '固件低于门槛且 gate 时应失败'
    Assert-True ($gate.Reason -match '^FIRMWARE_TOO_OLD:') 'gate 时应给出 CODE: detail 形式的 FIRMWARE_TOO_OLD'

    $fallback = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ ip = $mockBase; brand = 'H3C' }) `
        -Credential @{ user = 'admin'; pass = 'admin' } `
        -FirmwareConfig @{ minHdm = '3.99'; onUnsupported = 'fallback' }
    Assert-True $fallback.Ok 'fallback 时固件低版本仍应继续'
    Assert-Equal '' $fallback.Reason 'fallback 成功时 Reason 应为空'

    # 连接失败时 Ok=false 且 Reason 非空
    $bad = Invoke-BatPrecheck -HostEntry ([pscustomobject]@{ ip = 'http://127.0.0.1:1'; brand = 'H3C' }) `
        -Credential @{ user = 'admin'; pass = 'admin' } `
        -FirmwareConfig @{ minHdm = '3.31'; onUnsupported = 'gate' }
    Assert-True (-not $bad.Ok) '不可达主机预检应失败'
    Assert-True (-not [string]::IsNullOrWhiteSpace($bad.Reason)) '失败时应给出原因'
} finally {
    if ($null -ne $p -and -not $p.HasExited) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        $p.WaitForExit(5000) | Out-Null
    }
    Remove-Item -LiteralPath $state, $log -Force -ErrorAction SilentlyContinue
}

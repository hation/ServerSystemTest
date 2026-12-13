# tests/test-http-layer.ps1
# Task 1 测试：公共库 HTTP 层 + Mock 服务器
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

# 测试隔离：本文件只验证 HTTP 层与认证模式判定，关闭会话缓存，
# 避免同进程早先用例写入的有效 Token 被后续用例（如“错误密码必须失败”）复用而失去确定性。
$env:H3C_NO_SESSION_CACHE = '1'

$MockBase = Get-TestMockBase

# ==== 1. Basic 连接 + 通用请求 ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:AuthMode 'Basic'
    $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
    Assert-Equal $bios.Attributes.IOMMU 'Disabled'
    Assert-Equal $bios.Attributes.'XHCI2enable(MCM1/Die0)' 'Auto'
    $settings = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal $settings.Attributes.IOMMU 'Disabled'
    # 日志契约：每个请求一行 METHOD PATH STATUS
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'GET /redfish/v1/ 200') $true -Msg '日志应包含服务根请求行'
    Assert-Equal ($log -contains 'GET /redfish/v1/Systems/1/Bios 200') $true -Msg '日志应包含 Bios 请求行'
} finally {
    Stop-Mock
}

# ==== 2. Read-YesNo：env 优先 ====
$env:H3C_AUTO_YES = 'Y'
Assert-Equal (Read-YesNo) $true -Msg 'H3C_AUTO_YES=Y 应返回 $true'
$env:H3C_AUTO_YES = 'N'
Assert-Equal (Read-YesNo) $false -Msg 'H3C_AUTO_YES=N 应返回 $false'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue

# ==== 3. Session 流：Basic 探测 401 → Session 登录取 token ====
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:AuthMode 'Session'
    Assert-Equal $script:Token 'testtoken'
    $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
    Assert-Equal $bios.Attributes.IOMMU 'Disabled'
} finally {
    Stop-Mock
}

# ==== 4. PATCH：400 分支 + 合法合并 + 持久化 ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    # 非法值（CorePerformanceBoost=Enabled 不在 Auto|Disabled）→ throw 且消息含 PropertyValueNotInList
    $threw = $false
    try {
        Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"CorePerformanceBoost":"Enabled"}}'
    } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match 'PropertyValueNotInList') $true -Msg '400 错误消息应含 PropertyValueNotInList'
    }
    Assert-Equal $threw $true -Msg '非法值应抛异常'
    # 合法值 → 合并并回读
    $r = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}'
    Assert-Equal $r.Attributes.IOMMU 'Enabled'
    $settings = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal $settings.Attributes.IOMMU 'Enabled'
    $statePath = $script:MockStateFile
} finally {
    Stop-Mock
}
# 写操作后 StateFile 已持久化
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
Assert-Equal $db.settings.Attributes.IOMMU 'Enabled' -Msg '写操作后 StateFile 应持久化'
# 复用同一 StateFile 重启 Mock，待生效值应保持
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $settings = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal $settings.Attributes.IOMMU 'Enabled' -Msg '重启后待生效值应保持'
} finally {
    Stop-Mock
}

# ==== 5. Mock 契约冒烟 ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    # Reset → 204
    $r = Post-Rf -Path '/redfish/v1/Systems/1/Actions/ComputerSystem.Reset' -Json '{"ResetType":"ForceRestart"}'
    Assert-Equal ($null -eq $r) $true -Msg 'Reset 应返回 204'
    # 注册表（真机结构：{id} 为 MessageRegistryFile 壳，本体在 {id}.json；Attributes 为数组格式）
    $reg = Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json'
    Assert-Equal $reg.Id 'BiosAttributeRegistryH65.5.97' -Msg '.json 注册表本体应可读'
    $iommu = @($reg.RegistryEntries.Attributes | Where-Object { $_.AttributeName -eq 'IOMMU' })[0]
    Assert-Equal $iommu.Value[0].ValueName 'Disabled' -Msg '注册表数组格式应能取 IOMMU 允许值'
    $reg2 = Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97/'
    Assert-Equal $reg2.Id 'BiosAttributeRegistryH65.5.97'
    $coll = Get-Rf '/redfish/v1/Registries'
    Assert-Equal $coll.Members[0].'@odata.id' '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97'
    # AccountService
    $as = Get-Rf '/redfish/v1/AccountService'
    Assert-Equal $as.Id 'AccountService'
    $acc = Get-Rf '/redfish/v1/AccountService/Accounts'
    Assert-Equal $acc.'Members@odata.count' 1
    Assert-Equal $acc.Members[0].'@odata.id' '/redfish/v1/AccountService/Accounts/1'
    $pp = Get-Rf '/redfish/v1/AccountService/PasswordPolicy'
    Assert-Equal $pp.Id 'PasswordPolicy'
    # eth1：GET + PATCH 回读（切换 DHCP 只带 AddressOrigin，真机 IPMI 语义）
    $eth1 = Get-Rf '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
    Assert-Equal $eth1.MACAddress '7C:6A:D7:E3:6C:A4'
    Assert-Equal $eth1.IPv4Addresses[0].AddressOrigin 'Static'
    $r = Patch-Rf -Path '/redfish/v1/Managers/1/EthernetInterfaces/eth1' -Json '{"IPv4Addresses":[{"AddressOrigin":"DHCP"}]}'
    Assert-Equal $r.IPv4Addresses[0].AddressOrigin 'DHCP'
    Assert-Equal $r.IPv4Addresses[0].Address '192.168.1.2' -Msg '最小 body 应保留地址字段原值'
    $eth1b = Get-Rf '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
    Assert-Equal $eth1b.IPv4Addresses[0].AddressOrigin 'DHCP'
} finally {
    Stop-Mock
}

# ==== 6. 开关：-NoRegistry / -NoComplexity → 404，BIOS PATCH 不受影响 ====
Start-Mock -AuthMode Basic -NoRegistry -NoComplexity
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $threw = $false
    try { Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97' } catch { $threw = $true }
    Assert-Equal $threw $true -Msg '-NoRegistry 时注册表应 404'
    $threw = $false
    try { Get-Rf '/redfish/v1/AccountService/PasswordPolicy' } catch { $threw = $true }
    Assert-Equal $threw $true -Msg '-NoComplexity 时 PasswordPolicy 应 404'
    # allowed 校验独立于开关，合法 PATCH 仍应成功
    $r = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}'
    Assert-Equal $r.Attributes.IOMMU 'Enabled'
} finally {
    Stop-Mock
}

# ==== 7. ProtectedAuthRequired：根服务开放(200 不鉴权)但受保护资源拒绝 Basic（真机现场场景）====
#     密码错误 → Connect-HDM 必须快速失败并提示认证失败，不得再误报"已连接 Basic"
Start-Mock -AuthMode Basic -ProtectedAuthRequired
try {
    $threw = $false
    try { Connect-HDM -Base $MockBase -User admin -Pass wrong } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '认证失败') $true -Msg '错误密码应提示认证失败（不得误报已连接）'
    }
    Assert-Equal $threw $true -Msg '错误密码应抛认证失败异常'
    # 密码正确但 Basic 被资源拒绝 → 自动转 Session 登录，后续请求带 token 正常
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:AuthMode 'Session' -Msg 'Basic 被拒时应自动转 Session'
    Assert-Equal $script:Token 'testtoken'
    $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
    Assert-Equal $bios.Attributes.IOMMU 'Disabled' -Msg 'Session 认证下受保护资源应可读'
} finally {
    Stop-Mock
}

# ==== 8. Basic 模式正常路径回归：受保护资源验证通过 → 仍为 Basic（受保护资源验证不破坏原流程）====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:AuthMode 'Basic' -Msg '受保护资源验证 200 时仍应保持 Basic'
} finally {
    Stop-Mock
}

# ==== 9. Xorcore：If-Match 条件写（ETag 保留双引号，经临时头文件下发）====
Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $etag = Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ([string]::IsNullOrWhiteSpace($etag)) $false -Msg '应能读取 Bios/Settings 的 ETag'
    Assert-Equal ($etag -match '^W/".+"$') $true -Msg ('ETag 应保留 W/"..." 形式（实际：' + $etag + '）')
    # 携带 If-Match → 写入成功
    $r = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}' -Headers @("If-Match: $etag")
    Assert-Equal $r.Attributes.IOMMU 'Enabled' -Msg '带 If-Match 的写入应成功'
    # 不携带 If-Match → 412（证明 Mock 的条件写确实生效）
    $threw = $false
    try {
        Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Disabled"}}'
    } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match 'HTTP 412') $true -Msg '缺少 If-Match 应返回 412'
    }
    Assert-Equal $threw $true -Msg '缺少 If-Match 的写入应被拒绝'
    # 每次成功写入后 ETag 变化，下一次写前必须重读
    $etag2 = Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ($etag2 -eq $etag) $false -Msg ('写入后 ETag 应变化（旧 {0}，新 {1}）' -f $etag, $etag2)
} finally {
    Stop-Mock
}

Write-Output 'PASS: test-http-layer.ps1 全部通过'

# tests/test-dhcp-discovery.ps1
# Task 3：DHCP 发现脚本骨架——参数校验 / -DryRun / -Action Cleanup 的真实子进程退出码断言。
# 测试通过真实调用子进程（powershell -File）并断言退出码与 stdout，不做空断言。
. "$PSScriptRoot\test-helpers.ps1"

$script = Join-Path $PSScriptRoot '..\scripts\discovery\Invoke-HdmDhcpDiscovery.ps1'

# 用真实子进程执行脚本，返回其退出码（Start-Process -Wait -PassThru 在 PS 5.1 下可靠给出 ExitCode）
function Invoke-Discovery {
    param([string[]]$CliArgs)
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $CliArgs
    $p = Start-Process powershell -ArgumentList $all -PassThru -Wait -NoNewWindow
    return $p.ExitCode
}

$tmp = Join-Path $env:TEMP ('hdmdhcp-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    # 参数校验失败统一 exit 2
    Assert-Equal (Invoke-Discovery -CliArgs @('-InterfaceIndex', '1', '-PoolStart', '10.0.0.250', '-PoolEnd', '10.0.0.10', '-Json')) 2 '池起>止'
    Assert-Equal (Invoke-Discovery -CliArgs @('-InterfaceIndex', '1', '-PrefixLength', '40', '-Json')) 2 '前缀越界'
    Assert-Equal (Invoke-Discovery -CliArgs @('-InterfaceIndex', '1', '-OutDir', 'relative', '-Json')) 2 'OutDir 相对'
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-Json')) 2 'Cleanup 缺 StatePath'
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', 'x.json', '-Json')) 2 'Cleanup 相对路径'

    # Cleanup 幂等：state 指向不存在的 IP/规则名时仍应成功 exit 0
    $stateFile = Join-Path $tmp 'dhcp-state.json'
    $stateJson = '{"interfaceIndex":1,"addedIp":"203.0.113.254","firewallRule":"H3C-DHCP-Discovery-999999"}'
    [System.IO.File]::WriteAllText($stateFile, $stateJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', $stateFile, '-Json')) 0 'Cleanup 幂等（不存在的 IP/规则）'

    # 真实删除失败 → exit 2（用存在但不可删除的回环地址 127.0.0.1 触发真实失败）
    $lo = Get-NetIPAddress -IPAddress '127.0.0.1' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $lo) {
        $failState = Join-Path $tmp 'dhcp-state-fail.json'
        $failJson = '{"interfaceIndex":' + $lo.InterfaceIndex + ',"addedIp":"127.0.0.1","firewallRule":""}'
        [System.IO.File]::WriteAllText($failState, $failJson, (New-Object System.Text.UTF8Encoding($false)))
        Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', $failState, '-Json')) 2 'Cleanup 真实删除失败 → exit 2'
        Assert-Equal (Test-Path -LiteralPath $failState) $true 'Cleanup 失败时 state 保留'
    } else {
        Write-Output 'WARN: 未探测到 127.0.0.1，跳过「真实删除失败」用例'
    }

    # DryRun 合法 → exit 0 且 stdout 含 mode=dhcp 计划
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $script -InterfaceIndex 1 -PoolStart 10.0.0.10 -PoolEnd 10.0.0.250 -PrefixLength 24 -DryRun -Json
    Assert-Equal $LASTEXITCODE 0 'DryRun 退出码'
    Assert-Equal (($out | Out-String) -match '"mode"\s*:\s*"dhcp"') $true 'DryRun 含 mode=dhcp'
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

Write-Output 'test-dhcp-discovery: OK'

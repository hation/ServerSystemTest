# tests/test-bios-apply-cli.ps1
# CLI bios-apply/fru-set 桥接测试：mock 分支输出汇总（只纳入 allowed 主机），
# bios 护栏拒绝含 network/protocol/accounts 字段的配置，缺参退出码 2。
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $root 'Batch-OSDeploy.ps1'
$tmp = Join-Path $env:TEMP ("batbiosapply-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

function Invoke-Cli {
    param([string[]]$Arguments)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $cli @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
}

try {
    $planPath = Join-Path $tmp 'plan.json'
    [pscustomobject]@{
        hosts = @(
            [pscustomobject]@{ ip = '10.0.0.12'; allowed = $true; state = 'DISCOVERED' },
            [pscustomobject]@{ ip = '10.0.0.13'; allowed = $true; state = 'DISCOVERED' },
            [pscustomobject]@{ ip = '10.0.0.14'; allowed = $false; state = 'DISCOVERED' }
        )
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $planPath -Encoding UTF8

    $biosPath = Join-Path $tmp 'bios.json'
    '{"bootMode":"UEFI"}' | Set-Content -LiteralPath $biosPath -Encoding UTF8
    $badBiosPath = Join-Path $tmp 'bios-bad.json'
    '{"bootMode":"UEFI","network":[{"ip":"10.0.0.1"}]}' | Set-Content -LiteralPath $badBiosPath -Encoding UTF8

    # ===== 1) bios-apply mock：仅处理 allowed 主机，Json 键名齐全 =====
    $bios = Invoke-Cli -Arguments @('bios-apply', '-Mock', '-Plan', $planPath, '-User', 'admin', '-ConfigPath', $biosPath, '-Json')
    Assert-Equal $bios.Code 0 $bios.Output
    $biosJson = $bios.Output.Substring($bios.Output.IndexOf('{')) | ConvertFrom-Json
    Assert-Equal $biosJson.command 'bios-apply' 'command 字段'
    Assert-Equal $biosJson.kind 'bios' 'kind 字段'
    Assert-Equal $biosJson.total 2 'mock 只纳入 allowed 主机'
    Assert-Equal $biosJson.ok 2 'mock 全部 ok'
    Assert-Equal $biosJson.failed 0 'mock 无失败'
    Assert-Equal @($biosJson.results).Count 2 'results 明细数'
    Assert-True (@($biosJson.results | Where-Object { -not $_.ok }).Count -eq 0) 'mock 无失败明细'

    # ===== 2) fru-set mock =====
    $fru = Invoke-Cli -Arguments @('fru-set', '-Mock', '-Plan', $planPath, '-User', 'admin', '-FruSet', 'ProductName=H3C', '-Json')
    Assert-Equal $fru.Code 0 $fru.Output
    $fruJson = $fru.Output.Substring($fru.Output.IndexOf('{')) | ConvertFrom-Json
    Assert-Equal $fruJson.command 'fru-set' 'command 字段'
    Assert-Equal $fruJson.kind 'fru' 'kind 字段'
    Assert-Equal $fruJson.total 2 'fru-set mock 只纳入 allowed 主机'
    Assert-Equal $fruJson.ok 2 'fru-set mock 全部 ok'

    # ===== 3) 缺 -FruSet → 退出码 2 =====
    $missing = Invoke-Cli -Arguments @('fru-set', '-Mock', '-Plan', $planPath, '-User', 'admin', '-Json')
    Assert-Equal $missing.Code 2 '缺 -FruSet 应退出 2'
    Assert-True ($missing.Output -match 'FruSet') '错误应提示 FruSet'

    # ===== 4) bios 护栏：含 network 字段的配置被拒（错误文案含字段名）→ 退出码 2 =====
    $guard = Invoke-Cli -Arguments @('bios-apply', '-Mock', '-Plan', $planPath, '-User', 'admin', '-ConfigPath', $badBiosPath, '-Json')
    Assert-Equal $guard.Code 2 '含 network 的 BIOS 配置应退出 2'
    Assert-True ($guard.Output -match 'network') '错误文案应含字段名 network'

    Write-Output 'test-bios-apply-cli: PASS'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

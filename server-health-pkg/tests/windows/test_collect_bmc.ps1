# Windows 带外 BMC 采集回归（离线，不联网；夹具 + 函数打桩替代真实 BMC）
#
# 覆盖场景：
#   1) Redfish 正常：facts/env/findings 三件产物齐全，source=redfish，五个判定全 PASS
#   2) Redfish 降级：SEL Critical / 传感器 Critical / PSU 冗余丢失 → BMC-001/002/003 FAIL 且退出码 1
#   3) Redfish 401 → 回退 ipmitool，source=oob-ipmi，请求数=5（每资源只取一次）
#   4) BMC 完全不可达：bmc.available=no、判定全 SKIP、退出码 0（不崩、不假绿）
#   5) 请求硬上限：MaxRequests 压到 3，后续资源不再请求，BMC-005 记降级
#   6) 凭据红线：SH_BMC_PASS 不落盘、不打印
#   7) raw 脱敏：响应里的 Password 字段不落盘
#   8) 输出目录含空格（C:\...\My Out Dir）能跑通
#   9) ipmitool 缺失：优雅 SKIP 并写明中文原因
#  10) 参数错误退出码 2
#  11) 脚本编码：.ps1 必须是 CRLF

$script:HappyFixture = Join-Path $script:FixturesRoot 'oob-redfish-h620'
$script:UnauthFixture = Join-Path $script:FixturesRoot 'oob-redfish-unauth'
$script:IpmiFixture = Join-Path $script:FixturesRoot 'oob-ipmi-h620'
$script:UnreachableFixture = Join-Path $script:FixturesRoot 'oob-unreachable'

# 断言 findings.tsv 每行都是 11 列（id status severity title actual expected evidence impact hint runbook source）
function Assert-FindingsShape {
    param([string]$Out)
    $file = Join-Path $Out 'phase-oob\findings.tsv'
    Assert-FileExists $file '必须产出 phase-oob/findings.tsv'
    $lines = Get-FileLines $file
    Assert-Equal 5 $lines.Count 'findings 必须恰好 5 条（BMC-001..005）'
    $i = 0
    foreach ($line in $lines) {
        $i++
        Assert-Equal 11 (@($line -split "`t").Count) ('第 {0} 行 findings 必须 11 列' -f $i)
    }
}

# 断言 facts/*.tsv 每行 5 列、source 在带外白名单里、key 字符合法
function Assert-FactsContract {
    param([string]$Out)
    $file = Join-Path $Out 'phase-oob\facts\bmc.tsv'
    Assert-FileExists $file '必须产出 phase-oob/facts/bmc.tsv'
    foreach ($line in (Get-FileLines $file)) {
        $cols = @($line -split "`t")
        Assert-Equal 5 $cols.Count ('facts 行必须 5 列：' + $line)
        if ($cols.Count -lt 5) { continue }
        Assert-True ($cols[0] -match '^[A-Za-z0-9._:-]+$') ('fact key 字符合法：' + $cols[0])
        Assert-True (($cols[2] -ceq 'redfish') -or ($cols[2] -ceq 'oob-ipmi')) ('source 必须在带外白名单（redfish|oob-ipmi）：' + $cols[2])
    }
}

# 断言 TSV 用 LF（Linux 侧 awk 按 \n 切列，带 CR 会把最后一列弄脏）
function Assert-TsvUsesLf {
    param([string]$Path)
    $text = Read-TextUtf8 $Path
    Assert-False ($text -clike "*`r*") ('TSV 不得含 CR（Linux 侧 awk 会读脏）：' + (Split-Path -Leaf $Path))
}

Test-Case 'redfish_ok_facts_and_findings' {
    $out = Join-Path (New-TestTempDir 'redfish-ok') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Redfish', '-Out', $out, '-MockFixture', $script:HappyFixture, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '无 FAIL 时退出码 0'
    Assert-FactsContract $out
    Assert-Equal 'yes' (Get-FactValue 'bmc' 'bmc.available' $out) 'BMC 可用'
    Assert-Equal 'redfish' (Get-FactField 'bmc' 'bmc.available' $out 2) 'source 必须是 redfish'
    Assert-Equal 'redfish' (Get-FactValue 'bmc' 'bmc.protocol' $out) '协议标注 redfish'
    Assert-Equal '0' (Get-FactValue 'bmc' 'bmc.sel.critical.count' $out) 'SEL 无 Critical'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) '传感器名归一成合法 key 且状态 ok'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.sensor.FAN2.status' $out) '风扇状态 ok'
    Assert-Equal '2' (Get-FactValue 'bmc' 'bmc.psu.count' $out) '两个 PSU'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out) '两个 PSU 都 OK → 冗余 ok'
    Assert-Equal 'H620-G50' (Get-FactValue 'bmc' 'bmc.asset.model' $out) '资产型号'
    Assert-Equal 'H620G50SNABC123' (Get-FactValue 'bmc' 'bmc.asset.serial' $out) '资产序列号'

    Assert-Equal 'H620-G50' (Get-EnvValue 'model' $out) 'env.model'
    Assert-Equal 'H620G50SNABC123' (Get-EnvValue 'serial' $out) 'env.serial'
    Assert-Equal '2.30' (Get-EnvValue 'bmc.version' $out) 'env.bmc.version 取自 Managers.FirmwareVersion'
    Assert-Equal 'H620G50SNABC123' (Get-EnvValue 'machine_id' $out) 'machine_id 优先用 SN'
    Assert-Equal 'sn' (Get-EnvValue 'id_quality' $out) 'id_quality=sn'

    Assert-FindingsShape $out
    foreach ($id in @('BMC-001', 'BMC-002', 'BMC-003', 'BMC-004', 'BMC-005')) {
        Assert-Equal 'PASS' (Get-FindingField $id $out 1) ($id + ' 应 PASS')
        Assert-Equal 'redfish' (Get-FindingField $id $out 10) ($id + ' source=redfish')
    }

    # 请求纪律：硬上限 40、每资源只取一次、请求数可追溯
    $requests = [int](Get-FactValue 'bmc' 'bmc.requests.count' $out)
    Assert-True ($requests -gt 0) '必须记录请求次数'
    Assert-True ($requests -le 40) '请求数受 40 硬上限约束'
    $log = Join-Path $Out 'phase-oob\raw\oob-requests.log'
    Assert-FileExists $log '必须有请求流水（可追溯）'
    $logLines = Get-FileLines $log
    Assert-Equal $requests $logLines.Count 'fact 里的请求数与流水行数一致'
    $resources = @($logLines | ForEach-Object { (@($_ -split "`t"))[2] })
    $unique = @($resources | Select-Object -Unique)
    Assert-Equal $resources.Count $unique.Count '每资源只取一次（流水里不得出现重复资源）'

    Assert-TsvUsesLf (Join-Path $Out 'phase-oob\facts\bmc.tsv')
    Assert-TsvUsesLf (Join-Path $Out 'phase-oob\env.tsv')
    Assert-TsvUsesLf (Join-Path $Out 'phase-oob\findings.tsv')

    Assert-FileExists (Join-Path $Out 'phase-oob\raw\redfish-sel-entries.json') 'SEL 原始响应必须留档'
    Assert-FileExists (Join-Path $Out 'phase-oob\raw\redfish-power.json') 'Power 原始响应必须留档'
}

Test-Case 'redfish_degraded_findings' {
    # 在临时副本上改写三个资源，绝不改仓库夹具
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag 'degraded'
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Chassis\1\Thermal\index.json') @'
{
  "@odata.id": "/redfish/v1/Chassis/1/Thermal",
  "Id": "Thermal",
  "Temperatures": [
    { "Name": "CPU1 Temp", "ReadingCelsius": 98, "Status": { "State": "Enabled", "Health": "Critical" } },
    { "Name": "CPU2 Temp", "ReadingCelsius": 47, "Status": { "State": "Enabled", "Health": "OK" } }
  ],
  "Fans": [
    { "Name": "FAN1", "Reading": 9000, "Status": { "State": "Enabled", "Health": "OK" } },
    { "Name": "FAN2", "Reading": 1200, "Status": { "State": "Enabled", "Health": "Warning" } }
  ]
}
'@
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Chassis\1\Power\index.json') @'
{
  "@odata.id": "/redfish/v1/Chassis/1/Power",
  "Id": "Power",
  "PowerSupplies": [
    { "Name": "PS1", "Model": "PSU-800W", "Status": { "State": "Enabled", "Health": "OK" } },
    { "Name": "PS2", "Model": "PSU-800W", "Status": { "State": "Enabled", "Health": "Critical" } }
  ]
}
'@
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Systems\1\LogServices\SEL\Entries\index.json') @'
{
  "Members@odata.count": 3,
  "Members": [
    { "Id": "1", "Name": "Power Supply PS2", "Severity": "Critical", "Message": "Power Supply AC lost" },
    { "Id": "2", "Name": "Temperature CPU1 Temp", "Severity": "Critical", "Message": "Upper Critical going high" },
    { "Id": "3", "Name": "System Boot", "Severity": "OK", "Message": "System transitioned to running" }
  ]
}
'@

    $out = Join-Path (New-TestTempDir 'redfish-degraded') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 1 $r.ExitCode '存在 FAIL 时退出码 1'
    Assert-FindingsShape $out
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-001' $out 1) 'SEL 2 条 Critical → BMC-001 FAIL'
    Assert-Contains (Get-FindingField 'BMC-001' $out 4) '2' 'BMC-001 的 actual 要写出 critical 条数'
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-002' $out 1) '有 Critical 传感器 → BMC-002 FAIL'
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-003' $out 1) 'PSU 非 OK → BMC-003 FAIL'
    Assert-Equal 'degraded' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out) 'PSU 冗余降级'
    Assert-Equal 'cr' (Get-FactValue 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) 'Critical 映射成 cr'
    Assert-Equal 'warn' (Get-FactValue 'bmc' 'bmc.sensor.FAN2.status' $out) 'Warning 映射成 warn'
    Assert-Equal 'PASS' (Get-FindingField 'BMC-005' $out 1) '资源全采到 → BMC-005 PASS'
}

Test-Case 'redfish_401_falls_back_to_ipmi' {
    $out = Join-Path (New-TestTempDir 'fallback') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:UnauthFixture, '-User', 'svc-oob')

    Assert-Equal 1 $r.ExitCode 'IPMI 夹具里有 Critical → 退出码 1'
    Assert-FactsContract $out
    Assert-Equal 'yes' (Get-FactValue 'bmc' 'bmc.available' $out) 'Redfish 401 后回退 IPMI，BMC 仍可用'
    Assert-Equal 'oob-ipmi' (Get-FactValue 'bmc' 'bmc.protocol' $out) '协议降级为 oob-ipmi'
    Assert-Equal 'oob-ipmi' (Get-FactField 'bmc' 'bmc.available' $out 2) 'source 必须是 oob-ipmi'
    Assert-Equal '2' (Get-FactValue 'bmc' 'bmc.sel.critical.count' $out) 'SEL 里 2 条 Critical（排除 non-critical）'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.sensor.CPU0_Temp.status' $out) '传感器名归一（空格→下划线）'
    Assert-Equal '2' (Get-FactValue 'bmc' 'bmc.psu.count' $out) '两个 PSU'
    Assert-Equal 'degraded' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out) '任一 PSU 非 ok → degraded'
    Assert-Equal 'H620-G50' (Get-FactValue 'bmc' 'bmc.asset.model' $out) 'IPMI 回退也取资产型号'
    Assert-Equal 'H620G50SNABC999' (Get-FactValue 'bmc' 'bmc.asset.serial' $out) 'IPMI 回退也取资产序列号'
    Assert-Equal '2.30' (Get-EnvValue 'bmc.version' $out) 'BMC 版本取自 mc info'

    # 每资源只取一次：1 次 Redfish 服务根（401）+ 5 个只读命令（mc info / fru print / sel elist / sensor list / sdr psu）
    $requests = [int](Get-FactValue 'bmc' 'bmc.requests.count' $out)
    Assert-Equal 6 $requests 'Redfish 尝试 1 次 + IPMI 5 个只读请求'
    $logLines = Get-FileLines (Join-Path $Out 'phase-oob\raw\oob-requests.log')
    $resources = @($logLines | ForEach-Object { (@($_ -split "`t"))[2] })
    Assert-Equal $resources.Count (@($resources | Select-Object -Unique).Count) '每个 IPMI 资源只取一次'

    Assert-FindingsShape $out
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-001' $out 1) 'IPMI 侧 Critical → BMC-001 FAIL'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-005' $out 1) 'Redfish 不可用回退 IPMI → BMC-005 记降级'
    Assert-Equal 'oob-ipmi' (Get-FindingField 'BMC-001' $out 10) 'findings 的 source 必须跟协议一致'
    Assert-FileExists (Join-Path $Out 'phase-oob\raw\oob-redfish-error.txt') 'Redfish 失败要留中文原因'
    Assert-Contains (Read-TextUtf8 (Join-Path $Out 'phase-oob\raw\oob-redfish-error.txt')) '401' '原因里要带状态码'
}

Test-Case 'bmc_unreachable_is_skip_not_green' {
    $out = Join-Path (New-TestTempDir 'unreachable') 'out'
    $missingIpmi = Join-Path $env:TEMP 'no-such-dir\ipmitool.exe'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:UnreachableFixture, '-IpmiToolPath', $missingIpmi, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode 'BMC 完全不可达也必须退出 0（不算失败）'
    Assert-Equal 'no' (Get-FactValue 'bmc' 'bmc.available' $out) 'bmc.available=no'
    Assert-Equal '' (Get-FactRow 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) '不写任何传感器 key'
    $facts = Get-FileLines (Join-Path $out 'phase-oob\facts\bmc.tsv')
    Assert-Equal 0 (@($facts | Where-Object { $_ -clike 'bmc.sel.*' }).Count) '不造 SEL 假 0'
    Assert-Equal 0 (@($facts | Where-Object { $_ -clike 'bmc.psu.*' }).Count) '不造 PSU 假 0'

    Assert-FindingsShape $out
    foreach ($id in @('BMC-001', 'BMC-002', 'BMC-003', 'BMC-004', 'BMC-005')) {
        Assert-Equal 'SKIP' (Get-FindingField $id $out 1) ($id + ' 无数据源必须 SKIP，不能假 PASS')
    }
    Assert-FileExists (Join-Path $out 'phase-oob\raw\oob-unreachable.txt') '不可达要留中文原因文件'
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'phase-oob\raw\oob-unreachable.txt')) '不可达' '原因必须中文说明'
}

Test-Case 'request_cap_stops_early' {
    $out = Join-Path (New-TestTempDir 'cap') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:HappyFixture, '-MaxRequests', '3', '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '上限导致降级不等于 FAIL，退出码仍为 0'
    Assert-Equal '3' (Get-FactValue 'bmc' 'bmc.requests.count' $out) '请求数被压到上限 3'
    Assert-Equal 'yes' (Get-FactValue 'bmc' 'bmc.available' $out) '已采到的服务根可用性照常写'
    Assert-Equal '' (Get-FactRow 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) '配额用尽后不再取传感器'
    Assert-Equal 3 (Get-FileLines (Join-Path $out 'phase-oob\raw\oob-requests.log')).Count '流水恰好 3 行'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-005' $out 1) '采集不完整 → BMC-005 WARN'
    Assert-Contains (Get-FindingField 'BMC-005' $out 4) '上限' 'BMC-005 的 actual 要说明上限'
    Assert-FileExists (Join-Path $out 'phase-oob\raw\oob-capped.txt') '上限截断要留痕'
}

Test-Case 'credentials_never_written' {
    $secret = 'Sh-P@ss-9f3a'
    $out = Join-Path (New-TestTempDir 'secret') 'out'
    $old = $env:SH_BMC_PASS
    try {
        $env:SH_BMC_PASS = $secret
        $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:HappyFixture, '-User', 'svc-oob')
    } finally {
        if ($null -eq $old) { Remove-Item Env:SH_BMC_PASS -ErrorAction SilentlyContinue } else { $env:SH_BMC_PASS = $old }
    }

    Assert-Equal 0 $r.ExitCode '正常走完'
    Assert-NotContains $r.Output $secret '标准输出不得打印口令'
    $files = Get-AllFiles $out
    Assert-True ($files.Count -gt 0) '必须产出文件'
    foreach ($f in $files) {
        Assert-NotContains ([IO.Path]::GetFileName($f)) $secret ('文件名不得含口令：' + $f)
        Assert-NotContains (Read-TextUtf8 $f) $secret ('文件内容不得含口令：' + $f)
    }
}

Test-Case 'raw_response_is_sanitized' {
    $secret = 'M0ck-S3cr3t-77'
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag 'sanitize'
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Managers\1\index.json') (@'
{
  "@odata.id": "/redfish/v1/Managers/1",
  "Id": "1",
  "Name": "BMC",
  "ManagerType": "BMC",
  "FirmwareVersion": "2.30",
  "Password": "SECRET_PLACEHOLDER",
  "Status": { "State": "Enabled", "Health": "OK" }
}
'@).Replace('SECRET_PLACEHOLDER', $secret)

    $out = Join-Path (New-TestTempDir 'sanitize-out') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '脱敏不影响整体流程'
    $raw = Read-TextUtf8 (Join-Path $out 'phase-oob\raw\redfish-manager.json')
    Assert-NotContains $raw $secret 'Manager 响应里的口令不得落盘'
    Assert-Contains $raw '已脱敏' '被脱敏的行必须留下可追溯标记'
    Assert-Equal '2.30' (Get-EnvValue 'bmc.version' $out) '脱敏只作用于落盘，不影响解析'
}

Test-Case 'out_dir_with_spaces' {
    $out = Join-Path (New-TestTempDir 'spaces') 'My Out Dir\oob out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:HappyFixture, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '含空格输出目录不得失败'
    Assert-FileExists (Join-Path $out 'phase-oob\facts\bmc.tsv') '含空格目录下也要产出 facts'
    Assert-FileExists (Join-Path $out 'phase-oob\findings.tsv') '含空格目录下也要产出 findings'
}

Test-Case 'ipmitool_missing_is_skip_with_reason' {
    $out = Join-Path (New-TestTempDir 'noipmi') 'out'
    $missingIpmi = Join-Path $env:TEMP 'no-such-dir\ipmitool.exe'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Ipmi', '-Out', $out, '-IpmiToolPath', $missingIpmi, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '缺 ipmitool 属 SKIP，退出码 0'
    Assert-Equal 'no' (Get-FactValue 'bmc' 'bmc.available' $out) '缺工具 → bmc.available=no'
    Assert-FindingsShape $out
    foreach ($id in @('BMC-001', 'BMC-002', 'BMC-003', 'BMC-004', 'BMC-005')) {
        Assert-Equal 'SKIP' (Get-FindingField $id $out 1) ($id + ' 缺工具必须 SKIP')
    }
    $reason = Join-Path $out 'phase-oob\raw\oob-ipmitool-missing.txt'
    Assert-FileExists $reason '缺工具要留原因文件'
    Assert-Contains (Read-TextUtf8 $reason) 'ipmitool' '原因要点名缺的工具'
}

Test-Case 'bad_arguments_exit_2' {
    $out = Join-Path (New-TestTempDir 'badargs') 'out'
    $r1 = Invoke-CollectBmc @('-Out', $out, '-MockFixture', $script:HappyFixture)
    Assert-Equal 2 $r1.ExitCode '缺 BMC 地址 → 参数错误退出 2'

    $r2 = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Foo', '-Out', $out, '-MockFixture', $script:HappyFixture)
    Assert-Equal 2 $r2.ExitCode '非法协议 → 参数错误退出 2'

    $r3 = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MaxRequests', '0', '-MockFixture', $script:HappyFixture)
    Assert-Equal 2 $r3.ExitCode '请求上限 < 1 → 参数错误退出 2'
}

Test-Case 'script_files_use_crlf' {
    $files = @(
        (Join-Path $script:PkgRoot 'windows\Collect-Bmc.ps1'),
        (Join-Path $script:TestsRoot 'run-win-tests.ps1'),
        (Join-Path $script:TestsRoot 'windows\test_collect_bmc.ps1')
    )
    foreach ($f in $files) {
        Assert-FileExists $f ('脚本存在：' + (Split-Path -Leaf $f))
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        $bytes = [IO.File]::ReadAllBytes($f)
        $lf = 0
        $bareLf = 0
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            if ($bytes[$i] -ne 10) { continue }
            $lf++
            if ($i -eq 0 -or $bytes[$i - 1] -ne 13) { $bareLf++ }
        }
        Assert-True ($lf -gt 0) ((Split-Path -Leaf $f) + ' 必须用 CRLF 分行')
        Assert-Equal 0 $bareLf ((Split-Path -Leaf $f) + ' 不得出现孤立 LF（.ps1 必须 CRLF）')
    }
}

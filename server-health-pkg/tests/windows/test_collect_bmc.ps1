# Windows 带外 BMC 采集回归（离线，不联网；夹具 + 函数打桩替代真实 BMC）
#
# 判定 id 口径（与 rules/60-software.rules 一致，改需评审）：
#   BMC-001 带内 IPMI 不可用（**只属带内**，带外不得产出）
#   BMC-002 传感器非 ok        BMC-003 PSU 冗余
#   BMC-004 SEL Critical       BMC-005 采集降级（只属带外）
#   BMC-006 资产缺失（带外为主，规则侧 SKIP 兜底）
#
# 覆盖场景：
#   1) Redfish 正常：facts/env/findings 三件产物齐全，source=redfish，五个判定全 PASS
#   2) Redfish 降级：SEL Critical / 传感器 / PSU 冗余丢失 → BMC-004/002/003 且退出码 1
#   3) Redfish 401 → 回退 ipmitool，source=oob-ipmi，每资源只取一次
#   4) BMC 完全不可达：bmc.available=no、判定全 SKIP、退出码 0（不崩、不假绿）
#   5) 请求硬上限：MaxRequests 压到 3，后续资源不再请求，BMC-005 记降级
#   6) 凭据红线：SH_BMC_PASS 不落盘、不打印
#   7) raw 脱敏：响应里的 Password 字段不落盘
#   8) 输出目录含空格（C:\...\My Out Dir）能跑通
#   9) ipmitool 缺失：优雅 SKIP 并写明中文原因
#  10) 参数错误退出码 2；-MaxRequests 超红线钳到 40
#  11) 脚本编码：.ps1 必须是 CRLF
#  12) SEL 分页（nextLink）：不写 critical 计数，BMC-004 退 SKIP（假绿修复）
#  13) 带外与带内同 id 的 status/severity 必须一致；带外不得产出 BMC-001
#  14) -IpmiToolPath 真实存在时必须被使用（不得被静默清空）
#  15) IPMI 进程通道：口令只经 -E/环境变量、退出码可判、超时可杀
#  16) 单 PSU 不得判"冗余正常"
#  17) oob-requests.log 的协议列取实际通道（IPMI 回退后不得写成 Redfish）
#  18) 非交互（无口令）只告警不挂死；evidence 行号指向真实行
#  19) 传感器来源降级不得 PASS；SEL Deasserted 不计入 Critical
#  20) 未预期异常必须 exit 2 + 中文原因

$script:HappyFixture = Join-Path $script:FixturesRoot 'oob-redfish-h620'
$script:UnauthFixture = Join-Path $script:FixturesRoot 'oob-redfish-unauth'
$script:IpmiFixture = Join-Path $script:FixturesRoot 'oob-ipmi-h620'
$script:UnreachableFixture = Join-Path $script:FixturesRoot 'oob-unreachable'
$script:SoftwareRules = Join-Path $script:PkgRoot 'rules\60-software.rules'

# 带外结论的固定 id 清单（BMC-001 只能由带内产出）
$script:OobIds = @('BMC-002', 'BMC-003', 'BMC-004', 'BMC-005', 'BMC-006')

# ---------------------------------------------------------------------------
# 夹具构造（一律在临时副本上改，绝不改仓库夹具）
# ---------------------------------------------------------------------------

# New-BmcDegradedFixture <标签>：SEL 2 条 Critical + CPU1 Critical/FAN2 Warning + PS2 Critical
function New-BmcDegradedFixture {
    param([string]$Tag = 'degraded')
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag $Tag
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
    return $fx
}

# New-SinglePsuFixture <标签>：只有 1 个 PSU（Health=OK）——不存在"冗余"可比
function New-SinglePsuFixture {
    param([string]$Tag = 'singlepsu')
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag $Tag
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Chassis\1\Power\index.json') @'
{
  "@odata.id": "/redfish/v1/Chassis/1/Power",
  "Id": "Power",
  "PowerSupplies": [
    { "Name": "PS1", "Model": "PSU-800W", "Status": { "State": "Enabled", "Health": "OK" } }
  ]
}
'@
    return $fx
}

# New-AssetPlaceholderFixture <标签>：型号/序列号都是占位值
function New-AssetPlaceholderFixture {
    param([string]$Tag = 'asset')
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag $Tag
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Systems\1\index.json') @'
{
  "@odata.id": "/redfish/v1/Systems/1",
  "Id": "1",
  "Model": "To be filled by O.E.M.",
  "SerialNumber": "Not Specified",
  "UUID": "3f2504e0-4f89-11d3-9a0c-0305e82c3301",
  "Status": { "State": "Enabled", "Health": "OK" },
  "Links": { "Chassis": [ { "@odata.id": "/redfish/v1/Chassis/1" } ] }
}
'@
    return $fx
}

# New-IpmiStubExe <标签> → 编译出来的 ipmitool 桩 exe（只落测试临时目录，绝不进交付包）
#   行为：
#     * 每次调用把 `ARGV=<参数>|PW=<IPMI_PASSWORD>` 追加到 $env:SH_STUB_LOG（验证 -E 与环境变量传递）
#     * $env:SH_STUB_SLEEP_MS 有值时先睡再写 STUB-DONE（验证超时被杀）
#     * $env:SH_STUB_FAIL=1 时往 stderr 写原因并退出码 1（验证 stderr 并入 raw）
#     * 其它情况按 ipmitool 的输出格式回应（mc info / fru print / sel elist / sensor list / sdr type）
function New-IpmiStubExe {
    param([string]$Tag = 'ipmi')
    $dir = New-TestTempDir ('stub-' + $Tag)
    $exe = Join-Path $dir 'ipmitool.exe'
    $src = @'
using System;
using System.IO;
using System.Threading;
class IpmiStub {
  static int Main(string[] a) {
    string log = Environment.GetEnvironmentVariable("SH_STUB_LOG");
    string pw = Environment.GetEnvironmentVariable("IPMI_PASSWORD");
    if (pw == null) { pw = "<none>"; }
    string all = string.Join(" ", a);
    if (log != null && log.Length > 0) {
      File.AppendAllText(log, "ARGV=" + all + "\r\n");
      File.AppendAllText(log, "PW=" + pw + "\r\n");
    }
    string fail = Environment.GetEnvironmentVariable("SH_STUB_FAIL");
    if (fail != null && fail == "1") {
      Console.Error.WriteLine("Error: Unable to establish IPMI v2 / RMCP+ session");
      return 1;
    }
    string sleepMs = Environment.GetEnvironmentVariable("SH_STUB_SLEEP_MS");
    if (sleepMs != null && sleepMs.Length > 0) {
      int ms;
      if (int.TryParse(sleepMs, out ms)) { Thread.Sleep(ms); }
      if (log != null && log.Length > 0) { File.AppendAllText(log, "STUB-DONE\r\n"); }
      return 0;
    }
    if (all.Contains("mc info")) {
      Console.WriteLine("Device ID             : 32");
      Console.WriteLine("Firmware Revision     : 2.31");
    } else if (all.Contains("fru print")) {
      Console.WriteLine("Product Name          : H620-G50");
      Console.WriteLine("Product Serial        : H620G50SNSTUB01");
    } else if (all.Contains("sel elist")) {
      Console.WriteLine("   1 | 01/02/2026 | 10:00:00 | System Event | Transition to Running | Informational");
    } else if (all.Contains("sensor list")) {
      Console.WriteLine("FAN1             | 9000.000   | RPM        | ok    | na        | na");
    } else if (all.Contains("sdr type")) {
      Console.WriteLine("PS1 Status       | 01h | ok  | 10.1 | Presence detected");
      Console.WriteLine("PS2 Status       | 02h | ok  | 10.2 | Presence detected");
    }
    return 0;
  }
}
'@
    Add-Type -TypeDefinition $src -OutputAssembly $exe -OutputType ConsoleApplication -ReferencedAssemblies 'System.dll' -ErrorAction Stop
    return $exe
}

# ---------------------------------------------------------------------------
# 断言小工具
# ---------------------------------------------------------------------------

# 断言 findings.tsv 每行都是 11 列，且 id 固定为 BMC-002..006
function Assert-FindingsShape {
    param([string]$Out)
    $file = Join-Path $Out 'phase-oob\findings.tsv'
    Assert-FileExists $file '必须产出 phase-oob/findings.tsv'
    $lines = Get-FileLines $file
    Assert-Equal 5 $lines.Count 'findings 必须恰好 5 条（BMC-002..006）'
    $i = 0
    foreach ($line in $lines) {
        $i++
        Assert-Equal 11 (@($line -split "`t").Count) ('第 {0} 行 findings 必须 11 列' -f $i)
    }
    $ids = @($lines | ForEach-Object { (@($_ -split "`t"))[0] })
    Assert-Equal ($script:OobIds -join ',') ($ids -join ',') '带外结论固定 BMC-002..006（BMC-001 只属带内）'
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

# 断言某条 fact 的 evidence 行号落在 raw 文件里、且该行确实是这个传感器/事件
function Assert-EvidenceLineMatches {
    param([string]$Out, [string]$Key, [string]$Needle)
    $ev = Get-FactField 'bmc' $Key $Out 3
    $m = [regex]::Match($ev, '^raw/(?<f>[^:]+):(?<n>\d+)$')
    Assert-True $m.Success ('evidence 必须形如 raw/<文件>:<行号>：' + $Key + '=' + $ev)
    if (-not $m.Success) { return }
    $file = Join-Path (Join-Path $Out 'phase-oob\raw') $m.Groups['f'].Value
    Assert-FileExists $file ('evidence 指向的 raw 文件必须存在：' + $file)
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return }
    $lines = @((Read-TextUtf8 $file) -split "`n")
    $n = [int]$m.Groups['n'].Value
    Assert-True ($n -ge 1 -and $n -le $lines.Count) ('evidence 行号必须落在文件内：' + $ev)
    if ($n -ge 1 -and $n -le $lines.Count) {
        Assert-Contains $lines[$n - 1] $Needle ('evidence 必须指向真实行（该行含 ' + $Needle + '）：' + $ev)
    }
}

# Get-RuleRow <id> → rules/60-software.rules 里该 id 的 10 列（找不到返回空数组）
function Get-RuleRow {
    param([string]$Id)
    foreach ($line in (Get-FileLines $script:SoftwareRules)) {
        if ($line.StartsWith('#')) { continue }
        $cols = @($line -split '\|')
        if ($cols.Count -ge 10 -and $cols[0].Trim() -ceq $Id) { return $cols }
    }
    return @()
}

# ---------------------------------------------------------------------------
# 用例
# ---------------------------------------------------------------------------

Test-Case 'redfish_ok_facts_and_findings' {
    $out = Join-Path (New-TestTempDir 'redfish-ok') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Redfish', '-Out', $out, '-MockFixture', $script:HappyFixture, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '无 FAIL 时退出码 0'
    Assert-FactsContract $out
    Assert-Equal 'yes' (Get-FactValue 'bmc' 'bmc.available' $out) 'BMC 可用'
    Assert-Equal 'redfish' (Get-FactField 'bmc' 'bmc.available' $out 2) 'source 必须是 redfish'
    Assert-Equal 'redfish' (Get-FactValue 'bmc' 'bmc.protocol' $out) '协议标注 redfish'
    Assert-Equal '0' (Get-FactValue 'bmc' 'bmc.sel.critical.count' $out) 'SEL 无 Critical'
    Assert-Equal '0' (Get-FactValue 'bmc' 'bmc.sel.deasserted.count' $out) 'SEL 无 Deasserted'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) '传感器名归一成合法 key 且状态 ok'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.sensor.FAN2.status' $out) '风扇状态 ok'
    Assert-Equal '2' (Get-FactValue 'bmc' 'bmc.psu.count' $out) '两个 PSU'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out) '两个 PSU 都 OK → 冗余 ok'
    Assert-Equal 'H620-G50' (Get-FactValue 'bmc' 'bmc.asset.model' $out) '资产型号'
    Assert-Equal 'H620G50SNABC123' (Get-FactValue 'bmc' 'bmc.asset.serial' $out) '资产序列号'
    Assert-Equal '' (Get-FactRow 'bmc' 'bmc.asset.problem' $out) '资产完整时不写 bmc.asset.problem'

    Assert-Equal 'H620-G50' (Get-EnvValue 'model' $out) 'env.model'
    Assert-Equal 'H620G50SNABC123' (Get-EnvValue 'serial' $out) 'env.serial'
    Assert-Equal '2.30' (Get-EnvValue 'bmc.version' $out) 'env.bmc.version 取自 Managers.FirmwareVersion'
    Assert-Equal 'H620G50SNABC123' (Get-EnvValue 'machine_id' $out) 'machine_id 优先用 SN'
    Assert-Equal 'sn' (Get-EnvValue 'id_quality' $out) 'id_quality=sn'

    Assert-FindingsShape $out
    foreach ($id in $script:OobIds) {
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
    $channels = @($logLines | ForEach-Object { (@($_ -split "`t"))[1] })
    Assert-Equal 'redfish' (@($channels | Select-Object -Unique) -join ',') '纯 Redfish 采集时协议列恒为 redfish'

    Assert-TsvUsesLf (Join-Path $Out 'phase-oob\facts\bmc.tsv')
    Assert-TsvUsesLf (Join-Path $Out 'phase-oob\env.tsv')
    Assert-TsvUsesLf (Join-Path $Out 'phase-oob\findings.tsv')

    Assert-FileExists (Join-Path $Out 'phase-oob\raw\redfish-sel-entries.json') 'SEL 原始响应必须留档'
    Assert-FileExists (Join-Path $Out 'phase-oob\raw\redfish-power.json') 'Power 原始响应必须留档'

    # evidence 行号必须指向该传感器/PSU 在 raw 里的真实行（不是一律 :1）
    Assert-EvidenceLineMatches $out 'bmc.sensor.CPU1_Temp.status' 'CPU1 Temp'
    Assert-EvidenceLineMatches $out 'bmc.sensor.FAN1.status' 'FAN1'
    Assert-EvidenceLineMatches $out 'bmc.psu.redundancy' 'PS1'
}

Test-Case 'redfish_degraded_findings' {
    $fx = New-BmcDegradedFixture 'degraded'
    $out = Join-Path (New-TestTempDir 'redfish-degraded') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 1 $r.ExitCode '存在 FAIL 时退出码 1'
    Assert-FindingsShape $out
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-004' $out 1) 'SEL 2 条 Critical → BMC-004 FAIL'
    Assert-Contains (Get-FindingField 'BMC-004' $out 4) '2' 'BMC-004 的 actual 要写出 critical 条数'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-002' $out 1) '传感器非 ok → BMC-002 WARN（与带内规则同 id 同级别）'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-003' $out 1) 'PSU 非 OK → BMC-003 WARN'
    Assert-Equal 'degraded' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out) 'PSU 冗余降级'
    Assert-Equal 'cr' (Get-FactValue 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) 'Critical 映射成 cr'
    Assert-Equal 'warn' (Get-FactValue 'bmc' 'bmc.sensor.FAN2.status' $out) 'Warning 映射成 warn'
    Assert-Equal 'PASS' (Get-FindingField 'BMC-005' $out 1) '资源全采到 → BMC-005 PASS'

    # SEL 的证据必须指向第一条 Critical 的真实行
    Assert-EvidenceLineMatches $out 'bmc.sel.critical.count' 'Critical'
    Assert-EvidenceLineMatches $out 'bmc.psu.redundancy' 'PS2'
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
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-004' $out 1) 'IPMI 侧 Critical → BMC-004 FAIL'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-005' $out 1) 'Redfish 不可用回退 IPMI → BMC-005 记降级'
    Assert-Equal 'oob-ipmi' (Get-FindingField 'BMC-004' $out 10) 'findings 的 source 必须跟协议一致'
    Assert-FileExists (Join-Path $Out 'phase-oob\raw\oob-redfish-error.txt') 'Redfish 失败要留中文原因'
    Assert-Contains (Read-TextUtf8 (Join-Path $Out 'phase-oob\raw\oob-redfish-error.txt')) '401' '原因里要带状态码'

    # 协议列取每个请求的实际通道：第 1 行 Redfish（401），其余是 IPMI 回退
    Assert-Equal 'redfish' (@($logLines[0] -split "`t")[1]) '第 1 个请求走 Redfish'
    $i = 0
    foreach ($line in $logLines) {
        $i++
        if ($i -lt 2) { continue }
        Assert-Equal 'oob-ipmi' (@($line -split "`t")[1]) ('IPMI 回退后的请求必须标 oob-ipmi（第 {0} 行）' -f $i)
    }

    # IPMI 侧 evidence 也要指向真实行
    Assert-EvidenceLineMatches $out 'bmc.sensor.CPU0_Temp.status' 'CPU0 Temp'
    Assert-EvidenceLineMatches $out 'bmc.sel.critical.count' 'Critical'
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
    foreach ($id in $script:OobIds) {
        Assert-Equal 'SKIP' (Get-FindingField $id $out 1) ($id + ' 无数据源必须 SKIP，不能假 PASS')
    }
    Assert-FileExists (Join-Path $out 'phase-oob\raw\oob-unreachable.txt') '不可达要留中文原因文件'
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'phase-oob\raw\oob-unreachable.txt')) '不可达' '原因必须中文说明'
}

Test-Case 'sel_paged_is_skip_not_zero' {
    # 现场 SEL 500 条、首页 200 条全是 OK：老实现会写 0 并判 BMC-001 PASS（假绿 P0）
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag 'selpaged'
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Systems\1\LogServices\SEL\Entries\index.json') @'
{
  "Members@odata.count": 500,
  "Members@odata.nextLink": "/redfish/v1/Systems/1/LogServices/SEL/Entries?$skip=200",
  "Members": [
    { "Id": "1", "Name": "System Boot", "Severity": "OK", "Message": "System transitioned to running" }
  ]
}
'@
    $out = Join-Path (New-TestTempDir 'selpaged') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '分页降级不是 FAIL，退出码 0'
    Assert-Equal '' (Get-FactRow 'bmc' 'bmc.sel.critical.count' $out) 'SEL 分页时不得写 bmc.sel.critical.count（不许写首页算出的假 0）'
    Assert-Equal 'SKIP' (Get-FindingField 'BMC-004' $out 1) 'SEL 分页 → BMC-004 必须 SKIP，不得 PASS'
    Assert-Contains (Get-FindingField 'BMC-004' $out 4) '分页' 'SKIP 原因必须写明分页'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-005' $out 1) 'SEL 分页属采集降级 → BMC-005 WARN'
    Assert-FileExists (Join-Path $out 'phase-oob\raw\redfish-sel-paged.txt') '分页要留中文原因文件'
}

Test-Case 'oob_ids_match_inband_rules' {
    # I-1：同一现象两端不能有两套 id / 级别；带外不得占用 BMC-001
    $out = Join-Path (New-TestTempDir 'idsync-degraded') 'out'
    $fx = New-BmcDegradedFixture 'idsync'
    $null = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    foreach ($id in @('BMC-002', 'BMC-003', 'BMC-004')) {
        $rule = Get-RuleRow $id
        Assert-True ($rule.Count -ge 10) ('rules/60-software.rules 必须有 ' + $id)
        if ($rule.Count -lt 10) { continue }
        Assert-Equal $rule[1].Trim() (Get-FindingField $id $out 1) ($id + ' 的 status 必须与带内规则一致')
        Assert-Equal $rule[2].Trim() (Get-FindingField $id $out 2) ($id + ' 的 severity 必须与带内规则一致')
    }

    # 资产缺失是带外专有的 BMC-006（不是 BMC-004）
    $out2 = Join-Path (New-TestTempDir 'idsync-asset') 'out'
    $fx2 = New-AssetPlaceholderFixture 'idsync-asset'
    $null = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out2, '-MockFixture', $fx2, '-User', 'svc-oob')
    $rule6 = Get-RuleRow 'BMC-006'
    Assert-True ($rule6.Count -ge 10) 'rules/60-software.rules 必须有 BMC-006（SKIP 兜底行）'
    if ($rule6.Count -ge 10) {
        Assert-Equal 'WARN' (Get-FindingField 'BMC-006' $out2 1) '资产占位 → BMC-006 WARN'
        Assert-Equal $rule6[1].Trim() (Get-FindingField 'BMC-006' $out2 1) 'BMC-006 的 status 必须与规则一致'
        Assert-Equal $rule6[2].Trim() (Get-FindingField 'BMC-006' $out2 2) 'BMC-006 的 severity 必须与规则一致'
        Assert-Contains (Get-FactValue 'bmc' 'bmc.asset.problem' $out2) '型号' '资产异常必须写 bmc.asset.problem（规则触发用的结论 key）'
    }

    # 带内 BMC-001（带内 IPMI 不可用）不得被带外抢占
    $rule1 = Get-RuleRow 'BMC-001'
    Assert-True ($rule1.Count -ge 10) 'rules/60-software.rules 必须保留带内 BMC-001'
    if ($rule1.Count -ge 10) {
        Assert-Equal 'bmc.available' $rule1[3].Trim() 'BMC-001 只判定带内 bmc.available（带外不得产出同 id 结论）'
    }
    foreach ($o in @($out, $out2)) {
        Assert-Equal '' (Get-FindingRow 'BMC-001' $o) '带外 findings 里不得出现 BMC-001'
    }
}

Test-Case 'single_psu_is_skip_not_redundant_ok' {
    $out = Join-Path (New-TestTempDir 'singlepsu') 'out'
    $fx = New-SinglePsuFixture 'singlepsu'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '单 PSU 不是 FAIL'
    Assert-Equal '1' (Get-FactValue 'bmc' 'bmc.psu.count' $out) 'PSU 计数照写'
    Assert-Equal 'unknown' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out) '单 PSU 只能是 unknown（不得写 ok）'
    Assert-Equal 'SKIP' (Get-FindingField 'BMC-003' $out 1) '单 PSU → BMC-003 SKIP，不能判"冗余正常"'
    Assert-Contains (Get-FindingField 'BMC-003' $out 4) '仅 1 个 PSU' 'SKIP 原因要写清只有一个 PSU'
    Assert-FileExists (Join-Path $out 'phase-oob\raw\oob-psu-single.txt') '单 PSU 要留中文原因文件'

    # IPMI 通道同口径：SDR 只有 1 行 → 同样 unknown + SKIP
    $fx2 = New-FixtureCopy -Source $script:IpmiFixture -Tag 'singlepsu-ipmi'
    Set-TextUtf8NoBom (Join-Path $fx2 'ipmi\sdr-psu.txt') ("PS1 Status       | 01h | ok  | 10.1 | Presence detected`n")
    $out2 = Join-Path (New-TestTempDir 'singlepsu-ipmi') 'out'
    $null = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Ipmi', '-Out', $out2, '-MockFixture', $fx2, '-User', 'svc-oob')

    Assert-Equal 'unknown' (Get-FactValue 'bmc' 'bmc.psu.redundancy' $out2) 'IPMI 单 PSU 也只能是 unknown'
    Assert-Equal 'SKIP' (Get-FindingField 'BMC-003' $out2 1) 'IPMI 单 PSU → BMC-003 SKIP'
}

Test-Case 'sensor_source_degraded_is_warn' {
    # Thermal 采不到、Power 正常：可判定传感器存在但来源不全 → 不能 PASS
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag 'sensor-degraded'
    $thermal = Join-Path $fx 'redfish\v1\Chassis\1\Thermal\index.json'
    if (Test-Path -LiteralPath $thermal -PathType Leaf) { Remove-Item -LiteralPath $thermal -Force }
    Set-TextUtf8NoBom ($thermal + '.status') "500`n"
    $out = Join-Path (New-TestTempDir 'sensor-degraded') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '来源降级不等于 FAIL'
    Assert-Equal 'ok' (Get-FactValue 'bmc' 'bmc.sensor.VRM1_Voltage.status' $out) 'Power 侧传感器照常采到'
    Assert-Equal '' (Get-FactRow 'bmc' 'bmc.sensor.CPU1_Temp.status' $out) 'Thermal 失败 → 不写温度传感器'
    Assert-Equal 'WARN' (Get-FindingField 'BMC-002' $out 1) '传感器来源降级 → BMC-002 WARN（不得 PASS）'
    Assert-Contains (Get-FindingField 'BMC-002' $out 4) '来源降级' 'actual 必须写明"来源降级"'
    Assert-Contains (Get-FindingField 'BMC-002' $out 4) '可判定传感器' 'actual 要写出可判定传感器个数'
}

Test-Case 'sel_deasserted_not_counted_critical' {
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag 'deasserted'
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Systems\1\LogServices\SEL\Entries\index.json') @'
{
  "Members@odata.count": 3,
  "Members": [
    { "Id": "1", "Name": "Power Supply PS1", "Severity": "Critical", "MessageId": "LogEntry.1.0.PowerSupply.Deasserted", "Message": "Power Supply AC lost deasserted" },
    { "Id": "2", "Name": "Power Supply PS2", "Severity": "Critical", "Message": "Power Supply AC lost" },
    { "Id": "3", "Name": "System Boot", "Severity": "OK", "Message": "System transitioned to running" }
  ]
}
'@
    $out = Join-Path (New-TestTempDir 'deasserted') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal '1' (Get-FactValue 'bmc' 'bmc.sel.critical.count' $out) 'Deasserted 不计入 Critical 数（只剩 1 条）'
    Assert-Equal '1' (Get-FactValue 'bmc' 'bmc.sel.deasserted.count' $out) 'Deasserted 单独记数'
    Assert-Equal 'FAIL' (Get-FindingField 'BMC-004' $out 1) '仍有 1 条真实 Critical → FAIL'
    Assert-Equal 1 $r.ExitCode '存在 FAIL → 退出码 1'
    Assert-EvidenceLineMatches $out 'bmc.sel.critical.count' 'Power Supply PS2'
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

Test-Case 'max_requests_over_40_is_clamped' {
    $out = Join-Path (New-TestTempDir 'cap40') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:HappyFixture, '-MaxRequests', '100', '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '钳制不是错误'
    Assert-Contains $r.Output '40' '必须提示已按设计红线 40 钳制'
    Assert-Contains $r.Output '硬上限' '提示要点名硬上限'
    $requests = [int](Get-FactValue 'bmc' 'bmc.requests.count' $out)
    Assert-True ($requests -le 40) '请求数不得超过 40（设计红线）'
}

Test-Case 'ipmitool_path_is_used_when_present' {
    $exe = New-IpmiStubExe 'path-ok'
    $log = Join-Path (Split-Path -Parent $exe) 'argv.log'
    $out = Join-Path (New-TestTempDir 'path-ok') 'out'
    $old = $env:SH_STUB_LOG
    try {
        $env:SH_STUB_LOG = $log
        $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Ipmi', '-Out', $out, '-IpmiToolPath', $exe, '-User', 'svc-oob')
    } finally {
        if ($null -eq $old) { Remove-Item Env:SH_STUB_LOG -ErrorAction SilentlyContinue } else { $env:SH_STUB_LOG = $old }
    }

    Assert-Equal 0 $r.ExitCode 'IPMI 通道全 ok → 退出码 0'
    Assert-False (Test-Path -LiteralPath (Join-Path $out 'phase-oob\raw\oob-ipmitool-missing.txt')) '传了存在的 ipmitool 路径时不得报"缺工具"'
    Assert-Equal 'yes' (Get-FactValue 'bmc' 'bmc.available' $out) '探活成功 → bmc.available=yes'
    Assert-Equal 'oob-ipmi' (Get-FactValue 'bmc' 'bmc.protocol' $out) '协议 oob-ipmi'
    Assert-Equal 'H620-G50' (Get-FactValue 'bmc' 'bmc.asset.model' $out) 'fru print 的型号照常入库'
    Assert-True (Test-Path -LiteralPath $log -PathType Leaf) '桩必须被真实调用（-IpmiToolPath 不得被清空）'
    $logText = Read-TextUtf8 $log
    Assert-Contains $logText '-I lanplus' '必须用 lanplus 通道'
    Assert-Contains $logText 'mc info' '必须真的执行 mc info'
    Assert-FindingsShape $out
    foreach ($id in $script:OobIds) {
        Assert-Equal 'PASS' (Get-FindingField $id $out 1) ($id + ' 桩全 ok 时应 PASS')
    }
}

Test-Case 'ipmitool_path_missing_reason' {
    $out = Join-Path (New-TestTempDir 'path-missing') 'out'
    $missingIpmi = Join-Path $env:TEMP 'no-such-dir\ipmitool.exe'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Ipmi', '-Out', $out, '-IpmiToolPath', $missingIpmi, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '缺工具属 SKIP，退出码 0'
    Assert-Equal 'no' (Get-FactValue 'bmc' 'bmc.available' $out) '缺工具 → bmc.available=no'
    $reason = Join-Path $out 'phase-oob\raw\oob-ipmitool-missing.txt'
    Assert-FileExists $reason '缺工具要留原因文件'
    $text = Read-TextUtf8 $reason
    Assert-Contains $text 'ipmitool' '原因要点名缺的工具'
    Assert-Contains $text '路径不存在' '原因要说明 -IpmiToolPath 指向的路径不存在'
}

Test-Case 'ipmi_process_password_env_and_timeout' {
    # 直接从被测脚本里取出 Invoke-IpmiProcess 的真实实现（避免测试复制一份逻辑而测不到真身）
    $text = Read-TextUtf8 (Join-Path $script:PkgRoot 'windows\Collect-Bmc.ps1')
    $mCode = [regex]::Match($text, '(?ms)^function Get-ProcessExitCode\b.*?^\}')
    Assert-True $mCode.Success '必须能从 Collect-Bmc.ps1 里取到 Get-ProcessExitCode 函数定义'
    if ($mCode.Success) { Invoke-Expression $mCode.Value }
    $m = [regex]::Match($text, '(?ms)^function Invoke-IpmiProcess\b.*?^\}')
    Assert-True $m.Success '必须能从 Collect-Bmc.ps1 里取到 Invoke-IpmiProcess 函数定义'
    if (-not $m.Success) { return }
    Invoke-Expression $m.Value

    $exe = New-IpmiStubExe 'proc'
    $dir = Split-Path -Parent $exe
    $log = Join-Path $dir 'argv.log'
    $secret = 'Sh-P@ss-9f3a'
    $script:IpmiExe = $exe
    $script:IpmiHost = '127.0.0.1'
    $script:IpmiPort = 623
    $script:IpmiUser = 'svc-oob'
    $script:PlainPassword = $secret
    $script:TimeoutSec = 5
    $envs = @('SH_STUB_LOG', 'SH_STUB_FAIL', 'SH_STUB_SLEEP_MS')
    $saved = @{}
    foreach ($e in $envs) { $saved[$e] = [Environment]::GetEnvironmentVariable($e) }
    $oldPass = $env:IPMI_PASSWORD
    try {
        $env:IPMI_PASSWORD = 'old-legacy-pass'
        $env:SH_STUB_LOG = $log
        $ok = Invoke-IpmiProcess @('mc', 'info')

        Assert-True $ok.Ok '退出码 0 必须判成功（PS 5.1 下取不到 ExitCode 会让每次 IPMI 都假失败）'
        Assert-Contains $ok.Text 'Firmware Revision' 'stdout 必须回传'
        $logLines = @((Read-TextUtf8 $log) -split "`r?`n")
        $argvText = (@($logLines | Where-Object { $_ -like 'ARGV=*' }) -join ' ')
        Assert-True ($argvText -ne '') '桩必须记录到 argv（证明真的被执行）'
        Assert-Contains $argvText '-E' '口令必须走 -E（从环境变量读），不上命令行'
        Assert-NotContains $argvText $secret 'argv 里不得出现口令'
        Assert-Contains (Read-TextUtf8 $log) ('PW=' + $secret) 'IPMI_PASSWORD 必须传给子进程'
        Assert-Equal 'old-legacy-pass' $env:IPMI_PASSWORD '结束后父进程 env 必须复原（旧值不能被覆盖）'

        # stderr 必须并入 raw，退出码非 0 必须判失败
        $env:SH_STUB_FAIL = '1'
        $bad = Invoke-IpmiProcess @('mc', 'info')
        Assert-False $bad.Ok '退出码 1 必须判失败'
        Assert-Contains $bad.Reason '退出码' '失败原因要带退出码'
        Assert-Contains $bad.Text 'RMCP' 'stderr 必须并入 Text（落 raw 留证）'

        # 超时必须杀掉，不得挂死巡检
        Remove-Item Env:SH_STUB_FAIL -ErrorAction SilentlyContinue
        $env:SH_STUB_SLEEP_MS = '8000'
        $script:TimeoutSec = 1
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $slow = Invoke-IpmiProcess @('mc', 'info')
        $sw.Stop()
        Assert-False $slow.Ok '超时必须判失败'
        Assert-Contains $slow.Reason '超时' '原因要写超时'
        Assert-True ($sw.ElapsedMilliseconds -lt 6000) ('超时必须在 1 秒量级内返回（实际 {0} ms）' -f $sw.ElapsedMilliseconds)
        Assert-NotContains (Read-TextUtf8 $log) 'STUB-DONE' '超时的子进程必须被杀掉（不能跑完）'
    } finally {
        foreach ($e in $envs) {
            if ($null -eq $saved[$e]) { Remove-Item ('Env:' + $e) -ErrorAction SilentlyContinue } else { [Environment]::SetEnvironmentVariable($e, $saved[$e]) }
        }
        if ($null -eq $oldPass) { Remove-Item Env:IPMI_PASSWORD -ErrorAction SilentlyContinue } else { $env:IPMI_PASSWORD = $oldPass }
    }
}

Test-Case 'no_password_noninteractive_warns_not_hangs' {
    $out = Join-Path (New-TestTempDir 'nopass') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $script:HappyFixture, '-User', 'svc-oob')

    Assert-Equal 0 $r.ExitCode '非交互且没给口令时必须正常跑完（不得因等输入挂死）'
    Assert-Contains $r.Output '未提供口令' '必须告警说明没提供口令'
    Assert-Equal 'yes' (Get-FactValue 'bmc' 'bmc.available' $out) '夹具模式下照常采集'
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

Test-Case 'bad_arguments_exit_2' {
    $out = Join-Path (New-TestTempDir 'badargs') 'out'
    $r1 = Invoke-CollectBmc @('-Out', $out, '-MockFixture', $script:HappyFixture)
    Assert-Equal 2 $r1.ExitCode '缺 BMC 地址 → 参数错误退出 2'

    $r2 = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Protocol', 'Foo', '-Out', $out, '-MockFixture', $script:HappyFixture)
    Assert-Equal 2 $r2.ExitCode '非法协议 → 参数错误退出 2'

    $r3 = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MaxRequests', '0', '-MockFixture', $script:HappyFixture)
    Assert-Equal 2 $r3.ExitCode '请求上限 < 1 → 参数错误退出 2'
}

Test-Case 'unexpected_error_exits_2' {
    # 非数字的 Members@odata.count 会让解析抛异常：必须 exit 2 + 中文原因，且不产出"看似正常"的判定
    $fx = New-FixtureCopy -Source $script:HappyFixture -Tag 'badschema'
    Set-TextUtf8NoBom (Join-Path $fx 'redfish\v1\Systems\1\LogServices\SEL\Entries\index.json') @'
{
  "Members@odata.count": "abc",
  "Members": [
    { "Id": "1", "Name": "System Boot", "Severity": "OK", "Message": "System transitioned to running" }
  ]
}
'@
    $out = Join-Path (New-TestTempDir 'badschema') 'out'
    $r = Invoke-CollectBmc @('-Address', '127.0.0.1', '-Out', $out, '-MockFixture', $fx, '-User', 'svc-oob')

    Assert-Equal 2 $r.ExitCode '未预期异常必须退出 2（与"存在 FAIL=1"区分）'
    Assert-Contains $r.Output '异常中止' '必须用中文说明运行错误'
    Assert-False (Test-Path -LiteralPath (Join-Path $out 'phase-oob\findings.tsv')) '异常时不得留下看似正常的 findings.tsv'
}

Test-Case 'exit_code_unavailable_fails_closed' {
    # 取不到退出码绝不能当成成功（fail-open 会把被杀/异常退出的 ipmitool 当成"采集成功"）
    $text = Read-TextUtf8 (Join-Path $script:PkgRoot 'windows\Collect-Bmc.ps1')
    $mCode = [regex]::Match($text, '(?ms)^function Get-ProcessExitCode\b.*?^\}')
    Assert-True $mCode.Success '退出码读取必须收敛成 Get-ProcessExitCode（便于回归 fail-open）'
    $mProc = [regex]::Match($text, '(?ms)^function Invoke-IpmiProcess\b.*?^\}')
    Assert-True $mProc.Success '必须能从 Collect-Bmc.ps1 里取到 Invoke-IpmiProcess 函数定义'
    if (-not ($mCode.Success -and $mProc.Success)) { return }
    Assert-False ($mProc.Value -match '\$null\s+-eq\s+\$code\)\s*\{\s*\$code\s*=\s*0') '取不到退出码时不得再兜底成 0（fail-open 已修）'

    Invoke-Expression $mCode.Value
    Invoke-Expression $mProc.Value

    # 真实"取不到退出码"的进程：未启动的 Process 读 ExitCode 会抛异常
    $never = New-Object System.Diagnostics.Process
    Assert-True ($null -eq (Get-ProcessExitCode $never)) '未启动进程取不到退出码时必须返回 $null（不得返回 0）'
    Assert-True ($null -eq (Get-ProcessExitCode $null)) '进程对象为空时必须返回 $null'

    # 桩进程不给退出码（覆盖成"取不到"）→ 必须判失败，不写成功原因
    $exe = New-IpmiStubExe 'nocode'
    $script:IpmiExe = $exe
    $script:IpmiHost = '127.0.0.1'
    $script:IpmiPort = 623
    $script:IpmiUser = 'svc-oob'
    $script:PlainPassword = ''
    $script:TimeoutSec = 5
    function Get-ProcessExitCode { param($Proc) return $null }
    $bad = Invoke-IpmiProcess @('mc', 'info')
    Assert-False $bad.Ok '取不到退出码必须判失败（不得 fail-open 当成功）'
    Assert-Contains $bad.Reason '退出码' '原因要说明退出码取不到'
    Assert-Contains $bad.Reason '失败' '原因要写明按失败处理'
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
        Assert-Equal 239 $bytes[0] ((Split-Path -Leaf $f) + ' 必须带 UTF-8 BOM')
        Assert-Equal 187 $bytes[1] ((Split-Path -Leaf $f) + ' 必须带 UTF-8 BOM')
        Assert-Equal 191 $bytes[2] ((Split-Path -Leaf $f) + ' 必须带 UTF-8 BOM')
    }
}

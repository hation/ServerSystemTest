# WinPE 引导脚本回归（离线，不联网；不进真实 WinPE，用环境变量开关模拟）
#
# 被测对象：windows\Invoke-WinPE.cmd（设计 §8.3）+ docs\win-usage.md（参数速查）
#   先判定是否 WinPE，然后三选一（分支编号与 .cmd、docs\win-usage.md 全文一致）：
#   分支①（PowerShell 转调）有 PowerShell → 转调 Collect-Bmc.ps1（只带外）；
#   分支②（ipmitool 只读）无 PowerShell 但 ipmitool.exe 在 → 只跑只读 IPMI 命令；
#   分支③（手工清单）两者皆无 → 打印中文手工清单并 exit 0。
# 口径：
#   - 分支②/③ 一律退出 0：绝不因为环境不全中断重装/清盘现场流程；
#   - .cmd 必须是 UTF-8（无 BOM）+ CRLF，且正文第一行就 chcp 65001：
#     控制台默认 936 或被设成 65001（本 runner 就是）时中文都不乱码；
#   - 只读：签名里不得出现 power off / sel clear / sdr set / sensor thresh 这类写操作。
#
# 测试专用开关（只在本用例里设，绝不进交付物）：
#   SH_WINPE_NO_PS=1            视为"没有 PowerShell"
#   SH_WINPE_IPMITOOL=<路径>     指定 ipmitool.exe（给不存在的路径等价于"没装"）
#   SH_WINPE_OUT=<目录>          分支② 的输出目录

$script:WinPeCmd = Join-Path $script:PkgRoot 'windows\Invoke-WinPE.cmd'

# ---------------------------------------------------------------------------
# 调用小工具
# ---------------------------------------------------------------------------

# Invoke-WinPeCmd <参数数组> <环境变量表> → { ExitCode, Output }
#   用 ProcessStartInfo 显式给子进程 stdout/stderr 指定解码编码：runner 把
#   [Console]::OutputEncoding 设成了 UTF-8，直接 `& cmd.exe` 抓输出会被二次解码。
function Invoke-WinPeCmd {
    param(
        [string[]]$Arguments = @(),
        [hashtable]$Env = @{}
    )
    $saved = @{}
    foreach ($k in $Env.Keys) {
        $saved[$k] = [Environment]::GetEnvironmentVariable($k)
        [Environment]::SetEnvironmentVariable($k, [string]$Env[$k])
    }

    $code = -1
    $out = ''
    try {
        $dir = New-TestTempDir ('winpe-call')
        $wrapper = Join-Path $dir 'call-winpe.cmd'
        $lines = New-Object System.Collections.Generic.List[string]
        [void]$lines.Add('@echo off')
        $call = 'call "' + $script:WinPeCmd + '"'
        foreach ($a in $Arguments) { $call = $call + ' "' + $a + '"' }
        [void]$lines.Add($call)
        [void]$lines.Add('exit /b %ERRORLEVEL%')
        Set-TextUtf8NoBom $wrapper (($lines -join "`r`n") + "`r`n")

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'cmd.exe'
        $psi.Arguments = '/c "' + $wrapper + '"'
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        # .cmd 正文已 chcp 65001，所以子进程输出是 UTF-8
        $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
        $psi.StandardErrorEncoding = New-Object Text.UTF8Encoding($false)
        $psi.WorkingDirectory = $dir
        $p = [Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEnd()
        $err = $p.StandardError.ReadToEnd()
        $p.WaitForExit()
        $code = $p.ExitCode
        if ($err -ne '') { $out = $out + "`n" + $err }
    } catch {
        $out = '调用 cmd.exe 失败：' + $_.Exception.Message
    } finally {
        foreach ($k in $Env.Keys) {
            if ($null -eq $saved[$k]) { Remove-Item ('Env:' + $k) -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
        }
    }
    return [pscustomobject]@{ ExitCode = [int]$code; Output = [string]$out }
}

# New-IpmiStubForWinPe <标签> → 桩 ipmitool.exe（只落测试临时目录，不进交付包）
#   行为：把 `ARGV=<参数>` 与 `PW=<IPMI_PASSWORD>` **分成两行**追加到 $env:SH_STUB_LOG
#   （分两行才能干净地断言"口令没有进命令行"），并按命令回显可识别的一行。
function New-IpmiStubForWinPe {
    param([string]$Tag = 'winpe')
    $dir = New-TestTempDir ('stub-' + $Tag)
    $exe = Join-Path $dir 'ipmitool.exe'
    $src = @'
using System;
using System.IO;
class IpmiWinPeStub {
  static int Main(string[] a) {
    string log = Environment.GetEnvironmentVariable("SH_STUB_LOG");
    string pw = Environment.GetEnvironmentVariable("IPMI_PASSWORD");
    if (pw == null) { pw = "<none>"; }
    string all = string.Join(" ", a);
    if (log != null && log.Length > 0) {
      File.AppendAllText(log, "ARGV=" + all + "\r\n");
      File.AppendAllText(log, "PW=" + pw + "\r\n");
    }
    if (all.Contains("mc info")) { Console.WriteLine("Device ID             : 32"); }
    else if (all.Contains("fru print")) { Console.WriteLine("Product Name          : H620-G50"); }
    else if (all.Contains("sel elist")) { Console.WriteLine("   1 | 01/02/2026 | 10:00:00 | System Event | Transition to Running"); }
    else if (all.Contains("sensor list")) { Console.WriteLine("FAN1             | 9000.000   | RPM        | ok"); }
    else if (all.Contains("sdr type")) { Console.WriteLine("PS1 Status       | 01h | ok  | 10.1 | Presence detected"); }
    return 0;
  }
}
'@
    Add-Type -TypeDefinition $src -OutputAssembly $exe -OutputType ConsoleApplication -ReferencedAssemblies 'System.dll' -ErrorAction Stop
    return $exe
}

# ---------------------------------------------------------------------------
# 用例
# ---------------------------------------------------------------------------

Test-Case 'winpe_forwards_to_collect_bmc' {
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }

    $out = Join-Path (New-TestTempDir 'winpe-fwd') 'out'
    $r = Invoke-WinPeCmd -Arguments @(
        '-Address', '127.0.0.1',
        '-Out', $out,
        '-MockFixture', (Join-Path $script:FixturesRoot 'oob-redfish-h620'),
        '-User', 'svc-oob'
    )

    Assert-Equal 0 $r.ExitCode '有 PowerShell 时转调 Collect-Bmc.ps1，全 PASS 则退出码 0'
    Assert-Contains $r.Output 'PowerShell' '输出要说明走的是 PowerShell 通道'
    Assert-Contains $r.Output '转调' '输出要说明转调 Collect-Bmc.ps1（只带外）'
    Assert-FileExists (Join-Path $out 'phase-oob\findings.tsv') '带外采集必须真的跑起来（产出 findings.tsv）'
    Assert-FileExists (Join-Path $out 'phase-oob\facts\bmc.tsv') '带外采集必须真的跑起来（产出 facts）'
}

Test-Case 'winpe_without_powershell_prints_manual_checklist' {
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }

    $missingIpmi = Join-Path $env:TEMP 'no-such-dir-winpe\ipmitool.exe'
    $r = Invoke-WinPeCmd -Env @{ SH_WINPE_NO_PS = '1'; SH_WINPE_IPMITOOL = $missingIpmi }

    Assert-Equal 0 $r.ExitCode '既无 PowerShell 又无 ipmitool.exe：必须退出 0（绝不中断现场流程）'
    Assert-Contains $r.Output '只读' '手工清单必须写明"只读"'
    Assert-Contains $r.Output 'mc info' '清单要给出 mc info'
    Assert-Contains $r.Output 'fru print' '清单要给出 fru print'
    Assert-Contains $r.Output 'sel elist' '清单要给出 sel elist'
    Assert-Contains $r.Output 'sensor list' '清单要给出 sensor list'
    Assert-Contains $r.Output '手工' '清单标题要说明是手工记录'
    # 注意：PowerShell 的 -like 里 [ERR] 是字符类，必须转义成 `[ERR`] 才能按字面比对
    Assert-NotContains $r.Output '`[ERR`]' '缺工具不是错误，不得打 [ERR]'
    foreach ($bad in @('power off', 'power cycle', 'sel clear', 'sdr set', 'sensor thresh')) {
        Assert-NotContains $r.Output $bad ('手工清单里不得出现写操作：' + $bad)
    }
}

Test-Case 'winpe_without_powershell_uses_ipmitool_readonly' {
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }

    $exe = New-IpmiStubForWinPe 'winpe'
    $log = Join-Path (Split-Path -Parent $exe) 'argv.log'
    $out = Join-Path (New-TestTempDir 'winpe-ipmi') 'out'
    $secret = 'Wp-P@ss-7c1'
    $r = Invoke-WinPeCmd -Env @{
        SH_WINPE_NO_PS = '1'
        SH_WINPE_IPMITOOL = $exe
        SH_WINPE_OUT = $out
        SH_BMC_ADDR = '127.0.0.1'
        SH_BMC_USER = 'svc-oob'
        SH_BMC_PASS = $secret
        SH_STUB_LOG = $log
    }

    Assert-Equal 0 $r.ExitCode '有 ipmitool.exe 时只做只读采集，退出码 0'
    Assert-Contains $r.Output '只读' '输出要说明只跑只读命令'
    Assert-FileExists $log '桩必须被真实调用'
    if (-not (Test-Path -LiteralPath $log -PathType Leaf)) { return }
    $argvText = @((Read-TextUtf8 $log) -split "`r?`n" | Where-Object { $_ -like 'ARGV=*' }) -join ' '
    foreach ($cmd in @('mc info', 'fru print', 'sel elist', 'sensor list', 'sdr type')) {
        Assert-Contains $argvText $cmd ('必须执行只读命令：' + $cmd)
    }
    foreach ($bad in @('power off', 'power cycle', 'power reset', 'sel clear', 'sdr set', 'sensor thresh')) {
        Assert-NotContains $argvText $bad ('不得执行写操作：' + $bad)
    }
    Assert-NotContains $argvText $secret '口令不得出现在命令行（只经 -E + 环境变量）'
    Assert-Contains $argvText '-E' '口令必须用 -E 从环境变量读'
    Assert-Contains (Read-TextUtf8 $log) ('PW=' + $secret) 'IPMI_PASSWORD 必须传给子进程'

    Assert-FileExists (Join-Path $out 'raw\ipmi-mc-info.txt') '只读命令结果必须落盘'
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'raw\ipmi-mc-info.txt')) 'Device ID' '落盘内容是命令真实输出'
    Assert-FileExists (Join-Path $out 'raw\ipmi-sel-elist.txt') 'SEL 结果必须落盘'
    Assert-FileExists (Join-Path $out 'raw\ipmi-sdr-psu.txt') 'PSU 判定所需的 sdr type 结果必须落盘'
}

Test-Case 'winpe_cmd_merge_hint_and_sdr_type' {
    # M：合并提示必须给真实参数（Merge-Health.ps1 没有 -In），且分支② 必须补上 sdr type（PSU 判定需要）
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }
    $text = Read-TextUtf8 $script:WinPeCmd

    Assert-NotContains $text '-In ' '合并提示不得再写不存在的 -In 参数'
    Assert-Contains $text '-RunDir' '合并提示必须给出真实参数 -RunDir'
    Assert-Contains $text '-OobDir' '合并提示必须给出真实参数 -OobDir'
    Assert-Contains $text 'Merge-Health.ps1' '合并提示要点名脚本'
    Assert-Contains $text 'sdr type' '分支② 必须补上 sdr type "Power Supply"（WinPE 路径才拿得到 PSU 数）'
    Assert-Contains $text 'Power Supply' 'sdr type 必须限定 Power Supply 传感器类型'
    foreach ($bad in @('power off', 'power cycle', 'power reset', 'sel clear', 'sdr set', 'sensor thresh', 'fru write')) {
        Assert-NotContains $text $bad ('签名里不得出现写操作：' + $bad)
    }
}

Test-Case 'winpe_cmd_merge_hint_is_actionable' {
    # 分支② 只产 raw 原始证据（没有 findings.tsv），把该目录直接喂给 -OobDir 必然被
    # Merge-Health.ps1 以"找不到 findings.tsv"退出 2 —— 提示必须是现场真能走通的路：
    # 在 Windows 上用 Collect-Bmc.ps1 -Protocol Ipmi 重新采集（会产 phase-oob\findings.tsv）后再合并。
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }
    $text = Read-TextUtf8 $script:WinPeCmd

    Assert-Contains $text 'Collect-Bmc.ps1 -Protocol Ipmi' '提示必须给出真实可行的重新采集命令（Collect-Bmc.ps1 -Protocol Ipmi -Out ...）'
    Assert-Contains $text 'Merge-Health.ps1' '提示必须点名合并脚本'
    Assert-NotContains $text '-OobDir "%OUT_DIR%"' '分支② 没有 findings.tsv，不得提示拿该目录直接 -OobDir 合并（死路）'
    Assert-NotContains $text '两个参数都要给' '旧的"一起合并（两个参数都要给）"死路文案必须删掉'
    Assert-Contains $text '人工查阅' '已有的 raw 证据要说明可人工查阅 / 附在报告后'
}

Test-Case 'winpe_branch_numbering_consistent' {
    # 分支编号全包一致：① PowerShell 转调 / ② ipmitool 只读 / ③ 手工清单
    # （.cmd 注释与提示、docs\win-usage.md 表格、docs\operation-manual.md 表格、本测试文案共用同一套编号）
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }
    $text = Read-TextUtf8 $script:WinPeCmd
    $docPath = Join-Path $script:PkgRoot 'docs\win-usage.md'
    $doc = Read-TextUtf8 $docPath
    $manualPath = Join-Path $script:PkgRoot 'docs\operation-manual.md'
    $manual = Read-TextUtf8 $manualPath
    Assert-True ($manual -ne '') '必须提供 docs\operation-manual.md'

    foreach ($name in @('分支①（PowerShell 转调）', '分支②（ipmitool 只读）', '分支③（手工清单）')) {
        Assert-Contains $text $name ('Invoke-WinPE.cmd 必须用统一分支编号：' + $name)
        Assert-Contains $doc $name ('docs\win-usage.md 必须用统一分支编号：' + $name)
        Assert-Contains $manual $name ('docs\operation-manual.md 必须用统一分支编号：' + $name)
    }
    foreach ($bad in @('分支 2', '分支 3', '分支 4', '分支 ②', '分支 ③', '分支 ④', '分支 1）')) {
        Assert-NotContains $text $bad ('.cmd 不得残留旧分支编号：' + $bad)
        Assert-NotContains $doc $bad ('docs\win-usage.md 不得残留旧分支编号：' + $bad)
        Assert-NotContains $manual $bad ('docs\operation-manual.md 不得残留旧分支编号：' + $bad)
    }
    # 分支②不产 findings.tsv：手册不得把该目录当 -OobDir 直接合并（走不通的引导）
    Assert-Contains $manual '不产 findings.tsv' '手册必须写明分支②不产 findings.tsv'
    Assert-Contains $manual 'Collect-Bmc.ps1 -Protocol Ipmi' '手册必须给出现场真能走通的重新采集命令'
}

Test-Case 'win_usage_matches_scripts' {
    # docs\win-usage.md 必须与脚本实际行为一致：
    #   Redfish 用 Invoke-WebRequest -Method Get（不是 Invoke-RestMethod）；
    #   Invoke-WinPE.cmd 的分支② 只认环境变量 SH_WINPE_OUT（没有 -Address/-Out 传参）；
    #   参数表不得写不存在的东西（Merge-Health.ps1 没有 -In / -Mode bmc-only）。
    $docPath = Join-Path $script:PkgRoot 'docs\win-usage.md'
    Assert-FileExists $docPath '必须提供 docs\win-usage.md'
    if (-not (Test-Path -LiteralPath $docPath -PathType Leaf)) { return }
    $doc = Read-TextUtf8 $docPath

    Assert-Contains $doc 'Invoke-WebRequest' 'Collect-Bmc.ps1 实际用 Invoke-WebRequest -Method Get'
    Assert-NotContains $doc 'Invoke-RestMethod' '不得再写实现里没有的 Invoke-RestMethod'
    Assert-Contains $doc 'SH_WINPE_OUT' '分支② 的输出目录只认环境变量 SH_WINPE_OUT'
    Assert-NotContains $doc 'Invoke-WinPE.cmd -Address' 'Invoke-WinPE.cmd 只认环境变量，不得示范 -Address/-Out 传参'

    foreach ($p in @('-Address', '-Host', '-Protocol', '-Out', '-User', '-Password',
                     '-MaxRequests', '-TimeoutSec', '-SkipCertCheck', '-IpmiToolPath', '-MockFixture')) {
        Assert-Contains $doc $p ('Collect-Bmc.ps1 参数表缺：' + $p)
    }
    foreach ($p in @('-RunDir', '-OobDir', '-Mode', '-AllowMachineMismatch')) {
        Assert-Contains $doc $p ('Merge-Health.ps1 参数表缺：' + $p)
    }
    Assert-NotContains $doc '-Mode bmc-only' 'Merge-Health.ps1 的 -Mode 只有 both/internal/external'
    Assert-NotContains $doc '-In ' 'Merge-Health.ps1 没有 -In 参数'

    # .md 硬约束：LF（不得出现 CR）
    $bytes = [IO.File]::ReadAllBytes($docPath)
    $cr = 0
    for ($i = 0; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -eq 13) { $cr++ } }
    Assert-Equal 0 $cr 'docs\win-usage.md 必须用 LF 分行（不得出现 CR）'
}

Test-Case 'winpe_cmd_is_crlf_utf8' {
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }

    $bytes = [IO.File]::ReadAllBytes($script:WinPeCmd)
    $lf = 0
    $bareLf = 0
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -ne 10) { continue }
        $lf++
        if ($i -eq 0 -or $bytes[$i - 1] -ne 13) { $bareLf++ }
    }
    Assert-True ($lf -gt 0) 'Invoke-WinPE.cmd 必须用 CRLF 分行'
    Assert-Equal 0 $bareLf 'Invoke-WinPE.cmd 不得出现孤立 LF（.cmd 必须 CRLF）'
    Assert-Equal 64 $bytes[0] 'Invoke-WinPE.cmd 必须以 @echo off 开头（不得带 UTF-8 BOM）'

    $text = Read-TextUtf8 $script:WinPeCmd
    Assert-Contains $text 'chcp 65001' '.cmd 正文必须 chcp 65001（否则 936 控制台下中文乱码）'
    Assert-Contains $text '只读' '.cmd 的中文说明必须可读（编码要与 chcp 一致）'
    Assert-Contains $text 'ipmitool' '清单里要有 ipmitool 命令'
}

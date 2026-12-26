# WinPE 引导脚本回归（离线，不联网；不进真实 WinPE，用环境变量开关模拟）
#
# 被测对象：windows\Invoke-WinPE.cmd（设计 §8.3）
#   ① 判定是否 WinPE；② 有 PowerShell → 转调 Collect-Bmc.ps1（只带外）；
#   ③ 无 PowerShell 但 ipmitool.exe 在 → 只跑只读 IPMI 命令；④ 两者皆无 → 打印中文手工清单并 exit 0。
# 口径：
#   - 分支 ③/④ 一律退出 0：绝不因为环境不全中断重装/清盘现场流程；
#   - .cmd 必须是 UTF-8（无 BOM）+ CRLF，且正文第一行就 chcp 65001：
#     控制台默认 936 或被设成 65001（本 runner 就是）时中文都不乱码；
#   - 只读：签名里不得出现 power off / sel clear / sdr set / sensor thresh 这类写操作。
#
# 测试专用开关（只在本用例里设，绝不进交付物）：
#   SH_WINPE_NO_PS=1            视为"没有 PowerShell"
#   SH_WINPE_IPMITOOL=<路径>     指定 ipmitool.exe（给不存在的路径等价于"没装"）
#   SH_WINPE_OUT=<目录>          分支 ③ 的输出目录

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
    # M：合并提示必须给真实参数（Merge-Health.ps1 没有 -In），且分支 ③ 必须补上 sdr type（PSU 判定需要）
    Assert-FileExists $script:WinPeCmd '必须提供 windows\Invoke-WinPE.cmd'
    if (-not (Test-Path -LiteralPath $script:WinPeCmd -PathType Leaf)) { return }
    $text = Read-TextUtf8 $script:WinPeCmd

    Assert-NotContains $text '-In ' '合并提示不得再写不存在的 -In 参数'
    Assert-Contains $text '-RunDir' '合并提示必须给出真实参数 -RunDir'
    Assert-Contains $text '-OobDir' '合并提示必须给出真实参数 -OobDir'
    Assert-Contains $text 'Merge-Health.ps1' '合并提示要点名脚本'
    Assert-Contains $text 'sdr type' '分支 ③ 必须补上 sdr type "Power Supply"（WinPE 路径才拿得到 PSU 数）'
    Assert-Contains $text 'Power Supply' 'sdr type 必须限定 Power Supply 传感器类型'
    foreach ($bad in @('power off', 'power cycle', 'power reset', 'sel clear', 'sdr set', 'sensor thresh', 'fru write')) {
        Assert-NotContains $text $bad ('签名里不得出现写操作：' + $bad)
    }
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

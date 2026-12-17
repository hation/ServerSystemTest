using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// H3C-Config.ps1 / H3C-Bios-Snapshot.ps1 / H3C-Discover.ps1 / H3C-SessionCache.ps1 参数装配：
/// 返回 <see cref="PsArgs"/>，<c>ToCommandLine()</c> 给出与历史逐字一致的 ps1 -Command 内联字符串
/// （复用 <see cref="ArgsBuilder.JoinArgs"/> 单引号转义），<c>ToJsonArgs()</c> 给出常驻会话协议用的 JSON 对象。
/// 约定：
///   - 拼参顺序固定 <c>-Base -User -Pass -Action ... -Json -Yes -OutDir</c>；
///   - <c>-Yes</c> / <c>-Json</c> 恒传（<c>-Json</c> 模式不做交互输入，stdout 纯 JSON）；
///   - 空 base/user/pass 省略对应参数对（脚本回退默认值/会话缓存，不会 Read-Host 挂起）。
/// </summary>
public static class ConfigArgsBuilder
{
    /// <summary>Preview（只读预演）：<c>-Base -User -Pass -Action Preview [-ConfigPath] -Json -Yes -OutDir</c>。</summary>
    public static PsArgs Preview(string baseUrl, string user, string pass, string? configPath, string outDir)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("Action", "Preview");
        a.Add("ConfigPath", configPath);
        a.AddSwitch("Json");
        a.AddSwitch("Yes");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>Apply（写入）：<c>-Base -User -Pass -Action Apply -ConfigPath -BackupPath [-Reboot -RebootTimeoutSec] -Json -Yes -OutDir</c>。</summary>
    public static PsArgs Apply(string baseUrl, string user, string pass, string configPath, string backupPath,
        string outDir, bool reboot, int rebootTimeoutSec = 900)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("Action", "Apply");
        a.Add("ConfigPath", configPath);
        a.Add("BackupPath", backupPath);
        if (reboot)
        {
            a.AddSwitch("Reboot");
            a.Add("RebootTimeoutSec", rebootTimeoutSec.ToString());
        }
        a.AddSwitch("Json");
        a.AddSwitch("Yes");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>Snapshot（只读快照）：<c>-Base -User -Pass -Action Snapshot [-WriteRetrySleepSec] [-RebootPollIntervalSec] -Json -Yes -OutDir</c>。
    /// 两个等待参数仅在对应环境变量为正整数时透传，默认不传（脚本回退 2/10 秒）。</summary>
    public static PsArgs Snapshot(string baseUrl, string user, string pass, string outDir)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("Action", "Snapshot");
        AddEnvWaitSeconds(a);
        a.AddSwitch("Json");
        a.AddSwitch("Yes");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>Restore（差异还原）：<c>-Base -User -Pass -Action Restore -SnapshotPath [-IncludeAccounts] [-AllowIrreversible] [-WriteRetrySleepSec] [-RebootPollIntervalSec] -Json -Yes -OutDir</c>。
    /// 两个开关在脚本中为显式 opt-in 安全边界，默认不传；两个等待参数同样仅在环境变量为正整数时透传。</summary>
    public static PsArgs Restore(string baseUrl, string user, string pass, string snapshotPath, string outDir,
        bool includeAccounts = false, bool allowIrreversible = false)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("Action", "Restore");
        a.Add("SnapshotPath", snapshotPath);
        if (includeAccounts) { a.AddSwitch("IncludeAccounts"); }
        if (allowIrreversible) { a.AddSwitch("AllowIrreversible"); }
        AddEnvWaitSeconds(a);
        a.AddSwitch("Json");
        a.AddSwitch("Yes");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>Discover（BMC 扫描）：<c>-User -Pass [-ScanRanges 'a,b'] -Json -Yes -OutDir</c>（多网段逗号合并为单参数，由脚本拆分）。</summary>
    public static PsArgs Discover(string user, string? pass, IReadOnlyList<string> scanRanges, string outDir)
    {
        var a = new PsArgs();
        a.Add("User", user);
        a.Add("Pass", pass);
        if (scanRanges.Count > 0) { a.Add("ScanRanges", string.Join(",", scanRanges)); }
        a.AddSwitch("Json");
        a.AddSwitch("Yes");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>Discover（无密码）：等价于 <see cref="Discover(string, string?, IReadOnlyList{string}, string)"/> 且 pass=null（复用会话缓存/默认凭据）。</summary>
    public static PsArgs Discover(string user, IReadOnlyList<string> scanRanges, string outDir)
        => Discover(user, null, scanRanges, outDir);

    /// <summary>清除全部登录状态：<c>-Action Clear -Json -OutDir</c>。</summary>
    public static PsArgs SessionCacheClear(string outDir)
    {
        var a = new PsArgs();
        a.Add("Action", "Clear");
        a.AddSwitch("Json");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>按主机+用户删除登录状态：<c>-Action Remove [-Base] [-User] -Json -OutDir</c>（host 无 scheme 时脚本自动补 https://）。</summary>
    public static PsArgs SessionCacheRemove(string host, string user, string outDir)
    {
        var a = new PsArgs();
        a.Add("Action", "Remove");
        a.Add("Base", host);
        a.Add("User", user);
        a.AddSwitch("Json");
        a.Add("OutDir", outDir);
        return a;
    }

    /// <summary>日志打码：复用 <see cref="LogRedactor.RedactLine"/>，把 -Pass / -IpmiPass 值替换为 ***。</summary>
    public static string Redact(string line) => LogRedactor.RedactLine(line);

    /// <summary>-Base/-User/-Pass（空值省略：脚本 -Json 模式不做交互输入，缺密码直接报错）。</summary>
    private static PsArgs Common(string baseUrl, string user, string pass)
    {
        var a = new PsArgs();
        a.Add("Base", baseUrl);
        a.Add("User", user);
        a.Add("Pass", pass);
        return a;
    }

    /// <summary>
    /// 等待参数透传（默认不传，脚本回退 2/10 秒）：
    /// 环境变量 <c>H3C_BIOS_WRITE_RETRY_SLEEP</c> → <c>-WriteRetrySleepSec</c>，
    /// <c>H3C_REBOOT_POLL_INTERVAL_S</c> → <c>-RebootPollIntervalSec</c>；仅正整数生效，其余忽略。
    /// </summary>
    private static void AddEnvWaitSeconds(PsArgs a)
    {
        AddEnvSeconds(a, "H3C_BIOS_WRITE_RETRY_SLEEP", "WriteRetrySleepSec");
        AddEnvSeconds(a, "H3C_REBOOT_POLL_INTERVAL_S", "RebootPollIntervalSec");
    }

    private static void AddEnvSeconds(PsArgs a, string envName, string paramName)
    {
        var raw = Environment.GetEnvironmentVariable(envName);
        if (string.IsNullOrWhiteSpace(raw)) { return; }
        if (!int.TryParse(raw.Trim(), out var seconds) || seconds < 1) { return; }
        a.Add(paramName, seconds.ToString());
    }
}

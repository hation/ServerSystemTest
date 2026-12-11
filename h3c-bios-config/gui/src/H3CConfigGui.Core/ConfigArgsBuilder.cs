using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// H3C-Config.ps1 / H3C-Bios-Snapshot.ps1 / H3C-Discover.ps1 / H3C-SessionCache.ps1 参数装配：
/// 拼成 ps1 -Command 内联字符串（复用 <see cref="ArgsBuilder.JoinArgs"/> 单引号转义）。
/// 约定：
///   - 拼参顺序固定 <c>-Base -User -Pass -Action ... -Json -Yes -OutDir</c>；
///   - <c>-Yes</c> / <c>-Json</c> 恒传（<c>-Json</c> 模式不做交互输入，stdout 纯 JSON）；
///   - 空 base/user/pass 省略对应参数对（脚本回退默认值/会话缓存，不会 Read-Host 挂起）。
/// </summary>
public static class ConfigArgsBuilder
{
    /// <summary>Preview（只读预演）：<c>-Base -User -Pass -Action Preview [-ConfigPath] -Json -Yes -OutDir</c>。</summary>
    public static string Preview(string baseUrl, string user, string pass, string? configPath, string outDir)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Preview");
        if (!string.IsNullOrEmpty(configPath)) { a.Add("-ConfigPath"); a.Add(configPath); }
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>Apply（写入）：<c>-Base -User -Pass -Action Apply -ConfigPath -BackupPath [-Reboot -RebootTimeoutSec] -Json -Yes -OutDir</c>。</summary>
    public static string Apply(string baseUrl, string user, string pass, string configPath, string backupPath,
        string outDir, bool reboot, int rebootTimeoutSec = 900)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Apply");
        if (!string.IsNullOrEmpty(configPath)) { a.Add("-ConfigPath"); a.Add(configPath); }
        if (!string.IsNullOrEmpty(backupPath)) { a.Add("-BackupPath"); a.Add(backupPath); }
        if (reboot)
        {
            a.Add("-Reboot");
            a.Add("-RebootTimeoutSec"); a.Add(rebootTimeoutSec.ToString());
        }
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>Snapshot（只读快照）：<c>-Base -User -Pass -Action Snapshot -Json -Yes -OutDir</c>。</summary>
    public static string Snapshot(string baseUrl, string user, string pass, string outDir)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Snapshot");
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>Restore（差异还原）：<c>-Base -User -Pass -Action Restore -SnapshotPath [-IncludeAccounts] [-AllowIrreversible] -Json -Yes -OutDir</c>。
    /// 两个开关在脚本中为显式 opt-in 安全边界，默认不传。</summary>
    public static string Restore(string baseUrl, string user, string pass, string snapshotPath, string outDir,
        bool includeAccounts = false, bool allowIrreversible = false)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Restore");
        if (!string.IsNullOrEmpty(snapshotPath)) { a.Add("-SnapshotPath"); a.Add(snapshotPath); }
        if (includeAccounts) { a.Add("-IncludeAccounts"); }
        if (allowIrreversible) { a.Add("-AllowIrreversible"); }
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>Discover（BMC 扫描）：<c>-User -Pass [-ScanRanges 'a,b'] -Json -Yes -OutDir</c>（多网段逗号合并为单参数，由脚本拆分）。</summary>
    public static string Discover(string user, string? pass, IReadOnlyList<string> scanRanges, string outDir)
    {
        var a = new List<string>();
        if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
        if (!string.IsNullOrEmpty(pass)) { a.Add("-Pass"); a.Add(pass); }
        if (scanRanges.Count > 0) { a.Add("-ScanRanges"); a.Add(string.Join(",", scanRanges)); }
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>Discover（无密码）：等价于 <see cref="Discover(string, string?, IReadOnlyList{string}, string)"/> 且 pass=null（复用会话缓存/默认凭据）。</summary>
    public static string Discover(string user, IReadOnlyList<string> scanRanges, string outDir)
        => Discover(user, null, scanRanges, outDir);

    /// <summary>清除全部登录状态：<c>-Action Clear -Json -OutDir</c>。</summary>
    public static string SessionCacheClear(string outDir)
    {
        var a = new List<string> { "-Action", "Clear", "-Json", "-OutDir", outDir };
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>按主机+用户删除登录状态：<c>-Action Remove [-Base] [-User] -Json -OutDir</c>（host 无 scheme 时脚本自动补 https://）。</summary>
    public static string SessionCacheRemove(string host, string user, string outDir)
    {
        var a = new List<string> { "-Action", "Remove" };
        if (!string.IsNullOrEmpty(host)) { a.Add("-Base"); a.Add(host); }
        if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
        a.Add("-Json");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>日志打码：复用 <see cref="LogRedactor.RedactLine"/>，把 -Pass / -IpmiPass 值替换为 ***。</summary>
    public static string Redact(string line) => LogRedactor.RedactLine(line);

    /// <summary>-Base/-User/-Pass（空值省略：脚本 -Json 模式不做交互输入，缺密码直接报错）。</summary>
    private static List<string> Common(string baseUrl, string user, string pass)
    {
        var a = new List<string>();
        if (!string.IsNullOrEmpty(baseUrl)) { a.Add("-Base"); a.Add(baseUrl); }
        if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
        if (!string.IsNullOrEmpty(pass)) { a.Add("-Pass"); a.Add(pass); }
        return a;
    }
}

using System.Text.RegularExpressions;
using ServerTools.Gui.Core;

namespace H3CFruGui.Core;

/// <summary>IPMI 写入通道选项：GUI 传参用；<see cref="Enabled"/> = false 时等价于脚本 -NoIpmi；
/// <see cref="Preferred"/> = true 时追加 -IpmiPreferred（手动优先走 ipmitool，脚本侧仍是失败回退）。</summary>
public record IpmiOptions(string? Tool, string? User, string? Pass, int Port = 623, bool Enabled = true, bool Preferred = false);

/// <summary>
/// H3C-FRU.ps1 参数装配：把 GUI 页面参数拼成 ps1 -Command 内联字符串（复用 <see cref="ArgsBuilder.JoinArgs"/> 单引号转义）。
/// 约定：
///   - 拼参顺序固定 <c>-Base -User -Pass -Action -DeviceId [-Set|-JsonFile|-RestoreImage] [-Force] -Yes -OutDir [-BackupFile] [IpmiArgs]</c>；
///   - <c>-Yes</c> 恒传（GUI 子进程绝不落到交互提示）；<c>-Json</c>（Show）保证 stdout 纯 JSON；
///   - 空值省略对应参数对（脚本 <c>-Yes</c> 时缺密码直接报错，不会 Read-Host 挂起）。
/// </summary>
public static class FruArgsBuilder
{
    private static readonly Regex PassRegex = new(@"(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+)", RegexOptions.Compiled);
    private static readonly Regex IpmiPassRegex = new(@"(-IpmiPass\s+)(?:'[^']*(?:''[^']*)*'|\S+)", RegexOptions.Compiled);

    /// <summary>Show：<c>-Base -User -Pass -Action Show -DeviceId -Json -Yes -OutDir [IpmiArgs]</c>。</summary>
    public static string Show(string baseUrl, string user, string pass, int deviceId, string outDir, IpmiOptions? ipmi = null)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Show");
        a.Add("-DeviceId"); a.Add(deviceId.ToString());
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        a.AddRange(IpmiArgs(ipmi));
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>List：<c>-Base -User -Pass -Action List -Json -Yes -OutDir [IpmiArgs]</c>。
    /// 与 <see cref="Show"/> 同构但不输出 <c>-DeviceId</c>（List 未选设备，脚本侧 deviceId 固定 -1）。</summary>
    public static string ListDevices(string? baseUrl, string user, string pass, string outDir, IpmiOptions? ipmi = null)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("List");
        a.Add("-Json");
        a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        a.AddRange(IpmiArgs(ipmi));
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>Set：<c>-Base -User -Pass -Action Set -DeviceId [-Set 'k=v','k2=v2' | -JsonFile &lt;path&gt;] [-Force] -Yes -OutDir [-BackupFile] [-BackupDir] [IpmiArgs]</c>。
    /// <c>-Set</c> 只出现一次，多条目合并为 PS 数组字面量（脚本 <c>[string[]]$Set</c>）。
    /// <paramref name="backupDir"/> 非空时传 <c>-BackupDir</c>（IPMI 写前 EEPROM 整块镜像备份目录；仅 IPMI 模式使用）。</summary>
    public static string Set(string baseUrl, string user, string pass, int deviceId, IReadOnlyList<string>? setItems,
        string? jsonFile, bool force, bool yes, string outDir, string? backupFile, IpmiOptions? ipmi = null,
        string? backupDir = null)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Set");
        a.Add("-DeviceId"); a.Add(deviceId.ToString());

        var tail = new List<string>();
        if (!string.IsNullOrEmpty(jsonFile)) { tail.Add("-JsonFile"); tail.Add(jsonFile); }
        if (force) tail.Add("-Force");
        if (yes) tail.Add("-Yes");
        tail.Add("-OutDir"); tail.Add(outDir);
        if (!string.IsNullOrEmpty(backupFile)) { tail.Add("-BackupFile"); tail.Add(backupFile); }
        if (!string.IsNullOrEmpty(backupDir)) { tail.Add("-BackupDir"); tail.Add(backupDir); }
        tail.AddRange(IpmiArgs(ipmi));

        var parts = new List<string> { ArgsBuilder.JoinArgs(a) };
        var setSegment = SetSegment(setItems);
        if (setSegment != null) { parts.Add(setSegment); }
        if (tail.Count > 0) { parts.Add(ArgsBuilder.JoinArgs(tail)); }
        return string.Join(" ", parts);
    }

    /// <summary>
    /// <c>-Set</c> 段：多个 key=val 合并为**单个** <c>-Set</c> + PowerShell 数组字面量
    /// （<c>-Set 'a=1','b=2'</c>），因脚本 <c>[string[]]$Set</c> 重复传参会绑定失败。
    /// 空条目跳过；无条目返回 null（不输出 -Set）。
    /// </summary>
    private static string? SetSegment(IReadOnlyList<string>? setItems)
    {
        if (setItems == null) { return null; }
        var quoted = new List<string>();
        foreach (var item in setItems)
        {
            if (!string.IsNullOrEmpty(item)) { quoted.Add(ArgsBuilder.Quote(item)); }
        }
        return quoted.Count == 0 ? null : "-Set " + string.Join(",", quoted);
    }

    /// <summary>
    /// 镜像恢复：<c>-Base -User -Pass -Action Show -DeviceId -RestoreImage &lt;path&gt; -Yes -OutDir [IpmiArgs]</c>。
    /// 脚本以 <c>$RestoreImage</c> 分支触发恢复（位于 Show/Set 分支之前），<c>-Action</c> 取值不影响恢复流程。
    /// </summary>
    public static string RestoreImage(string baseUrl, string user, string pass, int deviceId, string imagePath,
        bool yes, string outDir, IpmiOptions? ipmi = null)
    {
        var a = Common(baseUrl, user, pass);
        a.Add("-Action"); a.Add("Show");
        a.Add("-DeviceId"); a.Add(deviceId.ToString());
        a.Add("-RestoreImage"); a.Add(imagePath);
        if (yes) a.Add("-Yes");
        a.Add("-OutDir"); a.Add(outDir);
        a.AddRange(IpmiArgs(ipmi));
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>BMC 自动嗅探：<c>[-User u] [-Pass p] -TimeoutSec n [-ScanRanges r1,r2] -Json -OutDir dir</c>。</summary>
    public static string Discover(string user, string? pass, IReadOnlyList<string>? scanRanges, int timeoutSec, string outDir)
    {
        var a = new List<string>();
        if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
        if (!string.IsNullOrEmpty(pass)) { a.Add("-Pass"); a.Add(pass); }
        a.Add("-TimeoutSec"); a.Add(timeoutSec.ToString());
        if (scanRanges is { Count: > 0 }) { a.Add("-ScanRanges"); a.Add(string.Join(",", scanRanges)); }
        a.Add("-Json");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>
    /// 关联旧备份：<c>-Action Link -BackupDir &lt;root&gt; -IdentityId &lt;id&gt; -OldSerial &lt;sn&gt; -Yes -Json -OutDir &lt;dir&gt;</c>
    /// （H3C-Fru-Identity.ps1）。<c>-Yes</c> 恒传避免 Read-Host 挂起；<c>-Force</c> **绝不自动追加**
    /// （证据不符时把脚本 reason 展示给用户）。
    /// </summary>
    public static string LinkOldSerial(string backupRoot, string identityId, string oldSerial, string outDir)
    {
        var a = new List<string>();
        a.Add("-Action"); a.Add("Link");
        a.Add("-BackupDir"); a.Add(backupRoot);
        a.Add("-IdentityId"); a.Add(identityId);
        a.Add("-OldSerial"); a.Add(oldSerial);
        a.Add("-Yes");
        a.Add("-Json");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>
    /// 迁移旧备份：<c>-Action Migrate -BackupDir 'a','b' [-Apply] -Json -OutDir &lt;dir&gt;</c>
    /// （H3C-Fru-Identity.ps1）。<c>-BackupDir</c> 是脚本 <c>[string[]]</c> 参数，必须拼成
    /// 单引号 + 逗号的数组字面量（不能重复传参）；默认 dry-run，仅 <paramref name="apply"/> 时追加 <c>-Apply</c>。
    /// 空白目录跳过；目录全为空 → <see cref="ArgumentException"/>（GUI 已保证非空，抛错暴露编程错误）。
    /// 注意：目录路径不得含逗号 —— 脚本按逗号归一化 CLI 传参（<c>Split(',')</c>），含逗号会被拆成多段。
    /// </summary>
    public static string MigrateIdentity(IReadOnlyList<string> dirs, bool apply, string outDir)
    {
        var quoted = new List<string>();
        if (dirs != null)
        {
            foreach (var dir in dirs)
            {
                if (!string.IsNullOrWhiteSpace(dir)) { quoted.Add(ArgsBuilder.Quote(dir)); }
            }
        }
        if (quoted.Count == 0) { throw new ArgumentException("迁移至少需要一个备份目录"); }

        var parts = new List<string> { ArgsBuilder.JoinArgs(new List<string> { "-Action", "Migrate" }) };
        parts.Add("-BackupDir " + string.Join(",", quoted));

        var tail = new List<string>();
        if (apply) { tail.Add("-Apply"); }
        tail.Add("-Json");
        tail.Add("-OutDir"); tail.Add(outDir);
        parts.Add(ArgsBuilder.JoinArgs(tail));
        return string.Join(" ", parts);
    }

    /// <summary>清除登录状态（全部清空）：<c>-Action Clear -Json -OutDir &lt;dir&gt;</c>。</summary>
    public static string SessionCacheClear(string outDir)
    {
        var a = new List<string>();
        a.Add("-Action"); a.Add("Clear");
        a.Add("-Json");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>按主机+用户删除登录状态：<c>-Action Remove -Base &lt;host&gt; -User &lt;u&gt; -Json -OutDir &lt;dir&gt;</c>；
    /// host 无 scheme（不含 <c>://</c>）时补 <c>https://</c>（复用 <see cref="NormalizeHost"/> 去前缀/尾斜杠/小写后拼接）。</summary>
    public static string SessionCacheRemove(string host, string user, string outDir)
    {
        var a = new List<string>();
        a.Add("-Action"); a.Add("Remove");
        if (!string.IsNullOrEmpty(host))
        {
            a.Add("-Base");
            a.Add(host.Contains("://", StringComparison.Ordinal) ? host : "https://" + NormalizeHost(host));
        }
        if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
        a.Add("-Json");
        a.Add("-OutDir"); a.Add(outDir);
        return ArgsBuilder.JoinArgs(a);
    }

    /// <summary>打码日志行中的 <c>-Pass</c> / <c>-IpmiPass</c> 及其值（单引号包裹或裸 token）→ <c>***</c>。</summary>
    public static string Redact(string line)
        => IpmiPassRegex.Replace(PassRegex.Replace(line, "${1}***"), "${1}***");

    /// <summary>规范化主机名：去 http(s):// 前缀、去尾斜杠、小写（与脚本 Get-NormalizedHost 一致，用于备份跨主机校验）。
    /// 委托共享 <see cref="HostNormalizer.Normalize"/>（FRU / Config 两个 GUI 共用同一份语义）。</summary>
    public static string NormalizeHost(string address) => HostNormalizer.Normalize(address);

    /// <summary>批量规范化主机名（地址记忆列表用）：逐项 <c>Trim()</c> + <see cref="NormalizeHost"/>，
    /// 丢弃空串，按 <see cref="StringComparer.OrdinalIgnoreCase"/> 去重并保持首次出现顺序。</summary>
    public static IReadOnlyList<string> NormalizeHosts(IEnumerable<string> hosts) => HostNormalizer.NormalizeAll(hosts);

    /// <summary>
    /// IPMI 参数：ipmi 为 null → 空；Enabled = false → <c>-NoIpmi</c>；Enabled = true → <c>-IpmiTool/-IpmiUser/-IpmiPass/-IpmiPort [-IpmiPreferred]</c>。
    /// Tool/User/Pass 空值省略（脚本侧 <c>if ($optIpmiUser) {…} else { $User }</c> 回退，行为等价）。
    /// Preferred 仅在 Enabled 时追加（NoIpmi 优先，脚本侧门控）。
    /// </summary>
    public static IReadOnlyList<string> IpmiArgs(IpmiOptions? ipmi)
    {
        if (ipmi is null) { return Array.Empty<string>(); }
        if (!ipmi.Enabled) { return new[] { "-NoIpmi" }; }
        var a = new List<string>();
        if (!string.IsNullOrEmpty(ipmi.Tool)) { a.Add("-IpmiTool"); a.Add(ipmi.Tool); }
        if (!string.IsNullOrEmpty(ipmi.User)) { a.Add("-IpmiUser"); a.Add(ipmi.User); }
        if (!string.IsNullOrEmpty(ipmi.Pass)) { a.Add("-IpmiPass"); a.Add(ipmi.Pass); }
        a.Add("-IpmiPort"); a.Add(ipmi.Port.ToString());
        if (ipmi.Preferred) { a.Add("-IpmiPreferred"); }
        return a;
    }

    /// <summary>-Base/-User/-Pass（空值省略：脚本 -Yes 时缺密码直接报错，绝不 Read-Host 挂起）。</summary>
    private static List<string> Common(string? baseUrl, string user, string pass)
    {
        var a = new List<string>();
        if (!string.IsNullOrEmpty(baseUrl)) { a.Add("-Base"); a.Add(baseUrl); }
        if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
        if (!string.IsNullOrEmpty(pass)) { a.Add("-Pass"); a.Add(pass); }
        return a;
    }
}

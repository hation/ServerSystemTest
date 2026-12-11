using System;
using System.IO;

namespace H3CFruGui;

/// <summary>
/// 路径集中管理：脚本 / 输出 / 备份 / AppData / cmdlog 统一入口（Task 9-11 页面复用，避免各处硬编码路径）。
/// 部署形态 = exe 与 scripts/、out/、backups/ 旁挂（AppContext.BaseDirectory），运行时自动创建。
/// </summary>
public static class ScriptPaths
{
    /// <summary>H3C-FRU.ps1：exe 同级 scripts\H3C-FRU.ps1。</summary>
    public static string FruScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-FRU.ps1");

    /// <summary>H3C-Discover.ps1（BMC 自动嗅探）：exe 同级 scripts\H3C-Discover.ps1。</summary>
    public static string DiscoverScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-Discover.ps1");

    /// <summary>H3C-SessionCache.ps1（HDM 登录状态管理）：exe 同级 scripts\H3C-SessionCache.ps1。</summary>
    public static string SessionCacheScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-SessionCache.ps1");

    /// <summary>结果输出根目录：exe 同级 out\。</summary>
    public static string OutRoot => Path.Combine(AppContext.BaseDirectory, "out");

    /// <summary>备份根目录：exe 同级 backups\。</summary>
    public static string BackupRoot => Path.Combine(AppContext.BaseDirectory, "backups");

    /// <summary>AppData 目录：%AppData%\H3CFruGui（cmdlog / error.log / theme.txt 等）。</summary>
    public static string AppDataDir =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "H3CFruGui");

    /// <summary>命令日志：AppDataDir\cmdlog.txt（写前经 FruArgsBuilder.Redact 打码，绝不落明文密码）。</summary>
    public static string CmdLogPath => Path.Combine(AppDataDir, "cmdlog.txt");

    /// <summary>上次扫描范围：AppDataDir\scan-ranges.json（只存范围，不存密码）。</summary>
    public static string ScanRangesPath => Path.Combine(AppDataDir, "scan-ranges.json");
}

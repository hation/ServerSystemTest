using System;
using System.IO;

namespace H3CConfigGui.Core;

/// <summary>
/// 路径集中管理：脚本 / 输出 / 备份 / AppData / cmdlog 统一入口（页面复用，避免各处硬编码路径）。
/// 部署形态 = exe 与 scripts/、out/、backups/ 旁挂（AppContext.BaseDirectory），运行时自动创建。
/// </summary>
public static class ScriptPaths
{
    /// <summary>H3C-Config.ps1（BIOS 配置读写主脚本）：exe 同级 scripts\H3C-Config.ps1。</summary>
    public static string ConfigScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-Config.ps1");

    /// <summary>H3C-Bios-Snapshot.ps1（BIOS 快照导出）：exe 同级 scripts\H3C-Bios-Snapshot.ps1。</summary>
    public static string SnapshotScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-Bios-Snapshot.ps1");

    /// <summary>H3C-Discover.ps1（BMC 自动嗅探）：exe 同级 scripts\H3C-Discover.ps1。</summary>
    public static string DiscoverScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-Discover.ps1");

    /// <summary>H3C-SessionCache.ps1（HDM 登录状态管理）：exe 同级 scripts\H3C-SessionCache.ps1。</summary>
    public static string SessionCacheScript => Path.Combine(AppContext.BaseDirectory, "scripts", "H3C-SessionCache.ps1");

    /// <summary>结果输出根目录：exe 同级 out\。</summary>
    public static string OutRoot => Path.Combine(AppContext.BaseDirectory, "out");

    /// <summary>备份根目录：exe 同级 backups\。</summary>
    public static string BackupRoot => Path.Combine(AppContext.BaseDirectory, "backups");

    /// <summary>AppData 目录：%AppData%\H3CConfigGui（cmdlog / error.log / theme.txt 等）。</summary>
    public static string AppDataDir =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "H3CConfigGui");

    /// <summary>命令日志：AppDataDir\cmdlog.txt（写前经参数装配 Redact 打码，绝不落明文密码）。</summary>
    public static string CmdLogPath => Path.Combine(AppDataDir, "cmdlog.txt");
}

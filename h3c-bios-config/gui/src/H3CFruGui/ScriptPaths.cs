using System;
using System.IO;
using ServerTools.Gui.Core;

namespace H3CFruGui;

/// <summary>
/// 路径集中管理：脚本 / 输出 / 备份 / AppData / cmdlog 统一入口（Task 9-11 页面复用，避免各处硬编码路径）。
/// 部署形态 = exe 与 scripts/、out/、backups/ 旁挂；脚本与 out/backups 经共享 <see cref="ScriptLocator"/>
/// （<c>searchUpwards=false</c>：直接以 <see cref="AppContext.BaseDirectory"/> 拼接，不校验存在性，与旧布局等价）。
/// </summary>
public static class ScriptPaths
{
    private static readonly ScriptLocator Locator = new(searchUpwards: false);

    /// <summary>H3C-FRU.ps1：exe 同级 scripts\H3C-FRU.ps1。</summary>
    public static string FruScript => Locator.Locate("scripts/H3C-FRU.ps1")!;

    /// <summary>H3C-Discover.ps1（BMC 自动嗅探）：exe 同级 scripts\H3C-Discover.ps1。</summary>
    public static string DiscoverScript => Locator.Locate("scripts/H3C-Discover.ps1")!;

    /// <summary>H3C-Fru-Identity.ps1（FRU 身份链 / 备份归属）：exe 同级 scripts\H3C-Fru-Identity.ps1。</summary>
    public static string IdentityScript => Locator.Locate("scripts/H3C-Fru-Identity.ps1")!;

    /// <summary>H3C-SessionCache.ps1（HDM 登录状态管理）：exe 同级 scripts\H3C-SessionCache.ps1。</summary>
    public static string SessionCacheScript => Locator.Locate("scripts/H3C-SessionCache.ps1")!;

    /// <summary>结果输出根目录：exe 同级 out\。</summary>
    public static string OutRoot => Locator.LocateDirectory("out")!;

    /// <summary>备份根目录：exe 同级 backups\。</summary>
    public static string BackupRoot => Locator.LocateDirectory("backups")!;

    /// <summary>AppData 目录：%AppData%\H3CFruGui（cmdlog / error.log / theme.txt 等）。</summary>
    public static string AppDataDir =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "H3CFruGui");

    /// <summary>命令日志：AppDataDir\cmdlog.txt（写前经 FruArgsBuilder.Redact 打码，绝不落明文密码）。</summary>
    public static string CmdLogPath => Path.Combine(AppDataDir, "cmdlog.txt");

    /// <summary>上次扫描范围：AppDataDir\scan-ranges.json（只存范围，不存密码）。</summary>
    public static string ScanRangesPath => Path.Combine(AppDataDir, "scan-ranges.json");
}

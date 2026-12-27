using System.Text.Json.Nodes;

namespace AotoDevOpsGui.Core.Models;

/// <summary>deploy.json 的已知字段；<see cref="Raw"/> 保留未知字段以便保存时写回。</summary>
public sealed class DeployProfile
{
    public string SharePath { get; set; } = string.Empty;

    public string ShareUnc { get; set; } = string.Empty;

    public string ShareCredentialRef { get; set; } = "share";

    public string RaidMode { get; set; } = "auto";

    public string RaidLevel { get; set; } = "RAID1";

    public bool RaidCreateIfAbsent { get; set; } = true;

    public string FirmwareMinHdm { get; set; } = "3.31";

    public string FirmwareOnUnsupported { get; set; } = "gate";

    public string WindowsImageName { get; set; } = "Windows Server 2022 SERVERSTANDARD";

    /// <summary>deploy.json 根级 <c>templates.kylin</c>；保存各 OS 上一次选择的模板 id，空白用默认。</summary>
    public string KylinTemplate { get; set; } = "kylin-v10sp3-desktop";

    /// <summary>deploy.json 根级 <c>templates.windows</c>；保存各 OS 上一次选择的模板 id，空白用默认。</summary>
    public string WindowsTemplate { get; set; } = "windows-server2022";

    /// <summary>
    /// 根级 <c>callback</c> 的 JSON 文本（可为对象、数组或字符串）。
    /// <c>null</c> 表示未编辑、按 <see cref="Raw"/> 原样保留；空白表示删除该键（CLI 不写入）。
    /// </summary>
    public string? CallbackJson { get; set; }

    /// <summary>加载时的原始 JSON 对象；保存时作为模板保留未知字段。</summary>
    public JsonObject? Raw { get; set; }
}

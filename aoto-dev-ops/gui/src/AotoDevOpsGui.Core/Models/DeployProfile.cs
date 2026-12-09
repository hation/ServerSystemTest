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

    /// <summary>加载时的原始 JSON 对象；保存时作为模板保留未知字段。</summary>
    public JsonObject? Raw { get; set; }
}

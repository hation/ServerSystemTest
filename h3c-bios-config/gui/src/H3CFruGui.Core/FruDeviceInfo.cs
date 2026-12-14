namespace H3CFruGui.Core;

/// <summary>
/// FRU 设备条目（result.json <c>devices[]</c> 的元素）。<see cref="Id"/> 即 IPMI FRU 设备号
/// （ipmitool <c>fru print &lt;id&gt;</c> / 脚本 <c>-DeviceId</c>）；缺失字段脚本侧给空串（历史上也给过 null），GUI 一律按空串容错。
/// </summary>
public sealed record FruDeviceInfo(int Id, string Name, string BoardMfg, string BoardProduct, string BoardSerial)
{
    /// <summary>下拉展示文本：<c>名称（ID n）</c>。</summary>
    public string Display => $"{Name}（ID {Id}）";
}

namespace ServerRestore.Core.Brands;

/// <summary>
/// 品牌描述：`shared/powershell/brands/*.brand.json` 的只读映射（品牌真值只有那一份，本类型不复制语义）。
/// M1 只取需要的差异项：品牌识别正则、默认 BMC IP、`resources.storage.links` 顺序、checkItems。
/// </summary>
public sealed record BrandProfile(
    string Brand,
    string DisplayName,
    IReadOnlyList<string> DefaultBmcIps,
    IReadOnlyList<string> ManufacturerPatterns,
    IReadOnlyList<string> ModelPatterns,
    IReadOnlyList<string> StorageLinks,
    IReadOnlyList<string> CheckItems);

using System.Text.Json;
using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Brands;

/// <summary>
/// 扫描 <c>brandsDir/*.brand.json</c>，非法清单跳过并记录诊断；始终合并内置 H3C 兜底。
/// </summary>
public sealed class BrandRegistry
{
    private const string BuiltinH3CId = "H3C";

    private readonly List<IBrandProvider> _brands = new();
    private readonly List<string> _diagnostics = new();

    public BrandRegistry(string brandsDir)
    {
        LoadDirectory(brandsDir);

        if (!_brands.Any(b => string.Equals(b.Id, BuiltinH3CId, StringComparison.OrdinalIgnoreCase)))
        {
            _brands.Add(BuiltinH3C());
        }
    }

    public IReadOnlyList<IBrandProvider> All => _brands;

    /// <summary>加载过程中被跳过的清单及原因。</summary>
    public IReadOnlyList<string> Diagnostics => _diagnostics;

    public IBrandProvider? Find(string? idOrAlias)
    {
        if (string.IsNullOrWhiteSpace(idOrAlias))
        {
            return null;
        }

        var key = idOrAlias.Trim();
        return _brands.FirstOrDefault(
            b => string.Equals(b.Id, key, StringComparison.OrdinalIgnoreCase)
                || b.Aliases.Any(a => string.Equals(a, key, StringComparison.OrdinalIgnoreCase)));
    }

    public BrandValidationResult ValidateHost(HostEntry host)
    {
        ArgumentNullException.ThrowIfNull(host);

        if (string.IsNullOrWhiteSpace(host.Brand))
        {
            return BrandValidationResult.Invalid("品牌不能为空。");
        }

        var provider = Find(host.Brand);
        if (provider is null)
        {
            return BrandValidationResult.Invalid($"未知品牌：{host.Brand.Trim()}");
        }

        return provider.ValidateHost(host);
    }

    private void LoadDirectory(string brandsDir)
    {
        if (string.IsNullOrWhiteSpace(brandsDir) || !Directory.Exists(brandsDir))
        {
            return;
        }

        foreach (var file in Directory.GetFiles(brandsDir, "*.brand.json")
                     .OrderBy(f => f, StringComparer.OrdinalIgnoreCase))
        {
            try
            {
                var root = JsonNode.Parse(File.ReadAllText(file)) as JsonObject;
                if (root is null)
                {
                    _diagnostics.Add($"品牌清单根节点不是 JSON 对象，已跳过：{file}");
                    continue;
                }

                var id = GetString(root, "id")?.Trim() ?? string.Empty;
                var displayName = GetString(root, "displayName")?.Trim() ?? string.Empty;
                if (id.Length == 0 || displayName.Length == 0)
                {
                    _diagnostics.Add($"品牌清单缺少 id 或 displayName，已跳过：{file}");
                    continue;
                }

                if (_brands.Any(b => string.Equals(b.Id, id, StringComparison.OrdinalIgnoreCase)))
                {
                    _diagnostics.Add($"品牌 id 重复，已跳过：{id}（{file}）");
                    continue;
                }

                var aliases = ReadAliases(root, id);
                var provider = new BrandProvider(
                    id,
                    displayName,
                    aliases,
                    GetBool(root, "discover", true),
                    GetString(root, "defaultFirmwareMin") ?? string.Empty,
                    GetString(root, "vendorLib"));
                _brands.Add(provider);
            }
            catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException)
            {
                _diagnostics.Add($"品牌清单无法读取，已跳过：{file}（{ex.Message}）");
            }
        }
    }

    private static IReadOnlyList<string> ReadAliases(JsonObject root, string id)
    {
        var aliases = new List<string> { id };
        if (root["aliases"] is JsonArray array)
        {
            foreach (var item in array)
            {
                if (item is JsonValue value && value.TryGetValue<string>(out var alias)
                    && !string.IsNullOrWhiteSpace(alias)
                    && !aliases.Contains(alias.Trim(), StringComparer.OrdinalIgnoreCase))
                {
                    aliases.Add(alias.Trim());
                }
            }
        }

        return aliases;
    }

    private static string? GetString(JsonObject root, string name)
    {
        if (root[name] is not JsonValue value)
        {
            return null;
        }

        return value.TryGetValue<string>(out var text) ? text : null;
    }

    private static bool GetBool(JsonObject root, string name, bool fallback)
    {
        if (root[name] is not JsonValue value)
        {
            return fallback;
        }

        return value.TryGetValue<bool>(out var flag) ? flag : fallback;
    }

    private static IBrandProvider BuiltinH3C() => new BrandProvider(
        BuiltinH3CId,
        "H3C（HDM）",
        new[] { "H3C", "HDM" },
        supportsDiscover: true,
        defaultFirmwareMin: "3.31",
        vendorLibRelativePath: "vendor/H3C-Redfish-Lib.ps1");

    private sealed class BrandProvider : IBrandProvider
    {
        public BrandProvider(
            string id,
            string displayName,
            IReadOnlyList<string> aliases,
            bool supportsDiscover,
            string defaultFirmwareMin,
            string? vendorLibRelativePath)
        {
            Id = id;
            DisplayName = displayName;
            Aliases = aliases;
            SupportsDiscover = supportsDiscover;
            DefaultFirmwareMin = defaultFirmwareMin;
            VendorLibRelativePath = string.IsNullOrWhiteSpace(vendorLibRelativePath)
                ? null
                : vendorLibRelativePath;
        }

        public string Id { get; }

        public string DisplayName { get; }

        public IReadOnlyList<string> Aliases { get; }

        public bool SupportsDiscover { get; }

        public string DefaultFirmwareMin { get; }

        public string CredentialRefMode => "hostIp";

        public string? VendorLibRelativePath { get; }

        public BrandValidationResult ValidateHost(HostEntry host)
        {
            ArgumentNullException.ThrowIfNull(host);
            return BrandValidationResult.Valid;
        }
    }
}

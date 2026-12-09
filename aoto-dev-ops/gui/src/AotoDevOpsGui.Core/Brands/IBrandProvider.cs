using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Brands;

/// <summary>品牌适配接口；当前只实现 H3C，后续新增品牌只需提供清单。</summary>
public interface IBrandProvider
{
    string Id { get; }

    string DisplayName { get; }

    IReadOnlyList<string> Aliases { get; }

    bool SupportsDiscover { get; }

    string DefaultFirmwareMin { get; }

    /// <summary>主机凭据引用方式；当前固定 <c>hostIp</c>。</summary>
    string CredentialRefMode { get; }

    string? VendorLibRelativePath { get; }

    BrandValidationResult ValidateHost(HostEntry host);
}

/// <summary>品牌校验结果；未知品牌作为警告但不阻断保存。</summary>
public sealed class BrandValidationResult
{
    public static readonly BrandValidationResult Valid = new(true, Array.Empty<string>());

    public BrandValidationResult(bool isValid, IReadOnlyList<string> messages)
    {
        IsValid = isValid;
        Messages = messages;
    }

    public bool IsValid { get; }

    public IReadOnlyList<string> Messages { get; }

    public static BrandValidationResult Invalid(params string[] messages) => new(false, messages);
}

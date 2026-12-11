using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;

namespace ServerTools.Gui.Core;

/// <summary>
/// 与 CLI 完全一致的 DPAPI 封装：UTF-8、<see cref="DataProtectionScope.CurrentUser"/>、熵为 <c>null</c>，
/// 密文以 <c>dpapi:</c> + Base64 存储。与 <see cref="SecretProtector"/> 语义不同，二者并存、不做合并。
/// </summary>
public static class DpapiProtector
{
    public const string Prefix = "dpapi:";

    [SupportedOSPlatform("windows")]
    public static string Protect(string plain)
    {
        ArgumentNullException.ThrowIfNull(plain);

        var cipher = ProtectedData.Protect(
            Encoding.UTF8.GetBytes(plain),
            optionalEntropy: null,
            DataProtectionScope.CurrentUser);

        return Prefix + Convert.ToBase64String(cipher);
    }

    /// <summary>解密 <c>dpapi:</c> 值；无前缀时按明文原样返回（与 CLI 行为一致）。</summary>
    [SupportedOSPlatform("windows")]
    public static string Unprotect(string dpapi)
    {
        if (string.IsNullOrEmpty(dpapi))
        {
            return string.Empty;
        }

        if (!dpapi.StartsWith(Prefix, StringComparison.Ordinal))
        {
            return dpapi;
        }

        try
        {
            var cipher = Convert.FromBase64String(dpapi.Substring(Prefix.Length));
            var plain = ProtectedData.Unprotect(cipher, optionalEntropy: null, DataProtectionScope.CurrentUser);
            return Encoding.UTF8.GetString(plain);
        }
        catch (Exception ex) when (ex is FormatException or CryptographicException)
        {
            // 不回显任何密文内容，避免敏感信息进入异常消息。
            throw new InvalidDataException("dpapi 密文无法解密。", ex);
        }
    }
}

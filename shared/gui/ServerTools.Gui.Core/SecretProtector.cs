using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;

namespace ServerTools.Gui.Core;

/// <summary>
/// 本机密码加密（Windows DPAPI，<see cref="DataProtectionScope.CurrentUser"/>）：
/// <see cref="Protect"/> 返回 Base64 密文，<see cref="Unprotect"/> 还原；空输入 → 空输出；
/// 非法/异机密文解密失败返回空字符串（防御式，不抛出导致崩溃）。
/// 公开 API 保持跨平台可调用，内部用 <see cref="OperatingSystem.IsWindows"/> 平台守卫后再调用
/// 标注为 Windows-only 的 DPAPI 成员。
/// 附加熵由 <c>entropyTag</c> 派生，默认 <see cref="DefaultEntropy"/>（历史值），
/// 保证已落盘的密文（如 config-state.json）仍可解密；不同用途应传不同 tag 相互隔离。
/// </summary>
public static class SecretProtector
{
    /// <summary>默认附加熵（历史值，勿修改，否则既有密文无法解密）。</summary>
    public const string DefaultEntropy = "H3CConfigGui.v1";

    /// <summary>加密明文 → Base64 密文；空输入返回空字符串（非 Windows 平台抛 <see cref="PlatformNotSupportedException"/>）。</summary>
    /// <param name="plaintext">明文口令。</param>
    /// <param name="entropyTag">附加熵标识，默认 <see cref="DefaultEntropy"/>。</param>
    public static string Protect(string plaintext, string entropyTag = DefaultEntropy)
    {
        if (string.IsNullOrEmpty(plaintext)) { return ""; }
        if (!OperatingSystem.IsWindows())
        {
            throw new PlatformNotSupportedException("Windows DPAPI 仅在 Windows 上可用。");
        }
        return ProtectOnWindows(plaintext, DeriveEntropy(entropyTag));
    }

    /// <summary>解密 Base64 密文 → 明文；空或非法/异机密文返回空字符串（非 Windows 平台返回空字符串）。</summary>
    /// <param name="cipherText">Base64 密文。</param>
    /// <param name="entropyTag">附加熵标识，默认 <see cref="DefaultEntropy"/>。</param>
    public static string Unprotect(string cipherText, string entropyTag = DefaultEntropy)
    {
        if (string.IsNullOrEmpty(cipherText)) { return ""; }
        if (!OperatingSystem.IsWindows()) { return ""; }
        try
        {
            return UnprotectOnWindows(cipherText, DeriveEntropy(entropyTag));
        }
        catch (Exception)
        {
            // 非法 Base64 / 异机 / 损坏密文 → 空字符串，保证应用不崩溃
            return "";
        }
    }

    /// <summary>附加熵标识 → 熵字节（UTF-8）。</summary>
    private static byte[] DeriveEntropy(string entropyTag) => Encoding.UTF8.GetBytes(entropyTag);

    [SupportedOSPlatform("windows")]
    private static string ProtectOnWindows(string plaintext, byte[] entropy)
        => Convert.ToBase64String(ProtectedData.Protect(
            Encoding.UTF8.GetBytes(plaintext), entropy, DataProtectionScope.CurrentUser));

    [SupportedOSPlatform("windows")]
    private static string UnprotectOnWindows(string cipherText, byte[] entropy)
    {
        var bytes = ProtectedData.Unprotect(
            Convert.FromBase64String(cipherText), entropy, DataProtectionScope.CurrentUser);
        return Encoding.UTF8.GetString(bytes);
    }
}

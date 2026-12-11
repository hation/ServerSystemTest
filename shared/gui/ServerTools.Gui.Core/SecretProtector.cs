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
/// </summary>
public static class SecretProtector
{
    /// <summary>附加熵，降低同用户下其他程序直接解密的可能。</summary>
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("H3CConfigGui.v1");

    /// <summary>加密明文 → Base64 密文；空输入返回空字符串（非 Windows 平台抛 <see cref="PlatformNotSupportedException"/>）。</summary>
    public static string Protect(string plaintext)
    {
        if (string.IsNullOrEmpty(plaintext)) { return ""; }
        if (!OperatingSystem.IsWindows())
        {
            throw new PlatformNotSupportedException("Windows DPAPI 仅在 Windows 上可用。");
        }
        return ProtectOnWindows(plaintext);
    }

    /// <summary>解密 Base64 密文 → 明文；空或非法/异机密文返回空字符串（非 Windows 平台返回空字符串）。</summary>
    public static string Unprotect(string cipherText)
    {
        if (string.IsNullOrEmpty(cipherText)) { return ""; }
        if (!OperatingSystem.IsWindows()) { return ""; }
        try
        {
            return UnprotectOnWindows(cipherText);
        }
        catch (Exception)
        {
            // 非法 Base64 / 异机 / 损坏密文 → 空字符串，保证应用不崩溃
            return "";
        }
    }

    [SupportedOSPlatform("windows")]
    private static string ProtectOnWindows(string plaintext)
        => Convert.ToBase64String(ProtectedData.Protect(
            Encoding.UTF8.GetBytes(plaintext), Entropy, DataProtectionScope.CurrentUser));

    [SupportedOSPlatform("windows")]
    private static string UnprotectOnWindows(string cipherText)
    {
        var bytes = ProtectedData.Unprotect(
            Convert.FromBase64String(cipherText), Entropy, DataProtectionScope.CurrentUser);
        return Encoding.UTF8.GetString(bytes);
    }
}

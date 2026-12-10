using System.Text;
using AotoDevOpsGui.Core.Runtime;
using AotoDevOpsGui.Core.Security;

namespace AotoDevOpsGui.Tests.Security;

public sealed class DpapiCompatibilityTests : IDisposable
{
    private const string HostSecret = "p@ss-GUI-6a1c";
    private const string SysSecret = "sys-GUI-3b9d";
    private const string ReverseSecret = "reverse-PS-8e2f";

    private readonly string _tempDir;
    private readonly string _cliRoot;

    public DpapiCompatibilityTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), "AotoDevOpsGuiDpapiTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tempDir);
        _cliRoot = CliTestEnvironment.FindCliRoot()!;
    }

    public void Dispose()
    {
        try { Directory.Delete(_tempDir, recursive: true); } catch { /* 测试清理失败不掩盖断言结果 */ }
    }

    [CliFact]
    public async Task CliCanDecryptGuiEncryptedHostCredential()
    {
        var path = WriteGuiCredentialFile();

        var script = $"""
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            . {Quote(Path.Combine(_cliRoot, "scripts", "Bat-Common.ps1"))}
            . {Quote(Path.Combine(_cliRoot, "scripts", "Bat-Plan.ps1"))}
            $c = Read-BatCredentials -Path {Quote(path)}
            $c['10.0.0.1'].pass
            """;

        var result = await RunPowerShellAsync(script);

        Assert.Equal(0, result.ExitCode);
        Assert.Contains(HostSecret, result.StdOut, StringComparison.Ordinal);
    }

    [CliFact]
    public async Task CliCanDecryptGuiEncryptedSystemCredential()
    {
        var path = WriteGuiCredentialFile();

        var script = $"""
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            Add-Type -AssemblyName System.Security
            . {Quote(Path.Combine(_cliRoot, "scripts", "Bat-Deploy-Lib.ps1"))}
            $s = Read-BatSystemSecrets -Path {Quote(path)}
            $s.sysPassword
            """;

        var result = await RunPowerShellAsync(script);

        Assert.Equal(0, result.ExitCode);
        Assert.Contains(SysSecret, result.StdOut, StringComparison.Ordinal);
    }

    [CliFact]
    public async Task GuiCanDecryptPowerShellEncryptedSecret()
    {
        var script = $"""
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            Add-Type -AssemblyName System.Security
            $bytes = [Text.Encoding]::UTF8.GetBytes({Quote(ReverseSecret)})
            $enc = [Security.Cryptography.ProtectedData]::Protect(
                $bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
            Write-Output ('dpapi:' + [Convert]::ToBase64String($enc))
            """;

        var result = await RunPowerShellAsync(script);

        Assert.Equal(0, result.ExitCode);
        var encrypted = result.StdOut.Trim();
        Assert.StartsWith("dpapi:", encrypted, StringComparison.Ordinal);
        Assert.Equal(ReverseSecret, DpapiProtector.Unprotect(encrypted));
    }

    private string WriteGuiCredentialFile()
    {
        var path = Path.Combine(_tempDir, "credentials.json");
        var document = new CredentialsDocument
        {
            Share = new CredentialEntry { User = "smb-user", Pass = "share-secret" },
            System = new SystemCredential
            {
                SysUser = "Administrator",
                SysPassword = SysSecret,
                RootPassword = "root-secret",
                SshPublicKey = "ssh-ed25519 AAAA",
            },
        };
        document.Hosts["10.0.0.1"] = new CredentialEntry { User = "admin", Pass = HostSecret };
        new CredentialsFileService().Save(path, document);
        return path;
    }

    private async Task<ProcessResult> RunPowerShellAsync(string script)
    {
        // 脚本内容全部为 ASCII（值均为 ASCII 哨兵），无 BOM 也不会被 PowerShell 5.1 误读。
        var scriptPath = Path.Combine(_tempDir, $"cli-{Guid.NewGuid():N}.ps1");
        File.WriteAllText(scriptPath, script, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));

        return await ProcessRunner.RunAsync(
            CliTestEnvironment.PowerShellPath,
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", scriptPath },
            new ProcessRunnerOptions { Timeout = TimeSpan.FromSeconds(60) },
            CancellationToken.None);
    }

    private static string Quote(string value) => "'" + value.Replace("'", "''") + "'";
}

/// <summary>CLI 兼容测试的环境探测：失败时跳过而非报错（例如仅拷贝测试产物时）。</summary>
internal static class CliTestEnvironment
{
    public static string? FindCliRoot()
    {
        foreach (var start in new[] { AppContext.BaseDirectory, Directory.GetCurrentDirectory() })
        {
            var directory = new DirectoryInfo(start);
            while (directory is not null)
            {
                var candidate = Path.Combine(directory.FullName, "aoto-dev-ops");
                if (File.Exists(Path.Combine(candidate, "scripts", "Bat-Plan.ps1")))
                {
                    return candidate;
                }

                directory = directory.Parent;
            }
        }

        return null;
    }

    /// <summary>优先使用系统内置的 Windows PowerShell，避免依赖 PATH 顺序。</summary>
    public static string PowerShellPath { get; } = ResolvePowerShell();

    private static string ResolvePowerShell()
    {
        var systemRoot = Environment.GetEnvironmentVariable("SystemRoot");
        if (!string.IsNullOrEmpty(systemRoot))
        {
            var bundled = Path.Combine(systemRoot, "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
            if (File.Exists(bundled))
            {
                return bundled;
            }
        }

        return "powershell.exe";
    }
}

/// <summary>DPAPI 仅 Windows 可用；CLI 根目录缺失时显式跳过，而非静默通过。</summary>
internal sealed class CliFactAttribute : FactAttribute
{
    public CliFactAttribute()
    {
        if (!OperatingSystem.IsWindows())
        {
            Skip = "DPAPI（ProtectedData CurrentUser）仅在 Windows 上可用。";
            return;
        }

        if (CliTestEnvironment.FindCliRoot() is null)
        {
            Skip = "未找到 aoto-dev-ops 目录，跳过 CLI 解密兼容性测试。";
        }
    }
}

/// <summary>DPAPI 仅 Windows 可用：非 Windows 平台显式跳过，而非静默通过。</summary>
internal sealed class WindowsFactAttribute : FactAttribute
{
    public WindowsFactAttribute()
    {
        if (!OperatingSystem.IsWindows())
        {
            Skip = "DPAPI（ProtectedData CurrentUser）仅在 Windows 上可用。";
        }
    }
}

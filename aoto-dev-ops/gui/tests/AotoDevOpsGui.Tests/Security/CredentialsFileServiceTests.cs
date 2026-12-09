using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Security;

namespace AotoDevOpsGui.Tests.Security;

public sealed class CredentialsFileServiceTests : IDisposable
{
    private const string Secret = "SENTINEL-PASS-4f2a";
    private const string SystemSecret = "SENTINEL-SYS-9c1b";
    private const string RootSecret = "SENTINEL-ROOT-7d3e";
    private const string ShareSecret = "SENTINEL-SHARE-2b8f";

    private readonly string _tempDir;

    public CredentialsFileServiceTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), "AotoDevOpsGuiCredTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tempDir);
    }

    public void Dispose()
    {
        try { Directory.Delete(_tempDir, recursive: true); } catch { /* 测试清理失败不掩盖断言结果 */ }
    }

    private string FilePath([System.Runtime.CompilerServices.CallerMemberName] string name = "")
        => Path.Combine(_tempDir, name + ".json");

    [WindowsFact]
    public void SaveEncryptsPlaintextPasswordsWithDpapiPrefix()
    {
        var path = FilePath();
        var service = new CredentialsFileService();

        service.Save(path, BuildDocument());

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        var hostPass = root["10.0.0.1"]!["pass"]!.GetValue<string>();
        var sharePass = root["share"]!["pass"]!.GetValue<string>();
        var sysPass = root["system"]!["sysPassword"]!.GetValue<string>();
        var rootPass = root["system"]!["rootPassword"]!.GetValue<string>();

        Assert.StartsWith("dpapi:", hostPass, StringComparison.Ordinal);
        Assert.StartsWith("dpapi:", sharePass, StringComparison.Ordinal);
        Assert.StartsWith("dpapi:", sysPass, StringComparison.Ordinal);
        Assert.StartsWith("dpapi:", rootPass, StringComparison.Ordinal);
        Assert.Equal(Secret, DpapiProtector.Unprotect(hostPass));
        Assert.Equal(ShareSecret, DpapiProtector.Unprotect(sharePass));
        Assert.Equal(SystemSecret, DpapiProtector.Unprotect(sysPass));
        Assert.Equal(RootSecret, DpapiProtector.Unprotect(rootPass));
        Assert.Equal("Administrator", root["system"]!["sysUser"]!.GetValue<string>());
        Assert.Equal("ssh-ed25519 AAAA-test", root["system"]!["sshPublicKey"]!.GetValue<string>());
    }

    [WindowsFact]
    public void SaveNeverWritesPlaintextToFile()
    {
        var path = FilePath();
        var service = new CredentialsFileService();

        service.Save(path, BuildDocument());

        var text = File.ReadAllText(path);
        Assert.DoesNotContain(Secret, text, StringComparison.Ordinal);
        Assert.DoesNotContain(SystemSecret, text, StringComparison.Ordinal);
        Assert.DoesNotContain(RootSecret, text, StringComparison.Ordinal);
        Assert.DoesNotContain(ShareSecret, text, StringComparison.Ordinal);
    }

    [WindowsFact]
    public void LoadReportsUserAndHasPassWithoutExposingSecrets()
    {
        var path = FilePath();
        var service = new CredentialsFileService();
        service.Save(path, BuildDocument());

        var document = service.Load(path);

        Assert.Equal("admin", document.Hosts["10.0.0.1"].User);
        Assert.Empty(document.Hosts["10.0.0.1"].Pass);
        Assert.True(document.Hosts["10.0.0.1"].HasPass);
        Assert.Equal("smb-user", document.Share!.User);
        Assert.Empty(document.Share.Pass);
        Assert.True(document.Share.HasPass);
        Assert.Equal("Administrator", document.System!.SysUser);
        Assert.Empty(document.System.SysPassword);
        Assert.True(document.System.HasSysPassword);
        Assert.True(document.System.HasRootPassword);
        Assert.Equal("ssh-ed25519 AAAA-test", document.System.SshPublicKey);
    }

    [WindowsFact]
    public void SavePreservesStoredPasswordWhenEntryPassIsEmpty()
    {
        var path = FilePath();
        var service = new CredentialsFileService();
        service.Save(path, BuildDocument());

        var loaded = service.Load(path);
        loaded.Hosts["10.0.0.1"].User = "admin2";
        service.Save(path, loaded);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal("admin2", root["10.0.0.1"]!["user"]!.GetValue<string>());
        Assert.Equal(Secret, DpapiProtector.Unprotect(root["10.0.0.1"]!["pass"]!.GetValue<string>()));
        Assert.Equal(SystemSecret, DpapiProtector.Unprotect(root["system"]!["sysPassword"]!.GetValue<string>()));
    }

    [WindowsFact]
    public void SaveCreatesTimestampedBackupBeforeOverwrite()
    {
        var path = FilePath();
        File.WriteAllText(path, """{ "10.0.0.9": { "user": "old", "pass": "" }, "future": "keep" }""");
        var service = new CredentialsFileService();

        service.Save(path, BuildDocument());

        var backups = Directory.GetFiles(_tempDir, "*.bak-*");
        Assert.Single(backups);
        Assert.Contains("10.0.0.9", File.ReadAllText(backups[0]));
    }

    [WindowsFact]
    public void SavePreservesUnknownKeys()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "note": "keep-root",
              "10.0.0.1": { "user": "admin", "pass": "", "future": 42 },
              "share": { "user": "smb-user", "pass": "", "extra": "keep-share" }
            }
            """);
        var service = new CredentialsFileService();

        service.Save(path, BuildDocument());

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal("keep-root", root["note"]!.GetValue<string>());
        Assert.Equal(42, root["10.0.0.1"]!["future"]!.GetValue<int>());
        Assert.Equal("keep-share", root["share"]!["extra"]!.GetValue<string>());
    }

    [WindowsFact]
    public void SaveLeavesNoTemporaryFiles()
    {
        var path = FilePath();
        var service = new CredentialsFileService();

        service.Save(path, BuildDocument());
        service.Save(path, BuildDocument());

        Assert.Empty(Directory.GetFiles(_tempDir, "*.tmp-*"));
    }

    [Fact]
    public void LoadThrowsForInvalidJson()
    {
        var path = FilePath();
        File.WriteAllText(path, "{ not-json ");

        Assert.Throws<InvalidDataException>(() => new CredentialsFileService().Load(path));
    }

    [Fact]
    public void LoadThrowsWhenFileMissing()
    {
        Assert.Throws<FileNotFoundException>(() => new CredentialsFileService().Load(FilePath()));
    }

    [WindowsFact]
    public void DpapiProtectorRoundTripsAndRejectsBadCiphertext()
    {
        var encrypted = DpapiProtector.Protect(Secret);

        Assert.StartsWith("dpapi:", encrypted, StringComparison.Ordinal);
        Assert.Equal(Secret, DpapiProtector.Unprotect(encrypted));
        Assert.Equal("plain", DpapiProtector.Unprotect("plain"));
        Assert.Throws<InvalidDataException>(() => DpapiProtector.Unprotect("dpapi:not-base64"));
    }

    [Fact]
    public void ValidateForPrepareRequiresShareCredentials()
    {
        var document = BuildLoadedDocument(includeShare: false);

        var errors = new CredentialsFileService().ValidateForPrepare(document, "windows");

        Assert.Contains(errors, e => e.Contains("share", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void ValidateForPrepareWindowsRequiresSysPassword()
    {
        var document = BuildLoadedDocument();
        document.System!.HasSysPassword = false;

        var errors = new CredentialsFileService().ValidateForPrepare(document, "windows");

        Assert.Contains(errors, e => e.Contains("sysPassword", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateForPrepareKylinRequiresRootPassword()
    {
        var document = BuildLoadedDocument();
        document.System!.HasRootPassword = false;

        var errors = new CredentialsFileService().ValidateForPrepare(document, "kylin");

        Assert.Contains(errors, e => e.Contains("rootPassword", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateForPrepareKylinPassesWhenAllPresent()
    {
        var document = BuildLoadedDocument();

        var errors = new CredentialsFileService().ValidateForPrepare(document, "kylin");

        Assert.Empty(errors);
    }

    [Fact]
    public void ValidateForInstallListsHostsMissingCredential()
    {
        var credentialsPath = FilePath("install-credentials");
        File.WriteAllText(
            credentialsPath,
            """
            {
              "share": { "user": "smb-user", "pass": "dpapi:AAAA" },
              "system": { "sysUser": "Administrator", "sysPassword": "dpapi:BBBB" }
            }
            """);
        var plan = new PlanFile
        {
            Os = "windows",
            CredentialsFile = credentialsPath,
            Hosts = new[]
            {
                new PlanHost { Ip = "10.0.0.1", BmcCredRef = "10.0.0.1", Allowed = true },
                new PlanHost { Ip = "10.0.0.2", BmcCredRef = "10.0.0.2", Allowed = true },
            },
        };

        var errors = new CredentialsFileService().ValidateForInstall(plan);

        Assert.Contains(errors, e => e.Contains("10.0.0.1", StringComparison.Ordinal) && e.Contains("10.0.0.2", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateForInstallPassesWhenAllCredentialsPresent()
    {
        var credentialsPath = FilePath("install-ok");
        File.WriteAllText(
            credentialsPath,
            """
            {
              "share": { "user": "smb-user", "pass": "dpapi:AAAA" },
              "system": { "sysUser": "Administrator", "sysPassword": "dpapi:BBBB" },
              "10.0.0.1": { "user": "admin", "pass": "dpapi:CCCC" }
            }
            """);
        var plan = new PlanFile
        {
            Os = "windows",
            CredentialsFile = credentialsPath,
            Hosts = new[] { new PlanHost { Ip = "10.0.0.1", BmcCredRef = "10.0.0.1", Allowed = true } },
        };

        var errors = new CredentialsFileService().ValidateForInstall(plan);

        Assert.Empty(errors);
    }

    [Fact]
    public void ValidateForInstallReportsMissingCredentialsFile()
    {
        var plan = new PlanFile { Os = "windows", CredentialsFile = FilePath("does-not-exist") };

        var errors = new CredentialsFileService().ValidateForInstall(plan);

        Assert.Contains(errors, e => e.Contains("凭据文件", StringComparison.Ordinal));
    }

    private static CredentialsDocument BuildDocument()
    {
        var document = new CredentialsDocument
        {
            Share = new CredentialEntry { User = "smb-user", Pass = ShareSecret },
            System = new SystemCredential
            {
                SysUser = "Administrator",
                SysPassword = SystemSecret,
                RootPassword = RootSecret,
                SshPublicKey = "ssh-ed25519 AAAA-test",
            },
        };
        document.Hosts["10.0.0.1"] = new CredentialEntry { User = "admin", Pass = Secret };
        return document;
    }

    private static CredentialsDocument BuildLoadedDocument(bool includeShare = true)
    {
        var document = new CredentialsDocument
        {
            System = new SystemCredential
            {
                SysUser = "Administrator",
                HasSysPassword = true,
                HasRootPassword = true,
                SshPublicKey = "ssh-ed25519 AAAA",
            },
        };
        if (includeShare)
        {
            document.Share = new CredentialEntry { User = "smb-user", HasPass = true };
        }

        return document;
    }
}

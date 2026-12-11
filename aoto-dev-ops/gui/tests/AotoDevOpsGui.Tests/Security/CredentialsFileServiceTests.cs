using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Security;
using ServerTools.Gui.Core;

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
    public void ValidateForInstallResolvesBmcCredRefAndReportsHostIps()
    {
        var credentialsPath = FilePath("install-credref");
        File.WriteAllText(
            credentialsPath,
            """
            {
              "share": { "user": "smb-user", "pass": "dpapi:AAAA" },
              "system": { "sysUser": "Administrator", "sysPassword": "dpapi:BBBB" },
              "bmc-01": { "user": "admin", "pass": "dpapi:CCCC" }
            }
            """);
        var plan = new PlanFile
        {
            Os = "windows",
            CredentialsFile = credentialsPath,
            Hosts = new[]
            {
                new PlanHost { Ip = "10.0.0.1", BmcCredRef = "bmc-01", Allowed = true },
                new PlanHost { Ip = "10.0.0.2", BmcCredRef = "bmc-02", Allowed = true },
            },
        };

        var errors = new CredentialsFileService().ValidateForInstall(plan);

        Assert.Contains(errors, e => e.Contains("10.0.0.2", StringComparison.Ordinal));
        Assert.DoesNotContain(errors, e => e.Contains("10.0.0.1", StringComparison.Ordinal));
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

    [WindowsFact]
    public void LoadIgnoresNonCredentialRootKeysAndSaveKeepsThem()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "note": "keep-root",
              "meta": { "owner": "ops" },
              "10.0.0.1": { "user": "u", "pass": "plain-pass" }
            }
            """);
        var service = new CredentialsFileService();

        var document = service.Load(path);

        Assert.Equal(new[] { "10.0.0.1" }, document.Hosts.Keys.ToArray());
        Assert.Equal("u", document.Hosts["10.0.0.1"].User);
        Assert.True(document.Hosts["10.0.0.1"].HasPass);

        service.Save(path, document);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal("keep-root", root["note"]!.GetValue<string>());
        Assert.Equal("ops", root["meta"]!["owner"]!.GetValue<string>());
        Assert.Equal("u", root["10.0.0.1"]!["user"]!.GetValue<string>());
        // 既有明文口令保存时原样保留，不被自动加密。
        Assert.Equal("plain-pass", root["10.0.0.1"]!["pass"]!.GetValue<string>());
        Assert.False(document.Hosts["10.0.0.1"].PassIsEncrypted);
    }

    [WindowsFact]
    public void LoadAndSaveReadCredentialKeysCaseInsensitively()
    {
        var path = FilePath();
        File.WriteAllText(path, """{ "10.0.0.5": { "User": "admin", "Pass": "dpapi:AAAA" }, "SYSTEM": { "SysUser": "root", "SysPassword": "dpapi:BBBB" } }""");
        var service = new CredentialsFileService();

        var document = service.Load(path);

        Assert.Equal("admin", document.Hosts["10.0.0.5"].User);
        Assert.True(document.Hosts["10.0.0.5"].HasPass);
        Assert.Equal("root", document.System!.SysUser);
        Assert.True(document.System.HasSysPassword);

        service.Save(path, document);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Single(root["10.0.0.5"]!.AsObject(), p => string.Equals(p.Key, "user", StringComparison.OrdinalIgnoreCase));
        Assert.Equal("admin", root["10.0.0.5"]!["User"]!.GetValue<string>());
        Assert.Equal("root", root["SYSTEM"]!["SysUser"]!.GetValue<string>());
    }

    [WindowsFact]
    public void LoadReportsWhetherStoredPasswordsAreEncrypted()
    {
        var path = FilePath();
        var service = new CredentialsFileService();
        service.Save(path, BuildDocument());

        var encrypted = service.Load(path);
        Assert.True(encrypted.Hosts["10.0.0.1"].PassIsEncrypted);
        Assert.True(encrypted.Share!.PassIsEncrypted);
        Assert.True(encrypted.System!.SysPasswordIsEncrypted);
        Assert.True(encrypted.System.RootPasswordIsEncrypted);

        var plainPath = FilePath("plain");
        File.WriteAllText(
            plainPath,
            """
            {
              "10.0.0.1": { "user": "u", "pass": "plain-pass" },
              "share": { "user": "s", "pass": "plain-pass" },
              "system": { "sysUser": "root", "sysPassword": "plain-pass" }
            }
            """);

        var plain = service.Load(plainPath);
        Assert.False(plain.Hosts["10.0.0.1"].PassIsEncrypted);
        Assert.False(plain.Share!.PassIsEncrypted);
        Assert.False(plain.System!.SysPasswordIsEncrypted);

        // 保存不会自动加密既有明文，需显式调用 EncryptAllPlaintext。
        service.Save(plainPath, plain);
        Assert.False(plain.Hosts["10.0.0.1"].PassIsEncrypted);
        Assert.False(plain.Share.PassIsEncrypted);
        Assert.False(plain.System.SysPasswordIsEncrypted);
        var savedRoot = JsonNode.Parse(File.ReadAllText(plainPath))!.AsObject();
        Assert.Equal("plain-pass", savedRoot["10.0.0.1"]!["pass"]!.GetValue<string>());

        service.EncryptAllPlaintext(plain);
        Assert.True(plain.Hosts["10.0.0.1"].PassIsEncrypted);
        Assert.True(plain.Share.PassIsEncrypted);
        Assert.True(plain.System.SysPasswordIsEncrypted);
    }

    [WindowsFact]
    public void SavePreservesExistingPlaintextPasswordWithoutEncrypting()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "10.0.0.1": { "user": "u", "pass": "plain-pass" },
              "share": { "user": "s", "pass": "plain-share" },
              "system": { "sysUser": "root", "sysPassword": "plain-sys", "rootPassword": "plain-root" }
            }
            """);
        var service = new CredentialsFileService();

        var document = service.Load(path);
        service.Save(path, document);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal("plain-pass", root["10.0.0.1"]!["pass"]!.GetValue<string>());
        Assert.Equal("plain-share", root["share"]!["pass"]!.GetValue<string>());
        Assert.Equal("plain-sys", root["system"]!["sysPassword"]!.GetValue<string>());
        Assert.Equal("plain-root", root["system"]!["rootPassword"]!.GetValue<string>());
        Assert.False(document.Hosts["10.0.0.1"].PassIsEncrypted);
        Assert.False(document.Share!.PassIsEncrypted);
        Assert.False(document.System!.SysPasswordIsEncrypted);
        Assert.False(document.System.RootPasswordIsEncrypted);
    }

    [WindowsFact]
    public void EncryptAllPlaintextEncryptsStoredPlaintextOnExplicitCall()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "10.0.0.1": { "user": "u", "pass": "plain-pass" },
              "share": { "user": "s", "pass": "plain-share" },
              "system": { "sysUser": "root", "sysPassword": "plain-sys", "rootPassword": "plain-root" }
            }
            """);
        var service = new CredentialsFileService();
        var document = service.Load(path);

        service.EncryptAllPlaintext(document);
        service.Save(path, document);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal("plain-pass", DpapiProtector.Unprotect(root["10.0.0.1"]!["pass"]!.GetValue<string>()));
        Assert.Equal("plain-share", DpapiProtector.Unprotect(root["share"]!["pass"]!.GetValue<string>()));
        Assert.Equal("plain-sys", DpapiProtector.Unprotect(root["system"]!["sysPassword"]!.GetValue<string>()));
        Assert.Equal("plain-root", DpapiProtector.Unprotect(root["system"]!["rootPassword"]!.GetValue<string>()));
        Assert.True(document.Hosts["10.0.0.1"].PassIsEncrypted);
        Assert.True(document.Share!.PassIsEncrypted);
        Assert.True(document.System!.SysPasswordIsEncrypted);
        Assert.True(document.System.RootPasswordIsEncrypted);
    }

    [WindowsFact]
    public void SavePreservesNonStringCredentialValues()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "10.0.0.1": { "user": 42, "pass": 123, "note": "keep" },
              "10.0.0.2": { "user": "u", "pass": null },
              "system": { "sysUser": "root", "sysPassword": 7 }
            }
            """);
        var service = new CredentialsFileService();

        var document = service.Load(path);
        service.Save(path, document);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal(42, root["10.0.0.1"]!["user"]!.GetValue<int>());
        Assert.Equal(123, root["10.0.0.1"]!["pass"]!.GetValue<int>());
        Assert.Equal("keep", root["10.0.0.1"]!["note"]!.GetValue<string>());
        Assert.True(root["10.0.0.2"]!.AsObject().ContainsKey("pass"));
        Assert.Null(root["10.0.0.2"]!["pass"]);
        Assert.Equal("u", root["10.0.0.2"]!["user"]!.GetValue<string>());
        Assert.Equal(7, root["system"]!["sysPassword"]!.GetValue<int>());
    }

    [Fact]
    public void LoadTreatsEmptyNullOrNonStringPasswordsAsNotSet()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "10.0.0.1": { "user": "u", "pass": "" },
              "10.0.0.2": { "user": "u", "pass": null },
              "10.0.0.3": { "user": "u", "pass": 123 },
              "share": { "user": "s", "pass": "" },
              "system": { "sysUser": "root", "sysPassword": null, "rootPassword": 7 }
            }
            """);
        var service = new CredentialsFileService();

        var document = service.Load(path);

        Assert.False(document.Hosts["10.0.0.1"].HasPass);
        Assert.False(document.Hosts["10.0.0.2"].HasPass);
        Assert.False(document.Hosts["10.0.0.3"].HasPass);
        Assert.False(document.Share!.HasPass);
        Assert.False(document.System!.HasSysPassword);
        Assert.False(document.System.HasRootPassword);

        var errors = service.ValidateForPrepare(document, "kylin");
        Assert.Contains(errors, e => e.Contains("share", StringComparison.OrdinalIgnoreCase));
        Assert.Contains(errors, e => e.Contains("sysPassword", StringComparison.Ordinal));
        Assert.Contains(errors, e => e.Contains("rootPassword", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateForInstallTreatsEmptyPasswordAsMissing()
    {
        var credentialsPath = FilePath("install-empty-pass");
        File.WriteAllText(
            credentialsPath,
            """
            {
              "share": { "user": "smb-user", "pass": "dpapi:AAAA" },
              "system": { "sysUser": "Administrator", "sysPassword": "dpapi:BBBB" },
              "10.0.0.1": { "user": "admin", "pass": "" }
            }
            """);
        var plan = new PlanFile
        {
            Os = "windows",
            CredentialsFile = credentialsPath,
            Hosts = new[] { new PlanHost { Ip = "10.0.0.1", BmcCredRef = "10.0.0.1", Allowed = true } },
        };

        var errors = new CredentialsFileService().ValidateForInstall(plan);

        Assert.Contains(errors, e => e.Contains("10.0.0.1", StringComparison.Ordinal));
    }

    [WindowsFact]
    public void SaveKeepsMissingPasswordKeysMissing()
    {
        var path = FilePath();
        File.WriteAllText(
            path,
            """
            {
              "10.0.0.1": { "user": "u" },
              "share": { "user": "s" },
              "system": { "sysUser": "root" }
            }
            """);
        var service = new CredentialsFileService();

        var document = service.Load(path);
        Assert.False(document.Hosts["10.0.0.1"].HasPass);
        Assert.False(document.Share!.HasPass);
        Assert.False(document.System!.HasSysPassword);
        Assert.False(document.System.HasRootPassword);

        service.Save(path, document);

        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.False(root["10.0.0.1"]!.AsObject().ContainsKey("pass"));
        Assert.False(root["share"]!.AsObject().ContainsKey("pass"));
        Assert.False(root["system"]!.AsObject().ContainsKey("sysPassword"));
        Assert.False(root["system"]!.AsObject().ContainsKey("rootPassword"));
    }

    [WindowsFact]
    public void SaveCreatesDistinctBackupsOnRapidSuccessiveSaves()
    {
        var path = FilePath();
        var service = new CredentialsFileService();

        service.Save(path, BuildDocument());
        service.Save(path, BuildDocument());
        service.Save(path, BuildDocument());

        var backups = Directory.GetFiles(_tempDir, "*.bak-*");
        Assert.Equal(2, backups.Length);
        Assert.Equal(backups.Length, backups.Distinct(StringComparer.OrdinalIgnoreCase).Count());
    }

    [Fact]
    public void ValidateForBmcAccountOnlyRequiresHostCredentials()
    {
        var credentialsPath = FilePath("bmc-account");
        File.WriteAllText(credentialsPath, """{ "10.0.0.1": { "user": "admin", "pass": "dpapi:CCCC" } }""");
        var plan = new PlanFile
        {
            Os = "windows",
            CredentialsFile = credentialsPath,
            Hosts = new[] { new PlanHost { Ip = "10.0.0.1", BmcCredRef = "10.0.0.1", Allowed = true } },
        };

        var errors = new CredentialsFileService().ValidateForBmcAccount(plan);

        Assert.Empty(errors);
        Assert.NotEmpty(new CredentialsFileService().ValidateForInstall(plan));
    }

    [Fact]
    public void ValidateForBmcAccountListsHostsMissingCredential()
    {
        var credentialsPath = FilePath("bmc-account-missing");
        File.WriteAllText(credentialsPath, """{ "10.0.0.1": { "user": "admin", "pass": "dpapi:CCCC" } }""");
        var plan = new PlanFile
        {
            Os = "windows",
            CredentialsFile = credentialsPath,
            Hosts = new[]
            {
                new PlanHost { Ip = "10.0.0.1", BmcCredRef = "10.0.0.1", Allowed = true },
                new PlanHost { Ip = "10.0.0.2", BmcCredRef = "10.0.0.2", Allowed = true },
                new PlanHost { Ip = "10.0.0.3", Allowed = false },
            },
        };

        var errors = new CredentialsFileService().ValidateForBmcAccount(plan);

        Assert.Contains(errors, e => e.Contains("10.0.0.2", StringComparison.Ordinal));
        Assert.DoesNotContain(errors, e => e.Contains("10.0.0.3", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateForBmcAccountReportsMissingCredentialsFile()
    {
        var plan = new PlanFile { Os = "windows", CredentialsFile = FilePath("no-file") };

        var errors = new CredentialsFileService().ValidateForBmcAccount(plan);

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

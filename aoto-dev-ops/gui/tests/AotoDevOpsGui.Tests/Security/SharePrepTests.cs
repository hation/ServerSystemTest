using AotoDevOpsGui.Core.Security;

namespace AotoDevOpsGui.Tests.Security;

/// <summary>
/// 共享工作区与共享账号准备的单元测试：所有系统调用均通过注入委托替换，
/// 不调用真实的 <c>NetUserAdd</c>/<c>NetUserDel</c>/<c>icacls</c>/硬链接 API；
/// 临时目录仅限本测试创建的 <c>aoto-shareprep-&lt;guid&gt;</c> 并在清理前校验路径归属。
/// </summary>
public sealed class SharePrepTests : IDisposable
{
    private const string TempDirPrefix = "aoto-shareprep-";

    private readonly string _tempDir;

    public SharePrepTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), TempDirPrefix + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tempDir);
    }

    public void Dispose()
    {
        if (string.IsNullOrWhiteSpace(_tempDir))
        {
            return;
        }

        string full;
        string tempRoot;
        try
        {
            full = Path.GetFullPath(_tempDir).TrimEnd('\\', '/');
            tempRoot = Path.GetFullPath(Path.GetTempPath()).TrimEnd('\\', '/');
        }
        catch
        {
            return;
        }

        // 只删除位于系统临时目录下、非根目录、且由本测试命名的目录，避免误删任何用户文件。
        if (!full.StartsWith(tempRoot + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
        {
            return;
        }

        var leaf = Path.GetFileName(full);
        if (string.IsNullOrEmpty(leaf) || !leaf.StartsWith(TempDirPrefix, StringComparison.Ordinal))
        {
            return;
        }

        try
        {
            if (Directory.Exists(full))
            {
                Directory.Delete(full, recursive: true);
            }
        }
        catch
        {
            // 测试清理失败不掩盖断言结果
        }
    }

    private string ShareRoot => Path.Combine(_tempDir, "share");

    private string WriteIso(string directory, string fileName, byte[] content)
    {
        Directory.CreateDirectory(directory);
        var isoPath = Path.Combine(directory, fileName);
        File.WriteAllBytes(isoPath, content);
        return isoPath;
    }

    [Fact]
    public void Prepare_SameVolume_CreatesHardLink()
    {
        var isoBytes = new byte[] { 0x41, 0x42, 0x43, 0x01, 0x02 };
        var isoPath = WriteIso(Path.Combine(_tempDir, "iso"), "Kylin.iso", isoBytes);
        string? calledLink = null;
        string? calledExisting = null;
        var preparer = new ShareWorkspacePreparer(ShareRoot, (linkPath, existingPath) =>
        {
            calledLink = linkPath;
            calledExisting = existingPath;
            File.Copy(existingPath, linkPath);
            return true;
        });

        var result = preparer.Prepare(isoPath);

        var expectedRoot = Path.GetFullPath(ShareRoot).TrimEnd('\\', '/');
        var expectedLink = Path.Combine(expectedRoot, "Kylin.iso");
        Assert.True(result.Success, result.Message);
        Assert.Equal(string.Empty, result.Message);
        Assert.Equal(expectedRoot, result.ShareRoot);
        Assert.Equal(expectedLink, result.EffectiveIsoPath);
        Assert.Equal(expectedLink, calledLink);
        Assert.Equal(Path.GetFullPath(isoPath), calledExisting);
        Assert.True(File.Exists(result.EffectiveIsoPath));
        Assert.Equal(isoBytes, File.ReadAllBytes(result.EffectiveIsoPath));
    }

    [Fact]
    public void Prepare_ExistingLinkReplaced()
    {
        var isoBytes = new byte[] { 0x10, 0x20, 0x30 };
        var isoPath = WriteIso(Path.Combine(_tempDir, "iso"), "Kylin.iso", isoBytes);
        var linkCalls = 0;
        var preparer = new ShareWorkspacePreparer(ShareRoot, (linkPath, existingPath) =>
        {
            linkCalls++;
            File.Copy(existingPath, linkPath, overwrite: true);
            return true;
        });

        var first = preparer.Prepare(isoPath);
        Assert.True(first.Success, first.Message);
        File.WriteAllBytes(first.EffectiveIsoPath, new byte[] { 0x99 });

        var second = preparer.Prepare(isoPath);

        Assert.True(second.Success, second.Message);
        Assert.Equal(first.EffectiveIsoPath, second.EffectiveIsoPath);
        Assert.Equal(2, linkCalls);
        Assert.Equal(isoBytes, File.ReadAllBytes(second.EffectiveIsoPath));
    }

    [Fact]
    public void Prepare_IsoAlreadyInShareRoot_NoLinkNeeded()
    {
        var isoBytes = new byte[] { 0x55, 0x66 };
        var isoPath = WriteIso(ShareRoot, "Kylin.iso", isoBytes);
        var linkCalls = 0;
        var preparer = new ShareWorkspacePreparer(ShareRoot, (_, _) =>
        {
            linkCalls++;
            return false;
        });

        var result = preparer.Prepare(isoPath);

        Assert.True(result.Success, result.Message);
        Assert.Equal(Path.GetFullPath(ShareRoot).TrimEnd('\\', '/'), result.ShareRoot);
        Assert.Equal(Path.GetFullPath(isoPath), result.EffectiveIsoPath);
        Assert.Equal(0, linkCalls);
        Assert.Equal(isoBytes, File.ReadAllBytes(result.EffectiveIsoPath));
    }

    [Fact]
    public void Prepare_HardLinkFails_ReturnsFailWithHint()
    {
        var isoPath = WriteIso(Path.Combine(_tempDir, "iso"), "Kylin.iso", new byte[] { 0x01 });
        var preparer = new ShareWorkspacePreparer(ShareRoot, (_, _) => false);

        var result = preparer.Prepare(isoPath);

        Assert.False(result.Success);
        Assert.Contains("高级设置", result.Message, StringComparison.Ordinal);
        Assert.Contains("share.path", result.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void Prepare_SameNameDirectory_ReturnsFail()
    {
        var isoPath = WriteIso(Path.Combine(_tempDir, "iso"), "Kylin.iso", new byte[] { 0x02 });
        var conflictDir = Path.Combine(Path.GetFullPath(ShareRoot).TrimEnd('\\', '/'), "Kylin.iso");
        Directory.CreateDirectory(conflictDir);
        var linkCalls = 0;
        var preparer = new ShareWorkspacePreparer(ShareRoot, (_, _) =>
        {
            linkCalls++;
            return true;
        });

        var result = preparer.Prepare(isoPath);

        Assert.False(result.Success);
        Assert.Equal($"共享目录存在同名目录，无法创建 ISO 链接：{conflictDir}", result.Message);
        Assert.Equal(0, linkCalls);
        Assert.True(Directory.Exists(conflictDir));
    }

    [Fact]
    public void Prepare_MissingIso_ReturnsFail()
    {
        var missing = Path.Combine(_tempDir, "iso", "not-exist.iso");
        var preparer = new ShareWorkspacePreparer(ShareRoot, (_, _) => true);

        var result = preparer.Prepare(missing);

        Assert.False(result.Success);
        Assert.Contains("ISO 不存在", result.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void CreateUserFlags_UseCorrectWin32Bits()
    {
        // 锁住 Win32 位值：UF_SCRIPT=0x1、UF_DONT_EXPIRE_PASSWD=0x10000，避免误用 UF_PASSWD_CANT_CHANGE=0x40。
        Assert.Equal(0x0001u, ShareAccountProvisioner.UfScript);
        Assert.Equal(0x00010000u, ShareAccountProvisioner.UfDontExpirePasswd);

        var flags = ShareAccountProvisioner.BuildNewUserFlags();
        Assert.Equal(0x00010001u, flags);
        Assert.Equal(0x0001u, flags & ShareAccountProvisioner.UfScript);
        Assert.Equal(0x00010000u, flags & ShareAccountProvisioner.UfDontExpirePasswd);
        Assert.Equal(0u, flags & 0x0040u);
    }

    [Theory]
    [InlineData(true, true, ShareAccountDecision.ReuseStored)]
    [InlineData(true, false, ShareAccountDecision.ReuseStored)]
    [InlineData(false, true, ShareAccountDecision.NeedsManual)]
    [InlineData(false, false, ShareAccountDecision.CreateNew)]
    public void Decide_CoversAllCombinations(bool credentialsHasShare, bool localUserExists, ShareAccountDecision expected)
    {
        Assert.Equal(expected, ShareAccountProvisioner.Decide(credentialsHasShare, localUserExists));
    }

    [Fact]
    public void GeneratePassword_MeetsPolicy()
    {
        var first = ShareAccountProvisioner.GeneratePassword();
        var second = ShareAccountProvisioner.GeneratePassword();

        Assert.Equal(24, first.Length);
        Assert.Equal(24, second.Length);
        Assert.Contains(first, c => char.IsUpper(c));
        Assert.Contains(first, c => char.IsLower(c));
        Assert.Contains(first, c => char.IsDigit(c));
        Assert.Contains(first, c => "!@#$%^*-_=+".Contains(c));
        Assert.NotEqual(first, second);

        // 避开 shell 敏感字符与大写易混淆字母、数字 0/1。
        Assert.DoesNotContain("\"", first, StringComparison.Ordinal);
        Assert.DoesNotContain("'", first, StringComparison.Ordinal);
        Assert.DoesNotContain("\\", first, StringComparison.Ordinal);
        Assert.DoesNotContain(" ", first, StringComparison.Ordinal);
        Assert.DoesNotContain("I", first, StringComparison.Ordinal);
        Assert.DoesNotContain("O", first, StringComparison.Ordinal);
        Assert.DoesNotContain("0", first, StringComparison.Ordinal);
        Assert.DoesNotContain("1", first, StringComparison.Ordinal);
    }

    [Fact]
    public void Ensure_ReusesStored()
    {
        var existsCalls = 0;
        var deleteCalls = 0;
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            localUserExists: _ =>
            {
                existsCalls++;
                return true;
            },
            createLocalUser: (_, _) => throw new InvalidOperationException("不应创建本机账号"),
            grantRead: (_, _) => throw new InvalidOperationException("不应授予目录权限"),
            deleteLocalUser: _ =>
            {
                deleteCalls++;
                return true;
            },
            log: logs.Add);

        var outcome = provisioner.Ensure(credentialsHasShare: true);

        Assert.True(outcome.Success);
        Assert.Equal(ShareAccountDecision.ReuseStored, outcome.Decision);
        Assert.Equal(string.Empty, outcome.User);
        Assert.Equal(string.Empty, outcome.NewPassword);
        Assert.Equal(string.Empty, outcome.Message);
        Assert.Equal(0, existsCalls);
        Assert.Equal(0, deleteCalls);
        Assert.Empty(logs);
    }

    [Fact]
    public void Ensure_ExistingLocalUserButNoCredential_NeedsManual()
    {
        var existsArgs = new List<string>();
        var createCalls = 0;
        var grantCalls = 0;
        var deleteCalls = 0;
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            localUserExists: name =>
            {
                existsArgs.Add(name);
                return true;
            },
            createLocalUser: (_, _) =>
            {
                createCalls++;
                return true;
            },
            grantRead: (_, _) =>
            {
                grantCalls++;
                return true;
            },
            deleteLocalUser: _ =>
            {
                deleteCalls++;
                return true;
            },
            log: logs.Add);

        var outcome = provisioner.Ensure(credentialsHasShare: false);

        Assert.False(outcome.Success);
        Assert.Equal(ShareAccountDecision.NeedsManual, outcome.Decision);
        Assert.Contains("osdeploy", outcome.Message, StringComparison.Ordinal);
        Assert.Contains("编辑凭据", outcome.Message, StringComparison.Ordinal);
        Assert.Equal(string.Empty, outcome.NewPassword);
        Assert.Equal(new[] { "osdeploy" }, existsArgs);
        Assert.Equal(0, createCalls);
        Assert.Equal(0, grantCalls);
        Assert.Equal(0, deleteCalls);
        Assert.Empty(logs);
    }

    [Fact]
    public void Ensure_CreatesUserAndGrantsRead()
    {
        var existsArgs = new List<string>();
        string? createdUser = null;
        string? createdPassword = null;
        string? grantedRoot = null;
        string? grantedUser = null;
        var deleteCalls = 0;
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            localUserExists: name =>
            {
                existsArgs.Add(name);
                return false;
            },
            createLocalUser: (name, password) =>
            {
                createdUser = name;
                createdPassword = password;
                return true;
            },
            grantRead: (root, user) =>
            {
                grantedRoot = root;
                grantedUser = user;
                return true;
            },
            deleteLocalUser: _ =>
            {
                deleteCalls++;
                return true;
            },
            log: logs.Add);

        var outcome = provisioner.Ensure(credentialsHasShare: false);

        Assert.True(outcome.Success, outcome.Message);
        Assert.Equal(ShareAccountDecision.CreateNew, outcome.Decision);
        Assert.Equal("osdeploy", outcome.User);
        Assert.False(string.IsNullOrEmpty(outcome.NewPassword));
        Assert.Equal(24, outcome.NewPassword.Length);
        Assert.Equal(new[] { "osdeploy" }, existsArgs);
        Assert.Equal("osdeploy", createdUser);
        Assert.Equal(outcome.NewPassword, createdPassword);
        Assert.Equal(_tempDir, grantedRoot);
        Assert.Equal("osdeploy", grantedUser);
        Assert.Equal(0, deleteCalls);

        var log = Assert.Single(logs);
        Assert.Contains("osdeploy", log, StringComparison.Ordinal);
        Assert.DoesNotContain(outcome.NewPassword, log, StringComparison.Ordinal);
    }

    [Fact]
    public void TryGrantRead_Success_CallsGrantReadWithRootAndUser()
    {
        string? grantedRoot = null;
        string? grantedUser = null;
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            grantRead: (root, user) =>
            {
                grantedRoot = root;
                grantedUser = user;
                return true;
            },
            log: logs.Add);

        var ok = provisioner.TryGrantRead("CORP\\osdeploy", out var message);

        Assert.True(ok);
        Assert.Equal(string.Empty, message);
        Assert.Equal(_tempDir, grantedRoot);
        Assert.Equal("CORP\\osdeploy", grantedUser);
        Assert.Single(logs);
    }

    [Fact]
    public void TryGrantRead_GrantFails_ReturnsFalseWithMessage()
    {
        var grantCalls = 0;
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            grantRead: (_, _) =>
            {
                grantCalls++;
                return false;
            },
            log: _ => { });

        var ok = provisioner.TryGrantRead("osdeploy", out var message);

        Assert.False(ok);
        Assert.NotEmpty(message);
        Assert.Contains("编辑凭据", message, StringComparison.Ordinal);
        Assert.Equal(1, grantCalls);
    }

    [Theory]
    [InlineData("osdeploy:(F)")]
    [InlineData("osdeploy /grant")]
    [InlineData("os deploy")]
    [InlineData("")]
    [InlineData("   ")]
    public void TryGrantRead_InvalidOrEmptyUser_DoesNotCallGrantRead(string user)
    {
        var grantCalls = 0;
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            grantRead: (_, _) =>
            {
                grantCalls++;
                return true;
            },
            log: _ => { });

        var ok = provisioner.TryGrantRead(user, out var message);

        Assert.False(ok);
        Assert.NotEmpty(message);
        Assert.Equal(0, grantCalls);
    }

    [Fact]
    public void Ensure_CreateUserFails_ReturnsFail()
    {
        var grantCalls = 0;
        var deleteCalls = 0;
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            localUserExists: _ => false,
            createLocalUser: (_, _) => false,
            grantRead: (_, _) =>
            {
                grantCalls++;
                return true;
            },
            deleteLocalUser: _ =>
            {
                deleteCalls++;
                return true;
            },
            log: logs.Add);

        var outcome = provisioner.Ensure(credentialsHasShare: false);

        Assert.False(outcome.Success);
        Assert.Equal(ShareAccountDecision.CreateNew, outcome.Decision);
        Assert.NotEmpty(outcome.Message);
        Assert.Contains("编辑凭据", outcome.Message, StringComparison.Ordinal);
        Assert.Equal(string.Empty, outcome.NewPassword);
        Assert.Equal(0, grantCalls);
        Assert.Equal(0, deleteCalls);
        Assert.Empty(logs);
    }

    [Fact]
    public void Ensure_GrantReadFails_RollsBackAccount_ReturnsFail()
    {
        var deleteArgs = new List<string>();
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            localUserExists: _ => false,
            createLocalUser: (_, _) => true,
            grantRead: (_, _) => false,
            deleteLocalUser: name =>
            {
                deleteArgs.Add(name);
                return true;
            },
            log: logs.Add);

        var outcome = provisioner.Ensure(credentialsHasShare: false);

        Assert.False(outcome.Success);
        Assert.Equal(ShareAccountDecision.CreateNew, outcome.Decision);
        Assert.Equal(string.Empty, outcome.User);
        Assert.Equal(string.Empty, outcome.NewPassword);
        Assert.Contains("已回滚删除该账号", outcome.Message, StringComparison.Ordinal);
        Assert.Contains("编辑凭据", outcome.Message, StringComparison.Ordinal);
        Assert.Equal(new[] { "osdeploy" }, deleteArgs);
        Assert.Empty(logs);
    }

    [Fact]
    public void Ensure_GrantReadFails_RollbackFails_ReturnsFailWithManualHint()
    {
        var deleteArgs = new List<string>();
        var logs = new List<string>();
        var provisioner = new ShareAccountProvisioner(
            _tempDir,
            localUserExists: _ => false,
            createLocalUser: (_, _) => true,
            grantRead: (_, _) => false,
            deleteLocalUser: name =>
            {
                deleteArgs.Add(name);
                return false;
            },
            log: logs.Add);

        var outcome = provisioner.Ensure(credentialsHasShare: false);

        Assert.False(outcome.Success);
        Assert.Equal(ShareAccountDecision.CreateNew, outcome.Decision);
        Assert.Equal("osdeploy", outcome.User);
        Assert.Equal(string.Empty, outcome.NewPassword);
        Assert.Contains("net user osdeploy /delete", outcome.Message, StringComparison.Ordinal);
        Assert.Contains("重试", outcome.Message, StringComparison.Ordinal);
        Assert.Contains("编辑凭据", outcome.Message, StringComparison.Ordinal);
        Assert.Equal(new[] { "osdeploy" }, deleteArgs);
        Assert.Empty(logs);
    }
}

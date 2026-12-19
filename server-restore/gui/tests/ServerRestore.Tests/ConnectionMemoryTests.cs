using ServerRestore.Core.Connect;
using ServerTools.Gui.Core;

namespace ServerRestore.Tests;

/// <summary>
/// 连接记忆（登录一次后脱机可用）的单元测试：全部用临时目录隔离凭据/偏好文件，
/// 不碰真实 <c>%AppData%</c>，也不联网。
/// </summary>
public sealed class ConnectionMemoryTests
{
    [Fact]
    public void Remember_then_TryRestore_returns_same_host()
    {
        var dir = TestPaths.TempDir();
        var profile = new ConnectionProfile("192.168.1.10", "admin", "P@ssw0rd!");

        new ConnectionMemory(dir).Remember(profile);

        // 新实例 = 下次启动：只读文件，不联网
        Assert.True(new ConnectionMemory(dir).TryRestore(out var restored));
        Assert.NotNull(restored);
        Assert.Equal("192.168.1.10", restored!.Host);
        Assert.Equal("admin", restored.User);
        Assert.Equal("P@ssw0rd!", restored.Password);
    }

    [Fact]
    public void Remember_does_not_store_plaintext_password()
    {
        var dir = TestPaths.TempDir();
        new ConnectionMemory(dir).Remember(new ConnectionProfile("192.168.1.10", "admin", "P@ssw0rd!"));

        var secret = Path.Combine(dir, ConnectionMemory.CredentialsFileName);
        Assert.True(File.Exists(secret));
        Assert.DoesNotContain("P@ssw0rd!", File.ReadAllText(secret), StringComparison.Ordinal);
    }

    [Fact]
    public void TryRestore_returns_false_when_no_preference()
    {
        var memory = new ConnectionMemory(TestPaths.TempDir());

        Assert.False(memory.TryRestore(out var restored));
        Assert.Null(restored);
    }

    [Fact]
    public void Forgot_clears_preference()
    {
        var dir = TestPaths.TempDir();
        var memory = new ConnectionMemory(dir);
        memory.Remember(new ConnectionProfile("192.168.1.10", "admin", "P@ssw0rd!"));

        memory.Forget();

        Assert.False(memory.TryRestore(out var restored));
        Assert.Null(restored);
        // 忘记后不能留下可解出的口令：新实例同样恢复不出来
        Assert.False(new ConnectionMemory(dir).TryRestore(out _));
    }

    [Fact]
    public void TryRestore_returns_false_when_credential_missing()
    {
        // 只有界面记忆（记住主机/用户），但密文文件被删：不能让主窗口拿到空口令进网
        var dir = TestPaths.TempDir();
        new LoginPreferencesStore(Path.Combine(dir, ConnectionMemory.PreferencesFileName)).Save(new LoginPreferences
        {
            LastHost = "192.168.1.10",
            LastUser = "admin",
            RememberPassword = true,
        });

        Assert.False(new ConnectionMemory(dir).TryRestore(out _));
    }

    [Fact]
    public void Remember_normalizes_host()
    {
        var dir = TestPaths.TempDir();
        new ConnectionMemory(dir).Remember(new ConnectionProfile(" https://10.0.0.10:8443/ ", "admin", "secret"));

        Assert.True(new ConnectionMemory(dir).TryRestore(out var restored));
        Assert.Equal("10.0.0.10:8443", restored!.Host);
    }

    [Fact]
    public void Remember_overwrites_previous_host()
    {
        var dir = TestPaths.TempDir();
        var memory = new ConnectionMemory(dir);

        memory.Remember(new ConnectionProfile("10.0.0.10", "admin", "first"));
        memory.Remember(new ConnectionProfile("10.0.0.11", "root", "second"));

        Assert.True(new ConnectionMemory(dir).TryRestore(out var restored));
        Assert.Equal("10.0.0.11", restored!.Host);
        Assert.Equal("root", restored.User);
        Assert.Equal("second", restored.Password);
    }

    [Fact]
    public void Remember_rejects_empty_host()
    {
        var memory = new ConnectionMemory(TestPaths.TempDir());

        Assert.Throws<ArgumentException>(() => memory.Remember(new ConnectionProfile("   ", "admin", "secret")));
    }

    [Fact]
    public void Remember_with_remember_password_stores_credential()
    {
        var dir = TestPaths.TempDir();
        new ConnectionMemory(dir).Remember(new ConnectionProfile("192.168.1.10", "admin", "P@ssw0rd!"), rememberPassword: true);

        var credential = new FileCredentialStore(Path.Combine(dir, ConnectionMemory.CredentialsFileName)).Read("192.168.1.10");
        Assert.NotNull(credential);
        Assert.Equal("P@ssw0rd!", credential!.Pass);
        Assert.True(new ConnectionMemory(dir).TryRestore(out _));
    }

    [Fact]
    public void Remember_without_remember_password_keeps_host_but_stores_no_credential()
    {
        // 共享机器上用户主动取消「记住密码」：只记主机，不得留下可解出的口令
        var dir = TestPaths.TempDir();
        var memory = new ConnectionMemory(dir);
        memory.Remember(new ConnectionProfile("192.168.1.10", "admin", "P@ssw0rd!"), rememberPassword: false);

        Assert.False(memory.TryRestore(out var restored));
        Assert.Null(restored);
        Assert.Null(new FileCredentialStore(Path.Combine(dir, ConnectionMemory.CredentialsFileName)).Read("192.168.1.10"));
        var preferences = new LoginPreferencesStore(Path.Combine(dir, ConnectionMemory.PreferencesFileName)).Load();
        Assert.Equal("192.168.1.10", preferences.LastHost);
        Assert.False(preferences.RememberPassword);
    }

    [Fact]
    public void Remember_without_remember_password_clears_previous_credential()
    {
        // 先记住过 A 主机，再以"不记住密码"登录 B：两台主机的旧密文都不能留在磁盘上
        var dir = TestPaths.TempDir();
        var memory = new ConnectionMemory(dir);
        memory.Remember(new ConnectionProfile("10.0.0.10", "admin", "first"));
        memory.Remember(new ConnectionProfile("10.0.0.11", "admin", "second"), rememberPassword: false);

        var credentials = new FileCredentialStore(Path.Combine(dir, ConnectionMemory.CredentialsFileName));
        Assert.Null(credentials.Read("10.0.0.10"));
        Assert.Null(credentials.Read("10.0.0.11"));
        Assert.False(new ConnectionMemory(dir).TryRestore(out _));
    }
}

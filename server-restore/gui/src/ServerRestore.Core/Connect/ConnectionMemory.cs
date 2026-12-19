using ServerTools.Gui.Core;

namespace ServerRestore.Core.Connect;

/// <summary>一次 HDM 登录的完整参数：主机（裸地址 <c>host[:port]</c>）、用户名、口令。只在内存里传递，不落明文。</summary>
public sealed record ConnectionProfile(string Host, string User, string Password);

/// <summary>
/// 连接记忆（2026-12-18 决策：首次登录后脱机可用）：把"上次登录的主机 + 凭据"落到本机，
/// 下次启动 <see cref="TryRestore"/> 只读文件、不联网，即可直接进主窗口。
/// <para>
/// 落盘两条：界面记忆 <c>login.json</c>（<see cref="LoginPreferencesStore"/>，只存主机/用户名/勾选状态）
/// 与凭据 <c>login-secret.json</c>（<see cref="FileCredentialStore"/>，口令为 DPAPI 密文）——
/// 沿用三件套的存储约定，不另造格式，也不在任何文件里写明文口令。
/// </para>
/// <para>
/// 恢复口径：必须"勾选了记住密码 + 主机可归一化 + 能解出非空口令"才算恢复成功；
/// 任一条不满足都返回 <see langword="false"/>（由登录页补登录），绝不让主窗口拿着空口令去联网。
/// </para>
/// </summary>
public sealed class ConnectionMemory
{
    /// <summary>界面记忆文件名（与三件套一致，放在应用数据目录下）。</summary>
    public const string PreferencesFileName = "login.json";

    /// <summary>凭据文件名（只含 DPAPI 密文）。</summary>
    public const string CredentialsFileName = "login-secret.json";

    private readonly FileCredentialStore _credentials;
    private readonly LoginPreferencesStore _preferences;

    /// <param name="dataDir">应用数据目录（如 <c>%AppData%\ServerRestoreGui</c>），文件不存在时写入会自动创建。</param>
    public ConnectionMemory(string dataDir)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(dataDir);
        _credentials = new FileCredentialStore(Path.Combine(dataDir, CredentialsFileName));
        _preferences = new LoginPreferencesStore(Path.Combine(dataDir, PreferencesFileName));
    }

    /// <summary>
    /// 尝试恢复上次登录：成功返回 true 并给出完整 <see cref="ConnectionProfile"/>；
    /// 没有记忆 / 没勾记住密码 / 密文缺失或解不出 → false（<paramref name="profile"/> 为 null）。
    /// 只读本机文件，不联网、不弹窗、不抛异常（损坏文件按"无记忆"处理，见共享存储的约定）。
    /// </summary>
    public bool TryRestore(out ConnectionProfile? profile)
    {
        profile = null;

        var preferences = _preferences.Load();
        if (!preferences.RememberPassword)
        {
            return false;
        }

        var host = HostNormalizer.Normalize(preferences.LastHost);
        if (host.Length == 0)
        {
            return false;
        }

        var credential = _credentials.Read(host);
        if (credential is null || credential.Pass.Length == 0)
        {
            return false;
        }

        var user = credential.User.Length > 0 ? credential.User : preferences.LastUser;
        if (user.Length == 0)
        {
            return false;
        }

        profile = new ConnectionProfile(host, user, credential.Pass);
        return true;
    }

    /// <summary>
    /// 记住一次登录：主机归一化后作为凭据 target。
    /// <paramref name="rememberPassword"/> 为 true 时口令经 DPAPI 加密落盘、下次启动可直接恢复；
    /// 为 false 时<b>只记主机/用户名并删除该主机的已存密文</b>（下次启动回落到登录页）。
    /// 无论哪种都清掉上一台主机的旧密文（本工具只记一台主机，旧口令不留在磁盘上）。
    /// 落盘失败会抛出（由调用方决定是否阻断本次使用）。
    /// </summary>
    public void Remember(ConnectionProfile profile, bool rememberPassword = true)
    {
        ArgumentNullException.ThrowIfNull(profile);

        var host = HostNormalizer.Normalize(profile.Host);
        if (host.Length == 0)
        {
            throw new ArgumentException("HDM 地址为空，无法记住登录", nameof(profile));
        }

        var user = profile.User ?? string.Empty;
        var previous = HostNormalizer.Normalize(_preferences.Load().LastHost);

        if (rememberPassword)
        {
            _credentials.Write(host, user, profile.Password ?? string.Empty);
        }
        else
        {
            // 不记密码：删掉该主机可能已存的旧密文，避免"取消勾选仍被记住"
            _credentials.Delete(host);
        }

        if (previous.Length > 0 && !string.Equals(previous, host, StringComparison.OrdinalIgnoreCase))
        {
            _credentials.Delete(previous);
        }

        _preferences.Save(new LoginPreferences
        {
            LastHost = host,
            LastUser = user,
            RememberPassword = rememberPassword,
        });
    }

    /// <summary>
    /// 忘记本机登录记忆：删除该主机的密文并清空界面记忆（上次主机/用户名/勾选状态）。
    /// 无论密文是否存在都会写回一次空记忆（顺带修掉损坏的 login.json）。
    /// </summary>
    public void Forget()
    {
        var host = HostNormalizer.Normalize(_preferences.Load().LastHost);
        if (host.Length > 0)
        {
            _credentials.Delete(host);
        }

        _preferences.Save(new LoginPreferences());
    }
}

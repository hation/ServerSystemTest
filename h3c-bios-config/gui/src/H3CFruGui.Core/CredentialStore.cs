namespace H3CFruGui.Core;

/// <summary>HDM 登录凭据（目标主机 target → 用户名/密码）。</summary>
/// <param name="User">用户名。</param>
/// <param name="Pass">密码。</param>
public record StoredCredential(string User, string Pass);

/// <summary>
/// 凭据存储接口。真实实现将基于 Windows Credential Manager（P/Invoke，留实机验收，
/// Task 10 用接口注入页面层）；此处仅定义契约，测试用 <see cref="MemoryCredentialStore"/>。
/// </summary>
public interface ICredentialStore
{
    /// <summary>读取指定目标的凭据；不存在返回 <c>null</c>。</summary>
    StoredCredential? Read(string target);

    /// <summary>写入/覆盖指定目标的凭据。</summary>
    void Write(string target, string user, string pass);

    /// <summary>删除指定目标的凭据；不存在则无操作。</summary>
    void Delete(string target);
}

/// <summary>内存版凭据存储（单测/原型用，进程内有效）。</summary>
public class MemoryCredentialStore : ICredentialStore
{
    private readonly Dictionary<string, StoredCredential> _credentials = new();

    public StoredCredential? Read(string target)
        => _credentials.TryGetValue(target, out var cred) ? cred : null;

    public void Write(string target, string user, string pass)
        => _credentials[target] = new StoredCredential(user, pass);

    public void Delete(string target)
        => _credentials.Remove(target);
}

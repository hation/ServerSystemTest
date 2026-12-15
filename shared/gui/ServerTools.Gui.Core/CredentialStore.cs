namespace ServerTools.Gui.Core;

/// <summary>HDM 登录凭据（目标主机 target → 用户名/密码）。</summary>
/// <param name="User">用户名。</param>
/// <param name="Pass">密码。</param>
public record StoredCredential(string User, string Pass);

/// <summary>
/// 凭据存储接口。实现见 <see cref="FileCredentialStore"/>（Windows DPAPI 加密文件）。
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

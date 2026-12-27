using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using AotoDevOpsGui.Core.Logging;

namespace AotoDevOpsGui.Core.Security;

/// <summary>共享账号准备决策：复用凭据文件已存账号 / 新建本机账号 / 需人工处理。</summary>
public enum ShareAccountDecision
{
    ReuseStored,
    CreateNew,
    NeedsManual,
}

/// <summary>共享账号准备结果。<see cref="NewPassword"/> 仅新建成功时非空，只交给调用方立即加密落盘。</summary>
public sealed class ShareAccountOutcome
{
    public bool Success { get; init; }

    public ShareAccountDecision Decision { get; init; }

    public string User { get; init; } = string.Empty;

    public string Message { get; init; } = string.Empty;

    /// <summary>仅 <see cref="ShareAccountDecision.CreateNew"/> 成功时非空（明文，仅内存；绝不写日志）。</summary>
    public string NewPassword { get; init; } = string.Empty;
}

/// <summary>
/// 精简模式共享账号准备：凭据文件已有 share 条目则直接复用；本机无同名账号则新建普通用户
/// （<c>NetUserAdd</c>，不加入管理员组）并授予共享根读权限；本机已有同名账号但凭据缺失时绝不重置口令，
/// 返回 <see cref="ShareAccountDecision.NeedsManual"/> 让用户走高级设置手工处理。
/// </summary>
public sealed class ShareAccountProvisioner
{
    public const string DefaultAccountName = "osdeploy";

    internal const uint UserPrivUser = 1;

    /// <summary>Win32 <c>UF_SCRIPT</c>。</summary>
    internal const uint UfScript = 0x0001;

    /// <summary>Win32 <c>UF_DONT_EXPIRE_PASSWD</c>（注意不是 <c>UF_PASSWD_CANT_CHANGE = 0x0040</c>）。</summary>
    internal const uint UfDontExpirePasswd = 0x00010000;

    private const int NerrSuccess = 0;
    private const int NerrUserNotFound = 2221;

    private const string UserComment = "Aoto DevOps SMB share";

    private const string UpperChars = "ABCDEFGHJKLMNPQRSTUVWXYZ";
    private const string LowerChars = "abcdefghijklmnopqrstuvwxyz";
    private const string DigitChars = "23456789";
    private const string SymbolChars = "!@#$%^*-_=+";

    private readonly string _shareRoot;
    private readonly string _accountName;
    private readonly Func<string, bool> _localUserExists;
    private readonly Func<string, string, bool> _createLocalUser;
    private readonly Func<string, string, bool> _grantRead;
    private readonly Func<string, bool> _deleteLocalUser;
    private readonly Action<string> _log;

    /// <param name="shareRoot">共享根目录，新建账号后需授予其读权限。</param>
    /// <param name="accountName">本机共享账号名（默认 <see cref="DefaultAccountName"/>）。</param>
    /// <param name="localUserExists">查询本机本地账号是否存在；默认实现查 netapi32，测试可注入。</param>
    /// <param name="createLocalUser">创建本机账号（账号名, 明文口令）；默认实现走 NetUserAdd，测试可注入。</param>
    /// <param name="grantRead">授予共享根读权限（共享根, 账号名）；默认实现走 icacls，测试可注入。</param>
    /// <param name="deleteLocalUser">删除本机账号（账号名），用于授权失败时回滚；默认实现走 NetUserDel，测试可注入。</param>
    /// <param name="log">日志输出委托；默认 <see cref="AppLogger.Info"/>，测试可注入无操作委托。</param>
    public ShareAccountProvisioner(
        string shareRoot,
        string accountName = DefaultAccountName,
        Func<string, bool>? localUserExists = null,
        Func<string, string, bool>? createLocalUser = null,
        Func<string, string, bool>? grantRead = null,
        Func<string, bool>? deleteLocalUser = null,
        Action<string>? log = null)
    {
        if (string.IsNullOrWhiteSpace(shareRoot))
        {
            throw new ArgumentException("共享根目录不能为空。", nameof(shareRoot));
        }

        if (string.IsNullOrWhiteSpace(accountName))
        {
            throw new ArgumentException("账号名不能为空。", nameof(accountName));
        }

        _shareRoot = shareRoot;
        _accountName = accountName;
        _localUserExists = localUserExists ?? DefaultLocalUserExists;
        _createLocalUser = createLocalUser ?? DefaultCreateLocalUser;
        _grantRead = grantRead ?? DefaultGrantRead;
        _deleteLocalUser = deleteLocalUser ?? DefaultDeleteLocalUser;
        _log = log ?? AppLogger.Info;
    }

    /// <summary>新建普通用户时传给 <c>NetUserAdd</c> 的 flags：脚本 + 口令永不过期。</summary>
    internal static uint BuildNewUserFlags() => UfScript | UfDontExpirePasswd;

    /// <summary>纯决策函数：凭据已有 share 一律复用；否则按本机是否已有同名账号决定新建或人工处理。</summary>
    public static ShareAccountDecision Decide(bool credentialsHasShare, bool localUserExists)
    {
        if (credentialsHasShare)
        {
            return ShareAccountDecision.ReuseStored;
        }

        return localUserExists ? ShareAccountDecision.NeedsManual : ShareAccountDecision.CreateNew;
    }

    /// <summary>用 CSPRNG 生成口令：大写（去 I/O）、小写、数字（去 0/1）、符号四类各至少 1 个后洗牌。</summary>
    public static string GeneratePassword(int length = 24)
    {
        if (length < 4)
        {
            throw new ArgumentOutOfRangeException(nameof(length), "口令长度至少为 4。");
        }

        var chars = new char[length];
        chars[0] = UpperChars[RandomNumberGenerator.GetInt32(UpperChars.Length)];
        chars[1] = LowerChars[RandomNumberGenerator.GetInt32(LowerChars.Length)];
        chars[2] = DigitChars[RandomNumberGenerator.GetInt32(DigitChars.Length)];
        chars[3] = SymbolChars[RandomNumberGenerator.GetInt32(SymbolChars.Length)];

        var all = UpperChars + LowerChars + DigitChars + SymbolChars;
        for (var i = 4; i < length; i++)
        {
            chars[i] = all[RandomNumberGenerator.GetInt32(all.Length)];
        }

        // Fisher-Yates 洗牌，避免四类字符固定在开头。
        for (var i = length - 1; i > 0; i--)
        {
            var j = RandomNumberGenerator.GetInt32(i + 1);
            (chars[i], chars[j]) = (chars[j], chars[i]);
        }

        return new string(chars);
    }

    /// <summary>仅当 <paramref name="credentialsHasShare"/> 为 false 时调用；按 <see cref="Decide"/> 执行。</summary>
    public ShareAccountOutcome Ensure(bool credentialsHasShare)
    {
        if (credentialsHasShare)
        {
            return new ShareAccountOutcome
            {
                Success = true,
                Decision = ShareAccountDecision.ReuseStored,
                User = string.Empty,
                Message = string.Empty,
                NewPassword = string.Empty,
            };
        }

        var localExists = SafeLocalUserExists();
        var decision = Decide(credentialsHasShare: false, localUserExists: localExists);

        if (decision == ShareAccountDecision.ReuseStored)
        {
            return new ShareAccountOutcome
            {
                Success = true,
                Decision = ShareAccountDecision.ReuseStored,
            };
        }

        if (decision == ShareAccountDecision.NeedsManual)
        {
            return new ShareAccountOutcome
            {
                Success = false,
                Decision = ShareAccountDecision.NeedsManual,
                User = string.Empty,
                Message = $"检测到本机已存在 {_accountName} 账号，但凭据文件没有它的口令；请在高级设置→编辑凭据…里填写 share 段，或改用其他账号",
            };
        }

        var password = GeneratePassword();
        bool created;
        try
        {
            created = _createLocalUser(_accountName, password);
        }
        catch (Exception)
        {
            created = false;
        }

        if (!created)
        {
            return new ShareAccountOutcome
            {
                Success = false,
                Decision = ShareAccountDecision.CreateNew,
                User = string.Empty,
                Message = $"创建本机共享账号 {_accountName} 失败（需要管理员权限或系统策略限制）：请改用高级设置→编辑凭据…填写 share 账号",
            };
        }

        bool granted;
        try
        {
            granted = _grantRead(_shareRoot, _accountName);
        }
        catch (Exception)
        {
            granted = false;
        }

        if (!granted)
        {
            // 授权失败时本机会残留一个口令未知的账号：尽力回滚删除，避免下次落入 NeedsManual。
            var rolledBack = SafeDeleteLocalUser();
            var message = rolledBack
                ? $"已创建账号 {_accountName} 但授予共享目录读权限失败，已回滚删除该账号；请改用高级设置→编辑凭据…填写 share 账号"
                : $"已创建账号 {_accountName} 但授予共享目录读权限失败，且回滚删除该账号失败；请用管理员命令行执行 net user {_accountName} /delete 删除该账号后重试，或改用高级设置→编辑凭据…填写 share 账号";
            return new ShareAccountOutcome
            {
                Success = false,
                Decision = ShareAccountDecision.CreateNew,
                User = rolledBack ? string.Empty : _accountName,
                Message = message,
            };
        }

        // 日志只记账号名与结果，绝不记录口令。
        TryLog($"已创建本机共享账号 {_accountName}（口令交由调用方加密保存）");
        return new ShareAccountOutcome
        {
            Success = true,
            Decision = ShareAccountDecision.CreateNew,
            User = _accountName,
            Message = string.Empty,
            NewPassword = password,
        };
    }

    /// <summary>
    /// 为已存在于凭据文件中的 share 账号补授共享根读权限（精简模式复用已存凭据时调用；新建账号由 <see cref="Ensure"/> 内部授权）。
    /// 账号名来自凭据文件，先做字符白名单校验再交给 icacls，避免被解释为权限修饰符或命令行参数。
    /// </summary>
    public bool TryGrantRead(string user, out string message)
    {
        var name = user?.Trim() ?? string.Empty;
        if (name.Length == 0)
        {
            message = "凭据文件中的 share 账号为空；请到高级设置→编辑凭据…填写 share 段";
            return false;
        }

        if (!IsSafeAccountName(name))
        {
            message = "凭据文件中的 share 账号名包含不支持的字符；请到高级设置→编辑凭据…修改 share 账号";
            return false;
        }

        bool granted;
        try
        {
            granted = _grantRead(_shareRoot, name);
        }
        catch (Exception)
        {
            granted = false;
        }

        if (!granted)
        {
            message = $"授予账号 {name} 对共享目录 {_shareRoot} 的读权限失败：请确认该账号存在且当前以管理员身份运行，或在高级设置→编辑凭据…改用其他 share 账号";
            return false;
        }

        TryLog($"已为 share 账号 {name} 授予共享目录读权限");
        message = string.Empty;
        return true;
    }

    private static bool IsSafeAccountName(string name)
    {
        foreach (var ch in name)
        {
            var allowed = (ch >= 'A' && ch <= 'Z')
                || (ch >= 'a' && ch <= 'z')
                || (ch >= '0' && ch <= '9')
                || ch is '.' or '_' or '-' or '\\' or '@' or '$';
            if (!allowed)
            {
                return false;
            }
        }

        return true;
    }

    private bool SafeLocalUserExists()
    {
        try
        {
            return _localUserExists(_accountName);
        }
        catch (Exception)
        {
            // 无法判断是否已存在时按“存在”处理，走 NeedsManual 更保守，不尝试创建/重置账号。
            return true;
        }
    }

    private bool SafeDeleteLocalUser()
    {
        try
        {
            return _deleteLocalUser(_accountName);
        }
        catch (Exception)
        {
            return false;
        }
    }

    private void TryLog(string message)
    {
        try
        {
            _log(message);
        }
        catch (Exception)
        {
            // 日志失败不影响主流程
        }
    }

    private static bool DefaultLocalUserExists(string userName)
    {
        if (!OperatingSystem.IsWindows())
        {
            return false;
        }

        return LocalUserExistsWindows(userName);
    }

    [SupportedOSPlatform("windows")]
    private static bool LocalUserExistsWindows(string userName)
    {
        var buffer = IntPtr.Zero;
        try
        {
            // 服务器名为 null 表示查询本机本地账号；仅 NERR_UserNotFound 才判定为不存在，
            // 其它错误码（如权限不足）按“存在/无法判断”返回 true，走 NeedsManual 更保守。
            var status = NetUserGetInfo(null, userName, 0, out buffer);
            return status != NerrUserNotFound;
        }
        catch (Exception ex) when (ex is DllNotFoundException or EntryPointNotFoundException)
        {
            return true;
        }
        finally
        {
            if (buffer != IntPtr.Zero)
            {
                try
                {
                    NetApiBufferFree(buffer);
                }
                catch (Exception ex) when (ex is DllNotFoundException or EntryPointNotFoundException)
                {
                    // 释放失败不影响结果
                }
            }
        }
    }

    private static bool DefaultCreateLocalUser(string userName, string password)
    {
        if (!OperatingSystem.IsWindows())
        {
            return false;
        }

        return CreateLocalUserWindows(userName, password);
    }

    [SupportedOSPlatform("windows")]
    private static bool CreateLocalUserWindows(string userName, string password)
    {
        var info = new UserInfo1
        {
            Name = userName,
            Password = password,
            PasswordAge = 0,
            Privilege = UserPrivUser,
            HomeDir = string.Empty,
            Comment = UserComment,
            Flags = BuildNewUserFlags(),
            ScriptPath = string.Empty,
        };

        try
        {
            // 口令经 P/Invoke 传入，不出现在进程命令行；level 1 建普通用户，不加入 Administrators。
            var status = NetUserAdd(IntPtr.Zero, 1, ref info, out _);
            if (status != NerrSuccess)
            {
                // 只记录错误码，不记录口令等敏感信息。
                AppLogger.Warn($"NetUserAdd 创建本机共享账号失败，错误码：{status}");
            }

            return status == NerrSuccess;
        }
        catch (Exception ex) when (ex is DllNotFoundException or EntryPointNotFoundException)
        {
            AppLogger.Warn("NetUserAdd 不可用，无法创建本机共享账号。");
            return false;
        }
        finally
        {
            info.Password = string.Empty;
        }
    }

    private static bool DefaultGrantRead(string shareRoot, string userName)
    {
        if (!OperatingSystem.IsWindows())
        {
            return false;
        }

        return GrantReadWindows(shareRoot, userName);
    }

    [SupportedOSPlatform("windows")]
    private static bool GrantReadWindows(string shareRoot, string userName)
    {
        try
        {
            var info = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "icacls.exe"),
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            // 用参数数组逐个传递，避免拼接命令行造成注入。
            info.ArgumentList.Add(shareRoot);
            info.ArgumentList.Add("/grant");
            info.ArgumentList.Add($"{userName}:(OI)(CI)R");
            info.ArgumentList.Add("/Q");

            using var process = Process.Start(info);
            if (process is null)
            {
                return false;
            }

            var stdOut = process.StandardOutput.ReadToEndAsync();
            var stdErr = process.StandardError.ReadToEndAsync();
            if (!process.WaitForExit(30_000))
            {
                try
                {
                    process.Kill();
                }
                catch (Exception)
                {
                    // 结束超时进程失败不影响失败结果
                }

                return false;
            }

            _ = stdOut.GetAwaiter().GetResult();
            _ = stdErr.GetAwaiter().GetResult();
            return process.ExitCode == 0;
        }
        catch (Exception ex) when (ex is Win32Exception or IOException or InvalidOperationException or UnauthorizedAccessException)
        {
            return false;
        }
    }

    private static bool DefaultDeleteLocalUser(string userName)
    {
        if (!OperatingSystem.IsWindows())
        {
            return false;
        }

        return DeleteLocalUserWindows(userName);
    }

    [SupportedOSPlatform("windows")]
    private static bool DeleteLocalUserWindows(string userName)
    {
        try
        {
            return NetUserDel(IntPtr.Zero, userName) == NerrSuccess;
        }
        catch (Exception ex) when (ex is DllNotFoundException or EntryPointNotFoundException)
        {
            return false;
        }
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct UserInfo1
    {
        [MarshalAs(UnmanagedType.LPWStr)]
        public string Name;

        [MarshalAs(UnmanagedType.LPWStr)]
        public string Password;

        public uint PasswordAge;

        public uint Privilege;

        [MarshalAs(UnmanagedType.LPWStr)]
        public string HomeDir;

        [MarshalAs(UnmanagedType.LPWStr)]
        public string Comment;

        public uint Flags;

        [MarshalAs(UnmanagedType.LPWStr)]
        public string ScriptPath;
    }

    [DllImport("netapi32.dll", EntryPoint = "NetUserAdd", CharSet = CharSet.Unicode, ExactSpelling = true)]
    [SupportedOSPlatform("windows")]
    private static extern int NetUserAdd(IntPtr servername, int level, ref UserInfo1 buf, out int parmErr);

    [DllImport("netapi32.dll", EntryPoint = "NetUserGetInfo", CharSet = CharSet.Unicode, ExactSpelling = true)]
    [SupportedOSPlatform("windows")]
    private static extern int NetUserGetInfo(string? servername, string username, int level, out IntPtr bufptr);

    [DllImport("netapi32.dll", EntryPoint = "NetUserDel", CharSet = CharSet.Unicode, ExactSpelling = true)]
    [SupportedOSPlatform("windows")]
    private static extern int NetUserDel(IntPtr servername, string username);

    [DllImport("netapi32.dll", EntryPoint = "NetApiBufferFree", ExactSpelling = true)]
    [SupportedOSPlatform("windows")]
    private static extern int NetApiBufferFree(IntPtr buffer);
}

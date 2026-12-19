using ServerRestore.Core.Verify;

namespace ServerRestore.Cli;

/// <summary>
/// CLI 退出码（设计文档 13 章）。固定的语义：
/// <see cref="Ok"/> 成功/校验一致，<see cref="ArgError"/> 参数或连接错误，
/// <see cref="VerifyFailed"/> 校验 FAIL，<see cref="Guarded"/> 被安全护栏拦截，
/// <see cref="Unverified"/> 完成但存在 UNVERIFIED/人工步，<see cref="Interrupted"/> 中断（可重跑）。
/// <para>
/// 校验结论映射只用 <see cref="From"/>：<b>Unverified 绝不映射成 0</b>，否则"没验成"会被脚本当成"验过了"。
/// </para>
/// </summary>
public static class ExitCodes
{
    public const int Ok = 0;
    public const int ArgError = 1;
    public const int VerifyFailed = 2;
    public const int Guarded = 3;
    public const int Unverified = 4;
    public const int Interrupted = 5;

    /// <summary>
    /// 校验结论 → 退出码：Fail 2、Unverified 4；Pass 与 PassWithNotes 都算"通过"（备注是非阻断的差异记录）。
    /// </summary>
    public static int From(Verdict verdict) => verdict switch
    {
        Verdict.Pass or Verdict.PassWithNotes => Ok,
        Verdict.Fail => VerifyFailed,
        Verdict.Unverified => Unverified,
        _ => ArgError,
    };
}

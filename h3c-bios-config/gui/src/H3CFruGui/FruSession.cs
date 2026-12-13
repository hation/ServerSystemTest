using H3CFruGui.Core;

namespace H3CFruGui;

/// <summary>
/// 连接会话：登录页连接成功时冻结的连接参数（地址/账号/密码/设备号/IPMI 配置），主窗口只读使用。
/// <see cref="Host"/> 为 <see cref="FruArgsBuilder.NormalizeHost"/> 规范化后的值（与备份跨主机校验、凭据 target 一致）。
/// 密码只在进程内存中流转，不落盘（凭据由登录页按勾选写入 <c>ICredentialStore</c>）。
/// </summary>
internal sealed record FruSession(string Host, string User, string Pass, int DeviceId, IpmiOptions Ipmi);

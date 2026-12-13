# FRU GUI 登录页独立 + 共享连接面板（v1.16.0）交付说明

- 日期：2026-12-14
- 分支：`feat/multi-brand-redfish`
- 设计 / 计划：`docs/superpowers/specs/2026-12-13-fru-gui-login-page-design.md`、`docs/superpowers/plans/2026-12-13-fru-gui-login-page.md`
- 基线：1.15.1（部署在 `C:\h3c-fru-gui`）

## 1. 为什么把连接区拆成独立登录页

用户真实窗口 1180×704，主窗口顶部常驻的「连接参数」卡 + 「IPMI 配置」卡 + 备份页「凭据管理」行合计约 230 DIP，
TabMain 内容区实测只剩约 360 DIP——三个列表只能看见 2~3 行、频繁内部滚动。把连接相关控件整体搬到独立登录页后，
主窗口只剩顶部设备条（约 40 DIP）+ 三页签 + 状态栏，内容区增至约 560 DIP（列表至少 4 行可视）。
采用 Config GUI 既有的「登录页 → 内容页」模式，两个工具结构一致。

## 2. 为什么登录页承担 Show 校验

连接成功即代表「能取数据」，所以登录页点连接后先跑一次 `-Action Show`：既探活，又验证设备号有效、
顺带拿到 SN 填到主窗口顶部设备条，进主窗口即有数据。代价是 Show 会耗时，故**失败必须留在登录页**
（不能先 Hide 再报错，否则窗口消失、用户无处看错误），登录页因此自带进度条 / 阶段文字 / 停止 / 日志。

## 3. 为什么抽 `ConnectionPanel` 共享

FRU 与 Config 的连接区控件几乎一致（地址/账号/密码、扫描、设置本机IP、清除登录状态、日志、连接）。
复制 XAML 会立刻产生两份漂移源，故抽到 `shared/gui/ServerTools.Gui.Wpf/ConnectionPanel`，差异**靠属性注入**：
`ShowCredentialButtons`（FRU true / Config false）、`ConnectButtonText`（「连接并查看」/「连接」）、
`RememberCredential`（FRU 代码显式置 false）。事件（Connect/Scan/LocalIp/ClearSession/Log/Save/Delete/
HostCommitted/HostSelectionChanged）由各 app 的登录页各自接线。

## 4. 已知取舍

- Config 登录页「示例与说明」卡可视高度 270 → 200（内容仍可在卡内滚动），保证 1180×704 工作区不裁切；
- FRU 登录页 IPMI 控件行用 `WrapPanel` 兜底：780 宽放不下时换行，靠 `SizeToContent=Height` 自适应，不横向裁切；
- 凭据仍是 `MemoryCredentialStore`（内存态），「保存/删除密码」的实机验收待做；
- 不做 UIA 自动化验收（2026-12-14 用户决定停用），界面由用户手动确认；本次证据 = 构建 + 单测 + 静态核对 + 包内容核对。

## 5. 复用陷阱（下次改面板先看这几条）

1. `ConnectionPanel.RememberCredential` 默认 **true**——FRU 必须在 `LoginWindow` 构造里显式置 false，否则会偷偷存密码；
2. 回填地址请写 `Conn.HostText`，**不要**触发 `HostSelectionChanged`（那是用户手选，会覆盖当前输入/改设备号）；
3. `Conn.SetBusy(true)` 会连带禁用「日志」按钮，运行中要再调 `Conn.SetLogEnabled(true)` 放开（两个 app 的登录页都这么做）。

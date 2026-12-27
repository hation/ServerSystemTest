# 发现页只展示候选 + 探测重试 设计文档

- 日期：2026-12-27
- 状态：待评审
- 范围：`aoto-dev-ops`（GUI 发现页行构建/文案/测试/文档）、`shared/powershell/H3C-Redfish-Lib.ps1`（仅发现探测请求函数）

## 1. 现象与根因

用户反馈（10.0.0.10，中科可控/GreatWall RH5260 V61，Redfish 1.9）：
1. 「发现」页扫 `10.0.0.0/24` 后没有任何勾选，且表格列出 508 行（绝大部分"关闭"）。
2. 要求：发现页只展示能嗅探到的 BMC（候选），嗅探失败的不展示。

排查结论：
- 12:50 / 12:52 两次 GUI 扫描结果 `开放 2，候选 0` → 不是"漏勾选"，而是**候选识别失败**，`10.0.0.10:443/80` 两行只是"端口开放、非 BMC 或认证失败"的非候选行（不可勾选），其余为关闭行。
- 直接用发现组件对 `10.0.0.10/32` 连跑 3 次：2 次识别为 `XorcoreBMC` 候选（root 匿名 200，`Vendor=GreatWall` → 新规则命中 xorcore 厂商文本），1 次失败。根因是发现探测函数 `Invoke-HdmDiscoverRequest` 的 curl 参数 `--connect-timeout 2 --max-time 3`、无 `--ssl-no-revoke`、无重试；该 BMC 的 TLS 会触发 schannel 重协商/吊销检查，偶发 3 秒以上无响应 → 本次请求判失败 → 整个目标不成为候选。实测加 `--ssl-no-revoke` 后 8 次里 7 次 ~120ms 成功；偶发一次超时后重试即可恢复。
- GUI `DiscoverRowBuilder` 把 `scanned` 里每个目标都生成一行（含关闭/失败），导致 508 行噪音。

## 2. 目标 / 非目标

### 目标
- 发现页结果表**只展示候选行**（嗅探成功、可勾选的 BMC）；关闭/未响应/非 BMC/认证失败/被品牌过滤的行不再展示。状态栏仍显示扫描汇总（目标数、主机数、开放数、候选数、用时）与"未发现候选 BMC"排查提示。
- 候选行默认勾选规则不变：`H3C` 与 `XorcoreBMC` 默认勾选，其他品牌候选显示但不勾选。
- 发现探测请求可靠性：对超时/连接类失败做有限重试，并规避 schannel 吊销检查卡顿，使 10.0.0.10 这类 BMC 能被稳定识别。

### 非目标
- 不改 `discover` CLI 的 JSON 契约与 `scanned` 数组内容（CLI 仍输出完整扫描明细，只是 GUI 不再全部展示）。
- 不改安装链路、认证、其他 Redfish 请求的超时参数（仅发现探测函数）。
- 不改变"端口开放但非 BMC/认证失败"的判定语义，只是 GUI 不展示该行。

## 3. 设计

### 3.1 GUI：只展示候选（`Core/Models/DiscoverRowBuilder.cs`）
- `Build(result)`：`scanned` 非空时，先按现有逻辑逐行关联候选，然后**过滤 `IsCandidate == true`** 的行返回；`scanned` 为空（旧 CLI 兼容路径）保持只由 candidates 合成。
- 结果：表格仅出现候选行；候选行的 `StatusText` 仍为"开放"（或沿用现有映射），勾选状态按 `IsAutoSelectedBrand`。
- `DiscoverView.xaml` 副标题补充："结果只展示嗅探成功的 BMC 候选；未响应、端口开放但非 BMC/认证失败的设备不显示。"（`NoCandidateHint` 文案保留，候选 0 时仍提示排查方向。）
- 测试（`DiscoverRowBuilderTests`）：
  - 新增：`scanned` 含 closed/filtered/open-非候选 行 + 1 个候选 → 只返回候选行；
  - 新增：全为非候选 → 返回空列表；
  - 现有"closed/filtered 行不可选"用例改为断言这些行不出现；
  - 既有 H3C/XorcoreBMC 默认勾选、legacy 合成用例保持。

### 3.2 探测可靠性（`shared/powershell/H3C-Redfish-Lib.ps1` 的 `Invoke-HdmDiscoverRequest`）
- curl 参数增加 `--ssl-no-revoke`（规避 schannel 吊销检查在离线/受限网络卡顿），`--max-time` 由 3 调为 4（成功响应实测 ~120ms，仅给偶发慢响应留余量）。
- 失败重试：对 curl 退出码 28（超时）/ 7（连接失败）/ 56（接收失败）最多尝试 3 次，间隔 400ms；其它退出码不重试。全部失败仍返回 `Status = -1`（语义不变）。
- 不改函数签名；只影响发现探测（该函数仅被 `Get-HdmRedfishIdentity` 调用）。
- 共享层改动按约定：`build\Sync-Shared.ps1` + `build\Test-SharedSync.ps1` + `build.ps1 -Target all -Test` 回归。
- 真机验证：对 `10.0.0.10/32` 连续运行发现组件 5 次，要求 5 次均识别 `XorcoreBMC` 候选；`aoto-dev-ops\tests\test-discover-cli.ps1`、`test-hdm-discovery.ps1` 通过。

### 3.3 文档
- `docs/gui-manual.md` 发现页章节：说明结果表只显示候选；扫描汇总与 0 候选提示仍在。
- `VERSION` 1.4.0 → 1.4.1（修复）；重新打包并部署 `C:\aoto-dev-ops-gui`。

## 4. 风险
- 共享库改动影响三 GUI 与 `h3c-bios-config` 的发现链路；重试最多增加 3×4s 单请求耗时，仅作用于 TCP 已开放的目标，整体仍受 `TimeoutSec`（显式范围默认 90s）约束。
- GUI 不再显示"端口开放但非 BMC"行后，排障时需看状态栏汇总（开放 N、候选 M）与提示文案；文档写明。

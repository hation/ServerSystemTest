# 三个 Windows 工具操作耗时重构实施计划

> 目标：降低 FRU / BIOS Config / 批量装机三个 GUI 的「一次操作」端到端耗时。
> 执行方式：subagent-driven（每任务独立实现 + 独立 reviewer），阶段末整体复查。
> 仓库根：`c:\Users\ganxin01\Documents\trae-work\ServerSystemTest`；忽略 `.worktrees`、`bin`、`obj`、`dist`。
> 规则来源：`AGENTS.md`（共享层改动必须回归三个 GUI；加密/持久化/跨层/脚本底层必须独立复审）。

## 0 灰度与开关约定（所有阶段共用）

- 已有开关：`H3C_NO_SESSION_CACHE=1`（`H3C-Redfish-Lib.ps1:1259-1260`）、`H3C_SESSION_CACHE`（`:107`）、`-NoSessionCache`（`:1229`）。
- 本计划新增：`H3C_TIMING=0|1`、`H3C_HTTP_TRANSPORT=curl|http`、`H3C_BIOS_WRITE_RETRY_SLEEP`、`H3C_REBOOT_POLL_INTERVAL_S`、`H3C_PS_SESSION=off`。
- 新增开关一律「默认值 = 现有行为」，环境变量可覆盖；GUI 不新增界面项（除 T1.2 的日志输出）。

## 1 现状与目标

| 耗时来源 | 证据位置 | 占比（定性） | 对应任务 |
| --- | --- | --- | --- |
| 进程创建：一次 FRU 连接 = 1×`powershell.exe` + 5~6×`curl.exe` | `shared\gui\ServerTools.Gui.Core\ProcessRunner.cs:177,213`；`h3c-bios-config\scripts\H3C-Redfish-Lib.ps1:80` | 高（每请求一次进程创建） | T1.3 / T3.1-T3.4 / T4.1-T4.5 |
| 重复登录：FRU 同一次操作内登录两次（Redfish 校验 + 网页登录） | `H3C-FRU.ps1:274,283`；`H3C-Redfish-Lib.ps1:2764,2776,2495,2516,2541` | 中高 | T2.1 / T2.2 |
| 重复读取：BIOS 一键设置三次全量读（预演/快照/写入各起一进程） | `H3CConfigGui\ConfigWindow.xaml.cs:274,329,339-342,647-651`；`H3C-Bios-Snapshot.ps1:594,621` | 中 | T4.4 |
| 固定等待：写后 2s 重试、重启后 10s 轮询（上限 900s） | `H3C-Bios-Snapshot.ps1:591-592,617-618`；`ConfigArgsBuilder.cs:38` | 中（重启场景为绝对大头，且不可压缩） | T1.4 |
| 会话不缓存：H3C 老式网页会话每次新建 cookie jar 并重新 gettoken | `H3C-Redfish-Lib.ps1:2513,2516,2541` | 中 | T2.3 |
| 无观测：只有整进程 `Duration`，无法定位步骤 | `ProcessRunner.cs:100,151,171` | —（阻碍优化） | T1.1 / T1.2 |

目标（用「次数」度量，不用秒）：

- FRU 一次连接：`powershell.exe` 1→1、`curl.exe` 5~6→0（T3）+ 网页登录 2→1（T2）+ 长期 0 次进程创建（T4）。
- BIOS 一键设置：3 进程 → 1 进程（T4.4），全量读 3 次 → 1~2 次。
- 固定等待：可配置，默认值不变；不改变重启轮询语义。

## 2 阶段划分

| 阶段 | 内容 | 独立上线 / 回退边界 | 依赖 |
| --- | --- | --- | --- |
| 一 | 基线埋点 + 低风险启动参数 + 固定等待参数化 | 纯新增日志与可选参数，默认行为不变；revert 单文件即回退 | 无 |
| 二 | 去重复登录 + 网页会话缓存 | 新缓存段可被 `H3C_NO_SESSION_CACHE=1` 整体关闭；回退到阶段一即恢复双登录 | 阶段一（需 T1.1 度量对比） |
| 三 | `curl.exe` → 进程内 HTTP | `H3C_HTTP_TRANSPORT=curl` 一行回退；curl 分支保留至阶段四验收后 | 阶段二（会话对象需在进程内保持） |
| 四 | GUI 常驻 PowerShell 会话 + Config 合并单进程 | `H3C_PS_SESSION=off` 回退到「每动作一进程」；合并流程失败仍回退三进程 | 阶段三（进程内 HTTP 是常驻会话的前提） |

阶段一至三任何一阶段验收通过即可单独发布；阶段四为终点，必须最后做。

## 3 任务表

### 阶段一：基线埋点与低风险开关

**T1.1 ps1 分步耗时埋点**

- 目标：登录 / 每次 HTTP / 写后回读 / 轮询轮次各自有耗时数据，可做前后对比。
- 涉及：`h3c-bios-config\scripts\H3C-Redfish-Lib.ps1:41-94`（`Invoke-CurlRaw`）、`:2495-2565`（`Connect-HdmWeb`）、`:2758`（`Connect-FruSession`）、`H3C-FRU.ps1:126`（`Write-FruProgress`）、`H3C-Bios-Snapshot.ps1:591,617`。
- 改法：①在 Lib 顶部新增 `Write-RfTiming -Step <name> -ElapsedMs <int> [-Extra <hashtable>]`，写 `$env:H3C_TIMING_LOG`（缺省 `%LOCALAPPDATA%\h3c-bios-config\timing.log`）一行 `yyyy-MM-dd HH:mm:ss.fff|step|ms|k=v`，同时 `Write-FruProgress` 加 `type='timer'` 分支写 `progress.jsonl`；②`Invoke-CurlRaw`/`Invoke-CurlWebRaw` 入口 `Stopwatch`，出口记录 `http:<Method> <Path>`、状态码、进程退出码；③`Connect-HDM`/`Connect-HdmWeb`/`Connect-FruSession` 记录 `login:*`；④写后回读与轮询各记录一次 `verify:*`、`reboot:poll#<n>`；⑤`H3C_TIMING=0` 全关。
- 验收：`powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-fru-mock.ps1` → `timing.log` 行数 ≥ 6 且含 `login:` 与 `http:` 两类；`progress.jsonl` 含 `"type":"timer"`。
- 风险/回退：低（只新增写日志）；`H3C_TIMING=0` 或 revert。
- 复审：**必须**（脚本底层 + 落盘路径）。

**T1.2 GUI 侧耗时可见**

- 目标：`ProcessRunner.Duration` 与分步耗时出现在 GUI 日志面板。
- 涉及：`shared\gui\ServerTools.Gui.Core\ProcessRunner.cs:100,151,171`；`H3CFruGui.Core\ProgressScanner.cs:6,23`；三个 GUI 的日志输出点与 `ScriptPaths.cs:35-39`。
- 改法：①`ProcessRunner` 完成时回调追加一行 `耗时 <ms>ms（exit=<code>）`；②`ProgressScanner` 解析 `type=timer` 时回显 `step ms`（不参与进度比例计算，保持单调 0..1 不变）；③Config/aoto 同样接入，aoto 侧走 `AotoDevOpsGui.Core\Cli\PowerShellInvoker.cs:87` 的 `WriteCommandLog`。
- 验收：`build.ps1 -Target shared -Test` + `-Target fru -Test`；实机点一次「读取」→ 日志面板出现总耗时行与 ≥3 条分步行。
- 风险/回退：低（仅展示）。
- 复审：否（并入阶段末整体复查）。

**T1.3 PowerShell 启动参数对齐**

- 目标：去掉启动横幅与交互等待，缩短进程启动与退出。
- 涉及：`ProcessRunner.cs:196-213`（`StartPs1` 构造 `ProcessStartInfo`）。
- 改法：`Arguments` 改为 `-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "{cmd}"`（保持 `-Command` 不变，`-File` 化留给 T4.5）；`Quote`/编码逻辑不动；补单测断言参数序列。
- 验收：`build.ps1 -Target shared -Test -Filter "FullyQualifiedName~ProcessRunner"`；实机各工具一次操作无横幅、无卡顿。
- 风险/回退：低；`-NonInteractive` 可能让脚本内 `Read-Host` 直接失败——FRU 已有 `-Yes` 门控（`H3C-FRU.ps1:269`），验收必须覆盖「无密码调用」路径。
- 复审：否。

**T1.4 固定等待参数化（默认值不变）**

- 目标：把写后 2s×2 与重启 10s 轮询变成可调，便于实测调优。
- 涉及：`H3C-Bios-Snapshot.ps1:591-592,617-618`；`h3c-bios-config\gui\src\H3CConfigGui.Core\ConfigArgsBuilder.cs:38`。
- 改法：脚本新增 `-WriteRetrySleepSec`（默认 2）与 `-RebootPollIntervalSec`（默认 10）参数，环境变量兜底；`ConfigArgsBuilder` 不传即用默认，仅在环境变量存在时透传；`900s` 上限不改。
- 验收：`powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-bios-snapshot.ps1`；实机确认默认参数下轮询间隔仍为 10s。
- 风险/回退：低（默认行为不变）；revert。
- 复审：否。

### 阶段二：去重复登录与会话复用

**T2.1 同进程请求去重**

- 目标：避免同一 ps1 进程内对同一 GET 重复发请求（`Systems/1` 被 `Get-BmcVendor:2636` 与缓存探活各取一次）。
- 涉及：`H3C-Redfish-Lib.ps1:41-94`、`:1260-1300`、`:2613-2675`。
- 改法：在 `Invoke-CurlRaw` 外层加 `$script:HttpGetMemo`（仅 `GET`、仅 200、TTL 0—即进程内永久），键 `Method+Path+Token指纹`；`Get-BmcVendor` 优先读 memo；`-NoMemo` 供写后回读绕过。
- 验收：`test-http-layer.ps1` + `test-brand-detect.ps1` 全绿；`timing.log` 中 `http:GET /redfish/v1/Systems/1` 计数由 2 降为 1。
- 风险/回退：中（缓存陈旧可能导致写后读到旧值，故写路径必须 `-NoMemo`）；revert 单函数。
- 复审：**必须**（影响写后校验正确性）。

**T2.2 FRU 去重复登录**

- 目标：`Connect-HDM` 已建 Redfish 会话后，网页登录不再重复走一遍品牌探测与凭据校验。
- 涉及：`H3C-FRU.ps1:274,283`；`H3C-Redfish-Lib.ps1:2758-2793`、`:2693-2701`、`:2613`。
- 改法：①`Connect-HDM` 结束时置 `$script:HdmSessionReady=$true` 并记录 token 指纹；②`Get-BmcVendor` 在 `HdmSessionReady` 时直接复用 `RfRes`，跳过 `Systems/1` 与 `FruInfo` 的重复探测（探测结果进程内只算一次）；③`Connect-FruSessionLegacy` 在 `HdmSessionReady` 且同 host+user 时跳过重复的凭据校验调用；网页登录本身保留（登录失败仍回退 Redfish，语义不变）。
- 验收：`test-fru.ps1` + `test-connect-cache.ps1`；实测 `timing.log` 中 `login:redfish` 1 次、`login:web` 1 次（原 2+2）；品牌识别文本不变。
- 风险/回退：中（跳过探测可能漏掉 `Xorcore` 判定）；保留 `-FullDetect` 强制全探测开关，revert 两组 if。
- 复审：**必须**。

**T2.3 H3C 网页会话缓存**

- 目标：网页 cookie + CSRF 复用，命中则跳过 `gettoken` + `/api/secure_session`。
- 涉及：`H3C-Redfish-Lib.ps1:96-155`（存储层）、`:2495-2565`（`Connect-HdmWeb`）、`:102-113`（路径）、`:1259-1260`（开关）。
- 改法：①`sessions.json` 条目新增 `web = { cookieJarDpapi, csrfDpapi, expiresUtc }`，与现有 token 条目同 key `<host[:port]>|<user>`；②cookie jar 内容用 `SecretProtector` 等价 DPAPI（CurrentUser）加密后以 Base64 落盘，使用前解密到 `%TEMP%` 临时 jar 并在 `finally` 删除；③命中后先做 1 次轻量探活 `GET /api/session_info`（或等价只读路由），200 且非登录页才复用，否则全量重登；④`-NoSessionCache`/`H3C_NO_SESSION_CACHE=1` 同时禁用 token 与 web 段。
- 验收：`test-session-cache.ps1` + `test-session-cache-script.ps1`；二次连接 `timing.log` 中无 `gettoken`/`secure_session` 行；`sessions.json` 中不出现 `password`/明文 cookie 字符串（可用 grep 断言）。
- 风险/回退：中高（凭据持久化）；`H3C_NO_SESSION_CACHE=1` 一行回退。
- 复审：**必须**（加密 + 持久化）。

**T2.4 缓存失效判定、过期与多账号隔离**

- 目标：缓存不产生跨账号串权限、不无限增长、失败可自愈。
- 涉及：`H3C-Redfish-Lib.ps1:96-155`、`:1338,1390`（写入点）、`:2560-2565`（失败清理）。
- 改法：①TTL：token 沿用现值，web 段 TTL 取 20 分钟且 `expiresUtc` 到期即删；②失效判定：401/403、响应含登录页特征（`/api/gettoken` 重定向、HTML `<html`）、CSRF 校验失败 → 删除该条目并重登一次（只重试一次，防死循环）；③隔离：key 必须含 user，登录用户变化即视为不同条目；④容量上限沿用 20 条 LRU，`.corrupt-` 备份逻辑复用；⑤补单测覆盖「过期 / 401 / 登录页 / 换账号」四种输入。
- 验收：`build.ps1 -Target shared -Test -Filter "FullyQualifiedName~Session"` + `h3c-bios-config\tests\test-session-cache.ps1`；构造过期条目后连接成功且日志出现一次「缓存失效，重新登录」。
- 风险/回退：中（安全边界）；`H3C_NO_SESSION_CACHE=1`。
- 复审：**必须**（安全）。

### 阶段三：`curl.exe` → 进程内 HTTP

**T3.1 传输层抽象与灰度开关**

- 目标：一条开关切换 curl / 进程内实现，两条路径可并行对比。
- 涉及：`H3C-Redfish-Lib.ps1:41-94`（`Invoke-CurlRaw`）、`:80`、web 侧 `Invoke-CurlWebRaw`。
- 改法：①保留 `Invoke-CurlRaw` 签名与返回结构 `{Status,Body,Headers}` 不变；②函数体内按 `$script:HttpTransport`（来自 `H3C_HTTP_TRANSPORT`，默认 `curl`）分派到 `Invoke-CurlRawLegacy` / `Invoke-HttpRaw`；③两实现返回完全同构对象，调用方零改动。
- 验收：`test-http-layer.ps1` 对两种 transport 各跑一遍（参数化），全绿。
- 风险/回退：低（默认仍 curl）；`H3C_HTTP_TRANSPORT=curl`。
- 复审：**必须**（跨层接口）。

**T3.2 `Invoke-HttpRaw` 进程内实现（兼容点逐项对齐）**

- 目标：用 `System.Net.Http.HttpClient`（PS 5.1 可加载 `System.Net.Http`）复刻 curl 行为。
- 涉及：新增函数于 `H3C-Redfish-Lib.ps1`（紧随 `Invoke-CurlRaw` 之后），参照 `:54-70` 的参数清单。
- 改法：①`-sk` → `ServerCertificateCustomValidationCallback = { $true }`；②`--noproxy *` → `UseProxy=$false` 且显式 `Proxy=$null`（避免继承系统代理）；③`--connect-timeout 10 --max-time 30` → `ConnectTimeout`（用 `HttpClientHandler`/`SocketsHttpHandler`）+ `CancellationTokenSource(30s)`，超时统一返回 `Status=-1` 且 Body 为错误文本（与原语义一致）；④`-D` → 取 `response.Headers`/`Content.Headers` 拼成 `K: V` 文本（保持 `If-Match`/`ETag` 原样含引号，这正是 `:66-69` 用临时文件的根因，进程内天然无引号丢失）；⑤body：请求 `UTF8Encoding($false)` 字节直写，响应按 UTF-8 读取（与原 `:61,86` 一致），不做 BOM 添加；⑥`--http1.1` → `Version=1.1`、`VersionPolicy=RequestVersionExact`；⑦重定向：`AllowAutoRedirect=$false`（原 curl 未加 `-L`，保持不跟随）。
- 验收：`test-http-layer.ps1` 覆盖自签证书 + 中文 body + `If-Match` + 30s 超时 + 404/401 + 重定向不跟随；与 curl 分支逐项 diff 结果一致。
- 风险/回退：中高（写路径）；开关回 curl。
- 复审：**必须**。

**T3.3 Web 会话传输内化**

- 目标：老式 H3C 网页会话不再依赖 `curl` 的 cookie jar 文件。
- 涉及：`Invoke-CurlWebRaw`、`H3C-Redfish-Lib.ps1:2513`（jar）、`:2541`（表单 POST）。
- 改法：①`Invoke-HttpWebRaw` 用 `CookieContainer` 持有会话 cookie；`-Anonymous`/`-NoCsrf`/`-Form` 语义保留；②CSRF 头拼装逻辑复用；③与 T2.3 的持久化衔接：序列化 `CookieContainer` 时再用 DPAPI，格式变化需同步 `sessions.json` 版本号 +1 并向后兼容旧条目。
- 验收：`test-session-cache*.ps1` + mock 服务器登录用例；transport=http 时 `%TEMP%` 下不再产生 `h3c-web-cookies-*.txt`。
- 风险/回退：中；`H3C_HTTP_TRANSPORT=curl`。
- 复审：**必须**（加密格式变更 + 会话）。

**T3.4 对等性验证与默认切换**

- 目标：把默认 transport 切到 `http`，保留 curl 兜底一个版本。
- 涉及：`$script:HttpTransport` 默认值。
- 改法：①默认值改 `http`；②`H3C_HTTP_TRANSPORT=curl` 保留至少一个发布周期；③在 `timing.log` 写一行 `transport=http` 便于运维确认。
- 验收：`h3c-bios-config\tests\run-all.ps1` 全绿；实机 FRU 读 + 改 + Config 预演 + aoto discover 全部通过；`timing.log` 中 `transport=http` 且无 `curl` 失败行。
- 风险/回退：中；一行回退。
- 复审：否（并入阶段末整体复查）。

### 阶段四：常驻会话与流程合并（最后做）

**T4.1 常驻会话协议设计**

- 目标：把「执行一次 ps1 action」变成「向长驻进程发一条命令」。
- 涉及：新增设计说明（写入本文件附录或 `docs\` 下设计稿）；对端实现落 `shared\gui\ServerTools.Gui.Core`（跨层接口）。
- 改法（协议必须确定）：①传输：命名管道 `\\.\pipe\server-tools-ps-<pid>-<guid>`，BOM-less UTF-8，JSON Lines 一行一消息；②请求 `{id,action,args,timeoutMs}`，响应 `{id,ok,code,resultPath,error}`，进度事件 `{id,type:'stage'|'timer',stage,data}`；③会话与主机绑定：进程由 GUI 按 `host+user` 启动一个（连接成功后才跨动作复用），切换主机即重建；④超时：GUI 侧 `timeoutMs` 未收到响应 → 发送 `cancel`，再 5s 无响应则 `Kill` 整进程树并标记会话失效；⑤崩溃/失效：读端 EOF 或退出码非 0 → 丢弃会话、下一次动作自动冷启动（对调用方透明）；⑥会话过期：ps1 侧检测 401/登录页 → 主动内部重登一次，失败则返回 `code=EBADSESSION`，GUI 冷启动；⑦清理：GUI 退出、切换主机、`AppDomain` 卸载时发 `{action:'close'}`，随后 `WaitForExit(3000)` 强杀；启动时扫描同名管道残留。
- 验收：协议文档评审通过 + 桩测试（回放固定 JSON）覆盖「正常/超时/崩溃/过期/关闭」五条分支。
- 风险/回退：中（纯设计 + 桩，无生产路径变更）。
- 复审：**必须**（跨层接口）。

**T4.2 常驻 worker 实现（ps1 侧）**

- 目标：一个 `powershell.exe` 存活期间服务多个 action，只登录一次。
- 涉及：新增 `h3c-bios-config\scripts\Session-Host.ps1`（或 `shared\powershell\` 下按 `build\Sync-Shared.ps1` 规则放置，需同步 aoto vendor 副本）。
- 改法：①主循环 `while`：读一行 JSON → 分派到 `H3C-FRU.ps1`/`H3C-Bios-Snapshot.ps1`/`H3C-Bios-Config.ps1` 的内部函数（不是新进程）；②登录态保存在脚本作用域（`$script:Token`/`$script:CsrfToken`/`$script:Base`），跨 action 复用；③`-OutDir`/`-Json` 契约不变（result.json 仍是 GUI 唯一结论来源）；④异常必须捕获后回写 `{ok:false}`，绝不让 host 退出；⑤`Write-FruProgress` 的 stage 事件透传为管道消息。
- 验收：`test-fru.ps1`/`test-config-apply.ps1` 走 host 模式跑一遍；同一会话连续 3 个 action，`timing.log` 中 `login:*` 只出现 1 次。
- 风险/回退：中高（脚本底层）；`H3C_PS_SESSION=off` 保持旧路径。
- 复审：**必须**（脚本底层）。

**T4.3 GUI 侧会话客户端与生命周期**

- 目标：`ProcessRunner.StartPs1` 之外新增 `PowerShellSession`，按需常驻、可靠回收。
- 涉及：`shared\gui\ServerTools.Gui.Core\ProcessRunner.cs:177-213`（复用 `ProcessStartInfo` 构造，保留 `-NoLogo -NoProfile -NonInteractive`）；三 GUI 的调用点。
- 改法：①`PowerShellSession : IAsyncDisposable`，懒启动（首次 action 才起进程）；②内置 `H3C_PS_SESSION=off` 时退化为「每 action 一进程」，调用方接口不变；③所有调用点改走 `IPsExecutor` 接口（`RunOnce` / `Session` 两种实现），便于单测注入假实现；④GUI `OnExit` 与 `deploy.ps1` 的占用检测需能识别常驻进程名（沿用 `powershell.exe`，靠命令行参数区分）。
- 验收：`build.ps1 -Target shared -Test`；关闭 GUI 后任务管理器无残留 `powershell.exe`（命令行含 `Session-Host.ps1`）；异常退出后重启可自愈。
- 风险/回退：中；`H3C_PS_SESSION=off`。
- 复审：**必须**（跨层接口）。

**T4.4 Config 一键设置合并单进程**

- 目标：预演 / 快照 / 写入 三段共用一次连接。
- 涉及：`H3CConfigGui\ConfigWindow.xaml.cs:274,329,339-342,647-651`；`ConfigArgsBuilder.cs`；`H3C-Bios-Snapshot.ps1:594,621`。
- 改法：①保留「必须先预演且签名一致」门控（`:310-316`）与快照失败即中止（`:330-334`）语义；②新增 `ConfigScript` 的 `-Action apply-with-snapshot`（或 host 模式下一次调用三阶段），在同一次连接内完成快照与写入；③`progress.jsonl` 的 stage 序列保持 `preview→snapshot→write→verify` 不变，GUI 进度条不动；④结果解析仍读同一份 `result.json`（`ConfigResultParser`），字段不变。
- 验收：`test-config-apply.ps1` + `test-config-preview.ps1`；实机一键设置（不重启 / 重启各一次）；日志显示进程数 3→1、全量读 3→1。
- 风险/回退：中高（硬件写路径）；保留三进程分支，环境变量回退。
- 复审：**必须**（硬件写 + 脚本）。

**T4.5 `StartPs1` 由 `-Command` 改 `-File`**

- 目标：消除命令行拼装与引号转义风险，与 aoto 现有做法对齐。
- 涉及：`ProcessRunner.cs:177-213`；对齐参考 `aoto-dev-ops\gui\src\AotoDevOpsGui.Core\Cli\PowerShellInvoker.cs:71-98,109-140`。
- 改法：①`StartPs1` 改为写临时 `run.ps1`（UTF-8 with BOM，`RestrictFileToCurrentUser` 同 aoto）后 `-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File <tmp>`；②退出码与 stdout/stderr 重定向语义不变；③临时目录在进程结束后删除（`finally`），异常也不残留；④保留一个发布周期的 `-Command` 兜底开关。
- 验收：`build.ps1 -Target shared -Test -Filter "FullyQualifiedName~ProcessRunner"`；三个 GUI 各跑一次操作；`%TEMP%` 无残留 `run.ps1`。
- 风险/回退：中；开关回 `-Command`。
- 复审：**必须**（脚本执行入口）。

### 阶段四执行记录（2026-12-17）

| 任务 | 状态 | 落地内容与验证 |
| --- | --- | --- |
| T4.1 | 已完成 | 协议定稿见 `docs\superpowers\specs\2026-12-17-ps-session-protocol-design.md`；常量在 `Session\SessionMessages.cs` 并被 `SessionProtocolTests.Protocol_ConstantsArePinned` 钉死；桩测试覆盖正常/超时/崩溃/过期/关闭。独立复审通过。 |
| T4.2 | 已完成 | `h3c-bios-config\scripts\Session-Host.ps1`（`Get-PsiVerbSpec` 为动词表唯一权威）+ `tests\test-session-host.ps1`（已登记 `run-all.ps1`）。独立复审通过。 |
| T4.3 | 已完成 | `Session\*`（`PowerShellSession`/`NamedPipeSessionTransport`/`SessionLineRouter`/`OrphanSessionLog`/`OrphanWorkerRegistry`/`OrphanSessionCleaner`）+ `Ps\*`（`IPsExecutor`/`ProcessPsExecutor`/`SessionPsExecutor`/`PsExecutorFactory`/`PsOutcomeMapper`）+ 两 GUI 接线（`PsExecutorHost`，FRU 含 `ResetSession`）。**④已完成**：`tools\dev\deploy.ps1` 新增 `Get-SessionWorkers`（`Get-CimInstance` 筛命令行含 `Session-Host.ps1` 的 `powershell.exe`）、2b 段残留提示、`-Force` 只在「原 GUI 已不在」时强杀、`-DryRun` 干跑；该脚本顺带按规约规范为 UTF-8 BOM + 全 CRLF。**⑦已完成**：GUI 首个动作前 `EnsureStartupCleanup()` 扫 `\\.\pipe\server-tools-ps-<guiPid>-*` + 清登记表，FRU 切连接时先 `Dispose` 再 `Cleanup`。**与设计稿的偏离**：孤儿识别用自有登记表 `<exe>\logs\session-workers.jsonl` 替代「扫进程命令行」，并加 PID 复用闸（`StartedUtc` 与 `Process.StartTime` 比对、容差 60s；取不到启动时间/属主未知一律不杀），符合「宁可不杀」。独立复审 1 轮 FAIL（2 个 P1 误杀）→ 修复 → 复核 PASS-WITH-NITS。 |
| T4.4 | **经用户确认跳过** | 目标指标已由 T4.3（preview/snapshot/apply 共用同一常驻 worker，进程数 3→1、登录 1 次）与 T2.1（`Invoke-CurlRaw` 进程内 GET 去重）达成；剩余收益仅一次命名管道往返，却需新增复合动作（改 3 个 ps1 + `PsVerbs` 9→10 + ArgsBuilder + Apply_Click + 3 套测试）。**验收口径据此修正**：原「全量读 3→1」不作要求（现状仍是段内三次 `RunScriptAsync`，但共用会话与 GET 去重缓存）。 |
| T4.5 | 已完成 | `ProcessRunner.StartPs1` 改 `-File` 执行临时 `run.ps1`（UTF-8 BOM + 仅当前用户 ACL），**参数经环境变量 `H3C_PS_ARGS` 传递、不落盘**（各调用点参数含明文 `-Pass`，写进 run.ps1 会违反 §4）；run.ps1 在 `Invoke-Expression` 前清空该变量；`H3C_PS_START=command` 回退内联 `-Command`；临时目录四条路径清理 + 24h 陈旧目录一次性清扫。独立复审 + 两轮修复复核通过。 |

阶段四收尾（两轮整支复查 + 三轮修复复核）后全量回归：`build.ps1 -Target all -Test` → 9/9 工程成功、退出码 0（Core 336 / FRU 214 / Config 86 / aoto 218，全通过 0 失败）。T4.3 的 ④⑦ 补齐后再次全量：Core 353 / FRU 214 / Config 86 / aoto 218，0 失败；`deploy.ps1 -Target fru -DryRun` 退出码 0 且未复制任何文件。

**遗留待办（不阻塞开发，实机/发布前处理）**

1. **默认 `transport=http` 尚未实机验证**（阶段三验收项）：实机前先用 `H3C_PS_SESSION=off` + `H3C_HTTP_TRANSPORT=curl` 做「同功能旧路径」对照。
2. **T4.5 的 `-File` + `%TEMP%` 执行路径**在启用 AppLocker/WDAC 脚本规则的机种可能被拒（`-ExecutionPolicy Bypass` 绕不过 AppLocker），且是 AMSI/EDR 高分特征；受限环境需 `H3C_PS_START=command`，或发布说明写明回退方式。
3. 命名管道未校验客户端 PID 所属用户（设计稿 §1.3 要求，当前依赖管道 DACL 兜底）。
4. 登录页（`H3CFruGui\LoginWindow`、`H3CConfigGui\LoginWindow`/`ConfigWindow`）的停止/超时文案仍是多行重复，与主窗口已完成的去重不一致。
5. `Ps\PsOutcomeMapper.cs` 的 `DescribeFailure`/`ShouldRecreateSession`/`IsMissingResult` 目前无生产调用方（仅测试引用），待接线或删除。
6. 会话单飞：一次 `fru.List` 会让后续动作排队（已在 GUI 侧以 `IsDeviceListRefreshing` 拦截并提示）。
7. 孤儿清理的边界（实测需真机确认）：`deploy.ps1` 的 CIM 命令行匹配是启发式（外层 shell 命令文本含 `Session-Host.ps1` 会被误列），且 `Get-SessionWorkers` 尚未在真实 worker 上验证（部署目录当前是旧包，没有 `Session-Host.ps1`）；登记表按 exe 目录分文件，跨目录（`bin\Debug` 调试跑 vs `C:\h3c-*-gui` 部署跑）的残留只能靠 `deploy.ps1` 兜底；登记表无跨进程锁（两实例并发 `Register`/`Unregister` 可能丢记录，后果只是漏清理、不会误杀）；`PsExecutorFactory.Dispose` 为顺序调用、无 `try/finally`，若 `_inner.Dispose()` 抛异常则会话不释放、登记不剔除（异常路径，概率极低）。

## 4 回归与验收

| 阶段 | 必跑命令 | 说明 |
| --- | --- | --- |
| 一 | `build.ps1 -Target shared -Test`；`-Target fru -Test`；`h3c-bios-config\tests\run-all.ps1` | 一阶段全跑一次建立基线 |
| 二 | `-Target fru -Test -Filter "FullyQualifiedName~Session"`；`h3c-bios-config\tests\test-session-cache.ps1`、`test-session-cache-script.ps1`、`test-connect-cache.ps1` | 加密/持久化必须独立复审 |
| 三 | `h3c-bios-config\tests\run-all.ps1`（含 `test-http-layer.ps1`、`test-multibrand-fru.ps1`、`test-multibrand-snapshot.ps1`） | mock 服务器 `Mock-Redfish-Server.ps1` 覆盖各品牌分支 |
| 四 | `build.ps1 -Target all -Test`；`run-all.ps1`；打包 `pack-gui.ps1`/`pack-config-gui.ps1`/`aoto-dev-ops\gui\pack-gui.ps1` + `tools\dev\deploy.ps1 -Target ...` | 共享层改动必须回归三个 GUI |

实机验证清单（每阶段末，H3C 真机 1 台）：

- [ ] FRU 读取（产品/主板/机箱三项）成功，品牌提示与改造前一致。
- [ ] FRU「修改 FRU → 提交修改」改一个非关键字段（如 AssetTag），回读校验通过；`timing.log` 中 `login:*` 次数符合预期。
- [ ] Config 预演成功；一键设置（不重启）成功且快照文件生成。
- [ ] Config 一键设置（重启）成功，轮询间隔仍为 10s。
- [ ] 错口令 / 断网 / 强杀进程后再操作：报错文案不劣化，无残留进程。
- [ ] aoto 单机 `discover` + 一次部署 smoke。

品牌分支覆盖（`bios-profiles` 实测存在：`h3c.map.json`、`xorcore.*`、`dell/hpe/huawei/inspur/lenovo` 的 `.fru.json`/`.map.json`）：

- H3C `Web` 模式（缓存命中 / 未命中两路）、H3C `Redfish` 回退、`Xorcore`（FruInfo）、`RedfishStandard`/`RedfishOem`（Dell/HPE/Huawei/Lenovo）。mock 必须全覆盖，实机至少 H3C 一种。

## 5 风险清单

1. **硬件写操作幂等性**：任何缓存/合并都不得跳过写后回读（`H3C-FRU.ps1:687`、`H3C-Bios-Snapshot.ps1:594`）；T2.1 的 GET memo 必须对写后回读强制 bypass，否则会「校验通过但实际没写」。
2. **会话复用导致跨账号串权限**：缓存 key 必须含 `host+user`；切换账号/主机必须重建会话；T2.4 补「换账号」用例，禁止跨条目回退匹配。
3. **常驻进程残留**：GUI 崩溃 / 强杀会让 `powershell.exe` 活着占凭据；T4.3 必须实现 close→等待→强杀三段，并在启动时清理同名管道残留；`deploy.ps1` 占用检测需能识别。（已落地：`Session\OrphanSessionCleaner` + `OrphanWorkerRegistry` 做启动清理与 PID 复用闸，`deploy.ps1` 的 `Get-SessionWorkers` 做部署前探测与 `-Force` 强杀。）
4. **打包后脚本与 GUI 版本漂移**：`aoto-dev-ops\vendor\H3C-Redfish-Lib.ps1` 与 `h3c-bios-config\scripts` 已是两副本；改 Lib 必须同步两侧并跑 `build\Test-SharedSync.ps1`，否则先改 GUI 后发脚本会出现「协议不匹配」。
5. **杀毒软件拦截长驻 PowerShell**：企业环境下长时间存活的 `powershell.exe` 易被判可疑；T4.2/T4.3 必须提供 `H3C_PS_SESSION=off` 回退，并在启动失败时自动降级为一次性进程而非报错。
6. **超时语义漂移**：curl `--max-time 30` 与 `HttpClient` 取消不完全等价（前者含连接+传输）；T3.2 必须让 `Status=-1` 的错误文本和调用方判断保持一致，避免把超时误判成 4xx。
7. **性能回退**：常驻会话若在空闲时持有 token 过期，首次动作会「先失败再重登」，可能比冷启动更慢；T4.1 需在空闲超时后主动关闭会话。

## 6 不做什么（本次范围外）

- 不改 BIOS 写入判定逻辑、`result.json` 结构、`progress.jsonl` 的 stage 名称与进度映射。
- 不改任何 UI 布局/控件（仅日志文本追加）。
- 不压缩重启后的轮询总时长上限（900s），不改「重启=是」的语义。
- 不动 `.worktrees\**`、`archive\`、`firpe-cleaner-native`、`sds-*` 等无关模块。
- 不引入第三方 HTTP 库（仅用 .NET 自带 `System.Net.Http`）；不引入 PowerShell 模块依赖。
- 不做并行/多机并发优化（属于另一议题）。
- 不升级 `VERSION`、不改打包脚本本身（仅调用）。

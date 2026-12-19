# 常驻 PowerShell 会话协议设计（T4.1）

> 计划来源：`docs/superpowers/plans/2026-12-15-tool-latency-refactor.md` 阶段四（T4.1 / T4.2 / T4.3）。
> 本文只定「线格式 + 消息模型 + 状态判定」，不实现命名管道运行时（那是 T4.3），也不改 ps1（那是 T4.2）。
> 落地代码：`shared/gui/ServerTools.Gui.Core/Session/`（`SessionMessages.cs`、`SessionJsonLines.cs`、`SessionStateMachine.cs`），
> 桩测试：`shared/gui/ServerTools.Gui.Core.Tests/SessionProtocolTests.cs`。

## 0. 目标与边界

**目标**：把「执行一次 ps1 action」从「起一个新进程 + 冷登录 + 跑完退出」变成「向长驻 worker 发一条命令」，
省掉每次动作的进程启动（约 300–600ms）与网页登录（约 1–3s）。

前置条件（阶段一/二/三已完成，本阶段直接复用，不重复造）：

| 已有能力 | 位置 | T4.1 如何使用 |
| --- | --- | --- |
| `ProcessRunner.StartPs1` 的统一 `powershell.exe` 启动参数与耗时埋点 | `shared/gui/ServerTools.Gui.Core/ProcessRunner.cs` | T4.3 起 worker 时复用它构造 `ProcessStartInfo`（只加一个参数），不另写一套 |
| 进程内 `HttpClient` 传输（`H3C_HTTP_TRANSPORT=http`，`curl` 为回退） | `h3c-bios-config/scripts/*.ps1` | worker 内部跑动作时沿用同一开关，协议层不感知 |
| `Write-RfTiming` 分步耗时埋点 | 同上 | 转成 `type="timer"` 进度事件推送（`progress.jsonl` 照旧写） |
| 会话缓存（CookieContainer 复用） | 同上 | worker 自然获得「跨动作复用登录态」，这正是本阶段收益来源 |
| `result.json` / `progress.jsonl` 契约 | 各工具 `*-Gui.Core` 解析器 | **完全不变**（见 §7） |

**边界**：本阶段**不**把 ps1 改造成常驻（T4.2）、不接真实管道与进程生命周期（T4.3）、不改三个 GUI 的 UI。

## 1. 传输：命名管道

### 1.1 管道命名

```
\\.\pipe\server-tools-ps-<pid>-<guid>
```

- `<pid>`：**GUI 进程**的 PID（不是 worker 的）。
  理由有两条，都必须在实现里守住：
  1. 管道名要在 `Process.Start` **之前**确定——GUI 是服务端、worker 是客户端（见 §1.2），启动前拿不到 worker PID；
  2. 只有带上 GUI PID，`§1.4` 的启动扫描才能准确区分「我上次崩溃留下的孤儿 worker」和「另一个 GUI 实例正在用的 worker」。
- `<guid>`：每会话一个 `Guid`，格式 `N`（32 位小写十六进制，无连字符），**不可预测**——它同时是弱化的访问凭据。
- 代码：GUI 侧调 `SessionProtocol.BuildPipeName(int guiProcessId, Guid sessionId)`，它返回的是**不含 `\\.\pipe\` 前缀的裸名**
  （`server-tools-ps-<pid>-<guid>`）；worker 侧把 `-SessionPipe` 收到的裸名**原样**交给 `NamedPipeClientStream`
  （该构造函数会自动补 `\\.\pipe\` 前缀）。两侧都**不得自行拼接前缀**——ps1 调不到 C# 方法，
  所以这里的一致性是「同一个裸名原样转交」，不是「引用同一份代码」。

### 1.2 谁是服务端（关键决策）

**GUI = 服务端（`NamedPipeServerStream`），ps1 worker = 客户端（`NamedPipeClientStream`）。**

| 备选 | 否决理由 |
| --- | --- |
| worker 建 server、GUI 去连 | GUI 必须等 worker 打印出管道名才能连，多一次带外握手；worker 崩溃时 GUI 侧只剩「连接被拒」，无法区分「还没起来」与「已死」 |
| 两个匿名管道模拟双向流 | 需要两套命名与清理逻辑，且 `.NET` 的 `AnonymousPipeServerStream` 不支持跨进程按名复用 |
| TCP 回环 | 需要挑端口、过防火墙、且端口可被本机其它进程抢注 |

服务端放在 GUI 的另一个好处：**连接成功**是唯一可信的「worker 已就绪」信号（替代读 stdout 等提示符）。

约束（T4.3 实现）：`maxNumberOfServerInstances = 1`、`PipeDirection.InOut`、`PipeTransmissionMode.Byte`（JSON Lines 自己切行，不依赖消息模式）。

### 1.3 ACL 约束

`NamedPipeServerStream` 默认 DACL 允许本机任意用户连接，必须显式收紧：

```csharp
var security = new PipeSecurity();
var current = WindowsIdentity.GetCurrent().User!;
security.AddAccessRule(new PipeAccessRule(current, PipeAccessRights.FullControl, AccessControlType.Allow));
// 显式拒绝远程：即使将来默认策略放宽，也不允许跨机器写入本会话
security.AddAccessRule(new PipeAccessRule(
    new SecurityIdentifier(WellKnownSidType.NetworkSid, null),
    PipeAccessRights.FullControl, AccessControlType.Deny));
```

- 只授予**当前用户** `FullControl`；不授予 `Everyone` / `Authenticated Users`。
- 不授予 `NetworkSid`（显式 Deny）。
- GUI 侧接受连接后应校验客户端 PID 的所属用户与自身一致（`GetNamedPipeClientProcessId` + `OpenProcess` 取 token 用户），
  不一致立即断开——管道名不可猜测是最外层防护，不是唯一防护。

### 1.4 残留清理

管道对象本身**随句柄消失而消失**（进程退出即无残留），真正会残留的是**worker 进程**（GUI 崩溃时没来得及发 `close`）。策略：

1. GUI 启动（以及切换主机时重建会话前）扫描 `\\.\pipe\` 下匹配 `server-tools-ps-*` 的名称；
   **对名字里 PID 等于本进程 PID 的**，说明是上次同 PID 崩溃留下的（PID 复用），名称里的 GUID 不可能有活着的服务端——记一行日志后按 §7 的清理流程处理。
2. 按命令行找孤儿 worker：`Get-CimInstance Win32_Process` 过滤 `Name='powershell.exe'` 且 `CommandLine` 同时含 `Session-Host.ps1`、
   `-SessionPipe server-tools-ps-<某个 pid>-<guid>`；其 `<pid>` ≠ 本进程 PID → 视为其他实例或历史残留：
   - 目标 worker 的父进程已不存在 → `Kill(entireProcessTree: true)`；
   - 父进程存在且是别的 GUI → **不动**。
3. 清理失败（权限/进程已退出）只记日志，**不阻断启动**。

## 2. 消息 schema

所有消息都是**单个 JSON 对象**。字段名精确（区分大小写），空值字段整字段省略。

### 2.1 请求 `Request`（GUI → worker）

| 字段 | 类型 | 必填 | 语义 |
| --- | --- | --- | --- |
| `id` | string | 是 | 1..64 字符，仅 `[A-Za-z0-9_-]`。GUI 生成（`Guid.ToString("N")`），用于关联进度事件与响应；`cancel` 复用被取消动作的 `id` |
| `action` | string | 是 | 动作名，见下方动作表；`cancel` / `close` 为保留值 |
| `args` | object | 否 | 动作参数；缺省 = 无参数。**必须是对象**，数组/标量判 `EBADREQ` |
| `timeoutMs` | int | 否 | 动作超时（毫秒）。缺省或 `0` = `SessionProtocol.DefaultTimeoutMs`（120000）；范围 `0..1800000`，越界判 `EBADREQ` |

动作名形如 `<工具>.<动词>`。**动词必须是既有 ps1 的 `-Action` 取值，逐字一致**（T4.2 只做转发，不新增动词）；
唯一例外是 `bios.ListCatalog`——它映射到独立开关 `-ListCatalog`，而不是 `-Action` 的取值。逐个核对脚本参数块后得到：

| 前缀 | 协议动词（`action` 点号后的部分） | 映射到的真实参数 | 出处（已核对） |
| --- | --- | --- | --- |
| `fru.` | `Show`、`Set`、`List`、`Interactive` | `-Action Show` / `-Action Set` / `-Action List` / `-Action Interactive`；`Set` 还需配套 `-Set <string[]>` 等参数 | `H3C-FRU.ps1:41` 的 `[ValidateSet('Show', 'Set', 'Interactive', 'List')][string]$Action = 'Show'` |
| `bios.` | `Preview`、`Apply` | `-Action Preview` / `-Action Apply` | `H3C-Config.ps1:38` 的 `[ValidateSet('Preview', 'Apply')][string]$Action = 'Preview'` |
| `bios.` | `ListCatalog`（**例外，不属 `-Action`**） | 独立开关 `-ListCatalog`（离线列出目录，不连主机、不需 `-Base`） | `H3C-Config.ps1:58` 的 `[switch]$ListCatalog` |
| `snapshot.` | `Snapshot`、`Restore`、`Verify` | `-Action Snapshot` / `-Action Restore` / `-Action Verify` | `H3C-Bios-Snapshot.ps1:34` 的 `[ValidateSet('Snapshot', 'Restore', 'Verify')][string]$Action = 'Snapshot'` |
| `aoto.` | 以 `aoto-dev-ops/scripts` 各脚本的 `-Action` 为准（已核实 `Bat-BmcAccount.ps1` 的 `EnsureOps`，其余脚本 T4.2 落地时补全） | 对应脚本的 `-Action` | `aoto-dev-ops/scripts/*.ps1` |

关于上表的两点约束（T4.2 必须遵守）：

- `bios.ListCatalog` 走的是 `H3C-Config.ps1` 里 `if ($ListCatalog) { …; exit 0 }` 的**独立分支**：会话模式下 worker 不能 `exit`，
  必须把它改成调用内部函数并返回响应；协议上它仍然占用一个 `id`、照常回 `Response`（`resultPath` 可为空）。
- `fru.Interactive` **在会话模式下不可用**：交互模式靠控制台 stdin 读人输入，而管道上行只有 JSON 行、没有 stdin 语义，
  一旦派发就会静默挂到 `timeoutMs` 才失败。需要交互时 GUI 必须退回 `H3C_PS_SESSION=off` 的冷启动路径（见 §8）。

另有两个与工具无关的保留值：`cancel`、`close`。
完整动词表由 T4.2 在 `Session-Host.ps1` 的动作分派表里落地——**协议层不校验动词**，
未知动词由 worker 回 `EBADREQ`，这样新增脚本不必先改共享库。

示例行（一行，无换行）：

```json
{"id":"9f2c4d1e8b7a4c3f9d0e1a2b3c4d5e6f","action":"fru.Set","args":{"base":"10.1.2.3","user":"admin","deviceId":"1","set":["AssetTag=A001"]},"timeoutMs":120000}
```

### 2.2 响应 `Response`（worker → GUI，一条请求恰好一条）

| 字段 | 类型 | 必填 | 语义 |
| --- | --- | --- | --- |
| `id` | string | 是 | 对应请求的 `id` |
| `ok` | bool | 是 | **协议层**是否成功。`true` 不代表业务成功——业务结论只看 `result.json`（§7） |
| `code` | string | 否 | 结果码，缺省 `"OK"`；`ok:false` 时必为 §6 的响应码之一 |
| `resultPath` | string \| null | 否 | 本次动作 `result.json` 的**绝对路径**；`cancel`/`close` 无文件产物时为 null/省略 |
| `error` | string \| null | 否 | 中文错误说明，直接进日志面板；成功时省略 |

示例行：

```json
{"id":"9f2c4d1e8b7a4c3f9d0e1a2b3c4d5e6f","ok":true,"code":"OK","resultPath":"C:\\h3c-config-gui\\out\\E20261217_101500\\result.json"}
```

```json
{"id":"9f2c4d1e8b7a4c3f9d0e1a2b3c4d5e6f","ok":false,"code":"EBADSESSION","error":"会话已失效，重登后仍返回登录页。"}
```

### 2.3 进度事件 `ProgressEvent`（worker → GUI，0..N 条，位于响应之前）

| 字段 | 类型 | 必填 | 语义 |
| --- | --- | --- | --- |
| `id` | string | 是 | 所属请求的 `id` |
| `type` | string | 是 | `"stage"`（阶段推进）或 `"timer"`（分步耗时）；其他值判 `EBADREQ` |
| `stage` | string | 是 | `stage` 时为阶段名（与 `progress.jsonl` 同名同序）；`timer` 时为 step 名 |
| `data` | object | 否 | 附加数据；`timer` 至少含 `ms`（int），可含 `status`/`exit`/`step` |

示例行：

```json
{"id":"9f2c4d1e8b7a4c3f9d0e1a2b3c4d5e6f","type":"stage","stage":"login"}
{"id":"9f2c4d1e8b7a4c3f9d0e1a2b3c4d5e6f","type":"timer","stage":"http:PATCH /redfish/v1/Systems/1","data":{"ms":212,"status":200,"exit":0}}
```

### 2.4 类型判定顺序

解码时按 **`action` → `ok` → `type`** 的先后判定（三类字段本应互斥，顺序只在写端出错时生效）：

1. 含 `action` 字段 → `Request`
2. 否则含 `ok` 字段 → `Response`
3. 否则含 `type` 字段 → `Progress`
4. 都没有 → `EBADKIND`

判定只看**字段是否存在**（不按类型分流），但**类型对不对**决定最终落哪个码。实现里的实际分工（与 `SessionJsonLines.TryDecode` 一致）：

| 情况 | 例子 | 结果码 |
| --- | --- | --- |
| `id` 缺失、非字符串、空、含非法字符 | `{"action":"fru.Show"}`、`{"id":123,…}`、`{"id":"a b",…}` | `EMISSINGID` |
| 字段类型与 schema 不符（反序列化即抛） | `"action":123`、`"ok":"true"`、`"timeoutMs":"60000"` | `EBADJSON` |
| 类型对但取值不合规 | `args` 非对象、`timeoutMs` 越界、`type` 不是 `stage`/`timer`、`action` 空白 | `EBADREQ` |

`EBADJSON` 而不是 `EBADREQ` 是**实现选择，不是笔误**：`action`/`ok` 在模型里是 `required string`/`required bool`，
`System.Text.Json` 在赋值阶段就抛 `JsonException`，此时还没到「按 kind 校验取值」那一步，所以统一按「这行不是合法 JSON 文档」处理。
T4.2 的 ps1 侧若要逐字对齐，就按同一张表判：**先看 `id` 是否字符串 → 再看字段类型 → 最后看取值**。

先判 `Request` 是刻意的：若对端把请求当响应回显，把它判成「非法请求」只需回一条 `EBADREQ`，
而判成「响应」会让 GUI 拿一个没有 `ok` 的东西去结束动作。

### 2.5 典型交互（逐步报文）

```
GUI → worker   {"id":"e1","action":"fru.Show","args":{"base":"10.1.2.3"},"timeoutMs":120000}
worker → GUI   {"id":"e1","type":"stage","stage":"connect"}
worker → GUI   {"id":"e1","type":"stage","stage":"login"}
worker → GUI   {"id":"e1","type":"timer","stage":"http:GET /redfish/v1/Managers/1","data":{"ms":98,"status":200}}
worker → GUI   {"id":"e1","type":"stage","stage":"parse"}
worker → GUI   {"id":"e1","ok":true,"code":"OK","resultPath":"C:\\...\\result.json"}
```

## 3. JSON Lines 编码规则

| 规则 | 要求 | 违反时 |
| --- | --- | --- |
| 字符编码 | **UTF-8，无 BOM**；写端用 `new UTF8Encoding(false)`（代码里固定为 `SessionJsonLines.Utf8NoBom`），不要用会写 BOM 的 `Encoding.UTF8` | 读端仍容忍首行 `\uFEFF` 并剥离（兼容 ps1 `Set-Content`） |
| 分隔 | 一条消息一行，以 `\n` 结束；读端按 `\n` 切行，并剥离行尾 `\r`。写端统一用 `SessionJsonLines.EncodeUtf8Line`（自带 `\n`），避免漏补换行导致两条消息粘连 | — |
| 内嵌换行 | **禁止**。字符串里的换行必须是 JSON 转义 `\n` / `\r`，物理行内不得出现裸 CR/LF | 解码返回 `EMULTILINE`；编码端 `FinishLine` 直接抛 `InvalidOperationException`（程序缺陷） |
| 单行上限 | **65536 个 UTF-16 字符**（`SessionProtocol.MaxLineChars`，按解码后 `string.Length`，不是字节；纯 ASCII ≈64 KiB，全中文最多 ≈192 KB 字节）。**T4.2 的 ps1 侧也必须按字符数判**，按字节判会让同一条消息在两侧得出不同结论 | 读端 `ELINETOOLONG`：**丢弃该行**，既不解码也不断连；写端超限直接抛。ps1 侧超长行没有可信的 `id` 可回，改写一行 stderr 后整行丢弃——**整行**意味着连残行尾部也不能当成一条新请求（行尾与「累积超限」落在同一块时，必须先按行判一次长度，否则超长行会被当成正常行执行） |
| 字段省略 | 值为 null 的字段整字段省略（`JsonIgnoreCondition.WhenWritingNull`）。这是**本实现的选择**，不是「与 ps1 一致」——实测 PS 5.1 的 `ConvertTo-Json` 会写出 `"resultPath":null` 而不省略 | 读端把「字段缺失」与「显式 null」**同等对待**（已实测，与上面那条对应） |
| 空对象/空行 | 空行、纯空白、仅 BOM → `EEMPTY`，读循环跳过 | 记录但不计错 |
| 非法 JSON | `EBADJSON`，**不抛异常** | 读循环记一行日志后继续读下一行 |
| 未知字段 | **容忍并忽略**（向前兼容：后续要给协议加字段时不必同步升级两侧） | — |
| 数字 | `timeoutMs`/`ms` 必须是整数，不接受字符串或浮点 | `EBADREQ` / `EBADJSON` |
| 顺序 | 字段顺序无语义，但本实现的编码器固定 `id,action,args,timeoutMs` / `id,ok,code,resultPath,error` / `id,type,stage,data`，便于抓包肉眼比对 | — |

**非法行的处理原则**：解码失败**只影响这一行**。GUI 侧若读不出 `id` 就无处回报，只能记日志丢弃；
worker 侧若能读出 `id` 就回 `EBADREQ`，否则写一行 stderr（不影响协议流）。
绝不因为一行脏数据重置会话——脏行通常来自日志误写进管道，而不是会话坏了。

## 4. 时序图

### 4.1 冷启动 + 正常动作

```
GUI                                        worker(powershell.exe)
 |-- Process.Start(powershell Session-Host.ps1 -SessionPipe <name>) --->|
 |-- NamedPipeServerStream.WaitForConnection() ---------------->|
 |<------------- NamedPipeClientStream.Connect() ---------------|
 |  [Starting → Ready]                                         |
 |-- {"id":"e1","action":"fru.Show",...} --------------------->|
 |<-------------------------------- {"id":"e1","type":"stage"} |
 |<-------------------------------- {"id":"e1","type":"timer"} |
 |<--------------------- {"id":"e1","ok":true,"resultPath":…}  |
 |  [Busy → Ready]                                             |
 |  后续动作直接复用同一条管道与同一份登录态                     |
```

worker 若连接管道失败（GUI 已退出 / 管道名不可用）直接非 0 退出码（`1`）退出，并在 stderr 留痕；
GUI 侧按「会话失效」走冷启动，不区分具体原因。

### 4.2 本地超时 → cancel → 宽限 → 强杀

```
GUI                                              worker
 |-- {"id":"e2","action":"bios.Apply",…} --------->|
 |   (timeoutMs 到期，未收到响应)                   |
 |   [Busy → Cancelling]                          |
 |-- {"id":"e2","action":"cancel"} -------------->|   收到 cancel：中断当前动作、写 result.json 后收尾
 |<---------------- {"id":"e2","ok":false,"code":"ECANCELED"} |   被取消的动作回 ECANCELED
 |<---------------- {"id":"e2","ok":true,"code":"OK"}         |   cancel 请求自身回 OK（仅表示「已受理」）
 |   [Cancelling → Ready]  会话继续复用            |
 |                                                |
 |   若 5s 内仍无任何响应：                        |
 |   [Cancelling → Faulted] → Kill(entireProcessTree) → 下次动作冷启动
```

`cancel` 复用被取消动作的 `id`（见 §2.1），因此两条响应同 `id`：**先**回被取消动作的
`{ok:false,code:'ECANCELED'}`，**再**回 cancel 请求自身的 `{ok:true,code:'OK'}`——保证「一条请求恰好一条响应」。
`ETIMEOUT` 只由 GUI 侧合成，worker 不再回 `ETIMEOUT`。

动作执行期间到达的其它请求（非 `cancel`/`close`）**排队**到动作结束后再处理（不打断当前动作，也不静默丢弃）；
非法 JSON 行仍直接丢弃。动作期间收到的 `close` 只记标志，动作应答之后补发该 `close` 的应答再退出。

排队前先过一次**判码**（`Handle-PsiInterruptLine`），两类行不进队列而是当场消化：

- 与当前动作**同 `id`** 的重复动作请求 → 当场回 `EBADREQ`（见 §6.1）。若让它排队，动作结束后会被当成一次
  新请求执行一遍——写动作就是重复写入。
- `id` 与当前动作**匹配**的 `cancel` → 置取消标志（不排队）。

`id` 与当前动作**不匹配**的 `cancel` 无法当场消化（不知道要取消谁），仍留在队列里；动作结束后由主循环处理，
此时没有正在执行的动作，回 `EBADREQ`。它的应答一条都不能少——「不知道取消谁」也是有应答的拒绝，而不是静默丢弃。

### 4.3 会话过期（EBADSESSION）

```
GUI                                              worker
 |-- {"id":"e3","action":"fru.Show",…} ---------->|  检测到 401 / 登录页
 |                                                |  ① 内部重登一次（Ensure-HdmSession）
 |                                                |  ② 重登成功且动作为**只读** → 重放动作
 |                                                |     重登成功但是**写动作** → 不重放，直接失败
 |<--------------- {"id":"e3","ok":false,"code":"EBADSESSION","error":"…"} |  ③ 重登失败 / 写动作不重放
 |   [Busy → Faulted] → 丢弃会话（EOF/退出码非 0 都是预期现象）
 |   下一次动作自动冷启动（对调用方透明）
```

**② 只对只读动作重放，写动作一律不重放**（判据是动词规格里的 `ReadOnly`，不是「带没带 `-Force`」——
`-Force` 只是确认开关）。理由：写动作可能在 401 之前已经把一部分字段写进了主机，重登后从头重放
等于把「写了一半的配置」再写一遍；字段间依赖、写入触发的 BMC 重启、动作本身不幂等，都让第二次写入的
结果不可预期，而 HDM 没有事务/回滚接口，「撤销」同样做不到。所以写动作（`fru.Set` / `fru.Interactive` /
`bios.Apply`）重登成功后仍回 `EBADSESSION`，由 GUI 按 §5.3 ② 丢弃会话、让用户决定是否重跑——
宁可让用户重跑一次，也不能在用户不知情的情况下写两遍。

重放前必须清掉本动作的取消标记（`PsiCancel`/`PsiCancelId`）并把动作结果码归零，否则会把上一次执行的
`ECANCELED` 或残留错误码当成重放后的结论；重放仍受同一个 `timeoutMs` 约束的服务端安全边界约束（§5.3），
重放期间到达的 `cancel` 照常生效。

### 4.4 关闭

```
GUI                                       worker
 |-- {"id":"c1","action":"close"} -------->|  退出读循环，返回退出码 0
 |<-------------- {"id":"c1","ok":true} ---|
 |<-------------- EOF ---------------------|
 |  [… → Closed]  WaitForExit(CloseWaitMs=3000) 兜底强杀 |
```

## 5. 会话生命周期状态机

### 5.1 状态

| 状态 | 含义 | 可派发动作 |
| --- | --- | --- |
| `Cold` | 无进程（初始态；空闲超时关闭后也回到这里） | 否（触发冷启动） |
| `Starting` | 进程已起、管道未握手 | 否 |
| `Ready` | 已握手、空闲 | **是（唯一）** |
| `Busy` | 有 1 个动作在执行（串行，不并发） | 否（排队） |
| `Cancelling` | 已发 `cancel`，等待应答（宽限 5s） | 否 |
| `Faulted` | EOF / 退出码非 0 / 取消超时被强杀 / EBADSESSION | 否（需 `Reset` 后再冷启动） |
| `Closed` | 已 `close` 或 GUI 退出，终态 | 否 |

### 5.2 迁移表

| 当前 | 事件 | 下一状态 |
| --- | --- | --- |
| Cold | `StartRequested` | Starting |
| Cold | `CloseRequested` | Closed |
| Starting | `HandshakeOk` | Ready |
| Starting | `StartFailed` / `PipeEof` / `ExitNonZero` | Faulted |
| Starting | `CloseRequested` | Closed |
| Ready | `ActionDispatched` | Busy |
| Ready | `PipeEof` / `ExitNonZero` | Faulted |
| Ready | `IdleExpired` | Cold |
| Ready | `CloseRequested` | Closed |
| Busy | `ResponseReceived`（含业务失败码） | Ready |
| Busy | `ResponseBadSession` | Faulted |
| Busy | `LocalTimeout` | Cancelling |
| Busy | `CloseRequested` | Cancelling（先取消，再关闭） |
| Busy | `PipeEof` / `ExitNonZero` | Faulted |
| Cancelling | `CancelAcknowledged` | Ready |
| Cancelling | `CloseRequested`（关闭待办重投） | Closed |
| Cancelling | `CancelExpired` / `PipeEof` / `ExitNonZero` | Faulted |
| Faulted | `Reset` | Cold |
| Faulted | `CloseRequested` | Closed |
| Closed | 任何事件 | 保持 Closed（`TryTransition` 返回 `false`） |

未列出的组合一律视为**非法迁移**：返回 `false` 并保持原状态，运行时记一行日志后忽略。
这不是防御性冗余——真实管道上「EOF 与响应几乎同时到达」是常态，必须允许乱序事件被安全丢弃。

实现：`SessionStateMachine.TryTransition(current, trigger, out next)` / `CanDispatch` / `RequiresColdStart` / `IsTerminal`。

**「先取消再关闭」的完整路径**（`Busy` 时收到关闭请求，例如用户点了关闭窗口）：

1. `Busy + CloseRequested → Cancelling`：运行时向 worker 发 `cancel`（写主机的动作必须停在其安全边界，
   不能直接掐进程），同时记 `closePending = true`。
2. worker 应答（被取消的动作回 `ECANCELED`）后，运行时发现 `closePending`，**重投 `CloseRequested`**：
   `Cancelling + CloseRequested → Closed`。这条迁移是必需的——若只走 `Cancelling + CancelAcknowledged → Ready`，
   `Ready` 下 `CanDispatch` 为 `true`，排队中的下一个动作会插进一个「正要关闭」的会话。
3. 进入 `Closed` 后按 §4.4 发 `close`（若还没发）、`WaitForExit(SessionProtocol.CloseWaitMs = 3000)`，逾期强杀。

**`CloseRequested` 的投递时机是硬约束（T4.3 必须守住）**：`Cancelling + CloseRequested → Closed` 这条迁移
在状态机里**无法区分**「收到 cancel 应答后重投」与「应答还没回就提前投」——纯函数只看 `(状态, 事件)`，
事件来得早或晚都是同一个 `CloseRequested`。但两者的后果天差地别：提前投等于**立刻**发 `close` 并
`WaitForExit(3000)` 后 `Kill(entireProcessTree)`，而 worker 可能正停在 `bios.Apply` 的写主机过程中间。
因此运行时必须在满足下列**任一**条件后才投递 `CloseRequested`：

- ① 已收到该 `cancel` 的应答（任意响应，含 `ECANCELED`）；或
- ② `SessionProtocol.CancelGraceMs`（5000ms）已超时。

两条件都不满足时，调用方必须**保持 `Cancelling`**（可以继续等，也可以把「用户点了关闭」记成 `closePending`），
不得为了「尽快关窗」提前迁移。

若第 2 步在宽限期内没有应答：`Cancelling + CancelExpired → Faulted`，直接强杀，不再尝试优雅关闭。

### 5.3 五条分支的判定条件

`SessionStateMachine.Classify(response, pipeClosed, exitCode, closeRequested)` 的**判定顺序即语义**：

| 优先级 | 条件 | 结局 | 后续 |
| --- | --- | --- | --- |
| ① | `closeRequested == true` | `Closed` | 会话终结；close 失败也不复用（已无可信状态） |
| ② | `response.code == EBADSESSION` | `SessionExpired` | 丢弃会话；**即使 worker 随后 EOF 也报「过期」而非「崩溃」**，否则排查方向会被带偏 |
| ③ | `pipeClosed == true` 或 `exitCode != 0` | `Crashed` | 丢弃会话；即使刚收到过正常响应（进程已不可信） |
| ④ | `response == null`（既无响应也无 EOF） | `Crashed` | 调用方用法错误，按会话异常处理 |
| ⑤ | `response.ok == true` | `Success` | 复用 |
| ⑥ | `code` 细分 | `Timeout` / `Canceled` / `Failed` | 三者都**不**丢会话（worker 已回响应说明它还健康） |

配套：`RequiresSessionReset(outcome)` → `Crashed` / `SessionExpired` / `Closed` 为 `true`。

超时判定本身（T4.3 运行时职责）：`timeoutMs` 内未收到 **响应** 即判超时（进度事件不重置计时器，
否则一个持续吐 `timer` 的卡死动作永远不会超时）；判超时后按 §4.2 发 `cancel`，宽限 `SessionProtocol.CancelGraceMs = 5000ms`。

### 5.4 会话键 = (host, user)

**一个会话只服务一个 `(host, user)` 组合**，这是会话复用与重建的唯一判据：

- 会话键相同 → 复用同一条管道与同一份登录态（这就是本阶段省掉「进程启动 + 登录」的收益来源）。
- 会话键**任一**分量变化（换主机，或**只换用户名**）→ 必须先 `close` 当前会话 → 丢弃 → 按 §4.1 冷启动新会话。
- 键的比较规则分两件事，不要混：
  - **比较会话键时忽略用户名大小写**（`StringComparer.OrdinalIgnoreCase`）：`admin` 与 `Admin` 视为同一个键，
    否则用户在输入框里改一个字母的大小写就会白丢一次登录态。
  - **连接与登录一律使用首次输入的原始字符串**（大小写原样传给 ps1 的 `-User`）：HDM 账号名是否大小写敏感
    未在真机确认，保守做法是「比较宽松、使用原样」——若 HDM 其实不敏感，那也仍然正确；若其实敏感，则不会把
    `Admin` 悄悄改成 `admin` 而登不上。
  - 主机按用户在界面里填写的 `base` 原样比较（不做 DNS 归一化、不折叠大小写）。

**为什么「只换用户名」也必须重建**（不是保守，是正确性要求）：worker 的登录态是脚本作用域里的
`$script:Token`/`$script:Cookie`。若沿用旧 worker、只把新用户名塞进 `args`，日志会显示「以 B 登录」，
而实际写进主机的请求仍由 A 的 token 授权——**FRU 资产标签、BIOS 配置会以别的账号身份落盘**。
这是硬件写场景下的越权/误操作风险，不能用「省一次登录」来换。

实现位置（T4.3）：会话工厂以 `(host, user)` 为键做字典；派发动作前比较当前会话键，不一致就按上面的流程重建。
`SessionProtocol` 本身不认识 `host`/`user`（协议不解析 `args`），键由运行时维护。

### 5.5 worker 脚本作用域会话态不变量（T4.2）

worker 用 **dot-source** 加载 `H3C-Redfish-Lib.ps1` 与三个入口脚本，四者共用**同一个脚本作用域**，
因此「会话态存在哪」不是实现细节，而是必须守住的不变量。

**问题**：dot-source 时被加载脚本的 `param()` 默认值会**直接写进调用方作用域**（不是局部变量）。
入口脚本都带 `param([string]$Base = '', [string]$User = '', …)`，于是「`fru.Show` 之后再加载 `H3C-Config.ps1`」
这一步会把 lib 刚建立的 `$script:Base` 清成空串 —— 实证撞名项只有 `Base`（`User`/`Pass` 等同名项 lib 不持有会话值）。

后果链（必须避免）：`Base` 为空 → `Test-HdmSessionReadyFor` 显式入参仍判「就绪」→ `Ensure-HdmSession` 不重连 →
lib 里 `$url = $script:Base + $Path` 得到相对 URL → 第二个动词族的**所有**动作 HTTP 全部失败。

**为什么不能靠「重新 dot-source lib」兜底**：lib 自己初始化时会把 `$script:Token`/`$script:HdmSessionReady` 重置为 `$null`（见 `Session-Host.ps1` 头部约束 1），
重载等于主动清会话，收益全丢。所以只能**保存 → 加载 → 还原**。

**恢复集推导**（不手写死名单，避免 lib 加变量后漏保护）：

| 步骤 | 做法 |
| --- | --- |
| ① | AST 解析 `H3C-Redfish-Lib.ps1`，取所有 `$script:<name>` 赋值语句左侧名 → `Get-PsiLibScriptVarNames` |
| ② | AST 解析三个入口脚本的 `param()` 名并取并集 → `Get-PsiScriptParamNames` |
| ③ | 恢复集 = ①∩②（会被 `param()` 覆盖的会话态，实测只有 `Base`）∪ 显式 `ExtraNames` |
| ④ | 结果惰性算一次并缓存在 `$script:PsiSessionStateNames` |

`ExtraNames` 补的是「lib 持有但入口 `param()` 不声明、然而加载/重连路径会读到」的登录态：
`Token`、`AuthMode`、`HdmSessionReady`、`RfRes`、`RfHttpClient`、`CsrfToken`、`BaseUser`、`BasePass`、
`WebCookieJar`、`WebCookieContainer`、`FruAuthMode`、`BmcVendor`、`BmcVendorDetail`、`BmcVendorResolved`、
`FruInfoPath`、`WebLoginError`、`HdmWebCachePath`、`HdmWebCacheDisabled`、`BiosRegistryCache`、
`BiosRegistryAttempted`、`HttpTransport`、`HttpTransportLogged`。

**刻意不列**（列了会带来副作用或只是纯缓存）：`HttpGetMemo`（清掉只损失性能）、`LastComplexity*`/`LastAccount*`（诊断用）、
`HdmTcpScanBatch`/`FruFields`（单次动作内的临时量，不应跨动作带入）。

**存在性还原**：会话态的值**允许是 `$null`**（例如未登录时 `Token` 就是 `$null`），
所以保存的是 `@{ Exists = $true/$false; Value = … }`，`Exists` 由 `Get-Variable -Scope Script -ErrorAction SilentlyContinue`
是否取到决定；还原时 `Exists=$false` 走 `Remove-Variable -Scope Script -ErrorAction SilentlyContinue`。
用「值不为空」判断存在性会把「本来是 `$null`」和「本来没有」混为一谈。

**实现位置**：`Session-Host.ps1` 的加载循环 —— 非 lib 且 lib 已加载时先 `Save-PsiSessionState`，
`try { . $scriptPath } finally { Restore-PsiSessionState }`（加载抛异常也必须还原），
且 `finally` 里同时**重装交互门控**：宿主覆盖的 `Read-YesNo`/`Read-Host` 会被后 dot-source 的 lib 同名函数顶掉（后定义者胜），
不重装就会退回 lib 版文案，且 lib 版命中 `$env:H3C_AUTO_YES` 时直接返回、不置 `PsiInteractionBlocked`，
写动作会被静默自动确认。门控只做「置标志 + throw」，**不修改** `$env:H3C_AUTO_YES`。

**顺带的不变量（Base 守卫）**：会话已就绪（`$script:HdmSessionReady` 非 `$null`）且本次未显式传 `Base` → 回 `EBADREQ`。
理由：worker 不替调用方「沿用上次的主机」——那会让一次误派发的写动作落到上一台机器上。
该守卫按动词表里的 `NeedsHost` 生效（`fru.*`、`bios.Preview/Apply`、`snapshot.*`）；
`bios.ListCatalog` 是 `H3C-Config.ps1` 里 `if ($ListCatalog)` 的**离线分支**，不连主机、不需要 `Base`，标 `NeedsHost=$false` 不拦。
`cancel`/`close` 是保留动作，不走该守卫。

## 6. 错误码表

### 6.1 响应码（出现在 `Response.code`，会上线）

| 码 | 触发条件 | GUI 应对 |
| --- | --- | --- |
| `OK` | 动作执行完毕且 ps1 侧正常返回 | 读 `resultPath` 得业务结论 |
| `EBADSESSION` | worker 检测到 401/登录页 → 内部重登一次仍失败 | **丢弃会话**，下次冷启动；本次动作按失败上报（可提示「会话过期，已自动重连」） |
| `ETIMEOUT` | GUI 侧 `timeoutMs` 到期未收到响应（客户端合成，worker 不会回） | 本次动作按超时失败；随后发 `cancel`，`cancel` 收尾后会话保持 |
| `ECANCELED` | 动作被 `cancel` 显式取消并已干净收尾（worker 回 `{ok:false,code:'ECANCELED'}`；`cancel` 请求自身回 `OK`） | 静默丢弃（通常是用户点了「停止」） |
| `EBADREQ` | 未知 `action`；`args` 非对象或含白名单外的键；`NeedsHost` 动词在会话已就绪时未显式传 `Base`（`bios.ListCatalog` 为离线分支，不校验 `Base`）；同一 `id` 的动作**仍在执行**时重复投递；`timeoutMs` 越界；参数绑定抛 `ParameterBindingException`；动作所属入口脚本未随安装包发布（该族族内动作全部 `EBADREQ`，会话与其它族不受影响） | 记日志 + 提示参数错误；**不**重建会话 |
| `EHOSTDOWN` | TCP 连接被拒/超时、DNS 失败、网段不通。**由 GUI 侧合成**：worker 不做连通性预检，也不会回这个码（ps1 侧只有 `EBADSESSION`/`EINTERNAL`/`EBADREQ`），所以这个码只出现在 GUI 的本地判定里 | 提示「主机不可达」；**不**重建会话（重建也连不上） |
| `EINTERNAL` | worker 未捕获异常兜底（必须回码后继续服务，绝不退出进程） | 记日志 + 按失败上报；会话保持 |

### 6.2 解码失败码（只回给本地调用方，不上线）

| 码 | 触发条件 |
| --- | --- |
| `EEMPTY` | 空行 / 纯空白 / 仅 BOM |
| `EMULTILINE` | 行内出现物理 CR/LF（对端把多条消息写成了一行） |
| `ELINETOOLONG` | 单行超过 65536 个 UTF-16 字符（`string.Length`，不是字节） |
| `EBADJSON` | 非合法 JSON，或根节点不是对象，或字段类型与协议不符 |
| `EMISSINGID` | 缺 `id`、`id` 非字符串、或 `id` 不满足 1..64 个 `[A-Za-z0-9_-]` |
| `EBADKIND` | 无法判别消息类型（无 `action`/`ok`/`type`） |

`EBADREQ` 两种角色都占：worker 能读出 `id` 时会把它当响应码回给 GUI；解码阶段发现参数不合规时也用它。

## 7. 与 `result.json` 的契约（不变）

**`result.json` 仍是 GUI 唯一结论来源；协议响应里的 `resultPath` 只是指向它。**

- `ok/code` 只表达**协议/会话层**结论；`ok:true` 的 `result.json` 里仍可能 `success=false`
  （例如 FRU 字段校验失败、BIOS 配置项被主机拒绝）。GUI 必须以既有解析器（`JsonResultParser` / 各工具 `*Result`）读文件下结论。
- 就绪顺序：worker **先**写完 `result.json`（`WriteAllText` 返回）**再**发响应；GUI 收到 `ok:true` 时文件必然已落盘。
- `resultPath` 存在但解析失败 → 走既有「结果缺失/结果损坏」路径（提示 + 记日志），**不在协议层重试**。
- `progress.jsonl` 照旧写（UI 进度条与事后排查都依赖它）；协议进度事件是**附加**通道，两者允许条数不等。
- 阶段名（stage）与两侧枚举的映射关系不变（计划 §6），本协议不引入新阶段名。

## 8. `H3C_PS_SESSION=off` 的退化语义

- 取值 `off`（大小写不敏感）→ **完全退回现状**：每个动作 `ProcessRunner.StartPs1` 起一个新进程，
  不创建管道、不起常驻 worker、状态机不参与；耗时行、退出码、超时、取消语义与当前版本逐字一致。
  这是排障时的唯一可靠对照，也是杀软/组策略拦住命名管道时的兜底（计划 §0 灰度约定、§5 风险 4）。
- 取值缺省或其它值 → 走会话路径（`on`）。
- **只在会话工厂构造时读一次**，运行中改变环境变量不生效：否则「开关切换」会让状态机在 Busy/Cancelling 中途失去定义。
- 运行期自动降级：会话路径**首次**冷启动失败（进程起不来、管道建不了、握手超时）→ 记一行日志、本进程内降级为 `off` 语义，
  并且**不再尝试**冷启动。降级是能力问题不是错误，不弹框。
- （T4.3 待确认）是否需要 `H3C_PS_SESSION=shadow` 影子模式：既跑会话又跑一次冷启动做结果对比——**不在 T4.1 范围**。

## 9. 与 T4.2 / T4.3 的接口边界

| 关注点 | T4.1（本文 + `Session/` 代码） | T4.2（ps1 侧 `Session-Host.ps1`） | T4.3（GUI 侧运行时） |
| --- | --- | --- | --- |
| 线格式 / 字段名 / 错误码 | **定义并实现**（消息模型 + 编解码 + 常量） | 遵守（`ConvertTo-Json -Compress` 产出同名字段） | 遵守（复用同一套模型） |
| 单行上限 / BOM / 换行规则 | **定义** | `-Compress` + 显式 `\n` 收尾；写管道必须显式构造 `StreamWriter($pipe, UTF8Encoding($false))`（见本节末） | `StreamReader(UTF8Encoding(false))` + 手动切行 |
| 状态机判定纯函数 | **实现**（`SessionStateMachine`） | 不涉及（worker 只认「收到 cancel/close 就收尾」） | **调用**并驱动进程/定时器 |
| 命名管道建立 / ACL / 校验 | 只定义命名与 ACL 约束 | 客户端 `Connect(timeout)` | 服务端 `NamedPipeServerStream` + `PipeSecurity` |
| 进程启动 / 强杀 / `WaitForExit` | 只定义常量数值：`DefaultTimeoutMs` 120s、`MaxTimeoutMs` 1800s、`CancelGraceMs` 5s、`CloseWaitMs` 3s、`IdleTimeoutMs` 600s | 收到 `close` 返回退出码 0 | `ProcessRunner` 启动、`Kill(entireProcessTree)`、按 `CloseWaitMs` 等退出 |
| 401/登录页检测与重登 | 只定义 `EBADSESSION` 语义 | **实现**（内部重登一次，失败回 `EBADSESSION`） | 只消费错误码 |
| `cancel` / `close` 的动作契约 | 定义保留动作名与 `id` 复用规则 | **实现**收尾逻辑 | 发报文 + 宽限计时 |
| 进度事件发射 | 定义 schema | **实现**（`Write-*Timing` 处旁路发送） | 消费并更新 UI |
| 残留清理 | 定义策略（§1.4） | — | **实现** |
| `H3C_PS_SESSION=off` | 定义语义 | 不需要（不启动即不涉及） | **实现**开关读取与降级 |

两侧对齐方式：T4.2 的 ps1 与 T4.1 的 codec 有任何字段改动，**必须同批改**，并由 `build/Test-SharedSync.ps1` 之外的
「固定 JSON 回放测试」（`SessionProtocolTests`）兜底——它是唯一能证明「两边认同一份线格式」的自动化手段。

**ps1 侧硬约束（已实测，写进 T4.2 的验收项）**：`ConvertTo-Json` **必须显式传 `-Depth`（≥5）**。
PS 5.1 的默认 `-Depth` 是 2，超深的对象会被**静默**序列化成字符串 `"System.Collections.Hashtable"`——
报文本身仍是合法 JSON、也仍是单行，但 `args`/`data` 里嵌套两层的值会全变成那句魔性字符串，
只能在联调时靠肉眼发现。回放测试里的 `timer` 事件（`data.ms`/`data.status`/`data.exit`）就是用来兜这个的。

**ps1 侧写 BOM 的坑（已实测）**：写管道必须显式指定编码，不能只写「不写 BOM」这句要求：

```powershell
$writer = New-Object System.IO.StreamWriter(
    $pipe,
    (New-Object System.Text.UTF8Encoding($false)))   # ← $false = 不写 BOM，必须显式给
```

实测（PS 5.1.26100.10068）：

| 写法 | 首 3 字节 | `{"a":1}` 写出的长度 |
| --- | --- | --- |
| `New-Object System.IO.StreamWriter($pipe)`（无参默认） | `123,34,97`（`{"a`） | 7 |
| `New-Object System.IO.StreamWriter($pipe, [System.Text.Encoding]::UTF8)` | `239,187,191`（`EF BB BF`） | 10 |
| `New-Object System.IO.StreamWriter($pipe, (New-Object System.Text.UTF8Encoding($false)))` | `123,34,97` | 7 |

即：**写成 `[System.Text.Encoding]::UTF8` 就会带 BOM**（`Encoding.UTF8` 的 preamble 是 3 字节）；
同类 cmdlet 也一样——实测 `'{"a":1}' | Out-File` 与 `Set-Content -Encoding UTF8` 写出的文件都是 `EF BB BF` 开头
（12 字节 = 3 字节 BOM + 8 字节正文 + 换行）。
无参默认虽然实测不带 BOM，但那是 .NET Framework 的实现细节，T4.2 **不得**依赖它，一律显式构造。

读端虽然会用 `TrimStart('\uFEFF')` 剥掉首行 BOM（§3 的兼容规则），但那只是**对 ps1 现状的容错**，不是许可：
BOM 会污染 `progress.jsonl` 与抓包对照，且只要哪天读端不再剥离，首行立刻变成 `EBADJSON`。

## 10. 未决项（明确不在 T4.1 范围）

1. **会话空闲超时阈值**：已定为 `SessionProtocol.IdleTimeoutMs = 600000`（10 分钟），见 §5.1 的 `IdleExpired`。
   该值只在 T4.3 里改成「到期即发 `close`」的触发条件，**不再作为待定项**。
2. **多主机并发**：当前语义是「一个 GUI 实例同时只有 1 个会话，会话键 = `(host, user)`，任一变化即重建」（§5.4）。
   若将来要并行操作多主机，需要 `(host, user)` 维度的会话池，协议天然支持（管道名含 GUID），但调度策略不在本阶段。
3. **取消的粒度**：`cancel` 目前是「整体中断」，若某个动作内部会写主机（`bios.Apply`），中断点必须落在安全边界（写完一个块之后），由 T4.2 定义。
4. **`close` 等满 `CloseWaitMs` 之后是否留证据**：强杀时是否落一份「最后一次进度」快照，T4.3 决定。
5. **`shadow` 影子模式**（§8）是否要做。
6. **`args` 的 schema 校验**：本阶段 `args` 对协议层是不透明对象，参数契约仍由 ps1 侧 `param()` 与既有校验负责，
   避免协议层成为第二定义处。**唯一的例外是 `Session-Host.ps1` 里的 `$script:PsiParamNames` 白名单**：
   worker 用 `& $spec.Fn @ht` 直接 splat 到入口函数的 `param()`，未知键会变成绑定失败，所以必须先按白名单挡掉
   （`EBADREQ` 未知参数）。这就让「参数定义」有了第二处，漏同步的后果是两个方向都错：白名单少一个合法参数 →
   GUI 传了就报未知参数；白名单多一个已删参数 → 幽灵参数静默通过。因此它必须与入口脚本 `param()` 对齐，
   由 `tests\test-session-host.ps1` 场景 16 用 AST 断言（白名单 ⊆ 各入口脚本 `param()`，且三族白名单非空）。

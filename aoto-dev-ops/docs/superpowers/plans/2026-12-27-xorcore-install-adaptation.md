# 中科可控（XorcoreBMC）安装适配 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 `aoto-dev-ops` 对 `XorcoreBMC` 完成无人值守安装：固件门槛按品牌、虚拟介质动态槽位、内置只读 NFSv3 服务端、CD1 挂 ISO / HD1 挂 OEMDRV 应答镜像、安装期 HTTP 稳健。

**Architecture:** 在 `AotoDevOpsGui.Core` 新增纯 BCL Socket 的只读 NFSv3 服务端（portmapper + MOUNT v3 + NFSv3），复用 `Aoto-DevOps-Gui.exe --nfs-server` 子进程由安装脚本拉起（脚本同时兼容旧名 `AotoDevOpsGui.exe`）；脚本按品牌能力选择 SMB/NFS 介质后端并动态解析虚拟介质槽位与 Actions；共享层 curl 加 `--ssl-no-revoke`，幂等 GET 有限重试。

**Tech Stack:** .NET 8（`net8.0` Core / `net8.0-windows` WPF，xUnit）、PowerShell 5.1、curl.exe。

**Spec:** `aoto-dev-ops/docs/superpowers/specs/2026-12-27-xorcore-install-adaptation-design.md`

## Global Constraints

- 零新增依赖：不新增 NuGet/npm/外部 exe；NFS 服务端只用 .NET BCL（`System.Net.Sockets`）。
- 运行时不得引入新语言（Python 仅可用于不进包的临时探测，用完删除）。
- 不修改 `.worktrees/**`；不触碰与本任务无关的未提交改动（如 `offline-stress-pkg/**`、`docs/命令执行逻辑.md`）。
- 不执行 `git commit` / `git push`（用户未要求提交）。
- 凭据只从现有 DPAPI `credentials.json` 在内存解密；不打印、不落盘、不写进日志或错误信息。
- 共享层（`shared/powershell/H3C-Redfish-Lib.ps1`）改动必须跑 `build\Sync-Shared.ps1` + `build\Test-SharedSync.ps1` + `tools\dev\build.ps1 -Target all -Test`。
- 版本号只在最终验收前由 Task 6 递增（1.4.1 → 1.5.0）；开发期不动 VERSION。
- 每个实现任务由独立 subagent 完成，随后由新 reviewer 复查通过才进入下一阶段；Task 6 前做整支复查。
- 脚本测试命令（仓库约定，逐个手动跑）：
  - `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-precheck.ps1`
  - `... -File aoto-dev-ops\tests\test-media.ps1`
  - `... -File aoto-dev-ops\tests\test-orchestrator.ps1`
  - `... -File aoto-dev-ops\tests\test-entry.ps1`
  - `... -File aoto-dev-ops\tests\test-e2e-mock.ps1`
  - 新增：`... -File aoto-dev-ops\tests\test-xorcore-adapt.ps1`、`... -File aoto-dev-ops\tests\test-http-retry.ps1`
- C# 构建/测试：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test [-Filter "FullyQualifiedName~<关键字>"]`

## Review Focus

1. NFS 路径越界：`MNT`/`LOOKUP` 收到 `/osdeploy/../..`、绝对路径、符号链接或空名时，不得访问导出根之外，返回 `NFS3ERR_ACCES/NOENT`。
2. XDR 边界：截断/超长 opaque、count 大于剩余数据、READ count 超过 1MB 或 offset 超过文件末尾时不得抛未处理异常或死循环。
3. 端口占用/被防火墙拦截：`111/2049/20048` 任一绑定失败时 ready 文件必须写 `status=error` 且子进程退出，脚本给出明确原因并清理进程。
4. NFS 子进程泄漏：挂载失败、启动失败、等待超时、收尾卸载失败任一路径都必须终止 NFS 子进程（`finally`），不遗留孤儿进程。
5. SMB 回归：H3C 等非 Xorcore 品牌必须仍走原 `cifs://`、`Initialize-BatShare`、`VmmControlType` 逻辑，既有测试不得改弱。

---

## 并行波次

- **Wave 1（并行 4 个 subagent，文件互不重叠）**：Task 1（NFS 协议核心）、Task 3（脚本适配）、Task 4（共享层 HTTP）、Task 5（GUI 传参）。
- **Wave 2（Task 1 完成后）**：Task 2（NFS 网络宿主 + GUI 入口 + loopback 集成 + 真机 T0 探测）。
- **Review**：每个任务完成后立即派独立 reviewer；Task 6 前做整支复查。
- **Wave 3**：Task 6（集成、真机端到端验收、文档、VERSION 1.5.0、打包部署）。

---

### Task 1: NFS 协议核心（纯逻辑，无 Socket）

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/NfsProtocol.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/XdrWriter.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/XdrReader.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/RpcMessage.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/NfsPathResolver.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/NfsFileHandleStore.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/NfsAttributes.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/PortmapHandler.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/MountHandler.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/Nfs3Handler.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Nfs/NfsProtocolTests.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Nfs/NfsHandlersTests.cs`

**Interfaces:**
- `NfsProtocol`：常量 `RpcProgramPortmap=100000`, `RpcProgramMount=100005`, `RpcProgramNfs=100003`, `RpcVersion=2`；NFSv3 状态码 `Nfs3Ok=0`, `Nfs3ErrNoEnt=2`, `Nfs3ErrIo=5`, `Nfs3ErrAcces=13`, `Nfs3ErrNotDir=20`, `Nfs3ErrIsDir=21`, `Nfs3ErrInval=22`, `Nfs3ErrRofs=30`, `Nfs3ErrNameTooLong=63`, `Nfs3ErrNotSupp=45`；`FtypeReg=1`, `FtypeDir=2`；MOUNT 状态码 `Mount3Ok=0`, `Mount3ErrNoEnt=2`, `Mount3ErrAcces=13`, `Mount3ErrNotDir=20`, `Mount3ErrServerFault=10006`。
- `XdrWriter`：`WriteUInt(uint)`, `WriteInt(int)`, `WriteULong(ulong)`, `WriteBool(bool)`, `WriteOpaque(ReadOnlySpan<byte>)`, `WriteString(string)`, `WriteFixedOpaque(ReadOnlySpan<byte>)`, `byte[] ToArray()`。4 字节对齐，opaque/string 前缀长度（string 含 UTF-8 字节数）。
- `XdrReader(ReadOnlySpan<byte>)`：`uint ReadUInt()`, `int ReadInt()`, `ulong ReadULong()`, `bool ReadBool()`, `byte[] ReadOpaque()`, `string ReadString()`, `byte[] ReadFixedOpaque(int)`, `int Remaining`；越界抛 `InvalidDataException`。
- `RpcCall`：`uint Xid`, `uint Program`, `uint Version`, `uint Procedure`, `byte[] Args`；`static bool TryParseCall(byte[] message, out RpcCall? call, out string? error)`；`static byte[] BuildReply(uint xid, byte[] results)`、`static byte[] BuildAcceptedReply(uint xid, byte[] results)`、`static byte[] BuildProgUnavailable(uint xid)`、`static byte[] BuildProgMismatch(uint xid, uint low, uint high)`、`static byte[] BuildProcUnavailable(uint xid)`。Reply 结构：xid + REPLY(1) + MSG_ACCEPTED(0) + verf flavor AUTH_NONE(0)+len 0 + accept_stat(0) + results。
- `NfsPathResolver(string rootPath, string exportName)`：`bool TryResolveMount(string dirPath, out string relativePath)`（接受 `/`、`/export`、`/export/...`；`..` 或越界返回 false，relativePath 用 `/` 分隔，根为 `""`）；`bool TryResolveChild(string dirRelative, string name, out string childRelative, out bool isDirectory)`（名字含 `/`、`\`、`..`、空则 false）；`string GetFullPath(string relativePath)`（拼 root 并做 `Path.GetFullPath` 前缀校验）。
- `NfsFileHandleStore`：`byte[] GetOrCreate(string relativePath)`（32 字节：`'N','F','S','3'` + 28 字节 SHA256(relativePath)），`bool TryGetPath(byte[] handle, out string relativePath)`（从哈希表反查）。
- `NfsAttributes`：`static byte[] BuildFattr3(string fullPath, string relativePath, bool isDirectory)`（按 NFSv3 `fattr3` 顺序：type/mode/nlink/uid=0/gid=0/size/used/rdev(2×uint)/fsid=1/fileid=8 字节/atime/mtime/ctime（RFC 1813 §3.3.1）；atime 用 `GetLastAccessTimeUtc`、mtime 用 `GetLastWriteTimeUtc`、ctime 用 `GetCreationTimeUtc`（file 用 `File.*`，dir 用 `Directory.*`）；mode 文件 `0x81A4`、目录 `0x41ED`；fileid 取 `SHA256(relativePath)` 前 8 字节）。
- `PortmapHandler`：`byte[] Handle(RpcCall call)`；支持 v2 proc 0 NULL、3 GETPORT（args：prog/vers/prot/port；prot 6=TCP、17=UDP；返回已注册程序端口：100005→`MountPort`、100003→`NfsPort`，否则 0）、4 DUMP（空链表 `uint 0`）。未知过程返回 `BuildProcUnavailable`。
- `MountHandler`：构造 `(NfsPathResolver resolver, NfsFileHandleStore handles, int mountPort, int nfsPort)`；`byte[] Handle(RpcCall call)`；v3 proc 0 NULL、1 MNT（args dirpath string；成功返回 status=0 + 32 字节 handle + auth_flavors 数组 `[0,1]`（长度 2 + 两个 int））、3 UMOUNT（status=0）、5 EXPORT（空链表 `uint 0`）；`dirpath` 为空或 `/` 按导出根处理；不存在返回 `Mount3ErrNoEnt`，越界返回 `Mount3ErrAcces`。
- `Nfs3Handler`：构造 `(NfsPathResolver resolver, NfsFileHandleStore handles, Action<string>? log = null)`；`byte[] Handle(RpcCall call)`；v3 proc 0 NULL、1 GETATTR、3 LOOKUP、4 ACCESS、6 READ、16 READDIR、17 READDIRPLUS、18 FSSTAT、19 FSINFO、20 PATHCONF、21 COMMIT；proc 2/7/8/9/10/11/12/13/14/15 返回 `Nfs3ErrRofs`；proc 5 READLINK 返回 `Nfs3ErrInval`。`READ` 单次最多 1,048,576 字节，对目录 READ 返回 `Nfs3ErrIsDir`；`ACCESS` 普通文件仅授予 READ，目录授予 READ|LOOKUP|EXECUTE；`READDIR`/`READDIRPLUS` 按 count 截断条目（count=0 返回空列表），可用 cookie 续读；`Nfs3Handler` 实现 `IDisposable` 释放缓存文件流；`FSINFO` rtmax=1048576、rtpref=65536、rtmult=4096、wtmax/wtpref/wtmult=0、dtpref=8192、maxfilesize=`0x7FFFFFFFFFFFFFFF`、time_delta={0,1}、properties=`0x0000001B`。失败响应按各过程规范带 `post_op_attr follows=false`。

- [ ] **Step 1: 写失败测试**（`NfsProtocolTests` + `NfsHandlersTests`）：覆盖 XDR 编解码/对齐/越界；`RpcMessage` 解析合法与非法 call；`NfsPathResolver` 越界（`/osdeploy/../etc`、`/other`、含 `\` 名字）返回 false；`PortmapHandler` GETPORT 返回注册端口、未知程序返回 0；`MountHandler` MNT `/osdeploy` 与 `/osdeploy/Kylin.iso` 均成功且返回 32 字节 handle；`Nfs3Handler` GETATTR/LOOKUP/READ 读出临时文件字节、offset 超尾返回 `eof=true` 且空数据、WRITE 返回 ROFS、READDIR 列出文件名、FSINFO 字段长度正确。
- [ ] **Step 2: 跑测试确认编译失败**（`build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~Nfs"`）。
- [ ] **Step 3: 实现上述文件**。所有公开类型 `internal` 或 `public` 均可，但需被同程序集测试访问：测试工程引用 Core 工程，若类型为 `internal` 需在 Core csproj 加 `InternalsVisibleTo("AotoDevOpsGui.Tests")`（若尚无）。
- [ ] **Step 4: 跑测试确认通过**：`build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~Nfs"` 全绿。
- [ ] **Step 5: 报告改动文件与测试输出**（不提交）。

---

### Task 2: NFS 网络宿主、GUI 入口、loopback 集成与真机 T0 探测

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/NfsServer.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Nfs/NfsServerHost.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Program.cs`（`Main(string[] args)`，`--nfs-server` 走 `NfsServerHost.Run(args)`）
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Nfs/NfsServerLoopbackTests.cs`

**Interfaces:**
- `NfsServerOptions { string RootPath; string ExportName; string BindAddress = "0.0.0.0"; string[] AllowedIps = []; int NfsPort = 2049; int MountPort = 20048; int RpcbindPort = 111; Action<string>? Log = null; }`
- `NfsServer : IAsyncDisposable`：`NfsServer(NfsServerOptions options)`；`Task StartAsync(CancellationToken ct)`（同时绑定 TCP+UDP 的 NfsPort/MountPort/RpcbindPort；`RpcbindPort <= 0` 时不监听 portmapper，供测试用高端口；任一绑定失败抛出带端口号的异常并关闭已监听资源）；`Task StopAsync()`；日志每行格式 `HH:mm:ss.fff <proto> <peer> prog=<n> ver=<v> proc=<p> -> <status>`。
- 来源校验：`AllowedIps` 非空时，远端 IP 不在列表内直接丢弃（TCP 关闭连接，UDP 忽略）；NFS 服务只读。
- `NfsServerHost.Run(string[] args, Action<string>? log = null)`：支持 `--key=value` 与 `--key value` 两种形式；参数 `--nfs-server`（存在即进入宿主）、`--root`、`--export`、`--allow`（逗号分隔 IP）、`--ready-file`、`--log-file`、`--bind`、`--port`（默认 2049）、`--mount-port`（默认 20048）、`--rpcbind-port`（默认 111）。成功：写 ready 文件 JSON `{"status":"ready","port":2049,"mountPort":20048,"rpcbindPort":111,"export":"...","root":"..."}` 后阻塞等待；失败：写 `{"status":"error","message":"..."}` 并返回 1。`--log-file` 存在时追加日志（UTF-8 无 BOM，失败不抛）。
- `Program.Main(string[] args)`：`args.Any(a => a.Equals("--nfs-server", StringComparison.OrdinalIgnoreCase))` 时直接 `return NfsServerHost.Run(args);`（不初始化 WPF）。

- [ ] **Step 1: 写 loopback 集成测试**（`NfsServerLoopbackTests`）：临时目录放 `sample.iso`（如 128KB 可预测字节）；探测 3 个空闲高端口（21049 起）启动 `NfsServer`（`RpcbindPort=0` 时另测不监听 111；再单独用空闲端口测 portmap GETPORT）；用自写最小 TCP 客户端：portmap GETPORT(100005) → MNT `/osdeploy` → NFS NULL/GETATTR/READ（分块读完整文件校验字节一致）/READDIR；另起 UDP 客户端发 NULL 断言有响应。断言越界 MNT `/../` 返回非 0。
- [ ] **Step 2: 跑测试确认失败**。
- [ ] **Step 3: 实现 `NfsServer`、`NfsServerHost`、修改 `Program.cs`**。TCP 监听用 `TcpListener`，每连接独立 `Task` 循环处理多条 record-marked 消息直到断开；UDP 用 `UdpClient` 收发包。`NfsServerHost` 用 `ManualResetEventSlim.Wait()` 阻塞，进程被脚本终止即退出。
- [ ] **Step 4: 跑测试确认通过**（`build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~Nfs"`）。
- [ ] **Step 5: 真机 T0 探测（只读+可逆）**：
  - 构建 exe：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto`，定位输出 exe（`gui\src\AotoDevOpsGui\bin\Debug\net8.0-windows\Aoto-DevOps-Gui.exe`）。
  - 在 `%TEMP%` 写临时探测脚本（DPAPI 解密 `C:\aoto-dev-ops-gui\config\credentials.json` 的 `10.0.0.10`，不打印凭据；用 curl 建会话），启动 exe：`--nfs-server --root=C:\ProgramData\AotoDevOps\share --export=OSDEPLOY --allow=10.0.0.10 --bind=10.0.0.110 --ready-file=<temp> --log-file=<temp>`。
  - 对 CD1 先 POST `.../EjectMedia` `{}` 复位，再 POST `.../InsertMedia` `{"Image":"nfs://10.0.0.110/OSDEPLOY/Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260.iso"}`；观察 ready、槽位 `Connected` 与 host 日志（记录 BMC 访问的端口/程序/版本/过程）。再对 HD1 做同样探测（answer 可用任意小文件如 `test.img`，探测后 Eject）。结束杀子进程、删临时文件。
  - 若日志显示 BMC 使用 NFSv2 或其它未支持过程/端口，记录完整 RPC 序列并在任务报告中说明需要补的范围（不擅自扩大实现）。
- [ ] **Step 6: 报告**：测试输出 + T0 探测结论（CD1/HD1 是否接受 `nfs://`、portmapper 是否被调用、协议版本、错误信息）。不提交。

---

### Task 3: 脚本适配（品牌能力、动态槽位、NFS 介质、主流程接入）

**Files:**
- Modify: `aoto-dev-ops/scripts/Bat-Common.ps1`（`ConvertFrom-BatCliArgs` 的 `$stringNames` 增加 `'NfsHostExe'`）
- Modify: `aoto-dev-ops/Batch-OSDeploy.ps1`（`Invoke-InstallCommand` 读取 `NfsHostExe` 并传给 `Invoke-BatInstall`）
- Modify: `aoto-dev-ops/scripts/Bat-Precheck.ps1`（`Get-BatBrandCapabilities`、`Get-BatVirtualMediaSlots` 动态槽位、`Invoke-BatPrecheck` 品牌/门槛/槽位）
- Modify: `aoto-dev-ops/scripts/Bat-Media.ps1`（`New-BatNfsUri`、`Mount-BatVirtualMedia`/`Dismount-BatVirtualMedia` 动态槽位与 NFS 分支、`Start-BatNfsHost`/`Stop-BatNfsHost`）
- Modify: `aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1`（`Invoke-BatInstall`/`Invoke-BatHostWorker`/`Invoke-BatHostPipeline` 增加 `-NfsHostExe`；NFS 分支启动/停止宿主、CD/HD 动态槽挂载与收尾）
- Test: `aoto-dev-ops/tests/test-xorcore-adapt.ps1`（新增）
- Test: `aoto-dev-ops/tests/test-precheck.ps1`、`test-media.ps1`、`test-orchestrator.ps1`（按需增补/保持既有用例通过）

**Interfaces:**
- `Get-BatBrandCapabilities -BrandName <string>` → `[pscustomobject]@{ Brand; MediaBackend='smb'|'nfs'; MinHdm='3.31'|''; SlotMatch='id'|'mediaTypes' }`；`XorcoreBMC`（大小写不敏感）→ `MediaBackend='nfs'`、`MinHdm=''`、`SlotMatch='mediaTypes'`；其余默认 `smb/3.31/id`。
- `Invoke-BatPrecheck` 返回对象新增 `Brand`、`MediaBackend`、`SlotMatch` 属性；品牌名取 `Get-RfCurrentBrandName`（`Get-Command` 存在才调用，异常置空）；`MinHdm` 为空时跳过固件门槛并记 INFO；槽位按 `-SlotMatch` 调用。
- `Get-BatVirtualMediaSlots -SlotMatch 'id'|'mediaTypes'`（默认 `id`）返回每项 `{ Role; Id; Path; Connected; Inserted; MediaTypes; InsertAction; EjectAction }`。`mediaTypes` 匹配：含 `CD` → Role=`CD`；含 `USBStick` → Role=`HD`。动作路径取 `$doc.Actions.'#VirtualMedia.InsertMedia'.target` / `EjectMedia.target`（用 `PSObject.Properties['#VirtualMedia.InsertMedia']` 读取，缺失回退 `"$memberPath/Actions/VirtualMedia.InsertMedia"` / `...EjectMedia`）。两角色缺一返回 `@()` 并 WARN。
- `New-BatNfsUri -Server <ip> -Export <name> -FileName <name>` → `nfs://<ip>/<export>/<fileName>`；`Export`/`FileName` 仅允许 `^[A-Za-z0-9._-]+$`，且不得为 `.`、以点开头或包含 `..`（与 `NfsPathResolver` 一致），否则 throw。
- `Mount-BatVirtualMedia -Slot <CD|HD> -ImageUri <uri> [-MediaType] [-SlotId] [-SlotPath] [-ActionPath] [-EjectActionPath] [-Backend 'smb'|'nfs']`：`Backend='smb'` 保持原逻辑；`Backend='nfs'` 时先对 `EjectActionPath` POST `{}`（忽略错误，记录 WARN），再向 `ActionPath`（缺省 `SlotPath`）POST `{"Image":"<uri>"}`，校验 2xx 后轮询槽位（`Get-Rf -Path <SlotPath> -NoMemo`，30×1s），满足任一即成功：`Connected=true`；或 `Inserted=true` 且（槽位 `Image` 为空或与请求 URI 忽略大小写相等）——真机 XorcoreBMC 3.30 的 `Connected` 可能持续为 false 但已实际挂载。成功记 INFO 说明命中的判据；超时抛错并附带最后槽位状态（Connected/Inserted/Image）。
- `Dismount-BatVirtualMedia -Slot <CD|HD> [-SlotId] [-SlotPath] [-ActionPath] [-Backend 'smb'|'nfs']`：`nfs` 时以 `Connected` 或 `Inserted` 为已挂载判据——仅当 `Connected` 与 `Inserted` 均为 false 才视为已断开直接返回；否则向 `ActionPath` POST `{}`；400/404/409 时重读 `Connected`/`Inserted`，仅两者均为 false 才判幂等成功，否则抛错并带最后状态（Connected/Inserted）；其余非 2xx 抛错并带最后状态。`smb` 保持原逻辑。
- `Start-BatNfsHost -ExePath <path> -Root <dir> -Export <name> -AllowIp <ip> [-BindIp <ip>] -ReadyFile <file> [-LogFile <file>] [-TimeoutSec 15]` → 返回 `[pscustomobject]@{ Process; ReadyFile }`；参数用 `--key="<value>"` 形式传给 exe（避免路径空格问题）；轮询 ready 文件，`status=error` 或进程提前退出即 throw（含 message）；超时杀进程并 throw。
- `Stop-BatNfsHost -Process <process>`：进程存在则 `Kill()` 并等待退出（吞异常），并释放 NFS 宿主命名互斥体。
- NFS 宿主命名互斥串行化：`Start-BatNfsHost` 启动子进程前获取 `Global\AotoDevOpsNfsHost`（无权限回退 `Local\AotoDevOpsNfsHost`）命名互斥体，启动失败/`Stop-BatNfsHost` 时释放；多台 Xorcore 并发安装共用固定端口 111/2049/20048，后一台等待前一台完成。
- `Invoke-BatInstall -Plan ... [-NfsHostExe <path>]`、`Invoke-BatHostWorker -Plan ... [-NfsHostExe <path>]`、`Invoke-BatHostPipeline -Plan ... [-NfsHostExe <path>]`；并发 worker 透传 `NfsHostExe`。
- `Invoke-BatHostPipeline` 在预检后按 `$precheck.MediaBackend` 分支：
  - `smb`：完全保留现有步骤（`Initialize-BatShare` → `New-BatCifsUri` → `Mount-BatVirtualMedia -Slot 'CD'/'HD'` → 收尾卸载）。
  - `nfs`：要求 `NfsHostExe` 存在（否则返回 `FAILED(NFS_HOST_MISSING)`）；导出名取 `Get-BatShareNameFromUnc -Unc $unc`，服务地址取 `Get-BatShareServerFromUnc -Unc $unc` 或 `Get-BatShareServerAddress`；`Start-BatNfsHost` 的 `Root`=`$sharePath`、`AllowIp`=`$ip`、`BindIp`=`$serverIp`、`ReadyFile`=plan 目录下 `nfs-ready-<ip>.json`、`LogFile`=plan 目录下 `nfs-<ip>.log`；CD/HD URI 用 `New-BatNfsUri`；挂载用 `$precheck.Slots` 中 Role=CD/HD 的 `Id/Path/InsertAction/EjectAction`，`Backend='nfs'`；收尾用对应槽位 `Dismount-BatVirtualMedia ... -Backend 'nfs'`；`finally` 中 `Stop-BatNfsHost`（覆盖挂载失败、等待失败、收尾失败所有路径）。
- `Invoke-BatHostPipeline` 中 `Start-BatNfsHost` 抛错时返回 `FAILED(NFS_HOST_START_FAILED)`（保留脱敏后的启动失败原因），不继续挂载。
- 清理 `Invoke-BatCleanup` 的 NFS 分支使用 `Get-BatVirtualMediaSlots -SlotMatch <SlotMatch> -AllowPartial`：只返回实际存在的 CD/HD 槽位并逐槽 Eject，单槽失败不阻断其他槽位与引导回落，全部尝试后汇总失败。
- 现有 `test-orchestrator.ps1` 中 `Invoke-BatHostPipeline` 桩函数需兼容新增可选参数 `$NfsHostExe`。

- [ ] **Step 1: 写失败测试** `tests/test-xorcore-adapt.ps1`：断言品牌能力（XorcoreBMC/H3C）；用桩 `Get-Rf` 返回 Xorcore 形态 `VirtualMedia`（CD1/HD1 + Actions + `MediaTypes`）验证 `Get-BatVirtualMediaSlots -SlotMatch mediaTypes` 映射与动作路径；`New-BatNfsUri` 正常与非法字符抛错；`Mount-BatVirtualMedia -Backend nfs` 请求顺序（先 Eject 空 body，再 Insert 仅 `Image`）、URI 校验与成功判据（Connected=true；或 Inserted=true 且 Image 为空/与请求 URI 忽略大小写相等；Image 不匹配不算成功）；`Dismount-BatVirtualMedia -Backend nfs` 幂等与成功（含真机形态 Connected=false + Inserted=true 仍发 Eject，400/404/409 复查仍 Inserted=true 判失败）；`Invoke-BatPrecheck` 在 Xorcore 品牌下固件 3.30 不拦截（桩 `Connect-HDM`/`Get-Rf`/`Get-RfCurrentBrandName`）。同时更新/确认既有 `test-precheck.ps1`、`test-media.ps1`、`test-orchestrator.ps1` 通过。
- [ ] **Step 2: 跑测试确认新用例失败**：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-xorcore-adapt.ps1`。
- [ ] **Step 3: 实现脚本改动**（按 Interfaces；`Bat-Media.ps1` 的 SMB 分支行为不得改变）。
- [ ] **Step 4: 跑全部受影响脚本测试**：`test-xorcore-adapt.ps1`、`test-precheck.ps1`、`test-media.ps1`、`test-orchestrator.ps1`、`test-entry.ps1`、`test-e2e-mock.ps1`，全部通过。
- [ ] **Step 5: 报告**改动与测试输出（不提交）。

---

### Task 4: 共享层 HTTP 稳健性

**Files:**
- Modify: `shared/powershell/H3C-Redfish-Lib.ps1`（`Invoke-CurlRawLegacy` curl 参数加 `'--ssl-no-revoke'`；`Invoke-Rf` 对 `Method='GET'` 且 `Status=-1` 重试最多 2 次，间隔 500ms）
- Sync: 运行 `build\Sync-Shared.ps1`（同步到 `aoto-dev-ops/vendor`、`h3c-bios-config/scripts` 等）
- Test: `aoto-dev-ops/tests/test-http-retry.ps1`（新增）

**Interfaces:**
- `Invoke-CurlRawLegacy` 的 `$curlArgs` 首段增加 `'--ssl-no-revoke'`（不改其它参数与返回结构）。
- `Invoke-Rf`：仅当 `$Method -ieq 'GET'` 且 `$resp.Status -eq -1` 时重试，最多共 3 次尝试（初始 + 2 次重试，每次前 `Start-Sleep -Milliseconds 500`）；非 GET 与其它状态码不重试；最终仍返回最后一次响应语义（`-1` 时抛原错误文案）。

- [ ] **Step 1: 写失败测试** `tests/test-http-retry.ps1`：dot-source `vendor/H3C-Redfish-Lib.ps1` 后用同名桩覆盖 `Invoke-CurlRaw`：GET 前两次返回 `Status=-1`、第三次 `Status=200, Body='{"ok":true}'` → 断言调用 3 次且返回对象；GET 三次均 -1 → 断言调用 3 次并抛错；POST -1 → 断言只调用 1 次并抛错；静态断言 `vendor/H3C-Redfish-Lib.ps1` 中 `Invoke-CurlRawLegacy` 含 `--ssl-no-revoke`。
- [ ] **Step 2: 跑测试确认失败**：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-http-retry.ps1`。
- [ ] **Step 3: 修改共享层并同步**：编辑 `shared/powershell/H3C-Redfish-Lib.ps1`，运行 `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`，再跑 `build\Test-SharedSync.ps1` 确认无漂移。
- [ ] **Step 4: 回归**：`test-http-retry.ps1` 通过；`tools\dev\build.ps1 -Target all -Test` 全绿；`aoto-dev-ops\tests\test-precheck.ps1` 等脚本测试通过。
- [ ] **Step 5: 报告**（不提交）。

---

### Task 5: GUI 传递 `-NfsHostExe`

**Files:**
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/CliArgBuilder.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/BatchCliClient.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/ExecuteView.xaml.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Cli/CliArgBuilderTests.cs` 或 `CliArgBuilderBatchTests.cs`

**Interfaces:**
- `CliArgBuilder.BuildInstall(..., string? nfsHostExe = null)`、`BuildRetry(..., string? nfsHostExe = null)`：非空时在 `-Json` 前追加 `"-NfsHostExe", Path.GetFullPath(nfsHostExe)`。
- `BatchCliClient.InstallAsync(..., ProcessRunnerOptions? options = null, CancellationToken ct = default, string? nfsHostExe = null)`、`RetryAsync(..., ProcessRunnerOptions? options = null, CancellationToken ct = default, string? nfsHostExe = null)`：透传给 argBuilder。
- `ExecuteView.OnInstallClick` / `OnRetryClick` 调用时传 `nfsHostExe: Environment.ProcessPath`（`Environment.ProcessPath` 为空时传 null）。

- [ ] **Step 1: 写失败测试**：`CliArgBuilder` 传 `nfsHostExe` 时参数含 `-NfsHostExe <绝对路径>` 且位于 `-Json` 之前；不传时不含该参数；`Retry` 同样覆盖。
- [ ] **Step 2: 跑测试确认失败**：`build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~CliArgBuilder"`。
- [ ] **Step 3: 实现**（按 Interfaces）。
- [ ] **Step 4: 跑测试确认通过**：`build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~Cli"`（以及 `BatchCliClient` 相关测试）。
- [ ] **Step 5: 报告**（不提交）。

---

### Task 6: 整支集成、真机端到端验收、文档、版本与打包部署

**Files:**
- Modify: `aoto-dev-ops/VERSION`（1.4.1 → 1.5.0）
- Modify: `aoto-dev-ops/docs/gui-manual.md`、`aoto-dev-ops/docs/operation-manual.md`（NFS 介质后端、Xorcore 说明、NFS 端口/防火墙注意）
- Modify: `aoto-dev-ops/README.md`（如涉及能力列表）
- Modify: `aoto-dev-ops/scripts/Bat-Report.ps1`（NFS/Xorcore 失败提示映射：MEDIA_MOUNT_FAILED 补充 NFS 说明、新增 NFS_HOST_MISSING / NFS_HOST_START_FAILED）
- Modify: `aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1`（`Start-BatNfsHost` 失败分支返回 `NFS_HOST_START_FAILED`）
- Modify: `aoto-dev-ops/tests/test-xorcore-adapt.ps1`（补失败提示与 `NFS_HOST_START_FAILED` 用例）
- Verify: 所有测试 + 真机 10.0.0.10 安装链路

**Steps:**
- [ ] **Step 1: 全量回归**：`tools\dev\build.ps1 -Target aoto -Test`；全部 `aoto-dev-ops\tests\test-*.ps1`；若 Task 4 已跑 `-Target all -Test` 可复用结果但需在最终改动后重跑 aoto 全量。
- [ ] **Step 2: 真机 T0/端到端验证（10.0.0.10）**：
  - 先用 `deploy.ps1 -Target aoto` 部署到 `C:\aoto-dev-ops-gui`（打包前 `pack-gui.ps1` 需先递增 VERSION）。
  - 验证：预检 `Ok=true`（无 `FIRMWARE_TOO_OLD`，槽位 CD1/HD1 命中）→ RAID `UseExisting` → NFS 子进程 ready → CD1/HD1 挂载成功（`Connected=true` 或 `Inserted=true` 且 `Image` 匹配）→ `Start-BatInstall` → `Wait-BatInstallComplete` 完成或给出明确证据；收尾卸载与 NFS 进程退出（`Get-Process` 无残留）。超时保留槽位与引导设置，但 NFS 宿主在 `finally` 中停止；重试挂载会无条件先 Eject 复位，cleanup 按槽位状态（Connected 或 Inserted）决定是否 Eject。
  - **完整安装会清空目标磁盘**，执行前必须向用户确认；若用户暂不确认，只做预检/挂载/卸载的可逆验证并记录。
- [ ] **Step 3: 文档与版本**：更新手册（Xorcore 安装说明、NFS 端口 111/2049/20048 与防火墙、无人值守前提、RAID 预配要求）；递增 `VERSION` 到 1.5.0。
- [ ] **Step 4: 打包与部署**：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\gui\pack-gui.ps1`；`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target aoto`（先关闭 GUI 或 `-Force`）；校验 `C:\aoto-dev-ops-gui\VERSION` = 1.5.0。
- [ ] **Step 5: 交付记录**：在 `aoto-dev-ops/docs/superpowers/notes/2026-12-27-xorcore-install-adaptation.md` 记录验证证据与遗留问题（不提交）。

---

### Task 7: 真机新发现修复——XorcoreBMC 无 BootProgress 的完成判定回退

**背景：** 真机 10.0.0.10 实测 XorcoreBMC 3.30 的 `/redfish/v1/Systems/1` 不返回 `BootProgress`（`PowerState=On`；一次性引导被消费后 `Boot.BootSourceOverrideEnabled=Disabled`），原 `Wait-BatInstallComplete` 永远等不到 `OSRunning`/`OSBootComplete` → `TIMEOUT`。每次主机启动周期 AuditLog 产生一条 `BIOS POST complete`；完整无人值守安装为 CD 引导第 1 次启动 + 硬盘 OS 第 2 次启动，共 2 条新的 `BIOS POST complete`。

**Files:**
- Modify: `aoto-dev-ops/scripts/Bat-Monitor.ps1`（`Get-BatInstallEvidence` 增加 `HasBootProgress`；新增 AuditLog 快照/基线/去重/证据组装辅助函数；`Wait-BatInstallComplete` 增加 `-Brand` 与回退判据）
- Modify: `aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1`（`Invoke-BatHostPipeline` 把 `$precheck.Brand` 传给 `Wait-BatInstallComplete`）
- Modify: `aoto-dev-ops/tests/test-xorcore-adapt.ps1`（新增 7.7a~h 回退判据用例；流水线桩透传品牌断言）
- Modify: `aoto-dev-ops/tests/test-monitor.ps1`（`HasBootProgress` 断言）
- Modify: `aoto-dev-ops/docs/superpowers/specs/2026-12-27-xorcore-install-adaptation-design.md`、`aoto-dev-ops/docs/operation-manual.md`、`aoto-dev-ops/docs/gui-manual.md`

**Interfaces / 行为：**
- `Wait-BatInstallComplete -TimeoutSec <int> [-Probe <scriptblock>] [-Sleep <scriptblock>] [-Brand <string>] [-AuditBaseline <object>]`；`-Brand` 默认空、`-AuditBaseline` 默认 `$null`，既有调用与测试桩兼容；传入非 null `-AuditBaseline` 时直接作为基线并跳过内部预读。
- 判定优先级：`Systems/1` 返回非空 `BootProgress` → 原判据不变（曾观察到 `PowerState=Off` → 当前 `On`、`BootSourceOverrideEnabled=Disabled`、`BootProgressLastState` 为 `OSRunning`/`OSBootComplete`；`PowerState=Off` 对所有帧无条件累计）；缺失/`null`/空（XorcoreBMC 真机）→ AuditLog 回退：
  - 建立基线：`XorcoreBMC` 在 `Start-BatInstall` 启动主机**之前**预读（`Invoke-BatHostPipeline` 采集并通过 `-AuditBaseline` 传入 `Wait-BatInstallComplete`；直接调用函数时在等待开始预读，其它品牌在首次发现缺失时建立基线）；读取 `/redfish/v1/Managers/1/LogServices/AuditLog/Entries` 最新 20 条建立基线（基线 `EventTimestamp` 集合 + 最大 `EventTimestamp`；集合 `Members` 需逐条 GET）。
  - 每轮读取最新 20 条，筛选 `Message` Trim 后精确等于 `'BIOS POST complete'` 且不在基线集合/晚于基线最大时间的新事件，按 `EventTimestamp` 去重累计（`'BIOS POST begin'` 等不计数）；**只用 `EventTimestamp`，严禁 `Created`（每次读取都变）**；不比较本地时间（BMC 时钟约 +28s）。
  - 新增 >= 2 且 `PowerState=On` 且 `BootSourceOverrideEnabled=Disabled`（字段缺失/为空视为满足）→ 成功，证据/日志含“XorcoreBMC 无 BootProgress，按 AuditLog BIOS POST complete 新增 2 次判定”。
  - 集合/条目 GET 失败或 404 容错跳过并继续轮询；集合首次读取失败时下一轮重试建立基线。
  - 超时失败证据/日志含 `PowerState`、`BootOverrideEnabled`、`BootProgressLastState`（空）、新增 POST complete 次数、最新 `EventTimestamp`、`BootProgress` 字段是否返回；返回结构与 `TIMEOUT` 错误码不变。
- SEL 读取慢且有 PSU 幻影事件，不作为主判据。
- 已知限制：依赖 AuditLog `Members` 最新在前且只读前 20 条（20 条窗口需覆盖单次轮询间隔内新增事件）；若 BMC 时钟回拨导致新事件 `EventTimestamp` 不晚于基线最大值，可能漏计；该判据是 BMC 侧启发式证据，`DONE_UNVERIFIED` 仍需人工核对。

**Steps:**
- [x] **Step 1: 补测试**：Xorcore 成功（基线 T0 → 轮询 T1 未完成 → T2 成功）、仅 1 条超时、`EventTimestamp` 去重（`Created` 变化不重复计数）、GET 失败/404 容错、H3C 回归（BootProgress 正常走原判据且不读 AuditLog）、非 Xorcore 无 BootProgress 同样回退、`BootSourceOverrideEnabled` 缺失视为满足、`HasBootProgress` 断言；复审补充 Off/Enabled 超时、早于基线最大时间旧事件不计入、`BIOS POST begin` 不计数、单次快照 2 条直接成功、`-AuditBaseline` 不内部预读、H3C Off 帧缺 BootProgress 累计 sawOff、流水线启动前预读基线顺序用例。
- [x] **Step 2: 实现** `Bat-Monitor.ps1` 回退判据与 `Bat-Deploy-Lib.ps1` 品牌透传、`Start-BatInstall` 前基线预读与 `-AuditBaseline` 传递。
- [x] **Step 3: 回归**：`test-xorcore-adapt.ps1`、`test-monitor.ps1`、`test-orchestrator.ps1`、`test-precheck.ps1`、`test-media.ps1`、`test-entry.ps1`、`test-e2e-mock.ps1` 全部通过。
- [x] **Step 4: 文档同步**：设计文档 §3.3、操作手册 §15.4、GUI 手册 5.7 与 TIMEOUT 排查说明。

---

### Task 8: Kylin 目标盘动态选择（%pre，不写死 sda/sdb）

**背景：** XorcoreBMC 真机安装 Kylin V10 SP3：应答盘是 64MB FAT32、卷标 `OEMDRV` 的虚拟 USB（HD1），在安装器中占 `/dev/sda`；真正目标盘是 RAID 逻辑盘 `/dev/sdb`（1.1T）。原 ks 写死 `ignoredisk --only-use=@@DISK@@`（`diskIndex=0`→`sda`），安装器停在“安装目的地未选中”。anaconda `preScriptPass` 先执行 `%pre` 再解析主 ks，可用 `%pre` 动态选盘后生成 `/tmp/bat-disk.ks` 再由 `%include` 引入。

**Files:**
- Modify: `aoto-dev-ops/templates/kylin-ks.template`（`%pre --interpreter=/bin/bash --log=/tmp/bat-disk-detect.log --erroronfail` 动态选盘 + `%include /tmp/bat-disk.ks`）
- Modify: `aoto-dev-ops/scripts/Bat-AnswerMedia.ps1`（仅更新 `Get-BatAnswerDiskName` / `New-BatKylinKs` 注释，不改签名与逻辑）
- Modify: `aoto-dev-ops/tests/test-answer.ps1`（契约断言改为 `%pre`/`PREFERRED`/`%include`/`OEMDRV` 与 `$target`）
- Modify: `aoto-dev-ops/docs/operation-manual.md`、`docs/gui-manual.md`、设计文档、交付记录

**行为：**
- `%pre` 识别应答盘（`/dev/disk/by-label/OEMDRV` → `readlink -f` + `lsblk -no PKNAME`），遍历 `lsblk -dn -o NAME,TYPE,RM,RO` 的整盘，排除应答盘/可移动盘（`RM=1`）/只读盘（`RO=1`）/光驱/`FSTYPE=iso9660`/小于 1GiB 设备（`OEMDRV` 卷标匹配大小写不敏感 `grep -qxi`）；优先 `PREFERRED`（`diskIndex` 渲染，默认 `0`→`sda`），仅 `PREFERRED="sda"` 且不在候选时回退最大候选盘，`PREFERRED!="sda"` 且不在候选时失败（不静默改选其他盘）；最多重试 5 次（间隔 2s，第 5 次失败后不再 sleep）。
- 写入 `/tmp/bat-disk.ks`：`ignoredisk`/`clearpart`/`part`/`bootloader` 全部使用 `$target`；主 ks 顶层以 `%include /tmp/bat-disk.ks` 引入（位于 `%pre` 的 `%end` 之后）。
- 找不到目标盘：输出中文错误到 stderr 并 `exit 1`，`--erroronfail` 中止安装（不生成 `/tmp/bat-disk.ks`）；非 `sda` 优先盘不可用时明确提示“指定的优先盘 $PREFERRED 不可用（可能为应答盘/可移动盘/光驱/小于 1GiB 或不存在），为避免误装到其他盘已中止”。
- `diskIndex` 保留为优先盘提示（只映射 `sd*`；NVMe 等盘无法指定，按自动选最大候选盘处理）；默认/`0` 时 `sda` 不可用（如应答盘）自动选最大候选盘，显式非 `sda` 盘不可用时报错中止；多盘环境需核对盘符/容量后再执行（破坏性操作）；不写死 `sda`/`sdb`。

**Steps:**
- [x] **Step 1: 改模板与注释**（仅上述两个文件，PowerShell 渲染逻辑不变）。
- [x] **Step 2: 更新 `tests/test-answer.ps1` 契约断言**：渲染 ks 含 `%pre --interpreter=/bin/bash`、`--erroronfail`、`PREFERRED="sda"`（`DiskIndex=0`）/`PREFERRED="sdb"`（`DiskIndex=1`）、`%include /tmp/bat-disk.ks`，不再出现静态 `ignoredisk --only-use=sda` / `bootloader --boot-drive=sda` / `--drives=sda` / `--ondisk=sda`；模板含 `OEMDRV` 排除与 `$target` 动态命令。
- [x] **Step 3: 跑 `aoto-dev-ops\tests\test-answer.ps1`**；用 WSL `bash -n` 对模板与渲染 ks 的 `%pre` 脚本做语法检查，并用模拟命令自检选盘逻辑（排除应答盘、优先盘、无候选盘报错）。
- [x] **Step 4: 文档同步**（操作手册 §15.1/§11、GUI 手册磁盘序号与 5.7、设计文档 §1/§3.3、本计划与交付记录）。
- [x] **Step 5: 独立复审修复**：显式非 `sda` 优先盘不可用不再静默回退（`detect_target` 返回非 0，重试后 `exit 1` 且不生成 `/tmp/bat-disk.ks`，错误信息区分两种情况）；`lsblk -dn -o NAME,TYPE,RM,RO` + `[ "$ro" = "0" ]` 排除只读设备；`lsblk -n -o FSTYPE ... grep -qxi "iso9660"` 排除 ISO 文件系统设备；`grep -qxi "OEMDRV"` 大小写不敏感；第 5 次失败后不再 `sleep 2`。测试补 `%pre`/`%end` 配对与 `%include` 顶层位置、无硬编码 `--drives=sda`/`--ondisk=sda`、RO/iso9660/大小写/非 sda 不回退/`sleep` 守卫断言；WSL `bash -n` 与模拟场景（sda 回退最大、sdb 不可用 exit 1 不生成文件、sdb 优先、RO/iso9660/小写 oemdrv 排除、无候选盘）全部通过。

---

### Task 9: Kylin 补丁 ISO 注入（真机新增：OEMDRV 自动检测未触发）

**背景：** 真机 10.0.0.10（`XorcoreBMC` 3.30）安装 Kylin V10 SP3 时，安装器未自动加载 HD1（卷标 `OEMDRV`）上的 `ks.cfg`：应答镜像内容正确（WSL `blkid` 验证 `LABEL=OEMDRV`、根目录有 `ks.cfg`），真机 `lsblk` 也能看到 64MB `OEMDRV` 设备，但安装器中 `/run/install/ks.cfg` 不存在（initrd 的 OEMDRV 自动检测规则未触发），安装停在语言选择页。由用户确认采用补丁 ISO 副本注入 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`。

**Files:**
- 当前：`C:\ProgramData\AotoDevOps\share\Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260-ks.iso`（share 下的补丁副本；同目录原 ISO 文件名无 `-ks`；生成脚本待产品化，尚未加入仓库）
- 待产品化：补丁 ISO 生成脚本（仓库内暂无，不要假设已有脚本路径或命令）

**行为：**
- 原 ISO 不修改；生成补丁副本，等长覆写 ISO 内 3 处引导配置：`/EFI/BOOT/grub.cfg`（ISO 中 2 处：根目录与 `/images/efiboot.img` 内副本）与 `/isolinux/isolinux.cfg`（1 处）。
- 在 3 个安装引导项（默认安装、`Test this media & install`、`basic graphics mode`）的 `linuxefi`/`linux` 行追加 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`；`Rescue` 项不注入。
- 文件字节数不变（4,685,445,120）；原 ISO SHA256 `576A6C64A288840B0794E861518D79433E2D8B4B5D426BDF05D553BB27BCCBBE` 不变；补丁 ISO SHA256 `C111445AAAA94CF3A60494251CC074179E9DF4D97B987B43E548D9B9AB1CB481`。
- `prepare -Iso` 需传入补丁 ISO；启动后跳过语言选择页，进入“安装信息摘要”（安装器中 `/run/install/ks.cfg` 存在），配合 Task 8 的 `%pre` 动态选盘可继续无人值守安装。

**Steps:**
- [x] **Step 1: 真机诊断**：确认应答镜像正确（WSL `blkid` 验证 `LABEL=OEMDRV`、根目录 `ks.cfg`）、真机 `lsblk` 可见 64MB `OEMDRV` 设备，但 `/run/install/ks.cfg` 不存在，安装停在语言选择页。
- [x] **Step 2: 生成补丁 ISO 副本**：等长覆写 3 处引导配置（2 处 `grub.cfg` + 1 处 `isolinux.cfg`），3 个安装引导项追加 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`（Rescue 不注入）；校验字节数与原 ISO SHA256 不变、补丁 ISO SHA256 如上。
- [x] **Step 3: 真机验证**：补丁 ISO 启动后跳过语言选择页并加载 `ks.cfg`（`/run/install/ks.cfg` 存在），进入“安装信息摘要”；随后暴露磁盘选择问题，已由 Task 8 修复。
- [ ] **Step 4: 补丁 ISO 生成脚本产品化**（待办，尚未实施）：将一次性补丁生成过程固化为仓库脚本并补充测试/文档；当前不要假设仓库里已有该脚本或命令。


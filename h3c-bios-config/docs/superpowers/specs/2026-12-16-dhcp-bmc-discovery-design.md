# DHCP 配址发现（本机临时 DHCP 服务器）设计

## 1. 意图

现场把服务器 BMC 管理口（H3C eth1）改成 DHCP 后，BMC 的地址由 DHCP 分配，工具现有的
「TCP 443/80 端口扫描」只能扫已知网段，扫不到地址未知的 BMC。现在只能临时用第三方工具
（`NetbootM-Dhcp.exe`，深度远程启动管理器）起一个 DHCP 服务器，让它给 BMC 发地址、再从
工具界面里抄 IP，回到本工具手工登录。

本功能把这条链路收进三套 GUI：在选定管理网卡上临时起一个最小 DHCP 服务，给 BMC 发地址并
记录 MAC→IP，随后自动用 Redfish 探测这些地址，直接把可用 BMC 作为候选列出来；扫描结束后
自动移除临时网络配置，恢复原状。

## 2. 目标

- 新增共享脚本 `Invoke-HdmDhcpDiscovery.ps1`（canonical 在 `shared/powershell/discovery/`），
  通过现有 `build/Sync-Shared.ps1` 物化到 h3c 与 aoto 两侧，作为唯一实现。
- 选定网卡若没有池网段地址，自动临时添加一个（池外、空闲）地址；结束（含异常/取消）时移除。
- 内置最小 DHCP 服务器（仅 DHCP，不做 PXE/TFTP）：应答 DISCOVER/REQUEST，分配地址、记录租约。
- 租约产生后自动调用现有 `Find-HdmScan` 做 Redfish 探测，候选 `source=dhcp`，可展示
  厂商/型号/SN/是否需登录；GUI 可直接选中登录。
- 三套 GUI（FRU、BIOS Config、批量装机）都能触发；共享一套执行器与一套弹窗，壳只负责
  「怎么跑脚本 / 怎么回填」。
- 发现后支持**批量下发**：对勾选的多台 BMC 一次性下发相同的 BIOS 设置项与 FRU 字段
  （三 GUI 共享弹窗多选直接执行；批量装机另提供 hosts.csv → plan.json 的批量命令，见 §14）。
- 发现后支持用**固定地址访问 DHCP 模式的 BMC**：本机 DHCP 按 MAC 保留表给它固定地址
  （BMC 保持 DHCP 不变，见 §15）。
- 非管理员时按现有 `LocalIpElevation` 模式 UAC 提权；取消授权不做任何修改。
- 结束必须还原：临时 IP、临时防火墙规则、监听端口全部清理；异常被硬杀时下次运行能识别并清理残留。

## 3. 非目标

- 不做 PXE/TFTP/引导文件分发（NetbootM 的这部分能力不需要）。
- 不做被动 DHCP 嗅探（监听现网 DHCP 报文）；本期只做「本机当 DHCP 服务器」。
- 不读取/依赖 `NetbootM-Dhcp` 的 `pxeboot.ini` 租约文件。
- 不做 IPv6 链路本地、SSDP、mDNS 发现。
- 不做与发现无关的 BMC 配置改造；「用固定地址访问 DHCP 模式的 BMC」「批量下发 BIOS/FRU」单独见
  §15 / §14（批量复用现有单机脚本能力，不新写改写引擎）。
- 不支持 DHCP 中继（`giaddr != 0`）跨网段分配；收到中继请求只记录并忽略。
- 不替代现有按网段扫描（`H3C-Discover.ps1` / `Invoke-HdmDiscovery.ps1` 接口保持原样，不改参数）。

## 4. 反目标（即使技术上跑通也算失败）

- 现场还有别的 DHCP 服务器时，静默和它抢答，导致 BMC 拿到别人分配的地址而工具记录错误 IP。
- 扫描结束后网卡多出一个 IP、或防火墙多出一条规则没删掉。
- 在办公网/业务网误发地址，给非 BMC 设备分配 IP 造成地址冲突。
- 管理员权限仅用于「改网络」，却被用来做其它持久化改动。

## 5. 已确认决策（用户）

1. **主场景**：笔记本直连 BMC 管理口或独占管理网，本机临时当 DHCP 服务器（方案 A）。
2. **实现层**：共享层实现，三套 GUI 统一（共享脚本 + 共享执行器 + 共享弹窗）。
3. **网卡地址**：自动加**池外**临时 IP（作为服务器地址），结束还原（需要管理员/UAC）。

## 6. 总体方案

```
GUI（FRU / Config / aoto）
  └─ 共享弹窗 DhcpDiscoverDialog（选网卡 / 池 / 超时 / 安全确认）
       └─ IDhcpDiscoverService（壳实现：拼参数、提权启动、解析 result.json）
            └─ Invoke-HdmDhcpDiscovery.ps1（共享，唯一实现）
                 ├─ 校验参数 + 检查占用
                 ├─ [提权进程内] 加临时 IP（如需）+ 临时防火墙规则（如需）
                 ├─ UDP/67 起最小 DHCP：DISCOVER→OFFER、REQUEST→ACK，记租约
                 ├─ 租约 IP 交给 Find-HdmScan 探测（source 覆写为 dhcp）
                 └─ finally：删临时规则 → 删临时 IP → 写 result.json

批量（发现之后，见 §14）
  ├─ 三 GUI 共享弹窗多选 → BatchMutationRunner（Core）→ 逐台调单机脚本
  └─ aoto：多选 → hosts.csv → prepare → plan.json
       └─ Batch-OSDeploy.ps1 -Command bios-apply/fru-set
            └─ Invoke-HdmBatchApply.ps1（共享）→ 逐台调本地单机脚本 → 聚合 JSON

固定分配（见 §15）
  弹窗录入 MAC→固定 IP → 作为 -Reservations 随同一次 DHCP 发现传入 → 命中 MAC 每次都拿到该地址
  （BMC 保持 DHCP 不变，本机 DHCP 侧做保留，BMC 侧零改动）
```

## 7. 脚本设计

### 7.1 文件与物化

| 文件 | 说明 |
| --- | --- |
| `shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1` | 新增，唯一实现 |
| `shared/powershell/discovery/HdmDiscovery.contract.md` | 增加 `mode=dhcp` 与 `leases`/`network` 字段说明 |
| `build/SharedSync.Map.ps1` | 增加新脚本到 h3c、aoto 两处映射 |
| `h3c-bios-config/scripts/discovery/*`、`aoto-dev-ops/components/HdmDiscovery/*` | 生成物，由 `Sync-Shared.ps1` 物化，不手改 |
| `shared/powershell/H3C-Config.ps1`、`shared/powershell/H3C-FRU.ps1` | 由 h3c 提升为 canonical，物化到 h3c/scripts 与 aoto/vendor（§14.2）|
| `shared/powershell/batch/Invoke-HdmBatchApply.ps1` | 新增，批量编排（§14.3），物化到 h3c/scripts/batch、aoto/components/HdmBatch |
| `shared/powershell/bios-targets.json`（及 `bios-profiles/`，若 `Apply` 引用）| 随 `H3C-Config.ps1` 一并物化到 aoto/vendor（§14.2 依赖核查）|

脚本只依赖 `H3C-Redfish-Lib.ps1`（dot-source），不引入 Npcap/第三方 DLL，不新增 exe。
批量脚本另依赖同目录物化的 `H3C-Config.ps1` / `H3C-FRU.ps1`（子进程调用，非 dot-source）。

### 7.2 参数

| 参数 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `-Action` | string | `Discover` | `Discover`=正常发现；`Cleanup`=只按 `-StatePath` 清理残留（提权后单独调用） |
| `-StatePath` | string | `''` | `Cleanup` 时必填，指向 `dhcp-state.json` 的**绝对路径** |
| `-InterfaceIndex` | int | 必填 | 目标网卡索引（GUI 用 `LocalIpConfig.ReadAdapters()` 的网卡列表选择） |
| `-InterfaceAlias` | string | `''` | 仅用于日志/结果展示 |
| `-ServerIp` | string | 自动 | 本机作为 DHCP 服务器使用的地址；默认在池外自动挑空闲地址 |
| `-PoolStart` / `-PoolEnd` | string | `10.0.0.10` / `10.0.0.250` | 地址池起止（含） |
| `-PrefixLength` | int | `24` | 前缀长度，1–30 |
| `-Gateway` | string | `''` | 非空时下发 option 3；默认不下发网关 |
| `-DnsServer` | string | `''` | 非空时下发 option 6 |
| `-TimeoutSec` | int | `60` | 监听窗口，30–600 |
| `-ListenPort` | int | `67` | DHCP 监听端口；单测/回归注入高位端口用（如 1067），生产保持 67 |
| `-KeepListening` | switch | 关 | 默认「首个租约 ACK 后结束」；加此开关则听满整个窗口（多台批量场景） |
| `-StopFile` | string | `''` | GUI 取消用：监听循环每秒检查该文件，存在即优雅退出 |
| `-ClientKeywords` | string[] | `@()` | 可选白名单：只回应 option 60/12 命中关键字的客户端；空=全部回应 |
| `-Reservations` | string[] | `@()` | 固定分配：`"MAC=IP"` 列表（如 `"7C:6A:D7:E3:6C:A4=10.0.0.11"`），命中的 MAC 分配指定地址（见 §15） |
| `-ReservationsFile` | string | `''` | 固定分配表 JSON 的**绝对路径**（GUI 持久化用），文件为**对象包裹** `{"reservations":[{"mac":"...","ip":"..."}]}`；与 `-Reservations` 合并，同 MAC 冲突时以 `-Reservations`（临时录入）优先 |
| `-User` | string | `''` | 探测账号（回填候选 `user`） |
| `-PassEnv` | string | `AOTO_GUI_SECRET` | 口令来源环境变量（与现有契约一致，命令行不收明文口令） |
| `-SessionCachePath` | string | `''` | 透传 `Find-HdmScan`，复用已有登录 token |
| `-LibDir` | string | `''` | 定位 `H3C-Redfish-Lib.ps1`，规则同现有入口 |
| `-Json` / `-OutDir` | switch/string | 关/`''` | 输出契约 JSON；`-OutDir` 写 `<OutDir>\result.json`（UTF-8 无 BOM） |
| `-SkipNetworkChange` | switch | 关 | 调试/测试：不自动加 IP、不加防火墙规则、**同时跳过管理员校验**，要求网卡已有池内地址 |
| `-DryRun` | switch | 关 | 只校验参数与占用、不监听，输出将要执行的网络变更计划 |

- **路径参数必须是绝对路径**（`-OutDir`、`-StopFile`、`-StatePath`、`-LibDir`、`-ReservationsFile`）：提权后工作目录变为
  `System32`，相对路径会解析失败；参数校验阶段发现相对路径直接 `exit 2`。

参数校验失败统一写错误并 `exit 2`；0 租约 `exit 1`；有候选 `exit 0`（与现有入口一致）。

### 7.3 执行流程

```
1. 参数校验（池合法、池内地址数 ≤ 253、ServerIp 不在池内、前缀 1–30、路径为绝对路径；
   保留表：MAC 合法、保留 IP 在池网段内且不与 ServerIp 冲突、表内 IP 不重复）
2. 读取网卡：必须存在、非回环、非虚拟网卡（沿用 LocalIpConfig 的虚拟网卡判定口径）
3. 判断 ServerIp：
   a. 网卡已有同网段**且在池外**的地址 → 用它（不再加 IP）；若现有地址落在池内则不可用，按 b 另找
   b. 否则从池外按 .254→.2 找空闲地址，ARP/邻居表 + 1 次 ping 判定未被占用
   c. 找不到 → exit 2 并提示手工指定 -ServerIp
4. 记录原始状态到 <OutDir>\dhcp-state.json（网卡索引、新增 IP、防火墙规则名）
5. 若未提权：提示需以管理员运行（GUI 负责提权）；脚本自身也做管理员校验
   （`-SkipNetworkChange` 时跳过本校验）
6. 加临时 IP（New-NetIPAddress）
7. 防火墙为启用状态时加临时入站规则（UDP 67，绑定当前 powershell.exe，Profile=Any），
   结束时删除；`-SkipNetworkChange` 时跳过 6/7
8. 绑定 UDP 0.0.0.0:<ListenPort>（SO_REUSEADDR + Broadcast）；绑定失败 exit 2（提示已有 DHCP 服务占用）
9. 循环收包直到：首个租约且未 -KeepListening / 超时 / StopFile 出现
   - 解析 BOOTP/DHCP，仅处理 DISCOVER(53=1)、REQUEST(53=3)，giaddr!=0 记录后忽略
   - 可选 ClientKeywords 过滤
   - 分配/复用租约（**先查保留表**，命中即用其固定 IP；否则走池顺序），冲突检测后回 OFFER/ACK
   - 每笔租约立即写一行日志（MAC/IP/主机名/厂商类），并写 progress.json
10. 关闭 socket
11. **先探测、后还原**：临时 IP 仍在时，对租约 IP 逐个 /32 调 Find-HdmScan（走现有品牌探测/认证逻辑），
    把命中候选的 Source 覆写为 'dhcp'，合并 scanned/summary
    （顺序不能反：先删 IP 会丢失到租约网段的路由，探测必然全失败）
12. finally：删防火墙规则 → 删临时 IP（只删本次加的）→ 删除 dhcp-state.json
    - 用户点「停止」：跳过第 11 步，直接还原
13. 输出契约 JSON（stdout 与 <OutDir>\result.json 同构），`network.restored` 反映还原结果
```

> 顺序说明：监听结束到还原之间是本脚本唯一持有临时 IP 的窗口；探测必须放在这个窗口内。
> 若探测耗时较长，`progress.json` 会进入 `probe` 阶段并显示剩余预算，GUI 不至于误判卡死。

### 7.4 网络配置生命周期与残留清理

- 只增删「本次新增的那个地址」，不动网卡原有静态 IP/DHCP 状态；不加网关、不改 DNS、不动路由。
- 防火墙规则名固定前缀 `H3C-DHCP-Discovery-<pid>`，`finally` 按名字删除，避免误删用户规则。
- `dhcp-state.json` 在加 IP **之前**写入，还原成功后删除；启动时若在
  `%TEMP%\hdm-dhcp-discovery\*.json` 发现上次残留（进程已不存在），按记录清理并写日志，
  清理失败只告警不阻断（避免残留导致下次无法加同一地址）。
- **强制还原入口**：`-Action Cleanup -StatePath <绝对路径>` 只做「删规则 + 删 IP」，不监听。
  `-StatePath` 缺失/非绝对 → exit 2；清理成功 → exit 0；清理出错 → exit 2。
  GUI 在提权进程超时/失去响应时用它（再次 UAC），不依赖父进程杀子进程。
- 临时 IP 若被系统拒绝（地址冲突），回退下一个空闲地址，最多重试 5 次。

### 7.5 进度文件 `progress.json`

提权进程无法重定向 stdout，进度用文件通道：脚本每 ≤1s 覆盖写 `<OutDir>\progress.json`（UTF-8 无 BOM）：

```json
{ "phase": "listen|probe|restore|done|error", "elapsedSec": 12.4,
  "packets": 7, "leases": 2, "message": "等待 BMC 发起 DHCP 请求…" }
```

GUI 每 500ms 轮询该文件更新计时/租约/阶段文案；文件缺失不报错（只在结束时一次性展示结果）。

### 7.6 DHCP 报文与分配策略

- 报文：BOOTP 固定头 236 字节 + magic cookie `0x63825363` + options + `0xFF`，总长补足 300 字节。
- 应答选项：`53` 消息类型、`54` 服务器标识、`51` 租期 600s、`58` T1=300、`59` T2=525、
  `1` 子网掩码；`-Gateway` 非空加 `3`；`-DnsServer` 非空加 `6`。
- 回复方式：`yiaddr`=分配地址，广播到 `255.255.255.255:68`（复制请求 flags/xid/chaddr）。
- **保留优先**：MAC 命中 `-Reservations`/`-ReservationsFile` 时直接分配其固定 IP（跳过往池顺序扫描），
  租约标记 `reserved=true`；固定 IP 须仍在池网段内且不与 `-ServerIp` 冲突（参数校验阶段保证）。
- 分配：未命中保留时按池顺序找空闲地址，同 MAC 在本会话内复用同一地址；先查 `Get-NetNeighbor`/`arp -a`
  是否已被别的 MAC 占用（Reachable/Stale 均跳过），再 ping 一次（超时 150ms，不回视为空闲）。
- REQUEST 处理：option 54 等于本机或未带 54 且 option 50 等于本机给该 MAC 的租约 → ACK；
  option 54 指向别的服务器 → 忽略（不 NAK，避免干扰现网）。
- 池耗尽：停止分配并写一条告警租约日志，不退出（仍可等待其它 REQUEST）。
- 监听绑定 0.0.0.0:67 的限制：Windows 下无法只绑单网卡，若同机多网卡同时收到 DHCP 广播，
  以「池网段匹配 + 分配记录」为准；文档与 GUI 提示「请在管理网卡所在网络使用」。

### 7.7 探测与结果 JSON

在现有契约上**只增字段不改旧字段**，`command` 仍为 `discover`，新增 `mode`：

```json
{
  "command": "discover",
  "mode": "dhcp",
  "ranges": ["10.0.0.12/32", "10.0.0.13/32"],
  "candidates": [
    { "ip": "10.0.0.12", "port": 443, "brand": "H3C", "base": "https://10.0.0.12",
      "source": "dhcp", "authRequired": true, "scheme": "https", "user": "admin",
      "product": "H3C UniServer R4900 G5", "serial": "CN123456", "vendor": "H3C" }
  ],
  "scanned": [ { "target": "10.0.0.12:443", "ip": "10.0.0.12", "port": 443,
                 "state": "open", "brand": "H3C", "reason": "" } ],
  "leases": [ { "mac": "7C:6A:D7:E3:6C:A4", "ip": "10.0.0.12", "hostname": "HDM-XXXX",
                "vendorClass": "H3C", "messageType": "ACK", "reserved": false,
                "at": "2026-12-16T19:20:31+08:00" } ],
  "network": { "interfaceIndex": 17, "interfaceAlias": "以太网",
               "serverIp": "10.0.0.254", "prefixLength": 24,
               "poolStart": "10.0.0.10", "poolEnd": "10.0.0.250",
               "addedIp": true, "firewallRule": false, "restored": true,
               "reservations": 1 },
  "summary": { "hosts": 1, "targets": 2, "open": 1, "candidates": 1, "elapsedSec": 41.3,
               "leases": 1, "ignoredRelayed": 0 }
}
```

- `source=dhcp`：GUI 来源列显示「DHCP」。
- `leases[]` 供 GUI 展示 MAC/主机名，便于现场区分多台；不含口令。
  `leases[].reserved=true` 表示该租约由固定分配命中（见 §15）；`network.reservations` 为生效的保留条数。
- `network.restored=false` 时 GUI 必须红字提示「临时网络配置未完全还原」并给出要手工删的 IP。

### 7.8 退出码

| 退出码 | 含义 |
| --- | --- |
| 0 | 有候选 |
| 1 | 正常结束但 0 候选（无租约或无 BMC 响应；JSON 完整） |
| 2 | 参数错误 / 网卡不存在 / 端口被占用 / 管理员权限缺失 / 结果写入失败 |

## 8. GUI 设计

### 8.1 共享弹窗 `DhcpDiscoverDialog`（ServerTools.Gui.Wpf）

- 字段：网卡下拉（仅以太网、已连接优先，复用 `LocalIpConfig.ReadAdapters` 的过滤口径）、
  池起/止、掩码（默认 /24）、超时（30/60/120/180）、
  「分配成功即停止」勾选（默认勾选）、高级项「仅回应含关键字的主机」（默认关）。
- 安全确认：必须勾选「我确认该网络没有其它 DHCP 服务器，且只连接 BMC 管理口」才能点「开始」；
  未勾选时按钮禁用并显示原因。
- 进度：计时、阶段文案、已收包数、租约列表（MAC/IP/主机名），来源为 `progress.json` 轮询
  （500ms）；「停止」写 `stop.flag`。
- 结果：候选表（IP/端口/状态/厂商/产品/序列号），与现有候选表列一致；底部「选中该主机」。
- 批量：结果区支持多选（复用 `ScanRangeDialog`/候选表的多选口径），底部新增
  「批量下发 BIOS / FRU」按钮（见 §14）；aoto 壳另提供「多选加入 hosts.csv」。
- 固定分配：弹窗新增「固定分配」区，录入/编辑 MAC→固定 IP（可从租约行一键「固定该 MAC 为…」），
  持久化到本地 `dhcp-reservations.json`，随每次发现以 `-ReservationsFile` 传入（见 §15）。
- 结束提示：成功→「发现 N 台，已还原本机网络配置」；0 租约→排查建议（网线/BMC 是否开 DHCP/
  是否还有别的 DHCP 服务器）；还原失败→红字提示并显示「清理残留」按钮（走 `-Action Cleanup`，再次 UAC）。

### 8.2 接口

新增共享模型与接口（`ServerTools.Gui.Core` / `ServerTools.Gui.Wpf`）：

```csharp
public sealed record DhcpDiscoverRequest(
    int InterfaceIndex, string InterfaceAlias, string ServerIp,
    string PoolStart, string PoolEnd, int PrefixLength, int TimeoutSec,
    bool KeepListening, string User, string? Password,
    IReadOnlyList<string> ClientKeywords, IReadOnlyList<DhcpReservation> Reservations);

/// <summary>固定分配（保留地址）：MAC → 固定 IP，BMC 保持 DHCP 不变（见 §15）。</summary>
public sealed record DhcpReservation(string Mac, string Ip);

public interface IDhcpDiscoverService
{
    string ScriptPath { get; }

    /// <summary>progress 回调由执行器读 &lt;OutDir&gt;\progress.json 后转成 DhcpProgress；
    /// 不支持进度时传 null（弹窗退化为本地计时）。</summary>
    Task<DhcpDiscoverOutcome?> DiscoverAsync(
        DhcpDiscoverRequest request, IProgress<DhcpProgress>? progress, CancellationToken ct);

    /// <summary>还原失败后的「清理残留」：提权执行 -Action Cleanup -StatePath。</summary>
    Task<bool> CleanupAsync(string statePath, CancellationToken ct);
}

public sealed record DhcpDiscoverOutcome(
    DiscoverResult Result, IReadOnlyList<DhcpLease> Leases, DhcpNetworkInfo Network, string StatePath);

public sealed record DhcpProgress(string Phase, double ElapsedSec, int Packets, int Leases, string Message);
```

批量相关（新增，`ServerTools.Gui.Core`，见 §14.5/§14.6）：

```csharp
public interface IBatchMutationService
{
    /// <summary>对多台串行执行同一单机动作；各壳沿用其单机脚本的返回契约。</summary>
    Task<BatchOutcome> ApplyAsync(
        BatchMutationRequest request, IProgress<BatchHostProgress>? progress, CancellationToken ct);
}

public sealed record BatchMutationRequest(
    IReadOnlyList<string> Hosts, string Kind /* bios | fru */,
    string User, string? Password, string? ConfigPath, string? FruSet, int? DeviceId = null);

public sealed record BatchHostResult(string Host, bool Ok, string Reason);
public sealed record BatchHostProgress(string Host, int Index, int Total, string Phase);
public sealed record BatchOutcome(IReadOnlyList<BatchHostResult> Results, int Ok, int Failed, double ElapsedSec);
```

`BatchMutationRunner`（Core）负责串行编排；各壳的 `IBatchMutationService` 实现把它桥接到自己的单机脚本调用。
`BatchRequestFactory.Build(...)`（Core）把界面输入规范化为 `BatchMutationRequest`：`Kind` 仅 `bios`/`fru`、`Hosts` 去空白/去空/`OrdinalIgnoreCase` 去重保序后非空、`User` 非空、`bios` 要求 `ConfigPath` 为已存在的绝对文件、`fru` 要求 `FruSet` 每逗号项含 `=`，不合规抛 `ArgumentException`；常量 `BatchRequestFactory.Bios=="bios"` / `.Fru=="fru"`。

### 8.3 三个壳的接入

| 壳 | 入口 | 执行器 |
| --- | --- | --- |
| H3C FRU | 登录页「扫描」旁新增「DHCP 发现」按钮 | 新 `FruDhcpDiscoverService`：提权启动脚本，`-LibDir <绝对路径>\scripts` |
| H3C Config | 登录页与主窗口「扫描」旁新增「DHCP 发现」 | 新 `ConfigDhcpDiscoverService`：同上 |
| 批量装机 | `DiscoverView` 工具栏新增「DHCP 发现」 | 复用共享 `DhcpDiscoverDialog` + 共享 `ElevatedScriptRunner` **直接**提权调用 `Invoke-HdmDhcpDiscovery.ps1`（与 FRU/Config 一致）；**不经** `Batch-OSDeploy.ps1`（非提权 CLI 进程无法加 IP/绑 67），故不新增 `discover-dhcp` 命令 |

- FRU/Config 的弹窗选中候选后直接回填登录地址（与现有 `ScanRangeDialog` 行为一致）。
- aoto 弹窗选中候选后加入 `DiscoverView` 的候选行（可多选：`leases` 与候选一起展示）。
- 三个壳共用同一个 `DhcpDiscoverDialog`，差异只体现在 `IDhcpDiscoverService` 实现与
  `ShowPasswordBox` 等选项上；Config 不显示口令框（沿用会话缓存），与现有扫描一致。

### 8.4 提权与取消

- 新增共享 `ElevatedScriptRunner`（`ServerTools.Gui.Core`），复用 `LocalIpElevation` 的
  `runas + UseShellExecute + 等待退出 + 读 result.json` 模式，UAC 取消（1223）返回友好提示。
- 已管理员：直接 `ProcessRunner` 启动并重定向输出，命令日志按现有惯例打码落盘。
- 取消：父进程写 `<OutDir>\stop.flag`，脚本 ≤1s 内退出并完成还原。
- **提权子进程无法被子进程 Kill**（父进程非管理员）：不做 KillTree 兜底。
  父进程等待 15s 宽限期，仍未退出则标记「等待清理」，并启用「清理残留」按钮
  （`-Action Cleanup -StatePath`，再次 UAC）；同时提示检查 `network.restored`。
- 所有脚本路径、`-OutDir`、`-StopFile`、`-StatePath` 由执行器拼成绝对路径后传入。
- 口令：沿用 `AOTO_GUI_SECRET` 环境变量注入；提权进程的环境继承需实现期验证，
  验证不通过时退化为「只做端口探测（authRequired=true）」，登录仍由后续正常流程完成。

## 9. 异常矩阵

| 场景 | 行为 |
| --- | --- |
| 非管理员 | 由 GUI 提权；脚本自身检测到非管理员直接 exit 2 |
| UAC 取消 | 不做任何修改，提示「已取消管理员授权」 |
| 网卡被禁用/拔出 | 下拉中标记；开始前校验，不可用则提示 |
| 端口 67 被占用（本机已有 DHCP 服务/ICS） | exit 2，提示关闭占用方后重试 |
| 池内地址全被占用 | 继续监听并告警；超时后 0 租约提示扩大池 |
| 网卡已有同网段且池外地址 | 不再加 IP，直接用该地址当服务器标识；现有地址若落在池内则忽略，改按池外另找 |
| 找不到空闲服务器地址 | exit 2，提示手工指定 `-ServerIp` |
| 收到中继请求（giaddr≠0） | 记录 `ignoredRelayed`，不回应 |
| 收到别的 DHCP 服务器 OFFER（现场有第二个 DHCP） | 无法阻止；靠强制安全确认 + 结果中记录「同一 MAC 收到多服务器应答」告警 |
| 脚本被硬杀 | 残留 state 文件，下次启动自动清理临时 IP/规则并提示 |
| 提权进程无响应（父进程无权 Kill） | stop.flag 优先；15s 宽限期后置灰结果区并显示「清理残留」（`-Action Cleanup`，再次 UAC） |
| Redfish 探测超时/认证失败 | 仍列出候选（authRequired=true），不阻断结果 |
| 结果目录不可写 | exit 2，stdout 仍输出 JSON |

## 10. 测试与验收

### 10.1 自动化

- PowerShell 单测（`tests/test-dhcp-discovery.ps1`，并加入 `tests/run-all.ps1`）：
  - 参数校验：池非法、ServerIp 在池内、前缀越界、网卡不存在 → exit 2 且信息明确。
  - 报文编解码：固定字节样本 → 解析出 xid/MAC/option 53/60/12/50/54；构造 OFFER/ACK →
    字节长度、magic cookie、选项顺序、广播目标正确（纯函数，不开 socket）。
  - 租约分配：同 MAC 复用、池耗尽、被邻居表占用的地址跳过、ServerIp 不进入池。
  - 保留分配：命中 `-Reservations` 的 MAC 拿到指定地址、非命中走池顺序、保留 IP 越界/冲突 → exit 2。
  - 本地回环双 socket 模拟 DORA：用 `-ListenPort 1067` 与客户端高位端口注入，
    `-SkipNetworkChange` 跳过管理员校验与网络变更，验证 OFFER/ACK 与租约记录。
  - `-DryRun` 不产生任何网络变更，输出计划 JSON。
  - `-Action Cleanup`：按构造的 state 文件删除临时 IP/规则（用假网卡/假规则名验证幂等与容错）。
- GUI 单测（xUnit）：`DhcpDiscoverRequest` 参数拼装、`DhcpDiscoverOutcome` 解析、
  结果行映射（source=dhcp→「DHCP」）、UAC 取消分支、stop.flag 取消分支。
- 共享同步：`build/Test-SharedSync.ps1` 覆盖新脚本；`build/Sync-Shared.ps1` 物化后校验无漂移。
- 回归：共享层改动按 AGENTS.md 跑 `build.ps1 -Target all -Test`；脚本底层改动单独独立复审。

### 10.2 真机验收（必须现场做）

1. 笔记本网卡未配置地址，直连 H3C 服务器管理口，BMC eth1 为 DHCP。
2. 勾选安全确认 → 开始 → 30s 内出现租约，候选显示 H3C/型号/SN，可直接登录。
3. 结束 `ipconfig /all`：网卡恢复原状，无 10.0.0.254 等临时地址；`Get-NetFirewallRule`
   无 `H3C-DHCP-Discovery-*` 残留。
4. 点「停止」中途取消：仍完成还原。
5. 现场已有 DHCP 服务器时（另一台路由/服务器发地址）：确认弹窗提示生效，结果中给出
   「多 DHCP 服务器应答」告警，不把错误记录当成可用候选（Redfish 探测不到的 IP 只进 scanned）。
6. 批量场景：多台服务器接在同一管理交换机，`-KeepListening` 听满窗口，租约列表齐全。
7. 固定分配：录入 MAC→固定 IP（如 `10.0.0.11`）后重跑发现，确认该 BMC 每次都拿到 `10.0.0.11`，
   BMC 仍为 DHCP 模式（`AddressOrigin=Dhcp`），用户用 `10.0.0.11` 稳定访问。

## 11. 风险与缓解

| 风险 | 缓解 |
| --- | --- |
| 与现场 DHCP 抢答 | 强制安全确认；默认池避开常见业务网段；结果只把 Redfish 探测通过的地址作为候选；记录多服务器告警 |
| 终端安全软件拦截「DHCP 服务器」行为 | 文档说明；不落地服务、不注册开机项；仅本进程监听 60s |
| 提权进程环境变量丢失导致无法认证 | 实现期验证；退化为端口探测，不阻断发现 |
| 临时 IP 未还原 | `finally` + state 文件 + 下次启动自清理 + 结果字段 `network.restored` |
| Windows 无法只绑单网卡 67 端口 | 池网段匹配 + 文档提示；多网卡环境需用户确认 |
| 大池（>/24）分配过慢/扫描过慢 | 池上限 253 个地址；探测按现有 1024 上限与预算控制 |

## 12. 我的默认决定（实现期可直接按此做，评审可改）

1. 默认池 `10.0.0.10–10.0.0.250/24`（沿用现场 `NetbootM` 的 `pxeboot.ini` 习惯），
   服务器地址默认取池外 `.254`，被占用则向下顺延。
2. 默认「首个租约 ACK 后结束」，多台场景用弹窗勾选「持续监听」。
3. 默认不按厂商过滤客户端；高级项关键字过滤默认关闭。
4. 默认不下发网关/DNS（直连场景不需要），填写后才下发。
5. DHCP 租期固定 600s（只为拿地址，不参与续租管理）。
6. 不改现有 `H3C-Discover.ps1` / `Invoke-HdmDiscovery.ps1` 的任何参数与行为；
   新能力全部落在新脚本，避免并行开发中的 GUI 报错。
7. 新脚本、契约、共享弹窗、三壳执行器都进同一个计划；先共享脚本 + 单测，再 GUI，再 aoto。
8. **先探测、后还原**：探测必须在持有临时 IP 的窗口内完成；点「停止」时跳过探测直接还原。
9. 进度走 `<OutDir>\progress.json` 文件通道（提权进程无法重定向 stdout），GUI 500ms 轮询。
10. 新增 `-ListenPort` 与 `-SkipNetworkChange`（后者同时跳过管理员校验），专门给单测/CI 用。
11. `-OutDir`/`-StopFile`/`-StatePath`/`-LibDir` 强制绝对路径（提权后 CWD=System32）。
12. 提权子进程不尝试 KillTree；用 stop.flag + `-Action Cleanup` 兜底，避免父进程无权终止时误报成功。
13. 批量装机的 DHCP 发现复用共享弹窗与共享 `ElevatedScriptRunner` 直接调用共享脚本（同 FRU/Config），
    **不**给 `Batch-OSDeploy.ps1` 加 `discover-dhcp`（提权需求与 CLI 子进程模型冲突）。
14. 批量命令默认串行（`-Concurrency 1`）、继续错误（`-ContinueOnError`）、不改现有 8 个命令；
    aoto 新增 `bios-apply` / `fru-set`（「固定分配」不需要 aoto 批量命令，见 §15）。
15. 批量内容逐台相同（复用现有模板）；「固定地址」= 本机 DHCP 按 MAC 保留表分配（`-Reservations`），
    BMC 保持 DHCP 不变，**不改 `AddressOrigin`、不调用 network 写入**（见 §15）。
16. `H3C-Config.ps1` / `H3C-FRU.ps1` 提升为 shared canonical，接口与返回契约不变（仅物理位移 + 物化）。
17. 批量 BIOS 的 `ConfigPath` 只含 BIOS 行；编排脚本校验并拒绝 network/账号/协议行——因 `H3C-Config.ps1 -Action Apply`
    会无条件执行 network 写入（PATCH `AddressOrigin`），带入 network 行就会把 BMC 改成 Static（违背 §12#15/§15），
    且**不改** `H3C-Config.ps1` 接口。批量 FRU 改走 `-FruSet`（编排脚本内部转临时 JSON 调 `H3C-FRU.ps1 -JsonFile`；`-Set` 为 `[string[]]`、不支持分号串）。
    （实施期回写：canonical 编排脚本已落实该守卫；**Config GUI 载体直连 `H3C-Config.ps1 -Action Apply` 未复用它 → 记为 M-1 非阻塞遗留**，见 §14.5。）
18. 每台 `ok` 判定 = 单机子脚本**退出码 0**（不再额外解析单机 JSON）；`exit 3`（安全护栏拦截）计 failed 并记 `reason`。
19. `-Reservations`（临时录入）优先于 `-ReservationsFile`（持久化）；§7.3 3a 只接受「同网段且池外」的现有地址。

## 13. 已决策的开放项（用户已确认）

1. **默认池沿用 `10.0.0.10–10.0.0.250/24`**（与现场 `NetbootM` 的 `pxeboot.ini` 一致），
   不改为默认留空。
2. **批量装机支持「多选加入 hosts.csv」**：DHCP 发现结果列表支持多选，一键写入 `hosts.csv`
   （复用现有 `DiscoverView` 多选与 `HostsCsvService.Save`，去重 IP + `MarkPlanStale`）。
3. **提供「DHCP 固定分配（保留地址）」**：BMC 保持 DHCP，本机 DHCP 按 MAC 给它固定地址（见 §15）；
   §3 已相应调整。

## 14. 批量执行（BIOS 设置项 / FRU 字段）

> **实施期回写（2026-12-17）**：本节参数与结果契约已对齐最终实现——编排脚本收敛为 `-Kind` + `-Hosts <文件>`，结果字段为 `host/ok/reason`；`BatchMutationRequest` 增加 `DeviceId`；各壳批量服务见 §14.5，其中 Config 载体守卫缺口记为 M-1。

### 14.1 目标与原则

- 对多台已发现 BMC 一次性下发**相同的** BIOS 设置项与/或 FRU 字段（内容逐台相同，复用现有模板）。
- **批量 BIOS 只下发 BIOS 行**：编排脚本校验并拒绝 network/账号/协议行（§12#17）。原因：
  `H3C-Config.ps1 -Action Apply` 会无条件执行 network 写入（PATCH `AddressOrigin`），带入 network 行会
  把 BMC 改成 Static——正是 §12#15/§15 明令避免的（本功能要的是「BMC 保持 DHCP，本机 DHCP 做保留」）。
- **不新建「批量改写引擎」**：批量 = 对**现有单机脚本**的串行编排（loop + 每台调用），
  逐台复用单机脚本与其返回契约（用户决策「先复用现有单机能力」）。
- 一台失败不阻断其它台；逐台汇总结果；凭据不落明文。

### 14.2 前置：单机脚本共享化（新增，必须回归三 GUI）

- 将 `h3c-bios-config/scripts/H3C-Config.ps1` 与 `H3C-FRU.ps1` 提升为 shared 规范源：
  - canonical：`shared/powershell/H3C-Config.ps1`、`shared/powershell/H3C-FRU.ps1`
  - 物化：`h3c-bios-config/scripts/`、`aoto-dev-ops/vendor/`（新增 `SharedSync.Map` 条目）
- **脚本对外接口（参数名/类型/顺序/默认值）与返回契约保持不变**，仅物理位移 + 物化。
- **依赖处置（已核实；实现期先验证目录布局）**：`H3C-Config.ps1` 的 `Apply/Preview` 会读同目录
  `bios-targets.json`（h3c 专属、此前在 `SharedSync.Map` 中标注「不物化」），**不**引用 `bios-profiles`。
  因 aoto 也要执行 BIOS 下发 → **把 `bios-targets.json` 一并提升为 shared canonical 并物化到
  aoto/vendor**（现有「不物化」条目相应调整）。实施前先在 aoto 侧跑一次 `Apply -DryRun` 验证。

### 14.3 批量编排脚本（新增共享）

- `shared/powershell/batch/Invoke-HdmBatchApply.ps1`（新目录，物化到 h3c 与 aoto）。
- 参数（`param()` 全非 Mandatory，校验阶段强制）：
  - `-Kind`：`bios` | `fru`（必填）。
  - `-Hosts <hosts 文件绝对路径>`：JSON 数组 `["10.0.0.12",...]` 或每行一个 IP（必填）。本期收敛为**单一主机来源**（原 `-Plan`/`-HostsCsv` 由各载体自行转换后写成 hosts 文件）。
  - `-ConfigPath <BIOS 配置 JSON 绝对路径>`：`Kind=bios` 必填。
  - `-FruSet <key=value 逗号分隔>`：`Kind=fru` 必填（脚本内部转成临时 JSON 再调 `H3C-FRU.ps1 -JsonFile`；`H3C-FRU.ps1 -Set` 为 `[string[]]`、不支持分号串，故不内联 `-Set`）。
  - `-User`（必填）；`-Pass` 与 `-PasswordFile` 二选一。
  - `-OutDir`（必填，绝对）；`-ScriptsDir`（必填，绝对，含三个单机脚本的目录）。
  - `-TimeoutSec`（单台子进程超时，默认 `900`）、`-StopOnError`（默认关=失败隔离继续）、`-Json`。
- 流程：逐台（串行；`-Concurrency` 本期只接受 1，不再作为参数暴露）→ 以**独立 `powershell.exe` 子进程**调本地单机脚本：
  - `Kind=bios`：先 `H3C-Bios-Snapshot.ps1 -Action Snapshot -SnapshotPath <OutDir>\<host>\backup.json`（退出码非 0 即该台 failed 且**短路不 Apply**）→ `H3C-Config.ps1 -Action Apply -ConfigPath <ConfigPath> -BackupPath <backup>`；Apply 前对 `-ConfigPath` 内容执行 `Test-BiosConfigSafe`（含非空 network/protocol/accounts 即 `throw`）。
  - `Kind=fru`：`H3C-FRU.ps1 -Action Set -JsonFile <临时 JSON> -Force`。
- **备份**：bios 路径的备份即上面的 Snapshot 产物（每台一份，位于 `<OutDir>\<host>\`）；快照失败即该台 failed，不阻断其它台。
- 输出契约（`<OutDir>\result.json`，UTF-8 无 BOM；`<OutDir>\progress.json` 记逐台进度）：

```json
{ "command": "batch-apply", "kind": "bios|fru",
  "total": 3, "ok": 2, "failed": 1,
  "results": [ { "host": "10.0.0.12", "ok": true, "reason": "" } ],
  "warnings": [] }
```

- 每台 `ok` 判定：单机子脚本**退出码 0** → ok；否则 failed 并记 `reason`（含守卫 `throw` / 退出码 `3`）。
- 退出码：0 全成功；1 存在失败（**注意：此处 1=有失败**，区别于 §7 发现脚本的 1=0 候选）；2 参数/环境错误。

### 14.4 载体 A：批量装机（hosts.csv → plan.json）

- `Batch-OSDeploy.ps1` 新增 `-Command bios-apply`、`fru-set`（加入白名单 `#L18` 与分发 switch `#L561-569`）。
- 复用现有链路：DHCP 发现多选 → `HostsCsvService.Save` 写 `hosts.csv` → `prepare` 生成 `plan.json`
  → 批量命令以 `-Plan` 为输入（与 `bmc-account` 一致）。
- 沿用 `Get-CliHostRows` / `Test-BatAllowedHost` 过滤；串行执行（`-Concurrency 1`）；
  凭据只从 `AOTO_GUI_SECRET` / `-PasswordFile`。
- 结果 JSON 见 14.3；GUI `BatchCliClient` 新增 `BiosApplyAsync` / `FruSetAsync`（复用 `CliArgBuilder`
  拼参；**新增 batch 结果解析器**——`DiscoverParser` 只解析 `discover` 契约，不可复用）。
- 同步更新白名单**报错文案** `Batch-OSDeploy.ps1#L21`（列全可用命令）。

### 14.5 载体 B：三 GUI 共享弹窗多选直接执行

- 共享弹窗结果区支持多选——**共享层当前无多选模型**（`ScanRangeDialog` 为单选 `ScanCandidateRow`），
  需新建共享多选候选模型（加 `IsSelected`）或沿用 aoto `DiscoverRow` 的多选口径。
- 「批量执行」区：BIOS 经**文件选择**指定一个已存在的 BIOS 配置 JSON（`DhcpDiscoverDialogOptions.DefaultBiosConfigPath` 可预填；Config 壳当前无 `SavePath`，故默认留空由用户 Browse）；
  FRU 填现有字段表单（`FruSet` + `DeviceId`）；点「批量下发」→ 对勾选的多台串行执行。
- 共享层新增**最小批处理执行器** `BatchMutationRunner`（`ServerTools.Gui.Core`）：
  - 输入：host 列表 + 每台的「单机调用」委托（各壳注入）；
  - 串行执行、逐台 `IProgress<BatchHostProgress>`、聚合 `BatchOutcome`。
- 各壳注入的单机调用：
  - FRU GUI → `FruBatchMutationService` 在 `<OutDir>\<host>\fields.json` 写字段 map（与 `Invoke-HdmBatchApply.ps1` 同规则）后调 `H3C-FRU.ps1 -Action Set -JsonFile`（不内联 `-Set`；`DeviceId` 默认 1）。
  - Config GUI → `ConfigBatchMutationService`：以用户选择的 BIOS 配置 JSON 为 `-ConfigPath`，先 `ConfigArgsBuilder.Snapshot(<OutDir>\<host> + -SnapshotPath backup.json)`（退出码非 0 即短路）再 `ConfigArgsBuilder.Apply(... -BackupPath backup.json)`。**已知遗留（M-1）**：该路径直接调 `H3C-Config.ps1 -Action Apply`，未复用 §14.3 编排脚本的「拒绝 network/协议/账号行」守卫（`Test-BiosConfigSafe`）；因 Config 壳无「导出 JSON」入口、可达性低，暂记 parked；若从严需另开独立 fix。
  - aoto → 弹窗只做发现 + 写 `hosts.csv`；批量下发走 14.4 的 `bios-apply` / `fru-set` 命令。

### 14.6 共享层批处理抽象（新增）

- 现共享层无任何多主机并发/汇总抽象（仅单进程 `ProcessRunner`）。本功能新增最小抽象：
  `BatchMutationRunner` + 模型 `BatchMutationRequest` / `BatchHostResult` / `BatchOutcome` / `BatchHostProgress`；
  **本期不做并发框架**：`-Concurrency` 参数保留但只接受 1（串行），>1 留待后续。

### 14.7 安全与约束

- 凭据不落明文（仅 `SecretProtector`/DPAPI + `FileCredentialStore`）；批量下发经 `-Pass` 子进程命令行传递，命令行明文暴露为本期已知遗留项（宜后续统一走 `-PasswordFile`）。
- 下发内容逐台相同（用户决策）；逐台不同属后续需求。
- 不改现有单机脚本接口；不修改现有 8 个 aoto 命令。
- BIOS 下发默认不自动重启（`-Reboot` 需显式）。

## 15. DHCP 固定分配（用固定地址访问 DHCP 模式的 BMC）

### 15.1 目标与语义（用户已确认）

- 需求：BMC（H3C eth1）**保持 DHCP 模式不变**，但用户希望**始终用同一个固定地址访问它**
  （如 `10.0.0.11`），不必每次看它这次拿到了什么地址。
- 方式：**本机 DHCP 服务器按 MAC 做保留分配**——用户指定「MAC → 固定 IP」，工具起 DHCP 服务时对
  该 MAC 发来的 DISCOVER/REQUEST 直接应答用户指定的地址。BMC 侧零改动（仍是 DHCP 客户端）。
- 明确**不**修改 BMC 的 `AddressOrigin`、**不**调用 `H3C-Config.ps1` 的 network 写入
  （早期的「改回静态」方案已废弃，见 §12 第 15 条）。

### 15.2 脚本能力（§7.2 的 `-Reservations` / `-ReservationsFile`）

- `-Reservations` = `"MAC=IP"` 列表；MAC 大小写不敏感、`-`/`:` 分隔均可，IP 须在池网段内。
- 命中保留表的 MAC → 直接分配其固定 IP（跳过池顺序扫描），租约标记 `reserved=true`。
- 校验：MAC 合法、保留 IP 在池网段内、不与 `-ServerIp` 冲突、表内 IP 不重复；违规 `exit 2`。
- 持久化：GUI 把保留表存到本地 `dhcp-reservations.json`（仅 MAC/IP，无口令），格式为对象包裹
  `{"reservations":[{"mac":"...","ip":"..."}]}`，每次发现读取并随 `-ReservationsFile` 传入；也支持只对当前这次发现临时录入。

### 15.3 交互（共享弹窗）

- 弹窗新增「固定分配」区：MAC→IP 的可增删行；可从租约行一键「固定该 MAC 为…」。
- 首次使用：先做一次无保留的发现，从租约列拿到 BMC 的 MAC，再填入想要的固定 IP（如 `10.0.0.11`），
  之后每次发现该 BMC 都会拿到该地址。
- 结果区租约显示「固定/动态」；候选 `ip` 即保留地址，用户用它登录。

### 15.4 与批量/多台的关系

- 保留按 MAC 生效，天然支持多台（每台一行 MAC→IP）；**不需要 aoto 侧批量命令**——预留是
  **本机 DHCP 服务器**的属性，不是对远端 BMC 的写操作，故无 `set-static` 类命令。
- 若某台想换固定地址，改保留表即可；BMC 侧无需操作。

### 15.5 风险与校验

- 现场若还有别的 DHCP 服务器抢答，BMC 可能先拿到别人的地址——沿用 §4/§9 的安全确认与告警。
- 保留 IP 若落在池外或与现有设备冲突 → 参数校验拒绝（`exit 2`），避免下发冲突地址。
- BMC 是否每次都会重放 DHCP（而非把地址写死）取决于其实现：真机验收确认「同一 BMC 每次重放 DHCP
  都拿到保留地址」；本方案不改 BMC，故不涉及 BMC 侧持久化失败回滚。

## 16. 测试补充（并入 §10）

- 编排脚本：`-Kind bios/fru` 参数校验、`-Hosts` 文件来源（JSON 数组或逐行 IP）、
  失败隔离、聚合 JSON、退出码（以 mock 单机脚本注入）。
- aoto：`bios-apply`/`fru-set` 白名单与参数、hosts.csv→plan.json 链路、
  结果解析（`BatchCliClient` 新方法）。
- GUI：`BatchMutationRunner` 串行/进度/汇总、多选映射。
- 共享同步：新增 canonical（`H3C-Config.ps1`/`H3C-FRU.ps1`/`bios-targets.json`/`Invoke-HdmBatchApply.ps1`）
  纳入 `Sync-Shared` + `Test-SharedSync` 漂移校验（并调整 `bios-targets.json` 的「不物化」条目）
  → 触发 `build.ps1 -Target all -Test`（三 GUI 回归）。
- 真机：多台 BMC 接同一管理交换机 → DHCP 发现 → 多选 → 批量下发相同 BIOS/FRU → 逐台核对；
  固定分配：录入 MAC→固定 IP 后重跑发现，确认同一 BMC 每次拿到该固定地址，且 `AddressOrigin` 仍为 DHCP。

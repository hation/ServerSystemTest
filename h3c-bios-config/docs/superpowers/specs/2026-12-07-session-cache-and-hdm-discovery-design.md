# 会话缓存登录 + BMC 自动发现 设计文档

> **历史归档（已取代）**：本文档为 2026-12-07 的设计快照。其中 `H3C-Discover` 的退出码契约（`2`=未发现 / `1`=参数错误）已由 2026-12-11 共享架构重构统一为 `0`=有候选 / `1`=零候选 / `2`=参数或库缺失。以下正文保留原貌；当前契约以 `docs/使用手册-命令版.md` 与 `docs/使用手册-详细讲解版.md` 为准。

- 日期：2026-12-07
- 状态：待评审
- 影响版本：1.5.0（新功能，次版本号 +1）

## 1. 目标

1. **会话缓存**：脚本进程退出后，Redfish Session Token 仍可在后续调用中复用，避免每次执行都重新登录。
2. **BMC 自动发现**：调用方（脚本/GUI）不传 `-Base` 时，自动扫描本机所在网段找到 BMC 管理口，确认品牌后用现有凭据登录。
3. **可复用**：两项能力都收在 `H3C-Redfish-Lib.ps1` 的 `Connect-HDM` 内，所有现有与将来的脚本自动获得，不各自实现。

## 2. 非目标

- 不修改用户网卡配置（不加辅助 IP、不改路由、不改 BMC 地址）。
- 不实现跨三层网段的自动发现（广播/ARP 到不了）。
- 不做 mDNS / LLDP / DHCP 租约读取（不是本项目部署形态）。
- 不改变 FRU/BIOS 业务逻辑。

## 3. 反目标（即使能跑也算失败）

- 缓存导致用户明明换了密码/换了设备却仍连到旧设备或旧会话。
- 发现过程把没有 BMC 的设备误判为 BMC，或因扫描拖慢每次普通调用（显式传 `-Base` 时必须零额外开销）。
- 缓存的 Token 以可被其他 Windows 用户直接读取的明文落盘。
- 登录失败时因缓存存在而掩盖真实错误（401 必须清晰报出，而不是反复重试）。

## 4. 场景与前提

- Windows + PowerShell 5.1。
- 运维笔记本与服务器 BMC 管理口直连，或与 BMC 在同一二层网段。
- 认证方式：H3C HDM 与中科可控（XorcoreBMC / OpenBMC 风格）均支持 Session 登录（`POST /redfish/v1/SessionService/Sessions` → 201 + `X-Auth-Token` + `Location`）。Basic 可用时仍保留现有探测逻辑。
- 凭据来源不变：`-Pass` → `passwords.json` → 交互输入。

## 5. 现有实现（改动基线）

`Connect-HDM -Base -User -Pass`（`scripts/H3C-Redfish-Lib.ps1`）：

1. Basic 探测 `GET /redfish/v1/`；
2. 200 时再 `GET /redfish/v1/Systems/1` 验证凭据，通过即 `AuthMode=Basic`；
3. 否则 Session 登录，取 `X-Auth-Token` 存 `$script:Token`，`AuthMode=Session`；
4. 401/403 抛出统一认证失败文案。

Token 只存在进程内 `$script:Token`，进程结束即丢失。

## 6. 会话缓存设计

### 6.1 存储位置与格式

- 路径：`%LOCALAPPDATA%\h3c-bios-config\sessions.json`（用户级，不随绿色包拷贝扩散；多个部署目录共享同一份缓存）。
- 目录/文件权限：文件仅创建者读写（不额外改 ACL，依赖 `%LOCALAPPDATA%` 默认用户隔离）。
- 结构：

```json
{
  "version": 1,
  "entries": {
    "10.0.0.12|admin": {
      "base": "https://10.0.0.12",
      "user": "admin",
      "vendor": "XorcoreBMC",
      "token": "DPAPI:base64...",
      "sessionId": "/redfish/v1/SessionService/Sessions/42",
      "expiresUtc": "2026-12-07T15:30:00Z",
      "updatedUtc": "2026-12-07T15:05:00Z",
      "lastOkUtc": "2026-12-07T15:05:00Z"
    }
  }
}
```

- Token 用 Windows DPAPI（`ProtectedData.Protect`，`CurrentUser` 作用域）加密后存 `DPAPI:` 前缀的 Base64；换机器/换用户无法解密 → 视为未命中，重新登录，不报错。
- 其他字段明文，便于排查；不含密码。
- 缓存条目上限 20，按 `lastOkUtc` 淘汰最旧，避免无限增长。

### 6.2 复用流程（Connect-HDM 内，优先于 Basic 探测）

1. 计算 key：`<主机>|<user>`（主机取自 `Base`，去协议/端口/路径，小写）。
2. 读缓存：不存在/无法解密/`expiresUtc` 已过 → 视为未命中，进入原有登录流程。
3. 命中：带 `X-Auth-Token` 发 `GET /redfish/v1/Systems/1`。
   - 200 → `AuthMode=Session`、`$script:Token` 复用，记 `lastOkUtc`，跳过登录。
   - 401/403 → 删除该条目，回退原有流程。
   - 其他（-1/5xx）→ 不删条目，回退原有流程（可能是网络抖动，不能误删）。
4. 新登录成功（Session 或 Basic）：
   - Session：读取 `GET /redfish/v1/SessionService` 的 `SessionTimeout`（秒，缺省 1800），`expiresUtc = 现在 + timeout - 60` 安全余量，写缓存；若旧条目存在且其 Token 仍可用，先 `DELETE` 旧 `sessionId`，防止会话表累积。
   - Basic：写一条 `token` 为空的条目（仅用于发现时优先尝试该地址），并更新 `lastOkUtc`。
   - 缓存 key 含端口（`host:port|user`；默认端口省略），避免同主机不同端口（测试 mock）互相命中。

### 6.3 失效与并发

- 同一 key 的写操作使用临时文件 + 原子替换（`Move-Item -Force`），避免两个进程同时写坏文件。
- 文件解析失败 → 重命名为 `sessions.json.corrupt-<时间戳>` 后重建，不中断业务。
- 关闭方式：`Connect-HDM -NoSessionCache`，或环境变量 `H3C_NO_SESSION_CACHE=1`。
- 不主动 DELETE 会话的时机：正常退出时保留（这正是复用价值）；仅在 401 清理、替换旧条目、或调用显式 `Clear-HdmSessionCache` 时删除。

## 7. BMC 自动发现设计

### 7.1 触发条件

- 调用方 `-Base` 为空/空白（`H3C-FRU.ps1` 的默认值 `https://10.0.0.10` 改为空）。
- 显式传 `-Base` 时完全不扫描。

### 7.2 扫描来源与顺序

1. **历史地址**：缓存中 `lastOkUtc` 最新的条目，按时间倒序逐个 `GET /redfish/v1/`（2 秒超时）验证；命中即返回（通常瞬时完成）。
2. **上次命中地址附近**：取最近一次成功的 IP，扫同网段内 `±8` 个地址（如 `10.0.0.12` → `10.0.0.4`~`10.0.0.20`）。现场经验：命中过一次后，后续目标通常就在附近几个地址内。
3. **常用默认地址**（与上两步去重）：
   - H3C：`192.168.1.2`；
   - 中科可控：`10.0.0.10` ~ `10.0.0.20`。
4. **本机网段**：枚举 `Get-NetIPAddress -AddressFamily IPv4`，过滤：
   - 排除 Loopback、APIPA（169.254.\*）、已断开适配器；
   - 排除虚拟网卡（描述含 Hyper-V / VMware / VirtualBox / WSL / Bluetooth 等）；
   - 保留前缀长度 ≥ 24 的地址，按其 /24 生成候选（前缀 < 24 时只取自身 /24，避免 6 万地址扫描）。
   - 排序：**无默认网关的适配器优先**（直连 BMC 的典型特征），其余随后。
5. 端口扫描：仅探测 443 与 80。并发 TCP connect，超时 300ms，最大并发 128；PS5.1 用 .NET `Socket.BeginConnect` + `WaitHandle` 实现。
6. 对开放端口做 Redfish 校验：`curl -sk --connect-timeout 2 --max-time 3 https://<ip>/redfish/v1/`，解析 JSON，满足任一条件即认定 BMC：
   - 含 `RedfishVersion`，或
   - `Vendor`/`Product`/`Manufacturer` 命中 `H3C`、`New H3C`、`Xorcore`、`中科可控`、`Sugon`；
   - 若匿名请求返回 401/403，则带 Basic 凭据重试一次再判定（复用 `Connect-HDM` 的探针语义）；仍失败但端口开放且返回 Redfish 错误体，也列为候选并标记 `authRequired`。
   - 发现阶段**不以“登录成功”作为认定条件**：凭据错误时设备仍是候选，由后续 `Connect-HDM` 登录并原样抛出 401，避免“0 台设备”的误导。

### 7.3 结果处理

- 1 台：直接使用，打印 `已自动发现 BMC：<ip>（<brand>）`。
- 多台：列编号 + IP + 品牌 + 主机名/SN（能取到就取），交互选择；非交互场景（`-Yes`、`-OutDir` 或无法 Read-Host）直接报错并列出候选，提示显式传 `-Base`。
- 0 台：报错并打印扫描过的网段与排查提示（网线/同网段/防火墙）。**不静默回退**到 `10.0.0.10`。

### 7.4 超时预算

- 历史地址：≤ 3 × 2 秒。
- 上次命中附近（≤17 个）+ 常用默认地址（≤12 个）：一次并发端口探测，约 0.3–1 秒。
- /24 扫描：约 1–4 秒（并发 128，两个端口）。
- 总预算上限 15 秒，超过即返回当前已找到的结果。

## 8. 集成点

- `H3C-Redfish-Lib.ps1`：
  - 新增 `Resolve-HdmEndpoint`（发现入口，返回 `{Base, Vendor, ...}`）。
  - 新增 `Get-HdmSessionCache` / `Set-HdmSessionCacheEntry` / `Remove-HdmSessionCacheEntry` / `Clear-HdmSessionCache`（内部使用，命名对外可调用便于排查）。
  - 改造 `Connect-HDM`：
    - 签名新增 `-NoSessionCache`、`-NonInteractive`、`-SessionCachePath`（均可选，默认值保持现有行为）；
    - `-Base` 允许为空 → 先发现；随后走 6.2 的缓存复用；
    - 环境变量兜底：`H3C_NO_SESSION_CACHE=1`、`H3C_SESSION_CACHE=<路径>`、`H3C_NONINTERACTIVE=1`（便于测试与 CI）。
- 各脚本：`H3C-FRU.ps1` 默认 Base 改为空；其余脚本的 `-Base` 仍为非必填，为空时同样自动发现。
  - 调用 `Connect-HDM` 时传入 `-NonInteractive:($Yes -or [bool]$OutDir)`（无对应参数的脚本传 `$false`），把非交互状态显式传给发现流程。
  - GUI 调用方若依赖默认 IP，需要在文档中说明改用 `-Base` 显式指定。
- `-Yes` / `-OutDir` 等非交互契约不变。

### 8.1 GUI / 外部调用契约（本次必须稳定）

GUI 与脚本是**进程级解耦**的（GUI 调 `scripts\*.ps1` 并解析结果文件），因此发现能力必须提供机器可读入口，不能只做"CLI 不传 -Base 自动发现"：

- 新增独立脚本 `scripts\H3C-Discover.ps1`：

```
H3C-Discover.ps1 [-User admin] [-Pass <可选，仅用于需鉴权的根资源探测>]
                 [-Json] [-OutDir <目录>] [-TimeoutSec 15] [-ScanRanges <逗号分隔的 CIDR 列表>] [-Yes]
```

- 复用库内 `Resolve-HdmEndpoint` / `Find-HdmCandidates`，不重复实现扫描逻辑。
- 输出契约（`-Json` 时写 stdout；传 `-OutDir` 时同时写 `<OutDir>\result.json`，与现有 GUI 结果解析方式一致）：

```json
{
  "success": true,
  "action": "Discover",
  "count": 1,
  "candidates": [
    {
      "base": "https://10.0.0.12",
      "ip": "10.0.0.12",
      "port": 443,
      "scheme": "https",
      "user": "admin",
      "vendor": "XorcoreBMC",
      "product": "2U Rack Server",
      "serial": "9800200308400719",
      "authRequired": false,
      "source": "subnet"
    }
  ],
  "selected": { "...": "仅当唯一候选时给出，与 candidates[0] 同结构" },
  "error": null
}
```

- 退出码：`0` 至少 1 个候选；`2` 未发现；`1` 参数/内部错误。`error` 字段给人类可读原因。
- **不返回密码**。`user` 仅作填充提示；密码由调用方按既有约定获取：
  - GUI：优先用其 `ICredentialStore` 按目标主机取；取不到再读工具根目录 `passwords.json` 的 `admin` 字段。
  - CLI：沿用 `-Pass` → `passwords.json` → 交互。
- GUI 侧（由 GUI 会话实现，本次不改 `gui/` 代码）：
  1. 加"自动发现"按钮 → 调 `H3C-Discover.ps1 -User <当前用户名或 admin> -Json -OutDir <临时目录>`；
  2. 1 个候选：填 IP/Base、用户名，并按上述规则填密码，然后照常执行 Show；
  3. 多个候选：弹选择列表（IP + 品牌 + SN），选定后填充；
  4. 0 个候选：显示 `error` 与排查提示，不覆盖用户已填内容。
- 该契约（脚本名、参数、JSON 字段、退出码）一经实现即视为稳定接口，后续 GUI 功能直接复用。

## 9. 安全

- 缓存不含明文密码；Token 经 DPAPI 加密。
- 扫描只读取，不改变网络配置；不发送广播风暴式请求。
- 错误信息不打印 Token。

## 10. 可测试性

- `Find-HdmCandidates` 支持注入 `-Subnets` 与 `-ProbeScript`，测试中不真扫网络。
- 缓存层通过 `Connect-HDM -SessionCachePath` 或 `H3C_SESSION_CACHE` 指向临时文件；现有 HTTP 层测试用随机端口，key 含端口后不会互相命中。
- HTTP 复用现有 mock server 测试框架（`tests/`），新增用例：
  1. 缓存命中 → 不触发登录；
  2. Token 401 → 删除条目并回退登录；
  3. 过期 → 直接登录；
  4. 损坏 JSON → 重建且业务继续；
  5. 发现：历史命中 / 单台 / 多台非交互报错 / 0 台报错。
- 定向测试只跑新增用例，全量仅在改公共层后按需执行（遵循项目测试分级约定）。

## 11. 文档与交付

- 更新两份使用手册、`cmd.txt`：不传 `-Base` 的行为、`H3C-Discover.ps1` 用法与 JSON 契约、`-NoSessionCache`、缓存文件位置、清理方法、发现失败排查。
- 版本 1.4.2 → 1.5.0；打包两个 zip；同步部署目录（保留 `passwords.json`、`fru-backups`、`outputs`）。

## 12. 留给实现者的决定

- 发现结果的品牌文案格式、日志措辞。
- 并发扫描的具体实现细节（`BeginConnect` 或 `Socket.Select`）、重试次数。
- 缓存淘汰策略的具体阈值（默认上限 20 条）。
- 是否在发现后把结果写回缓存的历史列表（默认写）。

# HDM 发现组件与 Aoto 发现页修复 设计文档

- 日期：2026-12-10
- 状态：待评审
- 范围：`aoto-dev-ops`（GUI + CLI + vendor + 新增 components）
- 参考实现：`h3c-bios-config`（`scripts/H3C-Discover.ps1`、`scripts/H3C-Redfish-Lib.ps1`、`scripts/H3C-Brand-Lib.ps1`、`scripts/brands/`）

## 1. 意图与背景

Aoto DevOps GUI 的「发现」页对真实 H3C 服务器扫描结果恒为 0 台。经逐行核对，链路存在两处断裂：

1. **品牌过滤清空候选**：GUI 固定传 `-Brands H3C`，CLI 按 `-like '*H3C*'` 过滤；但品牌识别依赖 `vendor/brands/*.brand.json`，该目录在 `aoto-dev-ops/vendor/` 下**不存在**，`Resolve-RfBrand` 对一切设备返回 `Unknown`，候选被全部丢弃。`gui/brands/h3c.brand.json` 是 GUI 自身的品牌注册表（`id/displayName/aliases`），并非 vendor 库消费的 profile 格式，不能替代。
2. **扫描范围不可控**：发现页无任何输入，CLI 参数白名单不含 `-Subnets/-Ports/-TimeoutSec`，`Invoke-DiscoverCommand` 只传 `User/Pass`，实际只扫本机物理网卡 /24、`192.168.1.2` 与会话缓存，总预算 15 秒（`vendor/H3C-Redfish-Lib.ps1:1019-1046`）。BMC 跨网段、虚拟网卡环境、网段枚举耗时都会导致 0 台。

同时，用户希望把「BMC/HDM 登录 + 扫描」整理成通用组件，后续嫁接到其他 HDM 工具。

已验证前提：`aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1` 与 h3c-bios-config 同名文件 **SHA256 完全一致**；`h3c-bios-config/scripts/brands/` 有 9 个可用 profile（含 `_default` 与模板）。因此本次不是重写，而是补齐数据文件、打通参数通路、定义稳定契约。

## 2. 目标 / 非目标 / 反目标

### 目标

- 发现页能够按用户指定范围（CIDR / 单个 IP，多段逗号分隔）扫描，并显示每台设备的探测结果与品牌。
- 默认不再按品牌过滤；识别出的品牌仅作为展示与勾选依据。
- 打开发现页自动回填本机物理网卡 /24；用户可追加、删除。
- 将扫描能力封装为 `components/HdmDiscovery/`：稳定命令行入口 + JSON 契约 + 品牌 profile，其他 HDM 工具可整体拷贝使用。
- CLI `discover` 支持范围/端口/超时透传，保持 `-Json` 输出向后兼容。
- 发布包（`gui/pack-gui.ps1`）包含品牌 profile 与组件目录，并纳入必需条目校验。

### 非目标

- 不新增 IPMI / SSH / WMI 发现；仍只做 Redfish（HTTP/HTTPS 443/80）。
- 不改动 install / prepare / execute / cleanup / bmc-account 的既有流程与语义。
- 不重写 `H3C-Redfish-Lib.ps1` / `H3C-Brand-Lib.ps1`（保持与上游字节一致，升级时可直接覆盖）。
- 不做品牌专属的 BIOS/FRU 功能扩展。
- GUI 仍只通过 CLI `-Json` 调用，不把扫描逻辑塞进 WPF。

### 反目标（做了也算失败）

- 把口令放到命令行参数（必须继续走环境变量 `AOTO_GUI_SECRET`）。
- 发现结果写日志/落盘时包含口令或明文凭据。
- 扫描过程中 UI 卡死、无法取消、无法关闭窗口。
- 为修 0 台而放宽到「任意 200 响应都算 BMC」，造成误报。

## 3. 约束

- PowerShell 5.1 + `curl.exe`；Windows 专用；端口 443/80。
- `AotoDevOpsGui.Core` 仍为 net8.0，不得引用 WPF。
- 不修改 CLI 既有参数语义；新增参数必须向后兼容（不传时保持旧行为）。
- 组件内不硬编码路径：库目录、品牌目录可参数覆盖；相对路径按「组件目录 → 仓库根」解析。
- 日志与界面文本统一经 `LogRedactor.Redact`。
- 版本号：本次功能发布为 `1.2.1`（`VERSION` 文件与包名同步）。

## 4. 组件设计（components/HdmDiscovery）

### 4.1 目录结构

```
aoto-dev-ops/
  components/
    HdmDiscovery/
      Invoke-HdmDiscovery.ps1      # 公开入口（稳定 CLI）
      HdmDiscovery.contract.md     # JSON 契约（本文件 4.3 的正式版）
      README.md                    # 嫁接说明（拷贝哪些目录、如何调用）
  vendor/
    H3C-Redfish-Lib.ps1            # 不变
    H3C-Brand-Lib.ps1              # 不变
    brands/                        # 新增：9 个 profile（含 .brand.ps1 钩子）
      _default.brand.json
      h3c.brand.json
      dell.brand.json  dell.brand.ps1
      hpe.brand.json   hpe.brand.ps1
      huawei.brand.json
      inspur.brand.json
      lenovo.brand.json
      xorcore.brand.json
      _template.brand.json  _template.brand.ps1   # 可不入发布包，见 6.2
```

**单一事实来源**：库与品牌 profile 只保留在 `vendor/`；组件入口通过 dot-source 复用 `vendor/H3C-Redfish-Lib.ps1`（该文件末尾会 dot-source `H3C-Brand-Lib.ps1`，后者以 `$PSScriptRoot/brands` 作为品牌目录，正好指向 `vendor/brands`）。组件不复制库文件，避免与上游漂移。

外部工具嫁接方式（写入 `components/HdmDiscovery/README.md`）：拷贝 `vendor/`（两个 ps1 + `brands/`）与 `components/HdmDiscovery/` 两个目录，保持相对位置，或通过 `-LibDir` / `-BrandsDir` 显式指定。

### 4.2 入口参数

```
Invoke-HdmDiscovery.ps1
  -Ranges <string[]>       # CIDR 或单个 IP，逗号/分号/换行分隔；空 = 旧默认（本机 /24 + 常用地址）
  -Ports <int[]>           # 默认 443,80
  -TimeoutSec <int>        # 默认：显式给出 Ranges 时 90，否则沿用库默认 15
  -User <string>           # 必填
  -PassEnv <string>        # 默认 AOTO_GUI_SECRET；从环境变量读取口令，命令行不接受明文口令；
                           # 环境变量缺失或为空 = 端口探测模式（不发送认证，候选标 authRequired=true），不报错
  -Brands <string[]>       # 可选；给出时仅过滤输出，不给 = 全部返回
  -SessionCachePath <path> # 可选；不给则禁用会话缓存，避免跨工具污染
  -Json                    # 输出 JSON；不带则人读文本
  -ProbeScript <scriptblock> # 测试注入点，透传 Find-HdmScan
  -LibDir <dir>            # 可选；默认 <repo>/vendor
```

入口内部：加载库 → 校验 `Ranges`（单段 CIDR 掩码 ≥ /22 或地址数 ≤ 1024，与库限制一致，超限报错）→ 解析 `-Pass` 自环境变量 → 调 `Find-HdmScan` → 归一化输出。

### 4.3 JSON 契约（向后兼容扩展）

现有 `candidates` 字段保持不变，新增 `scanned` 与 `summary`：

```json
{
  "command": "discover",
  "ranges": ["10.20.30.0/24", "192.168.1.2"],
  "candidates": [
    {
      "ip": "10.20.30.21",
      "port": 443,
      "brand": "H3C",
      "base": "https://10.20.30.21",
      "source": "subnet",
      "authRequired": false
    }
  ],
  "scanned": [
    { "target": "10.20.30.21:443", "state": "open", "brand": "H3C", "reason": "" },
    { "target": "10.20.30.22:443", "state": "closed", "brand": "", "reason": "连接超时" }
  ],
  "summary": { "hosts": 254, "targets": 508, "open": 1, "candidates": 1, "elapsedSec": 41.3 }
}
```

- `state` 枚举：`open` / `closed` / `filtered` / `error`。
  - `open`：TCP 端口可连（无论后续认证是否成功）；
  - `closed`：连接被拒绝；
  - `filtered`：连接超时/无响应；
  - `error`：探测过程异常（curl 缺失等）。
  - 端口开放但认证失败 → `state=open` 且 `authRequired=true`，不算 `filtered`。
- `summary.hosts` = 去重后的 IP 数；`summary.targets` = 实际探测的 `ip:port` 组合数（/24 + 443/80 = 508），GUI 文案按「探测 N 个目标（M 个 IP）」展示。
- `reason` 必须经脱敏（不含口令）。
- `candidates[].authRequired` 沿用库语义（401/403 也作为候选）。
- 0 候选时退出码仍为 1，但 stdout 必须包含完整 JSON，便于 GUI 解释「扫了 254 个目标、0 个开放端口」而不是只看到退出码。

### 4.4 探测语义（沿用库，不新增）

- 目标顺序：会话缓存（本次默认关闭）→ 邻里/±8 → 常用地址 → 指定网段。
- TCP 预扫 443/80，32 并发、每批 300ms，命中即校验 Redfish。
- 显式 `-Ranges` 时：跳过「常用地址猜测」，只扫用户范围（避免 15 秒预算被无关目标吃掉）；同时不再受旧 15 秒预算限制（默认 90 秒，可调）。
- 品牌识别失败但根资源带 `RedfishVersion` → 仍作为候选（`brand=Unknown`），不再被丢弃。

## 5. Aoto 侧改动

### 5.1 CLI（`Batch-OSDeploy.ps1` + `scripts/Bat-Common.ps1`）

- 参数白名单新增：`Subnets`、`Ports`、`TimeoutSec`（`Bat-Common.ps1` 的 `Get-CliValue` 可识别集合）。
- `Invoke-DiscoverCommand`：
  - 解析 `Subnets`（逗号/分号分隔，校验 CIDR 或 IPv4）、`Ports`、`TimeoutSec`；
  - 调用组件入口（`components/HdmDiscovery/Invoke-HdmDiscovery.ps1`）而不是直接调 `Find-HdmScan`，保证 CLI 与外部工具走同一契约；
  - `-Brands` 仅在用户显式传入时过滤；
  - 0 候选时仍输出 JSON 并置退出码 1。
- `discover` 帮助文本（若 CLI 有 usage）补三个参数。

### 5.2 GUI Core（AotoDevOpsGui.Core）

- `CliArgBuilder.BuildDiscover`：新增 `-Subnets` / `-Ports` / `-TimeoutSec`；**删除默认的 `-Brands H3C`**（本次不在界面提供品牌过滤控件；方法保留可选参数，仅为将来扩展）。
- 新增模型：`DiscoverResult { Candidates[], Scanned[], Summary }`；`DiscoverParser` 解析新字段，旧 JSON（无 scanned/summary）仍可用。
- 新增 `LocalSubnetProvider`：枚举 `NetworkInterface`，取 IPv4、非 Loopback、排除名称含 `Hyper-V / VMware / VirtualBox / WSL / Bluetooth / Loopback` 的虚拟适配器（并排除无线网卡 Wireless80211），输出 `/24` 字符串；无结果时返回空列表（界面提示手动输入）。

### 5.3 GUI 发现页（DiscoverView）

- 新增输入区：
  - `RangesBox`：多行/逗号分隔，占位提示 `10.20.30.0/24, 192.168.1.2`；
  - `PortsBox`：默认 `443,80`；
  - `TimeoutBox`：默认 `90`；
  - 按钮「填入本机网段」：调用 `LocalSubnetProvider` 填入并去重。
- 结果表按 `scanned` 展开（每个 `ip:port` 一行），列：IP、品牌、端口、来源、状态、勾选框；`candidates` 用于补齐品牌与来源，非候选行（closed/filtered/error）照常显示但勾选框禁用，便于解释「扫了 N 个目标、0 个开放」。
- 勾选策略（本设计决定）：**仅识别为 H3C 的候选默认勾选**；其他品牌与 Unknown 默认不勾选，并标注「当前安装链路仅支持 H3C」；提供「全选 / 全不选」。
- 扫描中：状态栏显示「扫描中… 已用时 N 秒」，按钮禁用，支持取消（复用 `_cts` + `CancelRunning` 模式），关窗时参与 `MainWindow` 的运行任务检查。
- 初始化：首次进入且 `RangesBox` 为空时自动填入本机全部物理网卡 /24（去重）；用户已输入过则不覆盖、不持久化。
- 0 结果时：展示 summary（目标数/开放端口数/耗时）与排查建议（网段、路由、防火墙、BMC 管理口），不再只弹「失败」。
- 口令来源不变：连接页内存口令 → `AOTO_GUI_SECRET` 环境变量。
- 加入主机表逻辑不变（`ResolveHostsCsvPath`）。

## 6. 打包与发布

### 6.1 两个打包脚本

**`gui/pack-gui.ps1`（GUI 发布包）**

- `vendor` 复制规则由 `*.ps1` 扩展为 `*.ps1` + `brands/*.brand.json` + `brands/*.brand.ps1`。
- 新增复制 `components/HdmDiscovery/**`。
- `$required` 增加：
  - `vendor/brands/h3c.brand.json`
  - `components/HdmDiscovery/Invoke-HdmDiscovery.ps1`
  - `components/HdmDiscovery/HdmDiscovery.contract.md`
- 禁止项不变（仍排除 credentials/hosts/plan/journal/appsettings）。

**`pack.ps1`（CLI 发布包 `h3c-batch-osdeploy.zip`）**

- 同样新增 `vendor/brands/**` 与 `components/HdmDiscovery/**` 的复制与必需条目校验；否则纯 CLI 用户拿到的 `discover` 会因缺组件或品牌 profile 而失效。
- 不做「组件缺失回退直接调 `Find-HdmScan`」的兼容分支：发布包、仓库开发态、测试环境三处都保证组件存在，回退分支只会掩盖打包遗漏。

### 6.2 发布包内容取舍

- 发布包内 `vendor/brands/` 含实际使用的 profile（`_default` + 7 个品牌）；`_template.*` 不打包。
- `VERSION` 置 `1.2.1`；两个 zip 同内容、同条目校验逻辑不变。

## 7. 测试与验证

- **组件 PS 测试**（新增 `aoto-dev-ops/tests/test-hdm-discovery.ps1`）：
  - 范围解析：CIDR、单 IP、多段、非法输入、超 1024 地址报错；
  - 通过 `-ProbeScript` 注入假探测，验证 `candidates/scanned/summary` 结构与退出码；
  - `-PassEnv` 缺失时报错且不打印口令。
- **CLI 测试**（`aoto-dev-ops/tests/`）：`discover -Subnets ... -Json` 透传、无 `-Brands` 不过滤、0 候选 JSON 完整、未知参数仍报错。
- **GUI 单元测试**：`CliArgBuilder`（含范围/端口/超时、不含 `-Brands`）、`DiscoverParser`（新/旧 JSON）、`LocalSubnetProvider`（纯函数部分：名称过滤）。
- **GUI 集成测试**：mock CLI 返回 scanned/summary，验证发现页勾选与加入 hosts 流程。
- **手工验证**：真实环境输入 `10.x` 管理网段，确认能列出 BMC 并加入主机表，再走计划生成与状态查询。

## 8. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 90 秒扫描期间用户误以为卡死 | 进度计时 + 取消按钮 + 按钮禁用 |
| CIDR 过大（如 /16）导致长时间扫描 | 单段 ≤1024 地址硬限制，超限报错并提示拆分 |
| 品牌 profile 与上游不同步 | vendor 目录保持上游拷贝；升级时整目录替换并在 README 记录版本 |
| 会话缓存跨工具污染 | 组件默认禁用缓存，需要时显式传 `-SessionCachePath` |
| 旧 GUI/CLI 组合下参数不识别 | CLI 新增参数有默认值；GUI 打包与 CLI 同包发布，版本一致 |
| `Unknown` 候选太多误加入主机表 | 默认不勾选 Unknown，需用户手动选择 |

## 9. 交付顺序（供后续计划拆解）

1. `vendor/brands/` 补齐 + 打包脚本纳入（先修主因）。
2. `components/HdmDiscovery/` 入口 + 契约 + PS 测试。
3. CLI `discover` 参数透传与 JSON 扩展 + CLI 测试。
4. GUI Core（CliArgBuilder / DiscoverParser / LocalSubnetProvider）+ 单元测试。
5. GUI 发现页 UI、取消、勾选策略、状态展示。
6. 打包 1.2.1（`pack-gui.ps1` + `pack.ps1`）、文档（README/操作手册发现章节）、最终验证与整支复查。

## 10. Builder-check 决议（设计者拍板）

外部 builder 复查提出的 8 个问题，逐一处理；均为可实现范围内可自行决定的事项，无需再向用户确认。

1. **CLI 发布包**：`pack.ps1` 同步纳入 `vendor/brands/**` 与 `components/HdmDiscovery/**`，并做必需条目校验；不加「组件缺失回退」分支（见 6.1）。
2. **默认勾选范围**：仅 H3C 默认勾选；Dell/HPE/浪潮等与 Unknown 默认不勾选，并提示「当前安装链路仅支持 H3C」。不扩 `BrandRegistry`，不改安装链路，不把品牌警告升级为阻断。
3. **结果表数据源**：以 `scanned` 展开为行，`candidates` 补齐品牌/来源；非候选行显示但勾选框禁用（见 5.3）。
4. **品牌过滤控件**：本次不加；`BuildDiscover` 不再传 `-Brands`，方法保留可选参数。
5. **口令语义**：环境变量缺失/为空 = 端口探测模式（不认证、`authRequired=true`），不报错；CLI 桥接时把 `-Pass` 值写入进程内环境变量（如 `AOTO_HDM_PASS`）再以 `-PassEnv` 传入组件，不再以参数继续传递明文。
6. **`state` / `summary` 口径**：`targets` 为 `ip:port` 探测数，`hosts` 为去重 IP 数；认证失败计 `open`（见 4.3）。
7. **本机网段回填**：`Initialize` 时自动填入全部物理网卡 /24，仅在输入框为空时执行，不持久化（见 5.3）。
8. **会话缓存隔离**：组件在未显式传 `-SessionCachePath` 时，传入一个位于 `%TEMP%` 的不存在路径（如 `aoto-hdm-discovery-nocache-<PID>.json`），从而既不读取也不写入默认缓存，不修改 vendor 库；组件测试通过临时 `TEMP` 隔离。单 IP 归一化为 `/32`；`-Brands` 匹配大小写不敏感；0 候选时 GUI 仍解析完整 JSON；`_template.*` 不入发布包。

# HdmDiscovery 统一发现契约

入口：`shared/powershell/discovery/Invoke-HdmDiscovery.ps1`（唯一契约实现）。通过 dot-source `H3C-Redfish-Lib.ps1` 复用扫描能力（该库末尾会加载同级 `H3C-Brand-Lib.ps1` 与 `brands/`）。

入口默认以 `<入口目录>\..\..\vendor` 定位库（见 `-LibDir`）。各工具物化后的实际布局不同：

- `aoto-dev-ops/components/HdmDiscovery/`：`../../` 即 `aoto-dev-ops/vendor/`，与默认一致，**可零参定位**。
- `h3c-bios-config/scripts/discovery/`：库与 `brands/` 物化在 `h3c-bios-config/scripts/`（即入口的上一级），默认的 `../..\vendor`（=`h3c-bios-config/vendor`）**不存在**，故调用方**必须显式传** `-LibDir <h3c-bios-config/scripts>`。

`h3c-bios-config/scripts/H3C-Discover.ps1` 为兼容薄包装，内部以 `-LibDir $PSScriptRoot`（即 `scripts/`）调用本入口。

## 参数

| 参数 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `-Ranges` | `string[]` | `@()` | CIDR 或单个 IPv4，多个值/逗号/分号/空白分隔。为空时沿用库默认（本机网段 + 常用地址）；非空时只扫指定范围且清空常用地址。 |
| `-Ports` | `int[]` | `@(443, 80)` | 探测端口。 |
| `-TimeoutSec` | `int` | `0` | `>0` 时直接使用；为 `0` 时显式 `-Ranges` 用 `90` 秒，自动网段用 `15` 秒。 |
| `-User` | `string` | `''` | 登录用户名；候选 `user` 字段回填该值。 |
| `-PassEnv` | `string` | `'AOTO_GUI_SECRET'` | 口令来源环境变量名；变量缺失或为空 = 端口探测模式（不认证，不报错）。 |
| `-Brands` | `string[]` | `@()` | 非空时按大小写不敏感包含匹配过滤候选（`Vendor -like "*<brand>*"`）；不传 = 不过滤。 |
| `-SessionCachePath` | `string` | `''` | 为空时使用 `%TEMP%\aoto-hdm-discovery-nocache-<PID>.json` 并设 `H3C_NO_SESSION_CACHE=1`，即不读也不写默认缓存。 |
| `-Json` | `switch` | 关 | 只输出一个 `ConvertTo-Json -Depth 6` 对象；不带则输出人读文本（候选表 + summary）。 |
| `-ProbeScript` | `scriptblock` | 无 | 测试注入点，原样透传给 `Find-HdmScan`；注入时逐个目标调用（入参为目标对象，取 `.Ip`/`.Port`），返回非空即候选。 |
| `-LibDir` | `string` | `''` | 为空时取 `<入口目录>\..\..\vendor`；缺 `H3C-Redfish-Lib.ps1` 时写错误并退出码 2。 |
| `-OutDir` | `string` | `''` | **扩展**。非空时把与 stdout 同构的 JSON 以 **UTF-8 无 BOM** 写入 `<OutDir>\result.json`（供 GUI 解析）。目录不存在时自动创建；写入失败写错误并退出码 2。不影响 stdout 输出。 |

## 范围规范化

1. 每个 `-Ranges` 元素按 `[,;\s]+` 拆分并去掉空项。
2. 裸 IPv4（无 `/`）自动补 `/32`。
3. 用 `ConvertFrom-HdmCidr` 校验，非法值输出 `非法扫描范围：<原值>` 并退出码 2。
4. 用 `Get-HdmCidrHostRange` 计算地址数，单段 `>1024` 时输出 `扫描网段过大：<CIDR> 含 <N> 个地址（单段上限 1024）...` 并退出码 2。
5. 非法/超限时**不回退**扫描本机网段。

## JSON 契约

```json
{
  "command": "discover",
  "ranges": ["10.20.30.0/24", "192.168.1.2/32"],
  "candidates": [
    {
      "ip": "10.20.30.21", "port": 443, "brand": "H3C",
      "base": "https://10.20.30.21", "source": "subnet", "authRequired": false,
      "scheme": "https", "user": "", "product": "H3C UniServer", "serial": "CN123456", "vendor": "H3C"
    }
  ],
  "scanned": [
    { "target": "10.20.30.21:443", "ip": "10.20.30.21", "port": 443, "state": "open", "brand": "H3C", "reason": "" },
    { "target": "10.20.30.22:443", "ip": "10.20.30.22", "port": 443, "state": "closed", "brand": "", "reason": "未响应" }
  ],
  "summary": { "hosts": 254, "targets": 508, "open": 1, "candidates": 1, "elapsedSec": 41.3 }
}
```

- `ranges`：规范化后的范围数组（裸 IP 已补 `/32`）。
- `candidates[]`：候选字段为**超集**，见下表。
- `scanned[]`：每个 `ip:port` 一行；`target` 为 `ip:port`，`reason` 为失败原因（已脱敏，不含口令）。

### `candidates[]` 字段（超集）

| 字段 | 来源 | 缺失时 |
|---|---|---|
| `ip` | 候选 `Ip` | — |
| `port` | 候选 `Port` | — |
| `brand` | 候选 `Vendor`（与原契约 `brand` 一致） | — |
| `base` | 候选 `Base` | — |
| `source` | 候选 `Source` | — |
| `authRequired` | 候选 `AuthRequired` | — |
| `scheme` | 候选 `Scheme`（`https`/`http`） | 空串 |
| `user` | 入口 `-User` 参数值 | 空串 |
| `product` | 候选 `Product`（Redfish 身份） | 空串 |
| `serial` | 候选 `Serial`（Redfish 身份） | 空串 |
| `vendor` | 候选 `Vendor`（与 `brand` 同源，供 h3c GUI 兼容） | 空串 |

> 说明：`brand` 与 `vendor` 同取候选 `Vendor`；`brand` 保持原契约字段名不变，`vendor` 为超集新增别名，供 h3c GUI 展示需要。

### `scanned[].state` 枚举

| state | 来源 |
|---|---|
| `open` | `Found=true`（已发现/需登录）；或状态为 `端口开放，非 BMC 或认证失败` |
| `closed` | 状态为 `未响应` |
| `filtered` | 候选被 `-Brands` 过滤（`reason='品牌不匹配'`，`brand` 保留原 `Vendor`） |
| `error` | 状态为 `未扫描（超时）`，或其它未命中但非 `未响应` 的防御分支（`reason` 为原始状态文本） |

`closed`/`filtered` 行的 `brand` 为空串，除非该 `ip:port` 对应候选存在。

### `mode` / `leases[]` / `network`（DHCP 模式）

`mode` 取值 `scan`（扫描，缺省）或 `dhcp`（本地临时 DHCP 监听）。`scan` 模式下 `leases` 为空数组、`network` 为 `null`。本节字段为**只增不改**：`command` 恒为 `discover`，原 `ranges`/`candidates`/`scanned`/`summary` 字段语义不变。

`leases[]` 字段：

| 字段 | 说明 | 缺失时 |
|---|---|---|
| `mac` | 客户端 MAC（如 `7C:6A:D7:E3:6C:A4`） | 空串 |
| `ip` | 下发的 IP | 空串 |
| `hostname` | 客户端上报主机名 | 空串 |
| `vendorClass` | DHCP vendor class 标识（如 `H3C`） | 空串 |
| `messageType` | DHCP 报文类型（如 `ACK`） | 空串 |
| `reserved` | 该 IP 是否为服务端保留地址 | `false` |
| `at` | 捕获时间（ISO 8601 字符串） | 空串 |

`network` 字段：

| 字段 | 说明 | 缺失时 |
|---|---|---|
| `interfaceIndex` | 网卡接口索引 | `0` |
| `interfaceAlias` | 网卡接口别名（如 `以太网`） | 空串 |
| `serverIp` | DHCP 服务端 IP | 空串 |
| `prefixLength` | 子网前缀长度 | `0` |
| `poolStart` | 地址池起始 IP | 空串 |
| `poolEnd` | 地址池结束 IP | 空串 |
| `addedIp` | 是否已为本机临时添加服务端 IP | `false` |
| `firewallRule` | 是否已添加防火墙规则 | `false` |
| `restored` | 运行结束后是否已还原临时改动 | `false` |
| `reservations` | 保留（reserved）租约数 | `0` |

`candidates[].source` 在 DHCP 模式下可为 `dhcp`。

## `summary` 口径

- `hosts`：`scanned` 去重 IP 数；`scanned` 为空时用输出候选的去重 IP 数。
- `targets`：`scanned.Count`（即实际探测的 `ip:port` 数）。
- `open`：`state=open` 的行数（认证失败也计 open）。
- `candidates`：品牌过滤后的候选数。
- `elapsedSec`：入口内秒表耗时，保留 1 位小数。
- `leases`：DHCP 模式下的租约数（`scan` 模式为 0）。
- `ignoredRelayed`：DHCP 模式下忽略的中继报文数（`scan` 模式为 0）。

## 结果落盘（`-OutDir`）

- 非空时写入 `<OutDir>\result.json`，内容与 stdout（`-Json`）**同构**——同一份 `ConvertTo-Json -Depth 6` 文本。
- 编码为 **UTF-8 无 BOM**（`UTF8Encoding($false)`），避免 GUI/工具按 UTF-8 读取时因 BOM 解析失败。
- 目录不存在时自动创建；写失败写错误并退出码 2。
- `-OutDir` 与 `-Json` 相互独立：不传 `-Json` 时 stdout 仍为人读文本，但 `result.json` 仍为 JSON。

## 退出码

| 退出码 | 含义 |
|---|---|
| `0` | 正常结束且候选数 > 0（**有候选**） |
| `1` | 正常结束但 0 候选（**零候选**；`-Json` 时 JSON 仍完整） |
| `2` | **参数或库缺失**：范围非法/超限、库文件缺失、结果文件写入失败 |

## 口令语义

- 命令行不接受明文口令；只从 `-PassEnv` 指向的环境变量读取。
- 变量不存在或为空 → 端口探测模式（不发送认证，候选 `authRequired=true`），不报错。
- 所有错误信息、JSON 与文本输出均不得包含口令。

## 目录相对位置

入口默认以 `<入口目录>\..\..\vendor` 定位库。aoto 侧物化布局与该默认一致：

```
<tool-root>/components/HdmDiscovery/Invoke-HdmDiscovery.ps1
<tool-root>/vendor/H3C-Redfish-Lib.ps1
<tool-root>/vendor/H3C-Brand-Lib.ps1
<tool-root>/vendor/brands/*.brand.json
```

h3c 侧入口物化到 `h3c-bios-config/scripts/discovery/`，而库与 `brands/` 在 `h3c-bios-config/scripts/`，与默认不符，调用方须显式传 `-LibDir <h3c-bios-config/scripts>`：

```
h3c-bios-config/scripts/discovery/Invoke-HdmDiscovery.ps1
h3c-bios-config/scripts/H3C-Redfish-Lib.ps1
h3c-bios-config/scripts/H3C-Brand-Lib.ps1
h3c-bios-config/scripts/brands/*.brand.json
```

canonical 位于仓库根 `shared/powershell/discovery/Invoke-HdmDiscovery.ps1`，由 `build/Sync-Shared.ps1` 物化到各工具本地路径；本地副本为生成物，请勿手改。

# HdmDiscovery 组件契约

入口：`components/HdmDiscovery/Invoke-HdmDiscovery.ps1`。通过 dot-source `vendor/H3C-Redfish-Lib.ps1` 复用扫描能力（该库末尾会加载 `vendor/H3C-Brand-Lib.ps1` 与 `vendor/brands/`）。

## 参数

| 参数 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `-Ranges` | `string[]` | `@()` | CIDR 或单个 IPv4，多个值/逗号/分号/空白分隔。为空时沿用库默认（本机网段 + 常用地址）；非空时只扫指定范围且清空常用地址。 |
| `-Ports` | `int[]` | `@(443, 80)` | 探测端口。 |
| `-TimeoutSec` | `int` | `0` | `>0` 时直接使用；为 `0` 时显式 `-Ranges` 用 `90` 秒，自动网段用 `15` 秒。 |
| `-User` | `string` | `''` | 登录用户名。 |
| `-PassEnv` | `string` | `'AOTO_GUI_SECRET'` | 口令来源环境变量名；变量缺失或为空 = 端口探测模式（不认证，不报错）。 |
| `-Brands` | `string[]` | `@()` | 非空时按大小写不敏感包含匹配过滤候选（`Vendor -like "*<brand>*"`）；不传 = 不过滤。 |
| `-SessionCachePath` | `string` | `''` | 为空时使用 `%TEMP%\aoto-hdm-discovery-nocache-<PID>.json` 并设 `H3C_NO_SESSION_CACHE=1`，即不读也不写默认缓存。 |
| `-Json` | `switch` | 关 | 只输出一个 `ConvertTo-Json -Depth 6` 对象；不带则输出人读文本（候选表 + summary）。 |
| `-ProbeScript` | `scriptblock` | 无 | 测试注入点，原样透传给 `Find-HdmScan`；注入时逐个目标调用，返回非空即候选。 |
| `-LibDir` | `string` | `''` | 为空时取 `<组件目录>\..\..\vendor`；缺 `H3C-Redfish-Lib.ps1` 时写错误并退出码 2。 |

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
    { "ip": "10.20.30.21", "port": 443, "brand": "H3C", "base": "https://10.20.30.21", "source": "subnet", "authRequired": false }
  ],
  "scanned": [
    { "target": "10.20.30.21:443", "ip": "10.20.30.21", "port": 443, "state": "open", "brand": "H3C", "reason": "" },
    { "target": "10.20.30.22:443", "ip": "10.20.30.22", "port": 443, "state": "closed", "brand": "", "reason": "未响应" }
  ],
  "summary": { "hosts": 254, "targets": 508, "open": 1, "candidates": 1, "elapsedSec": 41.3 }
}
```

- `ranges`：规范化后的范围数组（裸 IP 已补 `/32`）。
- `candidates[]`：`ip`/`port`/`brand`（`Vendor`）/`base`/`source`/`authRequired`。
- `scanned[]`：每个 `ip:port` 一行；`target` 为 `ip:port`，`reason` 为失败原因（已脱敏，不含口令）。

### `scanned[].state` 枚举

| state | 来源 |
|---|---|
| `open` | `Found=true`（已发现/需登录）；或状态为 `端口开放，非 BMC 或认证失败` |
| `closed` | 状态为 `未响应` |
| `filtered` | 候选被 `-Brands` 过滤（`reason='品牌不匹配'`，`brand` 保留原 `Vendor`） |
| `error` | 状态为 `未扫描（超时）`，或其它未命中但非 `未响应` 的防御分支（`reason` 为原始状态文本） |

`closed`/`filtered` 行的 `brand` 为空串，除非该 `ip:port` 对应候选存在。

## `summary` 口径

- `hosts`：`scanned` 去重 IP 数；`scanned` 为空时用输出候选的去重 IP 数。
- `targets`：`scanned.Count`（即实际探测的 `ip:port` 数）。
- `open`：`state=open` 的行数（认证失败也计 open）。
- `candidates`：品牌过滤后的候选数。
- `elapsedSec`：组件内秒表耗时，保留 1 位小数。

## 退出码

| 退出码 | 含义 |
|---|---|
| `0` | 正常结束且候选数 > 0 |
| `1` | 正常结束但 0 候选（`-Json` 时 JSON 仍完整） |
| `2` | 参数/范围非法，或库文件缺失 |

## 口令语义

- 命令行不接受明文口令；只从 `-PassEnv` 指向的环境变量读取。
- 变量不存在或为空 → 端口探测模式（不发送认证，候选 `authRequired=true`），不报错。
- 所有错误信息、JSON 与文本输出均不得包含口令。

## 目录相对位置

组件默认以 `<组件目录>\..\..\vendor` 定位库，因此组件目录与 `vendor/` 必须保持：

```
<root>/components/HdmDiscovery/Invoke-HdmDiscovery.ps1
<root>/vendor/H3C-Redfish-Lib.ps1
<root>/vendor/H3C-Brand-Lib.ps1
<root>/vendor/brands/*.brand.json
```

拷贝到其他工具时可用 `-LibDir` 覆盖库目录。

# H3C UniServer R4930 G5 BIOS/BMC 批量配置工具 — 设计文档

日期：2026-12-05
状态：待评审

## 1. 背景与目标

用户负责 H3C 运维，需要对 **H3C UniServer R4930 G5** 服务器（HDM/BMC，Redfish 接口）按需求清单（`h3c-bios-config/input/需求.txt`）将 BIOS/BMC 参数批量改为目标值。

最终交付：

1. **一键全改脚本** `H3C-Apply-All.ps1`：默认直接改全部项、末尾自动重启；`-Confirm` 参数改为"先列清单确认再改"，`-NoReboot` 参数跳过重启。
2. **单步修改脚本** `H3C-Step.ps1`：菜单逐项修改，等价实现同一清单。
3. **修改核对脚本** `H3C-CheckAll.ps1`：只读，逐项比对"当前值/待生效值 vs 目标值"，明确哪些改成功、哪些没改成功，输出 CSV。
4. **字段解释文档** `h3c-bios-config/docs/BIOS-BMC-参数说明.md`：解释每个字段含义、目标值意义、允许值、改与不改的影响。
5. **共享修改清单** `h3c-bios-config/scripts/bios-targets.json`：三个脚本共用的"单一事实源"，避免三处维护不一致。

参考：`h3c-bios-config/input/` 下现有 4 个脚本（H3C-Step(3).ps1 / H3C-Step-Die(3).ps1 / H3C-CheckAll(3).ps1 / H3C-QueryAllowed(3).ps1）。这些脚本有缺陷，本次重写，**不是在其上小修**。

## 2. 联网核实结论（字段与目标值合法性）

服务器真实 BIOS 属性快照见 `input/06_4.txt`（Redfish `GET /redfish/v1/Systems/1/Bios` 输出），字段名为唯一事实源。以下结论综合 06_4.txt、H3C 官方 BIOS 用户指南、H3C HDM Redfish 文档、现场 err-step 证据。

### 2.1 字段名核实的结论

| 需求项 | 需求目标 | 实际字段 | 当前值 | 结论 |
|---|---|---|---|---|
| aes | Enabled 确认 | `AESMode` | Enabled | ✅ 字段正确，已满足 |
| boot_mode | UEFI 确认 | `BootMode` | UEFI | ✅ 字段正确，已满足 |
| boot_order | HDD>Network>USB 确认 | `BootOrder1..4` | Hard Disk>Network>CD/DVD>Other Device | ⚠️ USB 不可独立设项，归入 Hard Disk 类 |
| c_state | Disabled 确认 | `GlobalC-stateControl` | Disabled | ✅ 字段正确，已满足 |
| console_redirection | Enabled 确认 | `ConsoleRedirection` | Enabled | ✅ 已满足 |
| core_performance_boost | Enabled 确认 | `CorePerformanceBoost` | Auto | ❌ 目标值不合法，等价 = Auto |
| iommu | Enabled 修改 | `IOMMU` | Disabled | ✅ 字段正确，Enabled 合法，**需改** |
| memory_interleaving | socket 确认 | `Memoryinterleaving` | Auto | ✅ 字段正确，Socket 合法，**需改** |
| p_state | P0 performance 修改 | `P-stateControl` | Enabled | ⚠️ 已满足；"P0 performance"由 DeterminismSlider=Performance 体现 |
| pxe_boot | Enabled 确认 | `OCP3.0Pxe` + `NetworkBoot` | Enabled + Enabled | ✅ 已满足 |
| rdrand | Enabled 确认 | `RDSEEDandRDRANDControl` | Auto | ⚠️ 需按注册表允许值判定 |
| smt_mode | Enabled 确认 | `SMTMode` | Enabled | ✅ 已满足 |
| sr_io_v | Enabled 确认 | `SRIOVSupport` | Enabled | ✅ 已满足 |
| svm_mode | Enabled 确认 | `SVMControl` | Enabled | ✅ 已满足 |
| usb_3_0 | Enabled 待定 | XHCI 控制器 ×3（XHCIController1enable(Die1)/XHCI2enable(MCM1/Die0)/XHCI3enable(MCM1/Die1)） | Auto ×3 | ✅ 字段正确，Enabled 合法，**需改** |
| bmc_ip_source | dhcp 修改 | eth1 `IPv4Addresses[0].AddressOrigin` | Static | ✅ **需改**为 DHCP |
| bmc_mgmt_port | Dedicated | eth1 `Oem.Public.ManagementNetworkPort[].Type` | Dedicated | ✅ 已满足 |
| terminal_bit_rate | 115200 确认 | `SerialPortBaudrate` | 115200 | ✅ 已满足 |
| terminal_flow_control | None 确认 | `FlowControl` | None | ✅ 已满足 |
| terminal_type | VT100 确认 | `TerminalType` | AUTO | ✅ 字段正确，VT100 合法，**需改** |

### 2.2 目标值合法性与等价值（有文档依据）

| 字段 | 允许值（H3C 文档核实） | 需求目标 | 结论 |
|---|---|---|---|
| CorePerformanceBoost | Auto（缺省）/ Disabled | Enabled | **Enabled 不合法**。等价值 **Auto**（缺省即开启核心性能加速） |
| IOMMU | Auto（缺省）/ Enabled / Disabled | Enabled | 合法 |
| Memoryinterleaving | 自动（缺省）/ 插槽 Socket / 裸片 Die / 通道 Channel / 没有 None | Socket | 合法（"插槽"对应 Socket） |
| DeterminismSlider | Auto（缺省）/ Power / Performance | Performance | 合法；H3C 文档：当 DeterminismControl=Manual 时该选项才显示并生效，若注册表/属性中存在 DeterminismControl 需先置 Manual |
| TerminalType | AUTO / VT100 / ANSI / VT-UTF8（标准 H3C/AMI 枚举） | VT100 | 合法 |
| BootOrder1..4 | Hard Disk / Network / CD/DVD / Other Device / Disabled | 第三项 USB | **USB 不合法**。H3C 文档：硬盘=硬盘和 USB 的启动项；USB 归入 Hard Disk 类 |
| XHCI* | Enabled / Disabled / Auto（缺省） | Enabled | 预期合法，PATCH 前以注册表/参考表校验 |
| RDSEEDandRDRANDControl | 以注册表为准（参考 Auto/Enabled/Disabled） | Enabled | 若允许值含 Enabled 则改；否则 Auto 即默认启用，提示 |

### 2.3 最终"需要修改"清单（脚本实际动作）

| # | 字段 / 操作 | 目标值 | 当前值 | 分类 |
|---|---|---|---|---|
| 1 | IOMMU | Enabled | Disabled | BIOS 修改 |
| 2 | Memoryinterleaving | Socket | Auto | BIOS 修改 |
| 3 | TerminalType | VT100 | AUTO | BIOS 修改 |
| 4 | DeterminismSlider（前置：若存在 DeterminismControl 则先置 Manual） | Performance | Auto | BIOS 修改 |
| 5 | XHCIController1enable(Die1) | Enabled | Auto | BIOS 修改（对应 usb_3_0） |
| 6 | XHCI2enable(MCM1/Die0) | Enabled | Auto | BIOS 修改（对应 usb_3_0） |
| 7 | XHCI3enable(MCM1/Die1) | Enabled | Auto | BIOS 修改（对应 usb_3_0） |
| 8 | RDSEEDandRDRANDControl | Enabled（若允许） | Auto | BIOS 修改（条件性） |
| 9 | BMC eth1 IPv4 → DHCP | DHCP | Static | BMC 网络修改（独立脚本 4.5，不进一键） |
| 10 | 账号 admin（存在即重置密码） | 每台自定义 | 现状 | 账号管理 |
| 11 | 账号 taobao（不存在则创建，存在则重置密码） | 每台自定义 | 无 | 账号管理 |
| 12 | 密码复杂度校验 | 关闭（允许简单密码） | 开 | 账号管理（若 API 可关） |

其余项为"确认项"：当前值已满足目标，脚本仅核对不修改（CorePerformanceBoost 保持 Auto；BootOrder 保持现状并提示 USB 归 Hard Disk；RDSEED 视允许值而定）。

### 2.4 现有脚本缺陷清单（本次必须修正）

1. `H3C-Step(3).ps1` 菜单项 7 直接改 `CorePerformanceBoost=Enabled` → 必然 400（值不合法）。
2. 注册表 URI 硬编码 `BiosAttributeRegistryH65.5.97` 直接访问失败（err-step 证据）→ 需动态发现端点。
3. `H3C-Step-Die(3).ps1` 菜单项 9 检查注册表时抛错即中止 → 需改为"找不到注册表不中止，回退参考表"。
4. `H3C-CheckAll(3).ps1` 属性名 `'Global-c-stateControl'` 与实际 `GlobalC-stateControl` 不符（连字符位置不同）→ C-State 必误报查询失败。
5. `H3C-CheckAll(3).ps1` 将 usb_3_0 正确识别为 XHCI（这部分逻辑对），保留。
6. 两个 Step 脚本冗余（菜单项 9 Socket vs Die 不一致）→ 合并为一份，清单驱动。

## 3. 非目标（Anti-goals）

- 不做 RAID 卡配置：服务器为 HBA-LSI-9500-LP-8i 直通卡，RAID 策略（auto_rebuild/read/write_policy/disk_cache_policy/raid_level）全部**不适用**，仅核对提示，不改。
- 不做 HDM 固件升级、不改 BIOS 管理员密码（需求未涉及）。
- 不改 `factory_default_configuration_accounts` / `ikvm` / `ipmi_lan_access`（待定项）：脚本只读核对现状 + 文档给出手动操作指引。
- **不支持多台批量**：脚本每次操作一台服务器（`-Base` 单地址）。用户已确认单台逐次执行。
- **不自动重启后重连**：一键脚本重启指令发出即结束，重启后的核对由用户另行执行 H3C-CheckAll.ps1。

## 4. 架构与关键设计

### 4.1 目录结构（脚本放在 `h3c-bios-config/scripts/`）

```
h3c-bios-config/
├── input/                       # 用户原始资料（只读，不动）
├── scripts/
│   ├── bios-targets.json        # 共享修改清单（单一事实源）
│   ├── H3C-Apply-All.ps1        # 一键全改（BIOS+账号+默认重启，不含 DHCP）
│   ├── H3C-Step.ps1             # 单步修改（菜单）
│   ├── H3C-CheckAll.ps1         # 只读核对
│   ├── H3C-SetBmcDhcp.ps1       # BMC eth1→DHCP 独立脚本（安全提示+保底建议）
│   └── H3C-Redfish-Lib.ps1      # 公共库：连接/请求/注册表发现/允许值判定
├── outputs/                     # 一键/核对脚本的 CSV 结果（时间戳文件名，防覆盖）
└── docs/
    └── BIOS-BMC-参数说明.md      # 字段解释文档
```

公共库 `H3C-Redfish-Lib.ps1` 用 dot-source 加载，三脚本共享 `Connect-HDM / Invoke-Rf / Get-BiosRegistry / Get-AllowedValues / Get-Manifest`，避免三处重复。

### 4.2 共享清单 bios-targets.json 结构

```json
{
  "bios": [
    { "key": "aes", "field": "AESMode", "target": "Enabled", "mode": "confirm",
      "note": "AES 指令集" },
    { "key": "iommu", "field": "IOMMU", "target": "Enabled", "mode": "change",
      "note": "IO 虚拟化" },
    { "key": "memory_interleaving", "field": "Memoryinterleaving", "target": "Socket", "mode": "change" },
    { "key": "terminal_type", "field": "TerminalType", "target": "VT100", "mode": "change" },
    { "key": "p_state", "field": "DeterminismSlider", "target": "Performance", "mode": "change",
      "prereq": { "field": "DeterminismControl", "target": "Manual" } },
    { "key": "usb_3_0", "field": "XHCIController1enable(Die1)", "target": "Enabled", "mode": "change" },
    { "key": "usb_3_0", "field": "XHCI2enable(MCM1/Die0)", "target": "Enabled", "mode": "change" },
    { "key": "usb_3_0", "field": "XHCI3enable(MCM1/Die1)", "target": "Enabled", "mode": "change" },
    { "key": "rdrand", "field": "RDSEEDandRDRANDControl", "target": "Enabled", "mode": "change",
      "fallback": "Auto", "fallbackNote": "Auto 即默认启用" },
    { "key": "core_performance_boost", "field": "CorePerformanceBoost", "target": "Auto", "mode": "confirm",
      "equivalent": "Enabled（本机仅支持 Auto/Disabled，Auto=开启）" },
    { "key": "boot_order", "field": "BootOrder", "target": "Hard Disk>Network>CD/DVD", "mode": "confirm",
      "note": "USB 归入 Hard Disk 类，不单独设项" }
  ],
  "accounts": [
    { "username": "admin",  "mode": "reset-if-exists" },
    { "username": "taobao", "mode": "create-or-reset" }
  ],
  "account_policy": { "password_complexity_check": false },
  "bmc_network": [
    { "key": "bmc_ip_source", "interface": "eth1", "addressOrigin": "DHCP" }
  ]
}
```

- `mode=change`：一键与单步都修改；`mode=confirm`：默认只核对，用户可在 `-IncludeConfirm` 参数下强制写入（保守，避免把"确认项"无意改坏）。
- `prereq`：若目标字段与前置字段存在且允许值含目标值，则先置前置字段。
- `fallback`：允许值不含 target 时使用的等价目标值。
- `bmc_network`：**仅供独立 DHCP 脚本（H3C-SetBmcDhcp.ps1）读取，一键脚本不处理**（见 4.5）。
- **账号密码不在清单中**：37 台服务器账号密码每台不同，清单只定义账号名（admin/taobao）与处理方式，密码在运行期由 `-AdminPassword`/`-TaobaoPassword` 参数传入或交互提示输入（见 4.6）。

### 4.3 允许值发现机制（解决注册表端点找不到的问题）

`Get-BiosRegistry` 动态发现，候选 URI 列表逐个 GET（成功即返回）：

```
/redfish/v1/Registries/{id}
/redfish/v1/Registries/{id}/
/redfish/v1/RegistryStore/registries/{id}
/redfish/v1/RegistryStore/registries/{id}.json
/redfish/v1/RegistryStore/registries/en/{id}
/redfish/v1/RegistryStore/registries/en/{id}.json
/redfish/v1/schemas/registries/{id}.json
```

同时先 `GET /redfish/v1/Registries` 枚举集合成员，逐个尝试。判定为 BIOS 注册表的标准：`RegistryEntries.Attributes` 非空且包含 `IOMMU`/`BootMode`/`BootOrder1` 任一属性。

若全部失败 → **不中止**，回退到内置参考表（字段→允许值，来源为 H3C 文档核实值，写入公共库）。PATCH 前一律先做允许值校验；校验通过才 PATCH，避免重复 400。

### 4.4 一键脚本 H3C-Apply-All.ps1 流程

**范围：** 仅处理 BIOS 修改项 + 账号管理 + 重启。**不包含** BMC 网络改 DHCP（用户明确要求：IP 动态设置独立处理，待其他设置确认生效后再做，避免改 DHCP 后连不上 BMC）。

```
参数：-Base -User -Pass（默认交互读取）；-AdminPassword -TaobaoPassword（账号密码，缺省交互输入）；-Confirm（先列清单+Y 确认再改）；-NoReboot（改完不重启）；-IncludeConfirm（把 mode=confirm 项也写入）；-OutCsv 输出路径（缺省为 outputs/H3C-apply-YYYYMMDD-HHmmss.csv，时间戳防覆盖）
1. 连接 HDM（Basic → Session）
2. GET /Systems/1/Bios + /Systems/1/Bios/Settings（当前值 + 待生效值）
3. Get-BiosRegistry 发现注册表 / 回退参考表
4. 生成"变更计划"：
   - 对 bios 每项：校验 target 在允许值内（否则用 fallback 或标记跳过并记录建议）
   - 当前已满足 → 跳过；需改 → 加入计划
   - 含 prereq 的项自动加入前置项（仅当该前置字段真实存在时）
5. -Confirm：打印计划表（字段 当前→目标），输入 Y 才继续
6. 逐项 PATCH /Systems/1/Bios/Settings（每次只改一项，单项失败不影响其他，记录该行失败原因）
   - 每项提交后读 Settings 回读确认
7. 账号：先关密码复杂度校验（若 API 可关），再按 4.6 建号/重置密码
8. 输出结果汇总 + 写 CSV
9. 默认打印"待生效值"汇总并 `ForceRestart`（连接尚在静态地址，重启指令可成功发出）→ 结束，提示"重启完成后请用原静态地址核对；确认生效后再单独执行 H3C-SetBmcDhcp.ps1"
   - `-NoReboot`：跳过重启，同样提示后续步骤
```

重启由 `POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset`（ForceRestart）完成。

### 4.5 BMC 网络改 DHCP（独立脚本 H3C-SetBmcDhcp.ps1）

**用户决策：** 与一键脚本分离。改 DHCP 会立刻让 BMC 重新取址、当前会话断开，若配置失败可能长时间失联。因此 DHCP 作为**独立脚本**，在用户确认其他设置已生效、且已做好保底通道后再执行。

脚本行为：
1. 连接 HDM
2. 读取 `/redfish/v1/Managers/1/EthernetInterfaces/eth1`，展示当前地址/来源/速率，以及 eth0（共享口）当前状态
3. 打印"安全改 DHCP 建议"，等待用户输入 Y 确认：
   - **方案 A（推荐）：先在 DHCP 服务器上为该端口 MAC 做地址保留**。本机 eth1 MAC 为 `7C:6A:D7:E3:6C:A4`（来自 06_4.txt 快照，脚本运行时自动读取实际值并展示），保留后 DHCP 每次下发同一固定 IP，永远可访问。
   - **方案 B（保底）：先给 eth0（共享口）配置一个静态 IP**，再改 eth1 为 DHCP；断连后用 eth0 静态地址访问 BMC。
   - **方案 C（兜底）：保持一个 HDM Web 远程控制台 / 物理控制台连接**。
4. PATCH eth1 `IPv4Addresses[0].AddressOrigin=DHCP`（Address/Gateway/SubnetMask 置 0.0.0.0）
5. 输出"连接即将断开"提示与恢复指引
6. 脚本不做重启、不做其他任何改动（只读 + 该单项）

### 4.6 账号管理（AccountService）

用户已确认（覆盖需求清单中 default_account 的"待定"标注）：**每台服务器设置两个账号 admin 与 taobao；账号已存在则重置其密码，不存在则创建；并关闭密码强度校验以允许简单密码。账号密码每台不同，运行期输入，不写死在清单里。**

- 密码来源：`-AdminPassword` / `-TaobaoPassword` 参数，或交互式 `Read-Host -AsSecureString` 提示（两次确认输入），避免明文落盘。
- 执行顺序：**先关闭密码复杂度校验，再建号/改密**（否则简单密码会被复杂度校验拒绝）。
- 密码复杂度校验关闭的候选端点（存在性探测，取第一个可用）：
  - `/redfish/v1/AccountService`（Oem 段 / PasswordPolicy 字段）
  - `/redfish/v1/AccountService/PasswordPolicy`
  - 其他 OEM 资源（由 `$select` 探测）
  - 均不可用 → 输出 HDM Web 手动步骤（HDM Web → 设置/安全 → 密码策略 → 关闭复杂度校验），并提示"先手动关闭复杂度，再重跑本脚本的账号步骤"。
- 账号操作（`/redfish/v1/AccountService/Accounts`）：
  - 不存在 → POST 创建（UserName + Password + RoleId=Administrator；RoleId 以现场枚举为准，探测失败则报错提示）
  - 存在 → PATCH `Password` 重置
- 注意：改 admin 密码后，Session Token 连接不受影响；Basic Auth 将失效（脚本优先 Session）。

### 4.7 单步脚本 H3C-Step.ps1

菜单（清单驱动，自动从 bios-targets.json 生成"修改"项）：

```
1 测试连接
2 查看 BIOS 当前值
3 查看 BIOS 待生效值
4 查询允许值（注册表/参考表）
5..N 逐项修改（每项显示 当前值→目标值，输入 Y 确认；含 prereq 自动先改前置）
N+1 账号管理（admin/taobao 密码 + 复杂度校验）
N+2 BMC eth1 → DHCP（独立步骤，复用 4.5 的安全提示与确认，带强警告）
N+3 重启服务器
0 退出
```

每项复用 4.4 的校验逻辑（改前校验允许值，失败给出等价值提示，不中止）。

### 4.8 核对脚本 H3C-CheckAll.ps1（只读）

- 读取当前 Bios.Attributes、Settings.Attributes（区分"已生效"与"已提交待重启"）、BMC 网络、账号列表、NetworkProtocol（IPMI/KVM）
- 逐项判定：
  - `通过`：当前值 = 目标值（或等价语义，如 CorePerformanceBoost=Auto）
  - `已提交待重启`：当前值≠目标值，但 Settings（待生效）= 目标值
  - `不符合`：当前值与待生效值均≠目标值
  - `需确认`：允许值无法判定 / 语义等价存疑 / 待定项（ikvm、ipmi_lan_access、factory_default）
  - `不适用`：HBA RAID 策略等
  - `查询失败`：字段不存在或资源不可读
- 修复 2.4 的 `GlobalC-stateControl` 属性名 bug
- 输出：屏幕汇总（按判定分组计数）+ CSV（含 Note 列说明；缺省路径 `outputs/H3C-check-YYYYMMDD-HHmmss.csv`，时间戳防覆盖）
- 全程只读，无 PATCH/POST

### 4.9 字段解释文档 BIOS-BMC-参数说明.md

按清单顺序逐字段说明：字段名 / 含义 / 目标值及意义 / 允许值 / 当前值 / 是否需要改 / 改动影响 / 注意事项。另设一节"等价值与陷阱"（CorePerformanceBoost=Auto≡Enabled、BootOrder USB 归 Hard Disk、Determinism 前置条件）。末尾附 H3C 官方文档出处链接。

## 5. 测试策略

无真实服务器可连时，用 **stub/mock 测试**：

1. **本地 mock Redfish HTTP 服务器**（PowerShell `HttpListener` 或 Node 脚本）：以 `input/06_4.txt` 为 GET 响应样本，实现 /Systems/1/Bios、/Bios/Settings、/Registries、/AccountService/Accounts 等端点；PATCH 对 BIOS 做"允许值校验 + 回读"，模拟 400 行为。
2. **测试脚本**（Pester 或轻量 assert）：覆盖
   - 清单 JSON 解析（字段、mode、prereq、fallback）
   - 允许值判定逻辑（合法/不合法/回退/前置）
   - 变更计划生成（已满足跳过、需改加入、条件项）
   - 错误分支：注册表全部 URI 失败 → 回退参考表不中止；PATCH 400 → 记录失败继续
   - 账号：创建/重置/复杂度开关探测分支
   - 核对脚本判定（通过/待重启/不符合 分支）
3. 语法校验：`powershell -NoProfile -Command "[void][System.Management.Automation.Language.Parser]::ParseFile(...)"`

真实服务器联调清单（交付后用户执行）：连接 → 查询允许值 → 一键演练（-NoReboot -Confirm）→ 核对 → 正式一键。

## 6. 交付物清单

| 文件 | 说明 |
|---|---|
| `h3c-bios-config/scripts/bios-targets.json` | 共享修改清单 |
| `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1` | 公共库（连接/请求/注册表发现/允许值/清单） |
| `h3c-bios-config/scripts/H3C-Apply-All.ps1` | 一键全改（BIOS+账号+默认重启，`-NoReboot`/`-Confirm`；不含 DHCP） |
| `h3c-bios-config/scripts/H3C-Step.ps1` | 单步修改 |
| `h3c-bios-config/scripts/H3C-CheckAll.ps1` | 只读核对 |
| `h3c-bios-config/scripts/H3C-SetBmcDhcp.ps1` | BMC eth1→DHCP 独立脚本（带安全提示与保底建议） |
| `h3c-bios-config/docs/BIOS-BMC-参数说明.md` | 字段解释文档 |
| `h3c-bios-config/docs/superpowers/plans/2026-12-05-h3c-bios-config-plan.md` | 实现计划（下阶段） |
| `h3c-bios-config/docs/superpowers/notes/2026-12-05-h3c-bios-config.md` | 交付记录（实现后） |

## 7. 风险与注意点

- **eth1 改 DHCP 会断连**：DHCP 独立脚本（4.5）执行，改前给出 MAC 地址保留 / eth0 静态保底 / 控制台兜底三种方案，改后提示恢复指引；一键脚本不含 DHCP（用户决策）。
- **admin 密码重置**：Session 连接不受影响；Basic 会失效。复杂度校验若无法经 API 关闭，文档给 HDM Web 步骤。
- **重启默认开启**：一键脚本默认 ForceRestart，用户需确认业务窗口。
- **允许值不可判定的项**（RDSEED 等）：以注册表/参考表为准，判定不了就标记"需确认"，不盲目 PATCH。
- 需求清单中"待定"的 I/O_policy 项为 HBA 不适用，不写入清单的 change 项。

## 8. 评审决策记录（builder-check 结论）

| # | builder-check 问题 | 结论 | 依据 |
|---|---|---|---|
| 1 | 允许值权威数据源？RDSEED/XHCI 真实允许值？ | 运行时发现注册表 + 参考表回退 + 判不了标"需确认"不盲目 PATCH（已定）；参考表中 RDSEED/XHCI 仅作为"预期值"，真机注册表输出（若有）可补进参考表增强准确度 | 设计 4.3；06_4.txt 无注册表内容 |
| 2 | 账号操作范围/复杂度校验是否越权？ | **用户已明确授权**：设置 admin+taobao 两账号、已存在即重置密码、关闭密码强度校验允许简单密码；需求清单"待定"标注被此授权覆盖 | 用户 AskUserQuestion 答复（2026-12-05） |
| 3 | DeterminismSlider 前置条件（本机无 DeterminismControl） | prereq 逻辑改为**仅当前置字段真实存在且允许值含目标值时才生效**；本机无该属性则直接 PATCH DeterminismSlider；改后由核对脚本验证 | 06_4.txt Attributes 无 DeterminismControl |
| 4 | BMC 改 DHCP 断连后重启/核对恢复 | **用户决策变更（2026-12-05 二版）**：DHCP 移出一键脚本，独立为 H3C-SetBmcDhcp.ps1；一键只做 BIOS+账号+重启。独立脚本改前提供三种保底方案（DHCP MAC 地址保留 / eth0 静态保底 / 控制台兜底），改后提示恢复路径 | 用户反馈"改 DHCP 可能连不上 BMC，待其他设置确认生效后再做" |
| 5 | 单台 vs 多台批量 | **用户已确认单台逐次执行**；多台批量列为非目标 | 用户 AskUserQuestion 答复（2026-12-05） |
| 6 | 等价值验收口径 | **用户已明确接受**：需求原文即要求"联网核实等价值并引导更新"（CorePerformanceBoost=Auto≡Enabled、BootOrder USB 归 Hard Disk 等）；核对脚本按语义等价判定并注明 Note | 用户原始需求表述 |
| 7 | 账号密码每台不同；37 台是否要批量 | **用户确认**：不加批量模式，单台逐次执行；账号密码每台不同，脚本运行时输入（-AdminPassword/-TaobaoPassword 或交互），清单只定义账号名 | 用户反馈"明天要搞 37 台，每台账号密码不一样，每台都要设置两个账号" |

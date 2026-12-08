# 多品牌 Redfish 适配 设计文档

- 日期：2026-12-08
- 状态：待评审
- 影响版本：1.7.0（新增功能，次版本号 +1；1.6.0 已由 BIOS 快照/恢复占用）
- 适用项目：`h3c-bios-config`

## 1. 背景与目标

现有工具只适配 H3C HDM（外加中科可控 XorcoreBMC 的 FRU 只读 + 资产标签写入）。Redfish 路径、BIOS 字段名、账号/网络资源位置全部按 H3C 写死。现在要让同一套工具接管 Dell、HPE、华为、联想、浪潮（以及已有 H3C / 中科可控）服务器，并且**后续再加新品牌只加配置、不改核心代码**。

本需求交付三件事：

1. **文档文字版**：把 `ServerRedfishApi` 中各品牌最新文档转成可搜索 Markdown，格式对齐 `docs/redfish-manual/6W104-Redfish参考手册-文字版.md`（页标记 + 目录 + `#/##/###` 标题 + UTF-8 无乱码）。
2. **FRU 兼容性结论与适配方案**：逐品牌说明现有 FRU 功能能否用、缺什么、怎么写；给出统一 FRU 读写策略。
3. **除 FRU 外的功能全部适配**：BIOS 读取/修改/核对、账号管理、BMC 网络（DHCP）、重启、BIOS 快照/恢复、BMC 自动发现、会话缓存。要求架构健壮、品牌可插拔。

## 2. 现状与差距

### 2.1 现有脚本（全部硬编码 H3C 资源路径）

| 脚本 | 作用 | 硬编码点 |
|---|---|---|
| `H3C-Redfish-Lib.ps1` | 连接/会话/请求/注册表/账号/FRU/IPMI | `Systems/1/Bios`、`AccountService`、`Managers/1/EthernetInterfaces/eth1`、`Systems/1/Actions/...` |
| `H3C-Apply-All.ps1` | 一键改 BIOS+账号+重启 | `Systems/1/Bios/Settings`、`Chassis/1`、`NetworkProtocol` |
| `H3C-CheckAll.ps1` | 只读核对 | 同上 + `Storages` |
| `H3C-Step.ps1` | 单步菜单修改 | 同上 |
| `H3C-Step-Rev.ps1` | 内存交错还原 | 同上 |
| `H3C-SetBmcDhcp.ps1` | BMC eth1→DHCP | `Managers/1/EthernetInterfaces/eth1|eth0` |
| `H3C-Bios-Snapshot.ps1` | BIOS 快照/差异恢复 | `Bios`、`Bios/Settings`、`eth0/eth1` |
| `H3C-FRU.ps1` + `H3C-IpmiFru.ps1` | FRU 查看/修改/恢复 | H3C Web `/api/fru`、Xorcore `/FruInfo`、IPMI |
| `H3C-Discover.ps1` | 机器可读发现 | 仅识别 H3C/Xorcore |

### 2.2 文档现状（`ServerRedfishApi`）

| 品牌 | 本地文档 | 文字层 | 结论 |
|---|---|---|---|
| H3C | 项目内已有 V3.53 文字版（`6W104...md`，549 页） | 有 | 直接复用，无需重转 |
| 华为 | `华为 iRM Redfish 接口说明 02`（892 页，2021-01-08） | 有 | 可用 |
| 联想 | `SR650 XCC REST API Guide` 第 7 版（330 页，2021-09） | 有 | 最新，优先用；第 5 版仅留档 |
| 浪潮 | `inspur.pdf`（73 页，2017 BMC 规格书） | 有 | 非完整 Redfish 接口手册，需联网补 |
| 戴尔 | 2018 白皮书（43 页）+ iDRAC Redfish 示例脚本库 | 有 | 接口样本足够定位路径，完整手册需联网补 |
| 惠普 | 无 PDF，仅 python-ilorest 库（含 BIOS/账号/网络/AssetTag 示例） | — | 示例可定位 iLO5 路径，完整手册需联网补 |
| 通用 | `restful白名单.pdf`（25 页） | **无（扫描件）** | 非品牌手册；无 OCR 引擎时标注“未转文字” |

已从文档/示例确认的差异（设计依据）：

- **系统资源 ID**：H3C/华为/联想 `Systems/1`；Dell `Systems/System.Embedded.1`；浪潮文档为 `Systems/System1`。
- **BIOS 待生效资源**：H3C/HPE/Dell/Huawei 为 `Bios/Settings`（HPE 也可能通过 `Bios.@Redfish.Settings.SettingsObject.@odata.id` 指向）；联想为 `Bios/Pending`。
- **BIOS 注册表**：Dell `Bios/BiosRegistry`；联想 `schemas/registries/BiosAttributeRegistry.1.0.0.json`；华为 `Registries` + `RegistryStore/AttributeRegistries`；H3C 需多候选探测。
- **AccountService**：华为/联想/HPE 在根 `/redfish/v1/AccountService`；Dell 在 `Managers/iDRAC.Embedded.1/AccountService`。
- **管理口网卡**：H3C `eth0/eth1`；联想 `Managers/1/EthernetInterfaces/NIC|ToHost`；Dell `iDRAC.Embedded.1%23iDRAC.Embedded.1-1-1` 一类长 ID；华为为 MAC 命名；HPE 集合成员 ID 为 `1` 等。
- **BIOS 写入语义**：Dell 可能返回 202 + Job；HPE/联想/华为需主机重启生效；H3C 为 Settings 待生效。
- **FRU**：没有任何品牌提供完整 13 字段的标准 Redfish FRU 资源。各品牌标准 `ComputerSystem/Chassis` 只暴露部分字段（Manufacturer/Model/PartNumber/SerialNumber/AssetTag/SKU），Dell 另有 OEM `DellAttributes/ServerInformation`；写侧通常只有 AssetTag 可写。**IPMI 仍是唯一能写全 12 字段的通用通道**。

## 3. 目标 / 非目标 / 反目标

### 3.1 目标

- 一套入口脚本 + 一个品牌适配层，覆盖 6 品牌；H3C 行为与输出保持现状。
- 加新品牌：新增 `brands/<brand>.brand.json`（必要时一个 `.ps1` 钩子）+ Mock profile + 测试 + 文档，**不改核心脚本**。
- 所有资源路径改为“集合枚举 + 链接跟随 + 配置覆盖”，不再假设固定 ID。
- 每个品牌有明确能力标注：支持 / 部分支持 / 不支持 / 文档不足，未确认的能力不盲写。
- 文档文字版与能力矩阵可追溯（标注文档版本与页码）。

### 3.2 非目标

- 不做固件升级、RAID 配置、BIOS 密码管理、证书管理。
- 不做多台并发批量；仍单台逐次执行。
- 不追求“同一组目标值”在所有品牌都能落地；语义项映射不到时标“需确认/不支持”。
- 不重写 GUI；GUI 通过现有契约继续调用脚本。
- 不实现完整 Redfish 客户端库；只封装本工具用到的资源与动作。

### 3.3 反目标（即使能跑也算失败）

- 为适配新品牌把 H3C 现有行为改坏（现有 20 项测试任一回退）。
- 修改/删除任何既有命令行参数名、类型、顺序、默认值；修改 GUI 契约字段。
- 在品牌/资源未确认时向设备盲发 PATCH。
- 把 A 品牌快照恢复到 B 品牌设备。
- FRU 写入整块覆盖 EEPROM（必须按字段/IPMI 字段编辑）。
- 文档文字版出现乱码（U+FFFD）或丢页。

## 4. 架构总览

```
入口脚本（CLI/GUI 契约不变）
  H3C-Apply-All / CheckAll / Step / Step-Rev / SetBmcDhcp /
  Bios-Snapshot / FRU / Discover
        │
        ▼
核心库 H3C-Redfish-Lib.ps1（保留原名，兼容 dot-source）
  ├── 连接/会话/缓存/发现（已有，扩展品牌识别）
  ├── 通用请求 Invoke-Rf / Get-Rf / Patch-Rf / Post-Rf（已有）
  ├── 资源解析器 Resolve-RfResources（新增）
  └── 品牌调度 Resolve-RfBrand / Get-RfBrandProfile（新增）
        │
        ▼
品牌适配层 scripts/brands/
  ├── _default.brand.json        通用 Redfish 兜底
  ├── h3c.brand.json   + h3c.brand.ps1（Web FRU、eth0/eth1、内存交错钩子）
  ├── xorcore.brand.json
  ├── dell.brand.json  + dell.brand.ps1（Jobs、DellAttributes、账户在 Manager 下）
  ├── hpe.brand.json   + hpe.brand.ps1（@Redfish.Settings、Oem.Hpe 网络）
  ├── huawei.brand.json
  ├── lenovo.brand.json + lenovo.brand.ps1（Bios/Pending）
  └── inspur.brand.json
        │
        ▼
数据配置 scripts/bios-profiles/
  ├── requirements.json          语义需求清单（跨品牌同一套）
  ├── <brand>.map.json           语义项 → 本品牌属性名/目标值/允许值/等价项
  ├── h3c.targets.json           （由现有 bios-targets.json 迁移，保留旧文件兼容）
  └── <brand>.fru.json           FRU 字段映射（标准路径 + OEM 覆盖）
```

### 4.1 品牌 profile 结构（`brands/<brand>.brand.json`）

```json
{
  "brand": "HPE",
  "displayName": "HPE iLO",
  "identity": {
    "oemKeys": ["Hpe"],
    "manufacturerPatterns": ["(?i)HPE|Hewlett"],
    "modelPatterns": ["(?i)ProLiant"],
    "managerIdPatterns": ["(?i)^1$"]
  },
  "resources": {
    "system": { "collection": "/redfish/v1/Systems", "idPattern": null },
    "manager": { "collection": "/redfish/v1/Managers" },
    "bios": { "from": "system", "link": "Bios" },
    "biosSettings": {
      "from": "biosLink", "link": "@Redfish.Settings/SettingsObject",
      "fallback": "{bios}/Settings"
    },
    "biosRegistry": { "candidates": ["{bios}/BiosRegistry", "{registries}/BiosAttributeRegistry*"] },
    "accountService": { "scope": "root", "fallback": "{manager}/AccountService" },
    "ethernetInterfaces": { "from": "manager", "link": "EthernetInterfaces" },
    "resetAction": { "from": "system", "link": "Actions/ComputerSystem.Reset" }
  },
  "capabilities": {
    "biosWrite": "settings",
    "biosWriteMode": "reboot-required",
    "biosJob": false,
    "assetTagWrite": true,
    "passwordPolicyWrite": "unsupported",
    "dhcpWrite": "patch-address-origin+ilo-reset"
  },
  "fru": { "mapFile": "hpe.fru.json", "writeMode": "asset-tag-or-ipmi" },
  "biosMapFile": "hpe.map.json"
}
```

- 路径模板变量：`{system}`、`{manager}`、`{bios}`、`{chassis}`、`{registries}`。
- `fallback` 是候选链，按顺序探测，首个可用生效；全部失败 → 返回 `Unsupported`，调用方标“需确认”，不写设备。
- `capabilities` 只描述“能做到什么”，具体怎么做由 brand hook（如 Dell Job、HPE iLO reset）实现。

### 4.2 品牌钩子（可选 `brands/<brand>.brand.ps1`）

**加载契约（避免全局函数污染与同名覆盖）**：钩子文件不使用 `function` 定义，而是**返回一个 hashtable，值为 scriptblock**。核心用调用（`&`）而非 dot-source 加载，结果缓存到 `$script:RfBrandHooks[$brand]`，只加载一次。

```powershell
# brands/dell.brand.ps1 —— 只返回数据，不定义全局函数
@{
    InvokeBiosWrite = {
        param($Ctx, [hashtable]$Body)
        # $Ctx.Resources / $Ctx.Brand / $Ctx.Capabilities
        # $Ctx.Get / $Ctx.Patch / $Ctx.Post / $Ctx.Sleep
        # 返回 @{ Success; Written; Skipped; Warnings; Error }
    }
    GetFru = { param($Ctx) <# 返回嵌套 { chassis; board; product } #> }
    SetFru = { param($Ctx, [hashtable]$Changes) <# 同标准返回 #> }
    SetDhcp = { param($Ctx, [string]$InterfacePath) <# 同标准返回 #> }
    SetPasswordPolicy = { param($Ctx, [bool]$Enabled) <# 同标准返回 #> }
    GetRoleId = { param($Ctx, [string]$Role) <# 返回字符串 #> }
}
```

| 钩子键 | 默认行为（未提供时） | 需要定制的品牌 |
|---|---|---|
| `InvokeBiosWrite` | 一次 PATCH `biosSettings` | Dell（Job）、联想（Pending） |
| `GetFru` | 标准 ComputerSystem/Chassis 映射 | H3C（Web API）、Xorcore（FruInfo）、Dell（OEM 补充） |
| `SetFru` | 仅 asset_tag → PATCH system | H3C（Web 13 字段）、Xorcore |
| `SetDhcp` | PATCH `IPv4Addresses[0].AddressOrigin` | HPE（含 iLO reset 提示/动作）、Dell（Job 或 OEM） |
| `SetPasswordPolicy` | 标准 `PasswordPolicy` | 各品牌能力不同，不支持则给手动步骤 |
| `GetRoleId` | `Administrator` | HPE Gen9（Oem.Hp 权限）、Dell（RoleId 兼容性） |

统一规则：

- 钩子入参 `$Ctx` 固定字段：`Brand`、`Resources`（RfRes）、`Capabilities`、`Base`、`User`、`Pass`、`Get/Patch/Post`（指向 `Get-Rf/Patch-Rf/Post-Rf`）、`Sleep`。
- 返回值统一为 `[pscustomobject]@{ Success; Written=@(); Skipped=@(); Warnings=@(); Error }`；钩子抛异常由核心捕获并转成 `Success=$false`，不中断其他项。
- 钩子不得读写 `$script:Base` 等核心全局变量，只能通过 `$Ctx`。
- 钩子文件缺失 → 全部用默认实现；钩子语法错误 → 连接后立即报错，列出文件与行号，不裸跑。

### 4.3 加新品牌步骤（写进 README）

1. 复制 `brands/_template.brand.json` 为 `<brand>.brand.json`，填 identity/resources/capabilities。
2. 若行为非标准，复制 `_template.brand.ps1` 实现所需钩子。
3. 加 `bios-profiles/<brand>.map.json`、`<brand>.fru.json`。
4. 在 `Mock-Redfish-Server.ps1` 加 `-Brand <brand>` 响应；加/复用测试。
5. 文档：`docs/redfish-manual/vendors/<brand>/` 文字版 + 能力矩阵行。
6. 新品牌接入不需要修改 `H3C-Redfish-Lib.ps1` 的核心逻辑；通用修复（§5.1 引导探测）与新增解析函数（§5、§5.2）除外。

## 5. 资源解析规则（canonical resolution）

新增 `Resolve-RfResources`，一次连接后解析并缓存到 `$script:RfRes`：

```
1. GET /redfish/v1
2. Systems 集合 → 选成员：
   - 若 profile.resources.system.idPattern 命中 → 用；
   - 否则取第一个成员（多成员时打印警告，支持新参数 -SystemId 覆盖）。
3. Managers 集合 → 同上（-ManagerId 覆盖）。
4. Chassis 集合 → 第一个 / profile 指定（-ChassisId 覆盖）。
5. 从 system 资源读：
   - Bios.@odata.id
   - Actions（找 *ComputerSystem.Reset）
   - EthernetInterfaces（若有）
   - Storage/Storages（兼容两种字段名）
6. 从 bios 资源读：
   - @Redfish.Settings.SettingsObject.@odata.id（标准）
   - profile 的 fallback（Bios/Settings、Bios/Pending）
7. 从 manager 资源读：
   - EthernetInterfaces 集合
   - NetworkProtocol
   - AccountService（Dell 在 Manager 下）
8. 根级 AccountService / SessionService。
```

解析结果结构固定：

```powershell
[pscustomobject]@{
  Brand='HPE'; SystemId='1'; ManagerId='1'; ChassisId='1'
  System='/redfish/v1/Systems/1'
  Bios='/redfish/v1/Systems/1/Bios'
  BiosSettings='/redfish/v1/Systems/1/Bios/Settings'
  BiosRegistry='/redfish/v1/Registries/BiosAttributeRegistry...'
  AccountService='/redfish/v1/AccountService'
  Accounts='/redfish/v1/AccountService/Accounts'
  EthernetInterfaces=@('/redfish/v1/Managers/1/EthernetInterfaces/1', ...)
  ManagementInterface='/redfish/v1/Managers/1/EthernetInterfaces/1'
  ResetAction='/redfish/v1/Systems/1/Actions/ComputerSystem.Reset'
  Capabilities=@{...}
}
```

- 所有入口脚本改为使用 `$script:RfRes`，不再出现 `Systems/1` 字面量（H3C profile 解析结果仍是 `Systems/1`，行为不变）。
- 解析失败时：抛出带品牌与候选路径的错误；`CheckAll` 标“查询失败”，`Apply` 中止该设备，不半途 PATCH。

### 5.1 连接引导探测改为品牌无关端点（核心必要改动）

现有 `Connect-HDM` 把 Basic 凭据校验、会话缓存有效性校验写死为 `GET /redfish/v1/Systems/1`。Dell 的系统 ID 是 `System.Embedded.1`，浪潮可能是 `System1`，该探测会 404，导致：

- Basic-only 设备被误判为“Basic 不可用”，转 Session 登录；
- 会话缓存永远校验失败，每条命令都重新登录（多会话设备可能触顶）。

改为品牌无关探测：

1. Basic 凭据校验：`GET /redfish/v1/Systems`（标准集合，所有品牌 200/401/403）。
2. 会话缓存有效性校验：同样 `GET /redfish/v1/Systems`；只要返回 200 即视为会话有效。
3. `Get-HdmRedfishIdentity` 补全 Product/Serial：先 `GET /redfish/v1/Systems` 取首成员 `@odata.id`，再 GET 该成员；不再假设 `/Systems/1`。

这是通用修复，不是品牌分支；H3C 上 `/redfish/v1/Systems` 同样可用，现有测试只断言行为不断言路径，预期全绿。若个别设备集合被禁，保留回退：集合 404 时再试 `/redfish/v1/Systems/1`。

### 5.2 注册表解析合同

`{registries}` 变量固定为 `/redfish/v1/Registries` 集合。`Get-BiosRegistry` 泛化为 `Resolve-BiosRegistry -Resources <RfRes>`，按以下顺序返回首个“含 `RegistryEntries.Attributes` 且属性非空”的文档：

1. profile `resources.biosRegistry.candidates`（品牌直连路径，如 Dell `{bios}/BiosRegistry`、联想 `schemas/registries/BiosAttributeRegistry.1.0.0.json`）。
2. `GET /redfish/v1/Registries` → 逐成员 GET：
   - 文档本身含 `RegistryEntries.Attributes` → 直接用；
   - 是 MessageRegistryFile 壳（含 `Location[]`）→ 跟随 `Location[0].Uri`（依次尝试 `Uri`、`ArchiveUri`、`PublicationUri`）后重新判断。
3. `GET /redfish/v1/RegistryStore/AttributeRegistries/en/<id>.json`（华为风格）。
4. `GET /redfish/v1/schemas/registries/BiosAttributeRegistry*.json`（联想风格）。
5. 全部失败 → 返回 `$null`，调用方回退品牌参考表；参考表也没有 → 该项标 `needs-confirm`，不写。

注册表解析结果缓存到 `$script:RfRes.BiosRegistry`，同一连接只解析一次。

## 6. 品牌识别

扩展现有 `Get-HdmRedfishIdentity` / `ConvertTo-HdmVendorName`：

| 品牌 | 判定依据（优先级从高到低） |
|---|---|
| Dell | 根/System `Oem.Dell`；`Manufacturer` 含 Dell；System Id `System.Embedded.1` |
| HPE | `Oem.Hpe`；Manufacturer 含 HPE/HP/Hewlett；Product 含 ProLiant |
| Huawei | `Oem.Huawei`；Manufacturer 含 Huawei/华为 |
| Lenovo | `Oem.Lenovo`；Manufacturer 含 Lenovo；Product 含 ThinkSystem/SR/ST |
| Inspur | `Oem.Inspur`；Manufacturer 含 Inspur/浪潮 |
| H3C | `Oem.BMC` / Manufacturer 含 H3C/新华三 |
| XorcoreBMC | 现有 FruInfo 结构校验（保持） |
| Unknown | 其余 |

- 识别顺序：`/redfish/v1` → `/Systems` 首成员 → `/Managers` 首成员 → OEM 键交叉校验。
- 允许显式覆盖：所有入口脚本末尾新增可选参数 `-Brand <H3C|XorcoreBMC|Dell|HPE|Huawei|Lenovo|Inspur|Unknown>`（只追加，不影响现有调用）。
- `Discover` 的 `vendor` 字段输出上述统一名称；旧值 `H3C` / `XorcoreBMC` 不变，GUI 兼容。

## 7. BIOS 语义映射

### 7.1 需求清单（`bios-profiles/requirements.json`）

把现有 H3C 需求抽象为语义项（与品牌无关）：

```json
{
  "version": 1,
  "items": [
    { "key": "aes", "label": "AES 指令集", "intent": "必须开启", "mode": "make-sure", "defaultTarget": "Enabled" },
    { "key": "boot_mode", "label": "启动模式", "intent": "UEFI", "mode": "make-sure", "defaultTarget": "UEFI" },
    { "key": "iommu", "label": "IO 虚拟化", "intent": "开启", "mode": "change", "defaultTarget": "Enabled" },
    { "key": "memory_interleaving", "label": "内存交错", "intent": "按机型", "mode": "change" },
    { "key": "smt", "label": "超线程", "intent": "开启", "mode": "make-sure", "defaultTarget": "Enabled" },
    { "key": "usb3", "label": "USB3.0", "intent": "开启", "mode": "change", "defaultTarget": "Enabled" },
    { "key": "sr_iov", "label": "SR-IOV", "intent": "开启", "mode": "make-sure", "defaultTarget": "Enabled" },
    { "key": "c_state", "label": "C-State", "intent": "关闭", "mode": "make-sure", "defaultTarget": "Disabled" },
    { "key": "rdrand", "label": "RDRAND/RDSEED", "intent": "开启", "mode": "change", "defaultTarget": "Enabled" },
    { "key": "terminal_type", "label": "串口终端类型", "intent": "VT100", "mode": "change", "defaultTarget": "VT100" },
    { "key": "terminal_bit_rate", "label": "串口波特率", "intent": "115200", "mode": "make-sure", "defaultTarget": "115200" },
    { "key": "terminal_flow_control", "label": "串口流控", "intent": "None", "mode": "make-sure", "defaultTarget": "None" },
    { "key": "boot_order", "label": "启动顺序", "intent": "HDD>Network>USB", "mode": "make-sure" },
    { "key": "bmc_ip_source", "label": "BMC 地址来源", "intent": "DHCP", "mode": "change", "defaultTarget": "DHCP" },
    { "key": "bmc_mgmt_port", "label": "BMC 管理口", "intent": "专用口", "mode": "make-sure" }
  ]
}
```

### 7.2 品牌映射（`bios-profiles/<brand>.map.json`）

```json
{
  "brand": "HPE",
  "items": {
    "aes": { "attributes": [ { "name": "ProcAes", "target": "Enabled" } ], "status": "mapped" },
    "usb3": { "attributes": [ { "name": "UsbControl", "target": "Enabled" } ], "status": "mapped" },
    "memory_interleaving": { "attributes": [], "status": "needs-confirm",
      "reason": "注册表未见明确等价项，需现场确认" },
    "terminal_type": { "attributes": [], "status": "unsupported" }
  }
}
```

- 一个语义项可映射到多个属性（如 H3C `usb_3_0` → 3 个 XHCI 字段）。
- 每个属性支持：`alternates`（候选属性名）、`target`、`allowed`（允许值，缺省查注册表）、`equivalent`（等价语义，如 Auto≡Enabled）、`prereq`、`fallback`、`confirmOnly`。
- `status`：`mapped` / `needs-confirm` / `unsupported` / `not-applicable`。

**双执行路径（避免改动 H3C 现有输出与 20 项测试）**：

| 品牌 | 计划来源 | 现有 `New-BiosPlan` / `Get-Verdict` | 参数 |
|---|---|---|---|
| H3C | `bios-targets.json`（现有运行时清单，**原样保留**） | 继续走现有代码路径，不重写 | `-ManifestPath` 仅 H3C 生效 |
| 非 H3C | `requirements.json` + `<brand>.map.json` | **编译成现有 manifest 行**（`{key,field,target,mode,prereq,fallback,note}`），复用 `New-BiosPlan` / `Get-Verdict` / `CheckAll` 判定循环，不新增并行 plan/verdict 代码 | 新增可选 `-MapPath` 覆盖品牌映射文件 |

- 编译规则：`status=mapped` → 按 requirement 的 `mode` 生成行（`change` 或 `confirm`）；`needs-confirm` → 生成 `mode=confirm` 行并在 `note` 标注“品牌映射待确认”；`unsupported`/`not-applicable` → 不进入 `bios` 行，另存 `manifest.unsupported[]` 供 CheckAll 末尾单列“未支持项”，Apply 不写。
- 一个语义项映射到多个属性 → 编译为多行（`key` 前缀区分，如 `usb3#1`）。
- `manifest.accounts` / `account_policy` / `bmc_network`：H3C 取原清单；非 H3C 取 `requirements.json` 的默认账号策略 + 品牌 profile 的管理口声明。
- 分派点只有一处：`Get-ActiveManifest -Brand -ManifestPath -MapPath` 返回上述统一结构；Apply/Check/Step 只替换 `Get-Manifest` 调用。
- H3C 传入 `-MapPath`、非 H3C 传入 `-ManifestPath`：均打印“该参数仅对 <适用品牌> 生效，已忽略”，不报错、不改变行为。
- **默认值校验顺序**：`-ManifestPath` 默认值 `scripts/bios-targets.json` 只对 H3C 做存在性校验；非 H3C 未显式传该参数时**不校验、不读取**（避免在非项目根 cwd 下误报“清单不存在”）。只有用户显式传了才提示“已忽略”。
- `requirements.json` 需覆盖现有 H3C 语义项全集（补齐 `p_state`、`core_performance_boost`、`console_redirection`、`svm`、`pxe`、`boot_order`、`raid_*` 等），但它只服务非 H3C；H3C 仍以清单为准。加一条一致性测试：H3C 清单里的 `key` 必须都能在 requirements 中找到（防止语义漂移）。
- 新品牌首版映射按文档 + 注册表生成；文档未覆盖的项一律 `needs-confirm`，脚本只核对不写。
- **H3C 专属核对项外移**：`network_protocol`（IPMI/KVM）、`Oem.Public.ManagementNetworkPort`、`BackupBatteryUnits`、`Storages` 等现有 H3C 检查，迁移为 `h3c.brand.json` 的 `checkItems` / `menuExtras` 声明；`CheckAll`/`Step` 按当前 profile 的声明渲染。非 H3C 不声明则不执行、不 PATCH，H3C 输出逐项保持不变。

### 7.3 写入策略

`Invoke-BrandBiosWrite`：

| 品牌 | 策略 |
|---|---|
| H3C / Huawei / Lenovo | PATCH 待生效资源（Settings/Pending），逐项提交 + 回读；重启生效 |
| HPE | PATCH `BiosSettings`，返回 200；提示需主机重启；部分只读项返回 400 → 记录失败继续 |
| Dell | PATCH `Bios/Settings`；若返回 202 + `Location` → 轮询 `Managers/iDRAC.Embedded.1/Jobs/<id>` 直到完成；超时/失败记录 |
| Inspur | 首版仅探测；有 Settings 则 PATCH，无则标 `unsupported` |

- 写前必须通过 `Test-ValueAllowed`（注册表 + 品牌参考表兜底）。
- 写后回读；`CheckAll` 判定逻辑保持现有五态（通过/已提交待重启/不符合/需确认/查询失败/不适用）。
- 现有 `-Confirm` / `-NoReboot` / `-IncludeConfirm` / `-MemoryInterleave` 参数与语义不变；`-MemoryInterleave` 仅 H3C 生效，其他品牌传入时提示“该品牌不支持内存交错快捷项，已忽略”。

## 8. FRU 适配

### 8.1 结论

| 品牌 | 标准 Redfish 可读 | 可写 | 现有功能兼容性 |
|---|---|---|---|
| H3C | 部分（Chassis/System 标准字段 + Web `/api/fru` 全量） | Web `/api/fru` 13 字段；IPMI 12 字段 | ✅ 已支持，保持不变 |
| 中科可控 | `Systems/1/FruInfo`（Product/MainBoard） | 仅 `asset_tag` | ✅ 已支持，保持不变 |
| HPE | System/Chassis 的 Manufacturer/Model/PartNumber/SerialNumber/AssetTag/SKU；board 信息有限 | `AssetTag`（PATCH ComputerSystem）；IPMI 12 字段 | ⚠️ 新增标准映射 + 资产标签写 |
| Dell | System/Chassis 标准字段 + OEM `DellAttributes/ServerInformation` | `AssetTag`（标准或 OEM）；IPMI 12 字段 | ⚠️ 新增 OEM 补充 |
| 华为 | System 的 AssetTag/Manufacturer/SerialNumber/PartNumber；Chassis 补充 | `AssetTag`；IPMI 12 字段 | ⚠️ 新增标准映射 |
| 联想 | System/Chassis 标准字段；PSU 等部件 FRU 在 OEM | `AssetTag`；IPMI 12 字段 | ⚠️ 新增标准映射 |
| 浪潮 | 文档不足，按通用标准探测 | `AssetTag`（若支持）；IPMI 12 字段 | ⚠️ 文档不足，探测式 |

**总体策略**：Redfish 只读展示（标准 + OEM 覆盖）→ 写 `asset_tag`（品牌支持时）→ 其余字段走 IPMI（现有 `H3C-IpmiFru.ps1`，12 字段，`configuration_model` 只读）。不再为新品牌实现私有大全套写入。

### 8.2 字段映射（`bios-profiles/<brand>.fru.json`）

```json
{
  "brand": "HPE",
  "read": {
    "product_manufacturer": ["{system}.Manufacturer"],
    "product_name": ["{system}.Model", "{system}.Product"],
    "product_part_number": ["{system}.PartNumber"],
    "product_serial_number": ["{system}.SerialNumber", "{chassis}.SerialNumber"],
    "product_version": ["{system}.BiosVersion"],
    "asset_tag": ["{system}.AssetTag", "{chassis}.AssetTag"],
    "chassis_part_number": ["{chassis}.PartNumber"],
    "chassis_serial_number": ["{chassis}.SerialNumber"],
    "board_manufacturer": ["{chassis}.Manufacturer"],
    "board_product_name": ["{chassis}.Model"],
    "board_serial_number": ["{chassis}.SerialNumber"],
    "board_part_number": ["{chassis}.PartNumber"],
    "configuration_model": ["{system}.SKU"]
  },
  "write": {
    "asset_tag": { "path": "{system}", "body": { "AssetTag": "{value}" } }
  }
}
```

- 路径为空/字段不存在 → 该字段显示 `N/A`，不报错。
- Dell 额外覆盖：`product_serial_number` 可回退 `{manager}.Oem.Dell.DellAttributes.ServerInformation.SystemServiceTag`，`asset_tag` 同理；实现前以文档核实。
- **内部数据形状**：品牌 FRU provider（`GetFru`）返回现有内部嵌套结构 `{ chassis = @{...}; board = @{...}; product = @{...} }`（snake_case 键），与 `Get-RedfishFru` / `/api/fru` 归一后的结构一致。`Get-FruFieldValue`、`New-FruPayload`、`Get-FruSn`、备份/恢复逻辑**不改**。
- **可写集合**：`Get-FruWritableKeys` 扩展为按 `$script:FruWriteMode` 返回：
  - `Ipmi` → 12 字段（不含 `configuration_model`），保持；
  - `RedfishBmc`（Xorcore）→ `asset_tag`，保持；
  - `RedfishStandard` / `RedfishOem` → `asset_tag`；
  - `Web`（H3C）→ 13 字段，保持。
  非可写字段在提交前拒绝并给出“该品牌 Redfish 仅资产标签可写，其他字段请启用 IPMI”的提示，绝不静默跳过或整块覆盖。
- **ETag**：标准 PATCH 前若响应头有 ETag，则带 `If-Match`；没有则不带（HPE/Huawei/Lenovo 示例均不强制）。Xorcore 仍按现有“每次重取 ETag”规则。
- **GUI 兼容**：`gui/src/H3CFruGui.Core/ResultParser.cs` 的修改工具标签映射需补充 `RedfishStandard`/`RedfishOem` 两个值（显示“Redfish”），未知值仍回退“未知”不崩溃；`writable` 数组直接决定可编辑字段，GUI 无需改布局。
- `mode` 字段新增值：`RedfishStandard`（标准映射 + 资产标签可写）、`RedfishOem`（OEM 补充）；旧值 `Web`/`Redfish`/`RedfishBmc`/`Ipmi` 不变。
- 写后回读校验、写前备份、跨主机 SN 校验、`-Yes/-OutDir/-BackupFile` 契约全部保持。

### 8.3 IPMI 兜底

- 现有 IPMI 探测与参数保持：`-IpmiTool/-IpmiUser/-IpmiPass/-IpmiPort/-NoIpmi/-IpmiPreferred/-BackupDir/-RestoreImage`。
- 新品牌在 Redfish 不可写或字段不全时，按现有规则自动兜底 IPMI；`-IpmiPreferred` 行为不变。
- IPMI 仅 ASCII 可见字符、≤63 字节；中文拒绝规则不变。

## 9. 账号 / 网络 / 重启 / 快照适配

### 9.1 账号（AccountService）

- 资源路径由 `Resolve-RfResources` 提供（根或 Manager 下）。
- 角色：默认 `Administrator`；HPE Gen9 用 `Oem.Hp.LoginName` 创建；Dell 验证 `RoleId` 是否被接受，否则回退 OEM。
- 密码策略：品牌能力不同；支持则 PATCH `PasswordPolicy`，不支持则输出 Web 手动步骤（现有行为），不阻断账号操作。
- 账号操作顺序不变：先尝试关复杂度 → 建号/改密 → 回读。
- 现有 `-AdminPassword/-TaobaoPassword`、`passwords.json`、交互输入逻辑不变。

### 9.2 BMC 网络（DHCP）

- `Resolve-RfResources` 枚举 `Managers/<id>/EthernetInterfaces`，profile 指定管理口选择规则：
  - H3C：`eth1`（专用），`eth0` 展示；
  - 联想：`NIC`（专用），`ToHost` 展示；
  - Dell：`iDRAC.Embedded.1-1-1` 一类 ID，按 `Oem.Dell`/名称匹配；
  - HPE：唯一/首个启用接口；
  - 华为：首个有 IPv4 的接口；
  - 浪潮：首个启用接口。
- 展示所有接口的地址/来源/MAC；默认管理口，新增可选 `-InterfaceId` 覆盖。
- 写入：PATCH `IPv4Addresses[0].AddressOrigin=DHCP`（保留地址字段清零规则按品牌）；HPE 需 iLO reset，打印提示或按 hook 执行。
- 现有 `H3C-SetBmcDhcp.ps1` 的安全提示、Y 确认、`H3C_AUTO_YES` 环境变量保持。
- `bios-targets.json` 的 `bmc_network` 仅 H3C 使用；其他品牌从 profile 取默认管理口。

### 9.3 重启

- 从 `$script:RfRes.ResetAction` 取动作路径，body 仍为 `{"ResetType":"ForceRestart"}`。
- 重启后轮询使用品牌对应的 BIOS 资源（现有快照/核对逻辑复用）。
- Dell/HPE 可能需要额外等待 Job/主机启动；超时参数沿用 `-RebootTimeoutSec`。

### 9.4 BIOS 快照 / 恢复

- 复用 `Resolve-RfResources`；快照的 `settings` 来源按品牌（Settings/Pending）。
- 快照文件 `version` 升为 2，新增：
  - `brand`
  - `resources: { system, bios, biosSettings, accountService, managementInterface }`
- 兼容旧 v1 快照（无 brand/resources）：按 H3C 处理。
- Restore 护栏新增：快照 `brand` 与当前品牌不一致 → exit 3（`-Force` 可跳过）；`biosSettings` 路径不一致时打印警告。
- 恢复逻辑仍只写差异、仍禁止 `ResetBios` / `ChangePassword` / 账号写回。

### 9.5 自动发现 / 会话缓存

- `Find-HdmCandidates` 的识别条件从“H3C/Xorcore 或任意 RedfishVersion”调整为“已知品牌或任意 RedfishVersion”，并在候选里输出品牌。
- 会话缓存结构不变（`base/user/vendor/token/sessionId/expiresUtc/...`）；`vendor` 允许新值。
- 旧缓存条目 `vendor=H3C/Unknown` 仍可复用；不因品牌扩展而失效。

## 10. 文档文字版整理

### 10.1 工具

新增 `tools/extract_vendor_pdfs.py`（通用、配置驱动）：

- 每个文档一条配置：`src`、`out`、`pages_expected`（可选）、TOC 策略（`dot-leader` / `numbered` / `none`）、关键词自检。
- 复用现有 `extract_pdfs.py` 的点线目录识别；对英文/无点线文档增加“编号标题行”识别；无法识别目录时保留全文 + 页标记。
- 输出统一：
  - 首行生成信息（源文件、页数、工具、编码）
  - 目录（可识别时）
  - `<!-- PDF 第 N 页 -->` 页标记
  - `#/##/###` 标题
- 自检：页数一致（若配置）、文件非空、关键词命中、标题数阈值、U+FFFD = 0。
- 支持 `--selftest`；失败非零退出。

### 10.2 输出路径与命名

```
docs/redfish-manual/
├── 6W104-Redfish参考手册-文字版.md            # 已有 H3C，保留
├── 6W116-BIOS用户指南-文字版.md                # 已有 H3C，保留
└── vendors/
    ├── README.md                              # 索引：品牌/文档/版本/日期/来源/页数
    ├── huawei/华为iRM-Redfish接口说明02-文字版.md
    ├── lenovo/Lenovo-SR650-XCC-REST-API-Guide-7th-文字版.md
    ├── lenovo/Lenovo-XCC-REST-API-Guide-5th-留档.md
    ├── dell/Dell-Redfish-白皮书-2018-文字版.md
    ├── dell/Dell-iDRAC9-Redfish-API-Guide-文字版.md   # 联网补抓，若成功
    ├── hpe/iLO5-REST-API-文字版.md                   # 联网补抓，若成功
    ├── inspur/浪潮-BMC-Redfish-文字版.md              # 本地 + 联网补充
    └── 多品牌能力矩阵.md
```

- H3C 用现有 V3.53 文字版，不重复转换 V3.25。
- `restful白名单.pdf` 无文字层：在 `vendors/README.md` 标注“扫描件、非品牌手册、未纳入”；不阻塞。
- 联网补抓失败：保留本地版并在索引注明“文档不足”，能力矩阵对应格标 `文档不足`。

### 10.3 能力矩阵（`vendors/多品牌能力矩阵.md`）

行 = 能力；列 = 品牌；每格 = `支持 / 部分 / 不支持 / 文档不足 / 待真机` + 文档页码出处。至少覆盖：

- 认证与会话（Basic/Session/Token）
- Systems/Managers/Chassis 资源发现
- BIOS 读取 / 待生效资源 / PATCH / 注册表 / Job / 重启生效
- BIOS 字段映射覆盖度（语义项 mapped/needs-confirm/unsupported 计数）
- 账号：创建 / 改密 / 角色 / 密码策略
- BMC 网络：读取 / DHCP / 专用口选择 / 生效方式
- 重启动作
- FRU：标准读 / OEM 读 / AssetTag 写 / IPMI 全字段
- 已知限制

## 11. 兼容性约束（硬约束）

1. **CLI 契约**：不重命名、不删除、不改变现有参数类型/顺序/默认值；只在参数块末尾追加可选参数（`-Brand` / `-SystemId` / `-ManagerId` / `-ChassisId` / `-InterfaceId`）。
2. **GUI 契约**：`H3C-FRU.ps1` 的 `-Yes/-OutDir/-BackupFile` 与 `result.json` 字段保持；`mode` 只增加新值不删旧值；`progress.jsonl` 阶段名不变。
3. **H3C 行为**：现有 20 项测试全绿；H3C 默认输出、错误消息、交互流程不变。唯一允许的核心行为变化是 §5.1 的引导探测改为 `GET /redfish/v1/Systems`（语义等价，H3C 结果不变）。
4. **缓存/发现文件格式**：会话缓存结构不变；旧条目可继续使用。
5. **打包**：
   - `pack.ps1` 递归复制 `scripts/` 与 `docs/redfish-manual/`，品牌文件自动纳入；
   - `gui/pack-gui.ps1` 目前是显式 5 个 ps1 清单，必须加入 `H3C-Brand-Lib.ps1` + `brands/` + `bios-profiles/`，并在打包后校验目录齐全。
6. **安全**：任何日志/输出/快照不得包含密码、Token；FRU 写前备份、写后回读、跨机拦截保持。

## 12. 测试策略

### 12.1 Mock 扩展

`tests/Mock-Redfish-Server.ps1` 增加 `-Brand <H3C|XorcoreBMC|Dell|HPE|Huawei|Lenovo|Inspur|Generic>`，按品牌返回不同资源形态：

- 根/集合成员 ID（`1` vs `System.Embedded.1`）
- BIOS 待生效资源路径（Settings/Pending）
- AccountService 位置（根 vs Manager）
- EthernetInterfaces 成员 ID 与字段（HPE `Oem.Hpe.DHCPv4`、联想 NIC/ToHost）
- 注册表位置与格式
- Dell 202+Job 行为
- FRU 标准/OEM 字段
- 默认继续支持 H3C（现有测试不改）。

### 12.2 新增测试（登记到 `tests/run-all.ps1`）

| 测试 | 覆盖 |
|---|---|
| `test-brand-detect.ps1` | 6+2 品牌识别、OEM 键、覆盖参数 |
| `test-brand-resolver.ps1` | 各品牌资源解析（system/manager/bios/settings/account/nic/reset） |
| `test-bios-profiles.ps1` | requirements/map 解析、语义项多字段、needs-confirm 不写、H3C 清单一致性 |
| `test-multibrand-bios.ps1` | 各品牌 Apply/Check/Step 在 Mock 上读改写核对；Dell Job；Lenovo Pending |
| `test-multibrand-accounts.ps1` | 根/Manager 账户、角色回退、密码策略不支持分支 |
| `test-multibrand-network.ps1` | 各品牌管理口选择、DHCP 写入、HPE reset 提示 |
| `test-multibrand-snapshot.ps1` | v2 快照、跨品牌拦截、v1 兼容、Pending 资源 |
| `test-multibrand-fru.ps1` | 标准读映射、OEM 覆盖、AssetTag 写、IPMI 兜底、N/A 字段、非可写字段拒绝 |
| `test-fru-mode-labels.ps1`（GUI Core 单测或等价） | `RedfishStandard/RedfishOem` 标签映射与未知值回退 |

- 快速通道（`-Fast`）加入纯逻辑测试：brand-detect 的匹配函数、bios-profiles 解析、resolver 的模板展开。
- 真机联调清单写入 `docs/测试指南.md`：每品牌连接 → 资源解析打印 → 只读核对 → `-NoReboot` 演练 → 真改 → 重启核对。

## 13. 交付物清单

| 文件 | 说明 |
|---|---|
| `docs/superpowers/specs/2026-12-08-multi-brand-redfish-adaptation-design.md` | 本设计 |
| `docs/superpowers/plans/2026-12-08-multi-brand-redfish-adaptation-plan.md` | 实现计划 |
| `docs/superpowers/notes/2026-12-08-multi-brand-redfish-adaptation.md` | 交付记录 |
| `tools/extract_vendor_pdfs.py` | 通用 PDF → Markdown 提取 |
| `docs/redfish-manual/vendors/README.md` | 文档索引 |
| `docs/redfish-manual/vendors/<brand>/*-文字版.md` | 各品牌文字版 |
| `docs/redfish-manual/vendors/多品牌能力矩阵.md` | 能力矩阵 |
| `scripts/H3C-Brand-Lib.ps1` | 品牌加载/识别/资源解析/调度 |
| `scripts/brands/*.brand.json` / `*.brand.ps1` | 品牌 profile 与钩子 |
| `scripts/bios-profiles/*.json` | 语义清单、品牌映射、FRU 映射 |
| 现有 9 个入口脚本 | 改为使用解析结果，参数只追加 |
| `tests/Mock-Redfish-Server.ps1` + 7 个新测试 | 多品牌 Mock 与回归 |
| `docs/使用手册-命令版.md` / `详细讲解版.md` / `BIOS-BMC-参数说明.md` / `测试指南.md` | 同步品牌说明、命令、限制 |
| `VERSION` 1.7.0 + `dist/*.zip` | 打包（两个 zip） |
| `gui/src/H3CFruGui.Core/ResultParser.cs` | 补充 `RedfishStandard/RedfishOem` 修改工具标签映射 |
| `gui/pack-gui.ps1` | 纳入品牌文件与校验 |

## 14. 分阶段实施（供 writing-plans 展开）

| 阶段 | 内容 | 完成判据 |
|---|---|---|
| A 文档 | 通用提取工具；华为/联想/浪潮/戴尔文字版；联网补 HPE/Dell/浪潮；索引 + 能力矩阵 | `--selftest` 全过；矩阵覆盖全部能力行 |
| B 适配核心 | 品牌识别 + profile 加载 + `Resolve-RfResources` + 资源解析缓存；H3C 入口切到解析层 | H3C 现有 20 测试全绿；`test-brand-detect/resolver` 通过 |
| C FRU | 标准映射 + OEM 覆盖 + AssetTag 写 + IPMI 兜底；H3C/Xorcore 行为不变 | `test-multibrand-fru` + 现有 FRU 测试全绿 |
| D 其余功能 | BIOS 映射/写入、账号、DHCP、重启、快照 v2、发现 | 各 `test-multibrand-*` 通过 |
| E 收尾 | 文档同步、GUI 打包清单、VERSION 1.7.0、双 zip、全量回归 | 全量 27+ 测试通过；两个 zip 内容一致 |

## 15. 风险与待确认

| # | 风险 | 应对 |
|---|---|---|
| 1 | HPE/Dell/浪潮完整文档联网抓取失败 | 用本地白皮书/示例/脚本定位路径；矩阵标“文档不足”；首版只开放已确认能力 |
| 2 | 各品牌 BIOS 属性名/允许值差异大 | 语义映射 + 注册表动态发现；未确认项 `needs-confirm` 不写 |
| 3 | Dell Job / HPE iLO reset 等异步语义 | 品牌钩子封装；超时与回读；失败只影响该项 |
| 4 | 联想 `Bios/Pending` 与 H3C `Bios/Settings` 语义差异 | 解析层统一为 `BiosSettings`；快照记录实际路径 |
| 5 | 部分品牌某能力实际不可用 | 能力矩阵明确标注；脚本给出手动步骤，不静默失败 |
| 6 | GUI 打包漏文件 | `pack-gui.ps1` 校验清单 + 打包后目录断言 |
| 7 | 无真机 | Mock 覆盖主要分支；交付真机联调清单，按品牌逐台验证 |
| 8 | 现有未提交改动（快照脚本/测试） | 实施前先确认基线；不与本次改动混在同一提交 |

## 16. 留给实现者的决定

- 品牌 profile 的字段命名细节与模板变量语法。
- `Resolve-RfResources` 的缓存粒度（连接级即可）。
- Dell Job 轮询间隔与超时默认值。
- HPE DHCP 后是否自动触发 iLO reset（默认只提示，需用户确认）。
- 文档提取器对英文无点线目录的启发式细节。
- 能力矩阵的具体排版。

## 17. Builder-check 决策记录

| # | 复查问题 | 决策 | 落在本文档 |
|---|---|---|---|
| 1 | BIOS 是否按品牌分叉执行路径 | **双来源、单执行路径**：H3C 原样用 `bios-targets.json`；非 H3C 把 requirements+map 编译成同形 manifest 行，复用现有 `New-BiosPlan`/`Get-Verdict`/CheckAll 循环；单点 `Get-ActiveManifest` 分派；`-ManifestPath` 仅 H3C、`-MapPath` 仅非 H3C。requirements 补齐 H3C 语义全集并加一致性测试。 | §7.2 |
| 2 | 品牌钩子调用契约 | 钩子文件**返回 hashtable of scriptblock**，核心用 `&` 加载并缓存，禁止定义全局函数；统一 `$Ctx` 入参与 `{Success,Written,Skipped,Warnings,Error}` 返回。 | §4.2 |
| 3 | `Connect-HDM` 引导探测写死 `/Systems/1` | 改为品牌无关的 `GET /redfish/v1/Systems`（Basic 校验 + 会话缓存校验 + identity 补全）；集合 404 时回退 `/Systems/1`。属通用修复，H3C 行为不变。 | §5.1 |
| 4 | FRU 新品牌内部契约与 GUI | provider 返回现有嵌套 `{chassis,board,product}`；`FruWriteMode` 新增 `RedfishStandard/RedfishOem`，可写集合仅 `asset_tag`；非可写字段提交前拒绝；ETag 有则带 `If-Match`；GUI `ResultParser` 补两个标签映射。 | §8.2 |
| 5 | `{registries}` 与注册表解析 | `{registries}` = `/redfish/v1/Registries`；`Resolve-BiosRegistry` 按 profile 候选 → Registries 集合/MessageRegistryFile `Location` → RegistryStore → schema 五级解析并缓存；全失败回退参考表，再失败标 `needs-confirm` 不写。 | §5.2 |
| 6 | 非 H3C 的 H3C 专属核对/菜单项 | H3C 专属检查（NetworkProtocol、Oem.Public 管理口、Storages 等）外移为 `h3c.brand.json` 的 `checkItems`/`menuExtras`；`CheckAll`/`Step` 按当前 profile 渲染；H3C 输出逐项不变。 | §7.2 |

无遗留“只能由用户回答”的问题；以下为实现者自行决定：Job 轮询参数、HPE iLO reset 是否自动、提取器启发式细节、矩阵排版。


# 中科可控 BIOS 配置项扩展设计（全量属性目录 + CLI 先行）

- 日期：2026-12-12
- 状态：**设计稿，待评审**（本轮不写代码）
- 关联：`docs/redfish-manual/vendors/xorcore/中科可控-BIOS属性全量说明.md`（143 项逐项说明）、`docs/superpowers/specs/2026-12-08-multi-brand-redfish-adaptation-design.md`（多品牌适配层）
- 目标机器：中科可控（品牌标识 `XorcoreBMC`），BIOS 属性注册表 `BiosAttributeRegistrySLH2041028`

---

## 1. 结论摘要

1. 中科可控这台机器的 **143 个 BIOS 属性全部 `ReadOnly=false`**，理论上都可经 `PATCH /redfish/v1/Systems/1/Bios/Settings` 写入（重启生效）。但其中 54 项界面隐藏、41 项界面置灰，约 20 项是厂商调试/内部位掩码，需要分级而非"全量开放"。
2. 现有 26 个跨品牌语义项只是**一份历史默认模板**，不能当成固定核对依据：后续核对项会变。因此把它降级为"默认目标表"，并新增**用户可替换的目标配置表**作为核对/写入的唯一依据（§7.4）。
3. 现状缺口有四处：`xorcore.map.json` 仍是 0 mapped；26 项之外没有"扩展项"容器；没有"用户自定目标表"入口；`H3C-Config.ps1`（GUI 后端）是 H3C 硬编码且账号写入**没有能力门控**。
4. 方案：**全量目录（元数据）+ 品牌扩展目录（可写项）+ 用户目标表（可变核对项）+ 编译进现有 manifest 行**，复用 `New-BiosPlan`/`Get-Verdict`/`CheckAll`/`Apply-All`，不新增并行执行路径；CLI 先行，GUI 第二阶段。
5. 默认写入策略按已确认口径：**给了目标值就纳入写入计划**；风险等级只用于提示与档位默认勾选，不阻断写入；唯一强制拦截是"未知字段 / 不在允许值 / 数值越界 / 依赖不满足 / 同批冲突 / 只读项未点名"。
6. 展示顺序按已确认口径：**精选项 > 可写项 > 只读项**，再按大分类分组；每一项都显示"修改状态"（未配置 / 已满足 / 将修改 / 待生效 / 不支持 / 只读 / 不允许值）。

---

## 2. 背景与目标

### 2.1 背景

- 项目已有 H3C 基线 13 项 + 26 项跨品牌语义清单，`XorcoreBMC`（中科可控）因"无厂商手册"全部标 `needs-confirm`，实际不可用。
- 现在拿到了中科可控 HDM 导出的 `biosRegistry.json`（属性、类型、允许值、默认值、菜单路径、Hidden/GrayOut）与 `biosCurSettings.json`（当前值），**证据缺口已补齐**：属性名与允许值不再需要靠文档推测。
- 用户诉求：先把"哪些能改、每个项是什么意思、怎么改"梳理清楚，形成可评审的配置方案；确认后再落地（API/CLI 优先，GUI 后置），优先服务中科可控机器。

### 2.2 目标

1. 形成一份**可核对的事实清单**：143 项逐项含义、解决的问题、允许值、默认/当前值、建议、风险（已单独成文）。
2. 给出**26 项语义映射的默认结论**，作为初始目标表；同时设计"用户可替换目标表"机制，保证后续核对项变化时不需要改代码。
3. 设计**扩展项机制**：在不动 `requirements.json` 语义的前提下，支持品牌专属的全量属性目录与可写项集合。
4. 设计 **CLI 契约**（Preview/Apply/Check 行结构、参数、校验、回读、快照恢复），并明确对 H3C 行为零影响。
5. 给出 **GUI 第二阶段设计**（品牌维度、优先级分组、修改状态、风险标记、档位填充、冲突提示）。

### 2.3 非目标

- 不在本轮写代码、不打包、不改 GUI。
- 不追求把 143 项全部做成"一键批量写入"；调试/内部位掩码类只做只读展示（目录中标注 `禁`）。
- 不实现"BIOS 界面等价的可视化菜单树编辑器"（只在 GUI 中按分组呈现，不做像素级还原）。
- 不改 H3C 的既有参数名、类型、顺序、默认值、CSV 列、菜单编号（硬约束）。

---

## 3. 约束（硬约束，来自项目既有约定）

| # | 约束 | 影响 |
|---|---|---|
| C1 | 不得修改历史脚本对外暴露的参数名、类型、顺序、默认值 | 新增能力只能"新增参数/新增字段"，不能重命名既有参数与输出列 |
| C2 | 不改 H3C 行为：`bios-targets.json` 仍是 H3C 唯一事实源，`Get-ActiveManifest` 对 H3C 原样返回 | 扩展项机制只对"声明了 catalog 的品牌"生效 |
| C3 | 写入前必须有快照（`H3C-Bios-Snapshot.ps1`），Apply 必须带 `-BackupPath` | 新流程沿用，不放松 |
| C4 | `needs-confirm` 项默认不写，必须显式 `-AllowNeedsConfirm` 才放行 | 保持"人工确认后才写"的门槛 |
| C5 | BIOS 写入后进入 Pending，重启才生效 | 所有判定必须区分"当前值"与"待生效值" |
| C6 | 对外命令必须可直接复制执行，不含占位符 | 设计中的 CLI 示例必须可跑 |
| C7 | 文档与版本同步：新增脚本要更新 README/使用手册/参数说明，打包递增版本号 | 落地阶段执行 |

---

## 4. 事实基线

| 项 | 事实 |
|---|---|
| 注册表 | 206 条 / 143 个唯一属性名；`Enumeration` 188、`Integer` 17、`String` 1（实机注册表与导出文件逐项一致） |
| 当前值 | 导出快照 143 个键；实机 `Bios` 返回 **136 项**（`B04D00*`/`B01D00*` 7 个槽位项运行时不存在，依赖硬件在位）；共同项值 0 差异 |
| 可写性 | 143 项 `ReadOnly=false`；54 项 `Hidden=true`；41 项 `GrayOut=true` |
| 生效条件 | 除 `DebugModeControl`、`TerminalType`、`BootTypeOrder0~4` 外均 `ResetRequired=true` |
| 写入资源 | `/Systems/1/Bios/Settings` 存在（`Attributes=null` 表示无 Pending）；`Bios` 与 `Settings` 各有独立 ETag（`W/"1797045277"` / `W/"1797049923"`） |
| 电源状态 | 探测时 `PowerState=Off`；能验证 Pending，不能验证重启后生效 |
| 重名属性 | `ConsoleRedirection` ×10；COM0~COM9 的 `TerminalType`/`Bitspersecond`/`DataBits`/`Parity`/`StopBits`/`FlowControl` 各 ×10（当前值被拍平为 1 个） |
| 菜单树 | Boot / Advanced / Chipset(CORE/DF/UMC/RAS/NBIO/ErrorManagement) / HYGONCBS / Security |
| 管理口 | `Managers/1/EthernetInterfaces` 为 `e8611ab00ee6`（启用）、`e8611ab00ee7`（禁用），ID 由 MAC 派生 |
| 已有实现 | 品牌 profile、`Get-ActiveManifest`（Semantic 编译）、`New-BiosPlan`/`Get-Verdict`、快照 v2、CheckAll/Apply-All 品牌化 |
| 已有缺口 | `xorcore.map.json` 0 mapped；没有用户目标表入口；`H3C-Config.ps1` 只用 `bios-targets.json`、死写 `eth1`、`BootOrder` 写死；`Invoke-AccountWrites` 无 `accountsWrite` 门控；Integer 字段按字符串下发 |

---

## 5. 能力判定规则（哪些"能改"，哪些"只是能写"）

对每个属性，结论分四档：

| 档 | 判定条件 | 处理 |
|---|---|---|
| **A 可写（纳入）** | 在注册表内、语义明确、有允许值/范围、风险可控 | 进入扩展目录，可按目标值写入 |
| **B 可写（受限）** | 在注册表内，但依赖上游项、且/或 Hidden/GrayOut、语义或生效条件需真机确认 | 进入目录，标 `needs-confirm`；先只核对，确认后再纳入写入 |
| **C 只读展示** | 能读到，但语义是状态/调试位掩码/不可回退风险极高 | 只在 Preview 展示当前值，不提供写入 |
| **D 本机不存在** | 注册表无该属性 | 在对应语义项下明确"本机不支持"，不给替代猜测 |

> 注意：`Hidden=true` 不等于不可写，也不等于安全。判定以"语义是否明确 + 是否有可回退路径"为准，不以 GUI 是否显示为准。

---

## 6. 26 项语义映射结论（`xorcore.map.json` 目标内容）

| # | 语义键 | 结论 | 目标字段（目标值） | 依据/备注 |
|---|---|---|---|---|
| 1 | `aes` | 不支持 | — | 注册表无 `AESMode` 类属性 |
| 2 | `boot_mode` | mapped | `BootType=UEFIBoot` | 唯一取值；写入等价空操作，仅核对 |
| 3 | `iommu` | mapped | `IOMMU=Enabled` | 当前 Enabled |
| 4 | `memory_interleaving` | mapped | `MemoryInterleaving=Socket` | 常规机型；不满足内存条数要求时固件忽略 |
| 5 | `memory_interleaving_die` | mapped（待确认生效） | `MemoryInterleaving=Die` | H3C 的"三件套"在本机不成立：无 `Channelinterleavinghash`，Size 无 2KB |
| 6 | `channel_interleaving_hash` | 不适用 | — | 注册表无该属性 |
| 7 | `memory_interleaving_size` | 不适用 | — | 允许值仅 256B/512B/Auto，无 2KB |
| 8 | `smt` | mapped | `SMTControl=Enabled` | — |
| 9 | `usb3` | 不支持 | — | 无任何 XHCI 控制器属性；仅 `USBRemovableDisk`（语义不同） |
| 10 | `usb_3_0` | 不适用 | — | H3C 清单别名 |
| 11 | `sr_iov` | mapped | `GlobalSRIOVSupport=Enabled` | 设备级 SR-IOV 受 Global 取值限制 |
| 12 | `c_state` | mapped | `CPUCstateControl=Disabled` | 允许值只有 Disabled/Auto，无 Enabled |
| 13 | `rdrand` | mapped | `RDSEEDandRDRANDControl=Enabled` | 当前 Auto（等价启用） |
| 14 | `terminal_type` | mapped（需业务确认） | `TerminalType=VT100+` | **无纯 VT100**；重名 10 条，一次 PATCH 是否全端口生效待真机 |
| 15 | `terminal_bit_rate` | mapped | `Bitspersecond=115200` | 重名 10 条 |
| 16 | `terminal_flow_control` | mapped | `FlowControl=None` | GrayOut，唯一取值 |
| 17 | `console_redirection` | mapped | `ConsoleRedirection=Enabled` | 重名 10 条 |
| 18 | `p_state` | mapped（语义近似） | `FixPState=P0` | 本机无 `DeterminismSlider`；`P0`=锁定最高性能档，效果近似"高性能" |
| 19 | `core_performance_boost` | mapped | `CorePerformanceBoost=Auto` | 本机无 Enabled，Auto=开启 |
| 20 | `svm` | mapped | `SVMControl=Enabled` | — |
| 21 | `pxe` | mapped | `NetworkStack=Enabled` + `IPv4PXESupport=Enabled` | 双字段 |
| 22 | `raid_mode` | 不支持 | — | RAID 不在 BIOS 属性层 |
| 23 | `raid_cache` | 不支持 | — | 同上 |
| 24 | `boot_order` | mapped（待确认） | `BootTypeOrder0=HardDiskDrive`、`1=PXE`、`2=USBDrive`、`3=DVDROMDrive`、`4=Others` | `USBDrive` 是独立值，能精确表达 HDD>Network>USB；5 项均 Hidden |
| 25 | `bmc_ip_source` | 非 BIOS | — | 由品牌网络层处理（`bmc_network`） |
| 26 | `bmc_mgmt_port` | 非 BIOS | — | 由管理口枚举处理 |

**计数**：mapped 17（其中 3 项带语义/生效注记）／不支持或不适用的 9（第 1、6、7、9、10、22、23、25、26）。

> **重要口径修订**：本节结论只作为"默认目标表"（`xorcore.targets.default.json`）的初始内容，**不是写死的核对标准**。核对项会随业务变化，用户可随时提供新的目标表覆盖它（§7.4）。`needs-confirm` 只保留给"注册表里没有、语义无法确认"的字段，不再用于上述已有映射的项。

> 与现有实现对齐：`needs-confirm` 编译为 `mode=confirm` 且永不写；`mapped` 且需求为 `change/make-sure` 编译为 `mode=change`。H3C 仍走 Legacy（`bios-targets.json`），不受本节影响。

---

## 7. 扩展配置项目录设计

### 7.1 两层数据：目录（元数据）+ 目标表（可变核对依据）

- **目录 catalog**（`<brand>.catalog.json`）：全量 143 项的"知识库"——含义、允许值、类型/范围、默认值、风险、只读标记、分组、优先级。**不承载"这次要核对什么"**。
- **目标表 targets**（`<brand>.targets.json` / 用户自备 CSV/JSON）：本次要核对/写入的项与目标值。**用户可随时替换**，工具按表做 diff。
- `requirements.json` 的 26 项语义清单只用于生成"默认目标表"，不再作为运行时唯一核对来源。

这样解决三个问题：核对项会变（换表即可，不改代码）、品牌专属项无处放（目录承载）、写入范围不可控（目标表显式声明）。

### 7.2 目录文件 Schema（`xorcore.catalog.json`）

```json
{
  "brand": "XorcoreBMC",
  "source": "input/BIOSConfig/biosRegistry.json（2026-12-12 导出）",
  "registryId": "BiosAttributeRegistrySLH2041028",
  "groups": [
    { "key": "perf", "label": "性能与电源", "order": 10, "menu": "./Chipset" },
    { "key": "mem", "label": "内存与 NUMA", "order": 20, "menu": "./Chipset/DFCommonOptions" },
    { "key": "ras", "label": "RAS 与错误管理", "order": 30, "menu": "./Chipset/ErrorManagement" },
    { "key": "pcie", "label": "PCIe 与虚拟化", "order": 40, "menu": "./Advanced/PCIConfiguration" },
    { "key": "boot", "label": "启动与 PXE", "order": 50, "menu": "./Boot" },
    { "key": "io", "label": "串口/存储/USB", "order": 60, "menu": "./Advanced/SystemConfiguration" },
    { "key": "sec", "label": "安全", "order": 70, "menu": "./Security" },
    { "key": "dbg", "label": "调试与厂商专用", "order": 80, "menu": "./HYGONCBS" }
  ],
  "items": [
    {
      "key": "profile_high_perf",
      "label": "应用档位：高性能",
      "group": "perf",
      "menu": "./Advanced/ApplicationProfileConfiguration",
      "field": "ApplicationProfileConfiguration",
      "type": "Enumeration",
      "values": ["Manual Mode", "BIOS Default Mode", "Balanced Mode", "Power Efficiency Mode", "High Performance Mode", "Virtualization Mode"],
      "curated": true,
      "priority": 10,
      "risk": "high",
      "profiles": ["P1"],
      "note": "非 Manual 会覆盖手工单项；同批次不得再写受其覆盖的项"
    },
    {
      "key": "ctdp_watt",
      "label": "自定义 cTDP 瓦数",
      "group": "perf",
      "menu": "./Chipset/NBIOCommonOptions",
      "field": "cTDP",
      "type": "Integer",
      "lowerBound": 0,
      "upperBound": 4294967295,
      "readonly": true,
      "risk": "high",
      "profiles": [],
      "prereq": { "field": "cTDPControl", "target": "Manual" },
      "note": "0=无效值；需按机型散热能力填写；默认只读展示，专家模式显式指定才会写"
    },
    {
      "key": "mem_interleaving",
      "label": "内存交织粒度",
      "group": "mem",
      "menu": "./Chipset/DFCommonOptions",
      "field": "MemoryInterleaving",
      "type": "Enumeration",
      "values": ["None", "Channel", "Die", "Socket", "Portion Die", "Auto"],
      "suggestedTarget": "Socket",
      "curated": true,
      "priority": 20,
      "risk": "high",
      "note": "常规机型 Socket；MongoDB 机型目标改 Die。目录按字段唯一，机型差异由目标表决定"
    }
  ]
}
```

字段约定：

| 字段 | 必填 | 说明 |
|---|---|---|
| `key` | 是 | 语义键，全局唯一；编译后作为 manifest 行 `key` |
| `label` | 是 | CLI/CSV/GUI 显示名（中文） |
| `group` | 是 | 分组键，引用 `groups[]` |
| `field` | 是 | Redfish 属性名（大小写敏感）；**目录内字段唯一** |
| `type` | 是 | `Enumeration` / `Integer` / `String` |
| `values` | 枚举必填 | 允许值（真机注册表解析成功时以注册表为准） |
| `lowerBound`/`upperBound` | 整数必填 | 范围校验 |
| `suggestedTarget` | 否 | **仅用于展示/档位模板**的建议值，不参与运行时写入判定 |
| `curated` | 否 | `true`=精选项（默认目标表会收录，展示排最前） |
| `priority` | 否 | 同组内排序（小在前） |
| `risk` | 是 | `low` / `medium` / `high` |
| `profiles` | 否 | 归属档位（P0~P6），用于 GUI 档位填充 |
| `prereq` | 否 | 上游依赖（`field`+`target`），不满足则跳过 |
| `note` | 否 | 展示给用户的说明/坑 |
| `status` | 否 | `mapped`（默认）/ `needs-confirm`（阻止写入，除非 `-AllowNeedsConfirm`） |
| `readonly` | 否 | `true`=只读展示（编译为 `apply=false`，GUI 禁用输入），用于 `禁` 类项 |

### 7.3 纳入目录的范围与"只读/禁"表达

- **全量收录**：143 项全部进入目录（满足"全量展示"要求），按 `curated` > 可写 > 只读三段排序，再按 `groups.order` 分组。
- **只读展示（`readonly: true`）**：编译为 `apply=false`，Preview 显示当前值与原因，GUI 禁用输入；专家模式下在目标表显式点名才写。清单：`DEBUGMODE`、`DEBUGLEVEL`、`HygonHBLDebug*`、`HygonPSPLOG*`、`HotPlugflags` 6 项、`B04D00SRIOVSupport`、`MemoryClockSpeed`、`cTDP`、`SecureFlash`、`OptionROM/RemovableMedia/FixedMedia`。
- **基线项**：`BootType`（唯一取值）、`DataBits/Parity/StopBits/FlowControl`（GrayOut 唯一值）保留在目录中，状态恒为"已满足/只读"，用于完整展示。

> `readonly` 与 `status=needs-confirm` 的区别：前者是"默认不写、可在目标表显式点名覆盖"；后者是"语义未确认，即使用户表给了值也要人工确认映射后再放开"。

> 只读展示项仍会出现在 Preview，但 `apply=false`，CSV/GUI 显示 `Verdict=不写入` 与原因。

### 7.4 用户目标配置表（核对项可替换的关键）

**定位**：运行时"要核对/写入什么"的唯一依据。默认由 26 项映射 + 精选项生成，用户可随时替换。

**文件形态**（两者都支持，CSV 便于 Excel 编辑）：

`scripts/bios-profiles/xorcore.targets.default.json`（随包默认模板）

```json
{
  "brand": "XorcoreBMC",
  "version": 1,
  "source": "默认模板（26 项语义映射 + P0 精选项）；可复制后修改",
  "items": [
    { "field": "IOMMU", "target": "Enabled", "apply": true, "group": "pcie", "note": "IO 虚拟化" },
    { "field": "SMTControl", "target": "Enabled", "apply": true, "group": "perf" },
    { "field": "MemoryInterleaving", "target": "Socket", "apply": true, "group": "mem" },
    { "field": "TerminalType", "target": "VT100+", "apply": true, "group": "io", "note": "本机无纯 VT100" }
  ]
}
```

用户 CSV（`-TargetPath` 指向，UTF-8 带表头）：

```csv
field,target,apply,group,note
IOMMU,Enabled,true,pcie,IO 虚拟化
SMTControl,Enabled,true,perf,
MemoryInterleaving,Die,true,mem,MongoDB 机型
```

**规则**：

1. 目标表按 `field` 匹配目录；表中出现、目录中没有的字段 → 标"未知字段"，不写。
2. 表中 `apply=false` 或未给 `target` → 只核对展示。
3. 目录中标 `readonly` 的项，若目标表显式给了 `target` 且 `apply=true` → 视为"专家操作"，允许写入，但结果标红并在摘要中计数。
4. 目录中标 `needs-confirm` 的项，目标表给了值也默认不写，除非同时传 `-AllowNeedsConfirm`（新增可选开关，显式人工确认）。
5. 目标表未覆盖的目录项 → 状态"未配置"，只展示当前值。
6. 目标表可含 `profiles` 之外的任意项，工具不再限制"只能核对 26 项"。

这样"核对项会变"只需换表：改 CSV/JSON → 重跑 Preview/CheckAll，不需要改代码、不需要重新打包。

---

## 8. 编译与数据模型（复用现有行结构）

### 8.1 编译入口（目录 + 目标表 → manifest 行）

`Get-ActiveManifest` 增加"品牌目录 + 目标表合并"：

1. 非 H3C：读 `requirements.json` + `<brand>.map.json` 编译 26 项（行为不变，仍产出默认语义行）。
2. 若 `<brand>.catalog.json` 存在：读 `groups[]`/`items[]`，生成**全量目录行**（含 `label`/`group`/`risk`/`type`/`values`/`bounds`/`readonly`/`curated`/`priority`），此时 `mode` 一律 `confirm`、`apply=false`（仅展示）。
3. 读目标表（`-TargetPath` 指定；缺省 `<brand>.targets.default.json`）：
   - 表中 `field` 命中目录 → 用表中的 `target`/`apply` 覆盖该行，`mode` 由 `apply` 决定（`true` → `change`）；
   - 表中 `field` 不在目录 → 生成"未知字段"行（`status=unknown`，不写）；
   - 目录中未被表覆盖 → 保持"未配置"（`apply=false`）。
4. 若目标表缺省且品牌无 `targets.default.json`：回退到第 1 步的 26 项语义行（兼容旧行为）。
5. 合并到 `manifest.bios`，并在 `manifest` 上挂 `groups`（供 GUI 排序/分组）。
6. 无 catalog 的品牌零变化（H3C 走 Legacy 分支，不读取 catalog/target 表）。

> 关键：**目录决定"能看到什么/能校验什么"，目标表决定"这次核对/写什么"**。换核对项 = 换表，不改代码。

### 8.2 行结构新增字段（全部为可缺省，向后兼容）

| 字段 | 用途 | 缺省 |
|---|---|---|
| `group` | 分组键 | `''`（旧行为：Group 固定 `BIOS`） |
| `risk` | 风险等级 | `''`（GUI 不显示徽标） |
| `type` | 数据类型 | 由注册表推断；推断失败按 `Enumeration` |
| `values` | 允许值覆盖 | 空（仍走注册表） |
| `lowerBound`/`upperBound` | 数值范围 | 空 |
| `menu` | BIOS 菜单路径（展示/定位） | 空 |
| `readonly` | 只读标记 | `false` |
| `curated` | 精选项标记（排序用） | `false` |
| `priority` | 组内排序 | `100` |
| `configured` | 是否被目标表覆盖 | `false` |
| `state` | 修改状态：`unset`/`ok`/`change`/`pending`/`readonly`/`unavailable`/`unsupported`/`invalid` | 编译期/预览期计算 |

> 不改既有字段名与语义；`Build-Catalog` 在 `Group`/`Field` 之外新增展示字段，CSV 列只在末尾追加，不调整既有列顺序。

### 8.3 冲突检测与互斥裁决（编译期 + Apply 前）

- **档位覆盖冲突**：同一批次含 `ApplicationProfileConfiguration != Manual Mode` 时，禁止同时写被档位覆盖的单项（性能/功耗/虚拟化相关）；命中则**整批拒绝**并输出冲突清单。
- **同字段冲突**：目录内 `field` 唯一（143 项）。目标表若对同一 `field` 出现两行且目标不同 → 报"同字段冲突"并整批拒绝；目标相同则合并为一行。机型差异（如 `MemoryInterleaving=Socket/Die`）由目标表取值决定，不靠目录多行表达。
- **prereq 不满足**（当前值与同批目标都不满足）时，跳过该项并在结果中写明原因（不阻断其它项）。

---

## 9. CLI 设计（第一阶段）

### 9.1 现状与改造点

| 脚本 | 现状 | 改造 |
|---|---|---|
| `H3C-CheckAll.ps1` | 已用 `Get-ActiveManifest -Brand` | **小改**：透传可选 `-TargetPath`/`-AllowNeedsConfirm`；不传时行为不变 |
| `H3C-Apply-All.ps1` | 已用 `Get-ActiveManifest -Brand` | **小改**：同上；写入前按 `type` 转换、按 `state` 过滤 |
| `H3C-Bios-Snapshot.ps1` | 已支持品牌（v2 快照） | 无需改 |
| `H3C-Config.ps1` | 只用 `bios-targets.json`；`eth1` 写死；`BootOrder` 写死；账号无能力门控；Integer 按字符串下发 | **必须改**（GUI 后端，见 §9.2） |

> 兼容性：`CheckAll`/`Apply-All` 的新参数必须可选且缺省关闭；H3C 不传时输出与现在逐字节一致（回归用例覆盖）。

### 9.2 `H3C-Config.ps1` 改造清单（不破坏既有契约）

1. **清单来源品牌化**：用 `Get-ActiveManifest -Brand <resolved> -ManifestPath <path> -MapPath <path>` 替换 `Get-Manifest`，并在 manifest 上读取 `groups`。
2. **BootOrder 硬编码分支保留给 H3C**：`field -eq 'BootOrder'` 的复合只读逻辑只在 H3C manifest 生效；中科可控用 5 个独立 `BootTypeOrder*` 行表达。
3. **Integer/String 类型**：PATCH body 按行 `type` 转换（Integer → JSON number，String → string），避免 `"16"` 被固件拒收。
4. **账号能力门控**：`Invoke-AccountWrites` 前检查 `Capabilities.accountsWrite`；为 false 时整段跳过并写 warning（当前缺失，中科可控若直接 Apply 会尝试建号）。
5. **网络行接口名**：从品牌 `resources.managementInterface` 解析，不能写死 `eth1`。中科可控实测为 `e8611ab00ee6`（启用）/`e8611ab00ee7`（禁用），ID 由 MAC 派生，需按"启用的那个"选取；H3C 保持 `eth1`。
6. **运行时缺项容忍**：`B04D00*`/`B01D00*` 等槽位属性在硬件不在位时不出现。目录行保留（状态 `unavailable`），目标表命中缺项时标"跳过-运行时不可用"，不得报错中止。
7. **新增参数**（全部可选，不改旧参数）：
   - `-TargetPath <path>`：用户目标配置表（CSV/JSON），缺省用品牌默认模板；这是"换核对项"的入口。
   - `-Items <k1,k2>`：只处理指定 key/field（在多目标表中做二次筛选）。
   - `-Groups <g1,g2>`：按分组过滤。
   - `-RiskMax <low|medium|high>`：过滤风险（默认 `high`，即不过滤）。
   - `-CatalogPath <path>`：指定 catalog（缺省用品牌默认文件）。
   - `-AllowNeedsConfirm`：允许写入目录中 `needs-confirm` 的项（显式人工确认）。
   - `-ListCatalog`：离线输出目录（字段/允许值/风险/建议值），不连接设备。
8. **输出扩展**：`rows[]` 追加 `group`/`risk`/`type`/`menu`/`values`/`bounds`/`state`/`curated`；既有字段（`type`/`key`/`label`/`group`/`field`/`current`/`target`/`apply`/`values`/`default`/`risky`/`verdict`/`note`）名称与含义不变。
9. **品牌识别修正（实测发现）**：该机 `Manufacturer=GreatWall`、`Model=RH5260V6`，而 Huawei profile 的 `modelPatterns` 含 `(?i)\bRH\d`，当前"Manufacturer+Model 拼成一个字符串再逐品牌匹配"的实现会**先命中 Huawei**。修正方式（不改参数、只改匹配策略）：
   - 两阶段匹配：先只匹配 `manufacturerPatterns`，全部未命中再匹配 `modelPatterns`；
   - Xorcore profile 的 `manufacturerPatterns` 增加 `(?i)GreatWall`（保留 Xorcore/Sugon/中科可控）；
   - 可选增强：以 `Bios.AttributeRegistry`（`BiosAttributeRegistrySLH2041028`）作为最终仲裁，命中则强制 Xorcore。
10. **注册表解析路径（实测核对）**：`/redfish/v1/Registries/BiosAttributeRegistrySLH2041028` 返回 `MessageRegistryFile`，本体在 `Location[0].Uri`（`/redfish/v1/RegistryStore/AttributeRegistries/en/BiosAttributeRegistrySLH2041028.json`）。现有 `Resolve-RegistryDoc` **已经会跟随 Location**，理论上无需改逻辑；需补一个回归用例（用实机壳文档结构）固化，防止后续重构丢失该能力。

### 9.3 写入护栏（按顺序执行）

```
载入目标表（-TargetPath 或品牌默认模板）→ 全表校验（字段/允许值/范围）
  → 快照（必须）
  → 读取当前值 / 待生效值 / 真机注册表（允许值以此为准）
  → 逐行校验：字段存在 → 允许值/范围 → readonly/needs-confirm → prereq → 同批冲突
  → 逐字段 PATCH Bios/Settings（一次一项，失败不阻断其它项）
  → PATCH 后回读 Bios/Settings，确认 Pending 等于目标值
  → 可选 -Reboot（默认不重启；GUI 由用户勾选）
  → 重启后 GET Bios 复核生效值
```

规则：
- **已满足**（当前值等于目标）→ 跳过，不写。
- **待生效已等于目标** → 跳过并提示"重启后生效"。
- **目标表字段不在目录/注册表** → 标"未知字段"，不写。
- **不允许值/越界** → 拒绝该行，记录原因，不写。
- **`readonly` 未显式点名** → 不写；点名后标"专家操作"。
- **`needs-confirm` 未加 `-AllowNeedsConfirm`** → 不写。
- **写入失败** → 记录 HTTP 状态与 `MessageId`，继续下一行。
- **回读不一致** → 标记"写入未生效（Pending 未变更）"，不谎报成功。
- 风险项不阻断，但 CSV/GUI 标红；`high` 项在交互模式要求额外确认（`-Yes`/`-Json` 场景跳过人工确认，但结果标注）。

### 9.4 结果字段（CSV / result.json）

- 既有列不变，末尾追加：`分组`、`风险`、`菜单路径`、`允许值`、`数值范围`、`修改状态`。
- 新增 `Verdict` 取值：`跳过-依赖不满足`、`跳过-同批冲突`、`跳过-需确认`、`跳过-未知字段`（不改变既有取值的含义）。
- 汇总区新增：`按分组统计`（将修改/已满足/跳过/失败）与`专家操作计数`，便于批量核对。

---

## 10. 默认写入策略与场景档位

### 10.1 默认策略（已确认）

- **目标表给了 `target` 且 `apply=true` → 纳入写入计划**（这是唯一的"默认可写"来源）。
- 目标表 `apply=false` 或未给 `target` → 只核对展示，不写。
- `readonly: true` 的项：默认不写；目标表显式点名并 `apply=true` → 视为专家操作，允许写入但结果标红。
- `needs-confirm` 的项：目标表给了值也不写，除非显式 `-AllowNeedsConfirm`。
- 风险等级不阻断写入，只影响 GUI 提示与档位默认勾选；`high` 项在交互模式多一次确认。
- 强制拦截仅六类：未知字段、不允许值/越界、`readonly` 未点名、`needs-confirm` 未确认、依赖不满足、同批冲突。

### 10.2 档位（P0~P6）

档位是"建议目标值集合"，用于**生成/填充目标表**与 GUI 一键填充；运行时不直接读档位，仍只认目标表。定义见《中科可控-BIOS属性全量说明》第 6 节。

- `P0` 基线合规：26 项映射的默认模板。
- `P1` 高性能、`P2` 虚拟化、`P3` 节能、`P4` RAS、`P5` 安全加固、`P6` 排障。

> CLI 提供 `-EmitTarget <P0..P6> <输出路径>`（可选）生成对应档位的目标表模板，用户可再改；不新增隐式行为。

---

## 11. GUI 设计（第二阶段）

### 11.1 现状

- `H3CConfigGui` 通过 `H3C-Config.ps1 -Action Preview` 拿 `rows[]` 建行（BIOS/网络/协议/账号四组），无品牌维度，无分组/风险展示，`Accounts` 组恒显示。

### 11.2 改造

| 区域 | 设计 |
|---|---|
| 连接后 | 显示品牌 + 机型 + SN + BIOS 版本（品牌已由 `Resolve-RfActiveBrand` 自动识别） |
| 排序 | **精选项（curated）> 可写项 > 只读项**，同段内按 `groups.order` + `priority`；"未配置"项排在同段末尾 |
| 分组 | 按 `groups[]` 折叠展示（性能/内存/RAS/PCIe/启动/IO/安全/调试） |
| 行 | 列：名称、当前值、目标值（枚举下拉 / 整数输入）、**修改状态**（未配置/已满足/将修改/待生效/不支持/只读/不允许值）、风险徽标、说明 |
| 目标表 | 顶部"载入目标表"（CSV/JSON）+ "另存为目标表"，换核对项不需要重新打包 |
| 筛选 | 搜索（字段/中文名）、按状态、按风险、按档位 |
| 档位 | 顶部下拉 `P0~P6` + "应用档位"按钮，一键填充目标值（可再改） |
| 冲突 | 选择 `ApplicationProfileConfiguration != Manual` 时，置灰并提示被覆盖项；同字段互斥组只允许选一个 |
| 只读项 | `readonly=true` 项显示当前值，输入框禁用；专家模式可解锁 |
| 账号 | `accountsWrite=false` 时隐藏账号组并提示"该品牌不支持 API 建号" |
| 预演/提交 | 复用现有 Preview → 差异列表 → Apply；提交前强制快照；结果页显示 Pending 与生效值两列 |

### 11.3 不做的

- 不做 BIOS 菜单树的像素级还原。
- 不做"目录之外的属性"的任意键值编辑器（目录已全量 143 项，足够覆盖）。

---

## 12. 真机验证方案（已有机器可连）

> 目标：把"注册表推断"升级为"实测契约"，并确认 Hidden/重名/依赖的真实行为。每步都可回退（先快照，后改回）。

**2026-12-12 真机只读探测记录（10.0.0.10，仅 GET）**：

| 检查项 | 实测结果 |
|---|---|
| 机型 | `Manufacturer=GreatWall`、`Model=RH5260V6`、`SN=CL5492035261900004`、`BiosVersion=SLH2041028`（与导出文件同源） |
| 注册表 | `/RegistryStore/AttributeRegistries/en/BiosAttributeRegistrySLH2041028.json` 可读；**206 条 / 143 唯一名，与导出文件逐项一致** |
| 当前值 | `GET /Systems/1/Bios` 返回 **136 项**，与导出快照共同的 136 项**值全部一致**（0 差异） |
| 缺失 7 项 | `B04D00*`、`B01D00*`（板载网卡/HBA 槽位项）运行时不存在 → **槽位属性依赖硬件在位，目录/目标表必须容忍“运行时缺项”** |
| Settings | `GET /Bios/Settings` 200，`Attributes=null`；ETag `W/"1797049923"`；`@Redfish.Settings.SettingsObject` 存在 → 具备 Pending 写入语义 |
| ETag | `Bios` ETag `W/"1797045277"`，`Settings` 独立 ETag → 写入需按 Settings ETag 带 `If-Match` |
| 电源状态 | `PowerState=Off` → 本轮无法验证写入生效，只能验证 Pending |
| 管理口 | `Managers/1/EthernetInterfaces` 为 `e8611ab00ee6`（启用）/`e8611ab00ee7`（禁用），**ID 是 MAC 派生，不是 `eth1`** |
| 重启动作 | 支持 `On/ForceOff/ForceOn/ForceRestart/GracefulRestart/GracefulShutdown/PowerCycle/ForcePowerCycle/Nmi/HyperForceOn/HyperForceOff` |
| 认证 | Basic `root` 可用；`OPTIONS` 返回 405（不代表不支持 PATCH，需以实际 PATCH 为准） |
| **V2 写入实测** | `PATCH Settings {QuietBoot:Disabled}` 200 → Pending 生效 → 上电 POST 约 2.5 分钟后 `Bios.QuietBoot=Disabled` → PATCH 回 `Enabled` → `ForceRestart` → `Bios.QuietBoot=Enabled`、Pending 清空。**写入/生效/恢复闭环已验证** |
| **If-Match 坑（实测）** | 必须传弱 ETag 且保留双引号：`If-Match: W/"1797052706"`。PowerShell 直接拼 `-H` 会吃掉引号导致 **412**；用 `--header @文件` 才能正确发送 |
| **ETag 变化规律** | 每次 PATCH 后 Settings ETag 递增变化（`W/"1797049923"` → `W/"1797052706"`），恢复前必须重新 GET 取最新 ETag |

| 步骤 | 内容 | 通过标准 |
|---|---|---|
| V1 只读基线 | **已完成**（见上表） | 注册表一致、Settings 存在、ETag 规则明确 |
| V2 低风险写入 | **已完成**：`QuietBoot` 改 `Disabled` → 上电生效 → 改回 `Enabled` → 重启复核 | **PASS**（Pending 与生效值都变化，恢复成功） |
| V3 Hidden 可写性 | `BootTypeOrder1/2`、`PCIeMaxPayloadSize`、`AddressHashBank` 各改一次 | 记录"接受/拒绝/接受但不生效"三类结果 |
| V4 重名属性 | `Bitspersecond` 改 9600 → 回读 | 判断是否一次作用全部 COM（当前值拍平为 1 个） |
| V5 依赖链 | `cTDPControl=Manual` + `cTDP=<机型安全值>`；随后改回 Auto | 依赖不满足时是否被拒；`cTDP` 生效后频率/温度可观测 |
| V6 档位覆盖 | `ApplicationProfileConfiguration=High Performance Mode` 与单项同批写入 | 确认覆盖行为，验证冲突检测必要性 |
| V7 启动顺序 | 写 `BootTypeOrder0~4` → 重启 → 与 BIOS 界面启动顺序核对 | 判断双向同步与界面覆盖风险 |
| V8 快照恢复 | 用快照 `Restore` 回写全部改动 | 差异为 0，说明回滚闭环可用 |

风险控制：每步前记录 Current/Pending，失败即回写；V2 起需上电，V5/V7 需维护窗口并保留物理/带外控制台。

**回滚手段（按优先级）**：①把目标字段 PATCH 回原值（已实测有效）；②用 `outputs/xorcore-bios-verify-20261212/01-bios-before.json` 全量回写；③`POST /Systems/1/Bios/Actions/Bios.ResetBios` 恢复出厂（最后手段，会丢失全部自定义项）。

---

## 13. 分期与验收

| 阶段 | 内容 | 验收 |
|---|---|---|
| **A 默认目标表 + 映射** | 按 §6 生成 `xorcore.targets.default.json`，重写 `xorcore.map.json`；跑 `CheckAll` 核对 | 中科可控 `CheckAll` 可完整输出；不支持项单列有原因；换一份目标表能直接改变核对项 |
| **B CLI 扩展** | 新增 `xorcore.catalog.json`（143 项全量）；`Get-ActiveManifest` 目录+目标表合并；品牌识别修正（GreatWall/两阶段匹配/AttributeRegistry 仲裁）；注册表跟随 `Location`；`H3C-Config.ps1` 品牌化 + Integer 类型 + 账号门控 + 新参数；`CheckAll`/`Apply-All` 透传 `-TargetPath` | `-ListCatalog` 可离线列出 143 项；Preview/Apply 对中科可控可用；品牌识别返回 `XorcoreBMC`；H3C 回归零差异 |
| **C 真机联调** | 按 §12 V1~V8 执行，产出实测契约表 | V2/V3/V4/V7 结论落到文档；必要时调整目录状态 |
| **D GUI** | 按 §11 改造配置页 | 优先级排序/状态列/目标表载入/风险/档位/冲突/账号门控可见可用；H3C 页面行为不变 |
| **E 收尾** | 更新 README/使用手册/参数说明/能力矩阵；打包递增版本号（主包+GUI 包） | 文档与包一致；`tests/run-all.ps1` 通过 |

> 测试策略遵循项目约定：A/B 阶段按影响面跑定向用例；打包前跑全量回归；不提前跑全量。

---

## 14. 风险与待确认

### 14.1 设计层风险

| 风险 | 影响 | 缓解 |
|---|---|---|
| `H3C-Config.ps1` 品牌化改动面较大 | 可能影响 H3C GUI | H3C 分支保持原逻辑；新增字段全部可缺省；先加回归测试再改 |
| Integer 类型此前按字符串下发 | 数值项写入 400 | 按行 `type` 转换；加定向用例 |
| 用户目标表写错字段名 | 静默不生效或误写 | 未知字段显式报"未知字段"；加载时先做全表校验并输出问题清单 |
| 目标表与目录版本漂移（注册表升级） | 允许值失效 | 每次 Preview 先比对真机注册表，允许值以真机为准；表内值不在允许值时报 `invalid` |
| 同批档位覆盖单项 | 写入结果与预期不符 | 编译期 + Apply 前双重冲突检测 |
| 重名属性（COM0~9） | 判定"是否生效"困难 | 默认只核对；V4 实测后再决定是否开放写入 |
| 槽位属性运行时缺项（实测少 7 项） | 目标表命中即报错，阻断整批 | 目录保留行、状态 `unavailable`，跳过而不中止 |
| 品牌误判为 Huawei（`RH\d` 命中） | 用错映射/能力，能力门控失效 | manufacturer 优先两阶段匹配 + 增加 GreatWall 规则 + AttributeRegistry 仲裁 |
| 注册表只拿到 MessageRegistryFile | 允许值校验退化为目录声明 | 已有 `Resolve-RegistryDoc` 跟随 Location，补回归用例固化 |

### 14.2 需用户/真机确认

1. 目标表的日常维护方式：Excel 另存 CSV，还是直接编辑 JSON？（影响模板默认格式与校验提示）
2. 启动顺序是否必须 API 化（`BootTypeOrder*` 全 Hidden，界面可能另有排序入口）。
3. 是否需要 `-EmitTarget P1~P6` 生成档位模板（还是只保留"默认模板 + 用户手改"）。
4. 上电与重启窗口：V2 起需把机器上电并允许重启；V5/V7 需维护窗口。
5. 槽位项（`B04D00*`/`B01D00*`）对应的网卡/HBA 是否为本机标配（当前运行时不存在这 7 项）。

---

## 15. 附录

- 143 项逐项说明：`docs/redfish-manual/vendors/xorcore/中科可控-BIOS属性全量说明.md`
- 现有能力核实（H3C）：`docs/redfish-manual/API能力核实.md`
- 多品牌能力矩阵：`docs/redfish-manual/vendors/多品牌能力矩阵.md`
- 现有映射文件：`scripts/bios-profiles/xorcore.map.json`（本设计将重写为默认目标表）
- 品牌 profile：`scripts/brands/xorcore.brand.json`（`accountsWrite=false`、`biosWrite=settings`）
- 导出源文件：`input/BIOSConfig/biosRegistry.json`、`input/BIOSConfig/biosCurSettings.json`

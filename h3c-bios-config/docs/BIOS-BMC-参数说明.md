# H3C UniServer R4930 G5 BIOS/BMC 参数说明

日期：2026-12-05
状态：与设计文档 `docs/superpowers/specs/2026-12-05-h3c-bios-config-design.md` 2.x 核实结论一致

## 1. 文档说明

### 1.1 适用服务器

- **H3C UniServer R4930 G5**（AMD EPYC / Hygon 平台），HDM/BMC 管理口支持 Redfish 接口（`https://<hdm-ip>/redfish/v1`）。
- 本文所有"当前值"均来自真实服务器快照 `input/06_4.txt`（Redfish `GET /redfish/v1/Systems/1/Bios`、EthernetInterfaces、NetworkProtocol、KvmService、Storage 输出），是字段名的唯一事实源。

### 1.2 文档用途

1. 逐字段解释每个 BIOS/BMC 参数：**含义 / 目标值及意义 / 允许值 / 当前值 / 是否需要改 / 改动影响 / 注意事项**，作为运维操作与决策依据；
2. 说明"等价值与陷阱"（需求目标与实际字段/取值不一致的地方），避免误改、漏改；
3. 给出 37 台服务器的单台操作流程建议与真机联调清单（命令可直接复制执行）。

### 1.3 配套工具目录结构

```
h3c-bios-config/
├── input/                       # 原始资料（只读，不动）
├── scripts/
│   ├── bios-targets.json        # 共享修改清单（单一事实源，字段/目标值/模式在此定义）
│   ├── H3C-Apply-All.ps1        # 一键全改（BIOS 修改项 + 账号管理 + 默认重启；不含 DHCP）
│   ├── H3C-Step.ps1             # 单步修改（菜单逐项人工修改，等价实现同一清单）
│   ├── H3C-CheckAll.ps1         # 只读核对（当前值/待生效值 vs 目标值，输出 CSV）
│   ├── H3C-SetBmcDhcp.ps1       # BMC eth1→DHCP 独立脚本（安全提示 + 保底建议）
│   └── H3C-Redfish-Lib.ps1      # 公共库（连接/请求/注册表发现/允许值判定/清单/账号）
├── outputs/                     # 一键/核对脚本的 CSV 结果（时间戳文件名，防覆盖）
└── docs/
    └── BIOS-BMC-参数说明.md      # 本文档
```

- 5 个脚本 + 共享清单 `bios-targets.json` 为全部可执行件；`outputs/` 为一键/核对脚本的 CSV 输出目录。
- **账号密码不在清单中**：37 台每台密码不同，运行期由 `-AdminPassword`/`-TaobaoPassword` 参数传入或交互式输入，不写死、不落清单；**账号密码会写入一键脚本的结果 CSV（"目标值"列明文，便于逐台核对），CSV 末尾含安全提醒，请妥善保管/加密存储**。

---

## 2. 字段说明总表（核心章节）

> 列说明：**是否需要改**取值为 改 / 已满足 / 等价 / 不适用 / 需确认；
> **允许值**以 H3C 官方文档核实值（注册表优先，内置参考表 `Get-ReferenceAllowed` 回退）为准，脚本 PATCH 前会做允许值校验。

### 2.1 BIOS 项（修改/确认项，按执行清单顺序）

| 字段名 | 含义 | 目标值及意义 | 允许值 | 当前值 | 是否需要改 | 改动影响 | 注意事项 |
|---|---|---|---|---|---|---|---|
| `IOMMU` | IO 内存管理单元，SR-IOV 与虚拟机直通依赖 IOMMU 地址翻译 | **Enabled**：开启 IO 虚拟化，满足虚拟机/容器对 IOMMU 的要求 | Auto（缺省）/ Enabled / Disabled | Disabled | **改**（mode=change） | 开启后系统 IOMMU 生效，DMA 重映射；一般不影响既有业务，个别老驱动需留意 | 目标值合法（H3C 文档核实）；改后需重启生效 |
| `Memoryinterleaving` | 内存交叉存取（Interleaving）粒度，影响跨插槽内存带宽均衡 | **Socket（插槽）**：跨 CPU 插槽交叉，提升多插槽内存带宽利用率（**Die 模式**另见 3.6） | 自动 Auto（缺省）/ 插槽 Socket / 裸片 Die / 通道 Channel / 没有 None | Auto | **改**（mode=change） | 内存访问在插槽间交叉，对 NUMA 感知应用带宽有正收益；对全插槽装满内存的机器收益最大 | "插槽"对应枚举值 Socket（**实测生效**）；改后需重启生效。**Die 模式（MongoDB 机器）需三字段配合 + 16/32 条内存，见陷阱 3.6** |
| `TerminalType` | 串口重定向终端类型（SOL/Console Redirection 显示协议） | **VT100**：需求要求的标准终端类型，兼容多数终端软件 | AUTO / VT100 / ANSI / VT-UTF8（H3C/AMI 标准枚举） | AUTO | **改**（mode=change） | 重定向终端按 VT100 协议解释控制字符；与终端软件（如 PuTTY）兼容性更稳定 | AUTO 为自适应，需求明确要 VT100；改后需重启生效 |
| `DeterminismSlider` | CPU 确定性/性能档位（AMD 平台"确定性滑块"），决定 CPU 是否在高位频率稳定运行 | **Performance**：需求"P0 performance"的落地体现（H3C 官方调优文档明确：P0 + Determinism Slider=Performance + cTDP 上调 = 高性能场景三件套） | Auto（缺省）/ Power / Performance | Auto | **改**（mode=change） | 性能档下 CPU 频率维持高位、波动小、性能稳定；功耗略高 | **前置**：H3C 文档说明该选项需 `DeterminismControl=Manual` 才显示并生效；本机 Attributes 中无 `DeterminismControl` 属性，脚本检测到"前置字段不存在"即直接修改，改后由核对脚本验证 |
| `P-stateControl` | CPU P-state 控制开关（AMD CPB/P-state 电源管理） | **Enabled 确认**（需求原目标，实际已满足）；需求"P0 performance"由上方 `DeterminismSlider=Performance` 体现 | 以注册表为准 | Enabled | **已满足**（mode=confirm，只核对不改） | 无需改动 | 需求项 p_state 落在两个字段：P-stateControl（已满足）+ DeterminismSlider（需改），勿只看一个 |
| `XHCIController1enable(Die1)` | XHCI（USB 3.0 控制器）开关，Die1 上的控制器 | **Enabled**：开启对应 XHCI 控制器 = USB 3.0 生效（对应需求 usb_3_0） | Auto（缺省）/ Enabled / Disabled | Auto | **改**（mode=change） | 开启后对应控制器上的 USB 3.0 口全速运行 | 字段名含括号，脚本用字符串成员访问取值，正常读写 |
| `XHCI2enable(MCM1/Die0)` | XHCI 控制器，MCM1 封装 Die0 | **Enabled**：同上 | Auto（缺省）/ Enabled / Disabled | Auto | **改**（mode=change） | 同上 | 同左；三个 XHCI 项逐一修改，逐项独立 PATCH |
| `XHCI3enable(MCM1/Die1)` | XHCI 控制器，MCM1 封装 Die1 | **Enabled**：同上 | Auto（缺省）/ Enabled / Disabled | Auto | **改**（mode=change） | 同上 | 同左 |
| `RDSEEDandRDRANDControl` | RDSEED/RDRAND 安全随机数指令开关（AMD 加密指令集） | **Enabled**：开启硬件随机数指令（需求确认项） | 以注册表为准；参考表 Auto / Enabled / Disabled | Auto | **改（条件性）**（mode=change，允许值含 Enabled 则改；否则 fallback=Auto） | 开启后系统可用硬件随机数指令；Auto 即默认启用，功能不缺 | **允许值校验机制**：脚本改前查注册表；允许值不含 Enabled 时自动回退 Auto（等价"默认启用"），并在结果中注明 |
| `CorePerformanceBoost` | 核心性能加速（AMD CPB，类似 Intel 睿频） | **Enabled 确认**（需求原文），但**本机仅支持 Auto/Disabled** | Auto（缺省）/ Disabled | Auto | **改（等价 Auto）**（mode=change：目标 Auto；已是 Auto 则跳过，Disabled 机器会被改回 Auto） | 本机当前 Auto 无需改动；若某台是 Disabled 会改回 Auto（开启态） | **陷阱 1**：需求"Enabled"→ 本机无 Enabled 枚举；Auto=开启（缺省即开启核心性能加速），**等价 Auto**。脚本按 Auto≡Enabled 判定 |
| `BootOrder1` | BIOS 启动顺序第 1 项 | **Hard Disk**（需求 HDD>Network>USB 的第 1 位） | Hard Disk / Network / CD/DVD / Other Device / Disabled | Hard Disk | **已满足**（mode=confirm，保持现状） | 无需改动 | **陷阱 2**：需求第 3 位"USB"不可单独设项，H3C 文档明确"硬盘=硬盘和 USB 的启动项"，USB 归入 Hard Disk 类 |
| `BootOrder2` | BIOS 启动顺序第 2 项 | **Network** | 同左 | Network | **已满足** | 无需改动 | 同上 |
| `BootOrder3` | BIOS 启动顺序第 3 项 | 需求写"USB"，**不合法**；保持现状 | 同左（无 USB 枚举） | CD/DVD | **已满足**（提示：USB 归 Hard Disk，需求已由"Hard Disk 含 USB"满足） | 无需改动 | **陷阱 2**：BootOrder3 不能填 USB |
| `BootOrder4` | BIOS 启动顺序第 4 项 | 保持现状 | 同左 | Other Device | **已满足** | 无需改动 | 同上 |

### 2.1-bis BIOS 项（纯确认项，当前值均已满足目标，只核对不改）

| 字段名 | 含义 | 目标值及意义 | 允许值 | 当前值 | 是否需要改 | 改动影响 | 注意事项 |
|---|---|---|---|---|---|---|---|
| `AESMode` | AES 加密指令集开关 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 需求项 aes |
| `BootMode` | 启动模式（UEFI/Legacy） | **UEFI 确认** | 以注册表为准 | UEFI | **已满足** | 无 | 需求项 boot_mode |
| `GlobalC-stateControl` | 全局 C-state（CPU 节能睡眠态）控制 | **Disabled 确认**（关闭 C-state 节能） | 以注册表为准 | Disabled | **已满足** | 无 | 字段名连字符位置为 `GlobalC-stateControl`（旧脚本误写 `Global-c-stateControl` 已修复） |
| `ConsoleRedirection` | 串口重定向（SOL）总开关 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 需求项 console_redirection |
| `OCP3.0Pxe` | OCP 3.0 网卡槽位 PXE 启动开关 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 需求项 pxe_boot（与 NetworkBoot 共同确认） |
| `NetworkBoot` | 网络启动（PXE/HTTP Boot）开关 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 同上 |
| `SMTMode` | 同步多线程（多核超线程）开关 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 需求项 smt_mode |
| `SRIOVSupport` | SR-IOV 单根虚拟化支持 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 需求项 sr_io_v |
| `SVMControl` | 安全虚拟机（AMD SVM，虚拟机嵌套）开关 | **Enabled 确认** | 以注册表为准 | Enabled | **已满足** | 无 | 需求项 svm_mode |
| `SerialPortBaudrate` | 串口重定向波特率 | **115200 确认** | 以注册表为准 | 115200 | **已满足** | 无 | 需求项 terminal_bit_rate |
| `FlowControl` | 串口流控 | **None 确认** | 以注册表为准 | None | **已满足** | 无 | 需求项 terminal_flow_control |

### 2.2 BMC 项

| 字段/资源 | 含义 | 目标值及意义 | 允许值/取值说明 | 当前值 | 是否需要改 | 改动影响 | 注意事项 |
|---|---|---|---|---|---|---|---|
| `bmc_ip_source`（eth1 `IPv4Addresses[0].AddressOrigin`） | BMC 专用管理口 eth1 的 IP 来源方式 | **DHCP**（需求 DynamicBmcDhcp）：由 DHCP 服务器下发地址，统一纳管 | Static / DHCP | Static（Address=192.168.1.2，掩码 255.255.255.0） | **改**（**独立脚本** H3C-SetBmcDhcp.ps1 执行，不进一键） | 改 DHCP 后 BMC 立即重新取址，**当前会话断开**；若 DHCP 不可达可能长时间失联 | **陷阱 5**：先做 MAC 地址保留（eth1 MAC `7C:6A:D7:E3:6C:A4`）/ eth0 静态保底 / 控制台兜底，确认其他设置全部生效后再单独执行 |
| `bmc_mgmt_port`（eth1 `Oem.Public.ManagementNetworkPort[].Type`） | eth1 管理口类型 | **Dedicated 确认**：专用管理口（与业务网隔离） | Dedicated / Shared（共享口为 eth0，`NcsiEnabled=true`） | Dedicated | **已满足** | 无 | eth0 为共享口（当前 DHCP、0.0.0.0、10M），改 eth1 前可先给 eth0 配静态 IP 作保底（方案 B） |
| `default_account`（admin / taobao） | HDM 本地账号 | 每台设 admin + taobao 两个账号；**已存在则重置密码，不存在则创建**；密码每台不同、运行期输入 | 账号名固定 admin/taobao；角色 Administrator | admin 存在（现状）；taobao 无 | **改（账号管理）** | 改 admin 密码后 Session 连接不受影响，Basic Auth 失效（脚本优先 Session） | **执行顺序**：先关密码复杂度校验再建号/改密，否则简单密码被拒；复杂度校验若 API 关不掉，先在 HDM Web 手动关（设置/安全 → 密码策略）。需求清单里的 admin/admin、taobao/9ijn0okm 仅为现场初值示例，正式执行按"每台自定义密码、运行期输入"（用户已确认）。**2026-12-06：admin 新密码统一 `admin123456`（11 位 ≥ 策略最小 8 位，长度校验可过）；taobao 用 `9ijn0okm`（8 位）**。密码过短（< 策略最小长度）会被 HDM 400 拒绝，工具已改前校验并明确报错 |
| `password_complexity_check`（AccountService 密码策略） | HDM 密码复杂度校验开关 | **关闭**：允许简单密码（需求允许 taobao/9ijn0okm 这类简单密码） | 开 / 关 | 开 | **改（条件性）**：API 可关则关；不可关则 HDM Web 手动关并提示 | 关闭后弱密码可设置；安全性由现场管理策略负责 | 关闭优先级：① 6W104 标准路径 `PATCH /redfish/v1/AccountService` + `{"Oem":{"Public":{"PassWordRule":{"PasswordComplexityCheckEnabled":false}}}}`（GET 响应含该节点时才发，PATCH 后读回 false 才算成功）；② 旧探测（Oem 一层布尔字段 / 顶层字段 / 内嵌 PasswordPolicy）；③ 独立 `/AccountService/PasswordPolicy`。全失败则提示 HDM Web 手动关闭，并回显 API 返回的失败原因 |
| `factory_default_configuration_accounts` | 出厂默认账号（BMC、IPMI LAN、SOL 三类默认账号）策略 | 需求"Enabled 确认"为**待定项**（2026-12-06 核实：无单一 Redfish 字段，由"账号启用 + IPMI LAN 开 + SOL 开"共同体现，工具已分别覆盖/核对） | 以 HDM 为准 | 快照无此资源 | **需确认**（已由账号/IPMI/SOL 三项覆盖；策略开关在 HDM Web 安全/账号设置确认） | 不自动改 | HDM Web 入口：安全/账号设置 → 出厂默认账号策略 |
| `ikvm`（KvmService + NetworkProtocol KVMIP） | 远程 KVM 控制台服务与许可 | 需求"enable, activate a license if any"（2026-12-06 核实：HDM Web → 远程服务 → 服务设置开启 KVM；license 按需激活） | ProtocolEnabled 开/关 | KVMIP ProtocolEnabled=true（Port 7578）；KvmService：PersistentUSBConnectionEnabled=true、Number 会话 0/4、SessionTimeoutMinutes=30 | **需确认**（现状已开启；license 激活需 HDM Web/许可文件，脚本不做） | 无自动改动 | 服务已启用；"activate a license"超出脚本范围，现场按 HDM Web 提示操作 |
| `ipmi_lan_access`（NetworkProtocol IPMI） | IPMI LAN 通道访问开关 | 需求"Enabled 确认"（2026-12-06 核实：HDM Web → 访问设置 → IPMI/DCMI 勾选启用，LAN 发标准 IPMI/DCMI 命令，端口 623 固定） | ProtocolEnabled 开/关 | IPMI ProtocolEnabled=true（Port 623） | **已满足**（现状已开启，只读核对） | 无自动改动 | 与 IPMI 直连管理相关，脚本不修改；如需关闭/开启走 HDM Web 访问设置 → IPMI/DCMI |

### 2.3 I/O policy 项（全部 HBA 不适用）

服务器存储控制器为 **HBA-LSI-9500-LP-8i 直通卡**（`input/06_4.txt` StorageControllers[0].Model=HBA-LSI-9500-LP-8i，Volumes 集合为空，磁盘 FirmwareStatus=JBOD）。直通卡不做 RAID，所有 RAID/缓存/重建策略字段**不适用**，仅核对提示，一律不改：

| 字段 | 需求目标 | 当前值 | 是否需要改 | 说明 |
|---|---|---|---|---|
| `auto_rebuild` | 待定 | —（HBA 无 RAID 卷） | **不适用** | 直通卡无 RAID 卷可重建；卷集合为空 |
| `boot_drive`（PD:0, boot tag） | 待定 | — | **不适用** | HBA 直通模式无逻辑盘/启动标签概念 |
| `disk_cache_policy` | enable 待定 | — | **不适用** | 直通卡无缓存策略（无 CacheCade/控制器缓存，Oem 中 Cache 相关字段为 null） |
| `raid_level` | No 待定 | — | **不适用** | HBA 不支持 RAID 级别；核对脚本对"raid_level 无卷"判通过 |
| `read_policy` | 待定 | — | **不适用** | 读策略属 RAID 控制器概念 |
| `write_policy` | 待定 | — | **不适用** | 写策略（WriteBack/WriteThrough）属 RAID 控制器概念 |

> 若现场某些机器实际装有 RAID 卡（非 HBA），上述字段才需另行评估；本文按快照 HBA 型号为准。

---

### 2.4 多品牌 BIOS 映射状态（v1.7.0 新增）

`scripts\bios-profiles\requirements.json` 定义 26 个跨品牌语义项；各品牌用 `<brand>.map.json` 声明映射状态（`mapped` / `needs-confirm` / `unsupported` / `not-applicable`）。当前计数如下（`not-applicable` 多为 H3C 专属的内存交错细分项，非 H3C 不适用）：

| 品牌 | mapped | needs-confirm | unsupported | not-applicable | 实际执行来源 |
|---|---:|---:|---:|---:|---|
| H3C | 12 | 0 | 2 | 12 | **仍用 `bios-targets.json` 原清单**；`h3c.map.json` 只用于语义一致性核对 |
| HPE | 10 | 7 | 3 | 6 | `requirements.json` + `hpe.map.json` |
| Lenovo | 1 | 17 | 2 | 6 | `requirements.json` + `lenovo.map.json`（写 `Bios/Pending`） |
| Dell | 0 | 18 | 2 | 6 | `requirements.json` + `dell.map.json`（全部待确认，首版不写） |
| Huawei | 0 | 18 | 2 | 6 | `requirements.json` + `huawei.map.json`（全部待确认，首版不写） |
| Inspur | 0 | 18 | 2 | 6 | `requirements.json` + `inspur.map.json`（全部待确认，首版不写） |
| XorcoreBMC | 0 | 18 | 2 | 6 | v1.14.0 起 BIOS 以**品牌属性目录 + 目标表**为准（见 2.5）；`xorcore.map.json` 仅在未提供目标表时回退 |
| Unknown | — | — | — | — | 无 `unknown.map.json`；`CheckAll`/`Apply` 报 `品牌 BIOS 映射（Unknown）不存在：<path>`，需 `-MapPath` 或先补全待确认映射 |

> `unsupported` 当前为 RAID 相关项（`raid_mode` / `raid_cache`）；HPE 另有 `svm`。

> `requirements.json` 的 `mode=make-sure` 语义为“确保目标值”（需要时写入），不是“只核对”；它仍受允许值校验与“已满足则跳过”约束。

**安全规则（硬约束）：**

1. `mapped` → 按语义项的 `mode` 生成行；`change` 与 `make-sure` 均表示“确保目标值”，编译为可写入行（计划逻辑在当前值已满足时自动跳过，不会无谓 PATCH）。
2. `needs-confirm` → 生成 `mode=confirm` 行并带 `status=needs-confirm` 标记，Note 标“品牌映射待确认”；`Apply` 默认**跳过**（`-IncludeConfirm` 不能放行），仅 `-AllowNeedsConfirm` 可显式放行（v1.14.0 起，单开关，对所有品牌一致）；`CheckAll` 强制判 **需确认**，并在末尾“未支持 / 待确认（品牌映射缺失）”分节单列。
3. `unsupported` / `not-applicable` → 不进入写入行；`CheckAll` 单列“未支持”，`Apply` 不写。
4. 映射未确认时先补齐映射（或改用目录 + 目标表）；确需按现有 `needs-confirm` 行写入时，必须显式传 `-AllowNeedsConfirm`，并在结果 CSV 中留痕“已按 -AllowNeedsConfirm 放行写入”。
5. H3C 传 `-MapPath`、非 H3C 显式传非默认 `-ManifestPath` 只提示“已忽略”，不改变行为；H3C 行为与 1.6.0 一致。

### 2.5 中科可控 BIOS 属性目录与目标表（v1.14.0 新增）

中科可控（`XorcoreBMC`）没有公开的 BIOS 属性手册，改为“品牌属性目录 + 用户目标表”两层数据驱动，现场只需维护目标表：

| 文件 | 作用 | 规模 |
|---|---|---|
| `scripts\bios-profiles\xorcore.catalog.json` | 品牌属性目录：注册表导出的全部 BIOS 属性元数据 | 143 项 / 8 组 |
| `scripts\bios-profiles\xorcore.targets.default.json` | 默认目标表（JSON 形态） | 21 行 |
| `scripts\bios-profiles\xorcore.targets.default.csv` | 默认目标表（CSV 形态，便于 Excel 维护） | 21 行 |

**目录分组（8 组）：**

| 分组键 | 含义 | 项数 |
|---|---|---:|
| `perf` | 性能与电源（SMT、CPU C-state、Core Performance Boost 等） | 23 |
| `mem` | 内存与 NUMA（NUMA、内存交织等） | 14 |
| `ras` | RAS 与错误管理 | 17 |
| `pcie` | PCIe 与虚拟化（IOMMU、Above4G 等） | 28 |
| `boot` | 启动与 PXE | 17 |
| `io` | 串口 / 存储 / USB | 22 |
| `sec` | 安全（密码策略、TPCM、TSME 等） | 11 |
| `dbg` | 调试与厂商专用 | 11 |

**目录文件条目字段（`xorcore.catalog.json` 的 `items[]`，实测并集）：**

| 字段 | 含义 | 说明 |
|---|---|---|
| `key` | 语义键 | 稳定的英文小写键，供 `-Items` 过滤 |
| `label` | 界面名 | 固件页面上的显示名 |
| `field` | Redfish BIOS 属性名 | 目标表按它匹配（大小写不敏感） |
| `group` | 分组键 | 上表 8 组之一，供 `-Groups` 过滤 |
| `menu` | BIOS 菜单路径 | 现场定位用 |
| `type` | 数据类型 | `Enumeration` / `Integer` / `String` |
| `values` | 枚举允许值 | `Enumeration` 类型的合法取值 |
| `lowerBound` / `upperBound` | 数值上下限 | `Integer` 类型的范围（条目里是两个平铺字段） |
| `readonly` | 是否只读 | `true` 时核对/写入均跳过 |
| `risk` | 风险级别 | `low` / `medium` / `high`，供 `-RiskMax` 过滤 |
| `curated` | 是否精选项 | 现场常用、已人工确认的字段 |
| `priority` | 排序权重 | 同段内由小到大 |
| `note` | 备注 | 取值陷阱、依赖关系说明（仅部分条目有） |

**输出行字段名（与目录文件不同）：**

| 输出字段 | 来源 | 说明 |
|---|---|---|
| `dataType` | 目录 `type` | 清单行 `type` 已用于区分行种类（`bios` / `network` / `protocol` / `account`），故数据类型在输出行叫 `dataType` |
| `bounds` | 目录 `lowerBound` + `upperBound` | 合成对象 `{ lowerBound, upperBound }`，二者皆空时为 `$null` |
| `status` | 目录条目（通常没有） | 缺省 `mapped`；只有目标表字段不在目录内时派生 `unknown-field`（视为未知字段并跳过） |

> **`dataType` / `bounds` 只存在于输出行**：读 `xorcore.catalog.json` 本身用 `type` / `lowerBound` / `upperBound`；读预览、核对、`-ListCatalog -Json` 的 `rows` 用 `dataType` / `bounds`。

**目标表列与规则：**

| 列 | 必填 | 说明 |
|---|---|---|
| `field` | 是 | Redfish BIOS 属性名；与目录大小写不敏感匹配 |
| `target` | 否 | 目标值；为空即“未配置”（不核对、不写入） |
| `apply` | 否 | `true/True/1/yes/y` 或 `false/False/0/no/n`，缺省 `true` |
| `group` | 否 | 展示分组，缺省沿用目录分组 |
| `note` | 否 | 现场备注 |

- 目标表可用 CSV 或 JSON（`{ brand, version, items[] }`）两种形态，通过 `-TargetPath` 指定。不传时按两种情形解析：用品牌默认目录（不传 `-CatalogPath`）时取同目录的 `xorcore.targets.default.json`（21 行）；显式传 `-CatalogPath` 时只在该目录文件同目录找 `<去掉 .catalog.json>.targets.default.json`，找不到则全部按“未配置”处理（不回退品牌默认目标表）。显式 `-TargetPath` 始终优先。
- CSV 支持 UTF-8 BOM、中文、引号内逗号与空行；缺 `field` 的非空行直接报错。
- 未知字段报 `未知字段：<field>` 并跳过；同字段目标冲突整批拒绝。

**行状态与写入判定：**

| 状态 | 触发条件 | Apply |
|---|---|---|
| 未配置 | `target` 为空或字段不在目标表 | 不写 |
| 已满足 | 当前值 = 目标值 | 跳过 |
| 将修改 | 当前值 ≠ 目标值 | 写入并回读 |
| 待生效 | 已提交到 `Bios/Settings`，待重启 | 不重复写 |
| 只读 | 目录 `readonly=true` | 不写 |
| 不支持 | 机型/固件无该属性 | 不写 |
| 不允许值 | 目标值不在枚举/范围内 | 不写，先改目标表 |
| 运行时不可用 | 目标表有、本次注册表没有 | 跳过该项，不影响其他行 |
| 待确认 | `status=needs-confirm`（当前 xorcore 目录未使用，缺省 `mapped`） | 默认不写；`-AllowNeedsConfirm` 放行 |

**写入链路（中科可控）：**

- `PATCH /redfish/v1/Systems/1/Bios/Settings`，必须带 `If-Match` 弱 ETag 且**保留双引号**（如 `W/"1797052706"`）。
- **每次写前重新读取 ETag**；412 时重读并重试一次；仍失败只该行失败。
- `dataType=Integer` 按 `[long]` 下发，避免固件类型校验失败。
- 待生效语义：写入后 `Bios` 侧需重启才变化，核对显示“待生效”。

**能力矩阵（XorcoreBMC）：** `accountsWrite=true`（`accountsCreate=post`、`passwordPolicyWrite=standard`）——Apply 按标准 Redfish `POST /AccountService/Accounts` 建号、`PATCH /AccountService/Accounts/<id>` 改密；密码复杂度无法关闭时输出 Web 手动步骤但不阻断建号。连接期会读取 `AccountService` 根、账号集合与成员；BIOS 可写。H3C 仍走 `scripts\bios-targets.json`，传 `-TargetPath` 会被忽略并告警（Config 文案 `-TargetPath 仅对目录模式（非 H3C 品牌）生效，已忽略`；CheckAll/Apply-All 走共享层文案 `该参数仅对 非 H3C 品牌 生效，已忽略：-TargetPath <路径>`），输出零差异。`-CatalogPath` 只有 `H3C-Config.ps1` 支持，`CheckAll` / `Apply-All` 无此参数（传了直接参数错误）。

> 命令行用法（`-ListCatalog`、`-TargetPath`、`-Items/-Groups/-RiskMax`、`-AllowNeedsConfirm`）见《使用手册-命令版》第十二节；品牌证据见 `docs\redfish-manual\vendors\xorcore\中科可控-BIOS属性全量说明.md`。

## 3. 等价值与陷阱（决策依据）

以下 6 点是需求原文与真实字段/取值不一致的地方，**先看这里再动手**：

### 3.1 CorePerformanceBoost：需求 Enabled ≡ 本机 Auto（已改为 change 项，保证 37 台一律开启）
需求 `core_performance_boost:Enabled 确认`，但本机（H3C AMD/Hygon BIOS）`CorePerformanceBoost` 仅支持 **Auto（缺省）/ Disabled** 两个枚举，**无 Enabled**。Auto=开启（缺省即开启核心性能加速），**等价于需求想要的 Enabled**。
- 脚本处理：目标值按等价 **Auto** 写入清单（mode=change）——已是 Auto 的机器跳过不改；**若某台是 Disabled 会被改回 Auto**（保证 37 台都处于开启态）。`Enabled` 永远不得写入（值不合法，PATCH 必 400）。
- 运行期验证（Linux）：`grep -m1 cpb /proc/cpuinfo` 有 `cpb` 标志即支持加速；`turbostat`/`cpupower frequency-info` 观察频率能超过 CPU 标称基频即为加速生效。

### 3.2 BootOrder：USB 归入 Hard Disk 类
需求 `boot_order:HDD > Network > USB 确认`，但 H3C 文档明确 **"硬盘 = 硬盘和 USB 的启动项"**，启动顺序枚举为 Hard Disk / Network / CD/DVD / Other Device / Disabled，**USB 不可单独设项**。
- 需求"HDD>Network>USB"由"**Hard Disk（含 USB）> Network**"满足；BootOrder3 填 USB 会 400。
- 当前 BootOrder1..4 = Hard Disk>Network>CD/DVD>Other Device，保持现状即可，仅核对。

### 3.3 DeterminismSlider 前置条件（DeterminismControl=Manual）
H3C 文档：`DeterminismSlider` 在 `DeterminismControl=Manual` 时才显示并生效。
- 本机 Attributes **无 `DeterminismControl` 属性** → 前置字段不存在，脚本检测后**直接修改 DeterminismSlider=Performance**，改后由核对脚本验证实际生效。
- 若现场某台注册表/属性中存在 `DeterminismControl`，脚本会先置 Manual 再改 Slider（prereq 逻辑仅在前置字段真实存在时生效）。

### 3.4 BMC eth1 改 DHCP 会断连（必须独立执行）
改 DHCP 会立刻让 BMC 重新取址、**当前会话断开**；DHCP 配置失败则长时间失联。因此：
- DHCP **不进一键脚本**，由独立脚本 `H3C-SetBmcDhcp.ps1` 执行，且必须**在其他设置确认生效后**再做；
- 执行前三选一保底：**方案 A（推荐）** 在 DHCP 服务器按 eth1 MAC `7C:6A:D7:E3:6C:A4` 做地址保留（保留后每次下发同一固定 IP，永远可访问）；**方案 B** 先给 eth0（共享口）配静态 IP 再改；**方案 C** 保持 HDM 远程/物理控制台连接。
- 脚本 PATCH `eth1 IPv4Addresses[0].{AddressOrigin=DHCP, Address/Gateway/SubnetMask=0.0.0.0}`，随后打印恢复指引（到 DHCP 服务器查新地址）。

### 3.5 允许值校验机制（改前必查，判不了就标"需确认"）
- 脚本 PATCH 前一律做允许值校验：**注册表优先**（`Get-BiosRegistry` 动态发现 `/redfish/v1/Registries/{id}` 等候选 URI，失败不中止），**回退内置参考表**（`Get-ReferenceAllowed`，值来源于 H3C 文档核实）。
- 目标值不在允许值内 → 用 `fallback`（如 RDSEED→Auto）；无 fallback → 跳过该项并提示等价值。
- **判定不了（注册表与参考表都没有）→ 标记"需确认"，不盲目 PATCH**（核对脚本输出 `需确认` 判定）。

### 3.6 Die 内存交织（MongoDB 机器）：必须三字段配合 + 16/32 条内存
需求 `memory_interleaving` 除 Socket（其他机器，实测生效）外，MongoDB 机器要求 **Die（裸片）模式**。但**只改 `Memoryinterleaving=Die` 一项不会生效**（2026-12-06 现场实测）——H3C NPD 部署文档（S11）明确 Die 模式需要：

| 步骤 | BIOS 菜单 | Redfish 字段 | 值 |
|---|---|---|---|
| 1 | 内存交错 → 裸片(DIE) | `Memoryinterleaving` | **Die** |
| 2 | 禁用信道交错哈希 | `Channelinterleavinghash` | **Disabled**（当前 Auto） |
| 3 | 内存交错大小 → 2 KB | `Memoryinterleavingsize` | **2 KB**（当前 Auto；真机注册表允许值为带空格写法 2 KB） |

**硬性前提**（S11 3.1.1 原文）：海光 CPU 的"基于 DIE 的内存交织"（每 CPU 1 NUMA 模式）**必须配备 16 或 32 条内存**，条数不满足则 Die 模式无法生效；Socket 模式无此限制。
- **工具支持**：一键/单步/核对脚本均带 `-MemoryInterleave Die|Socket` 参数（缺省交互选择：1=Die（MongoDB） 2=Socket（其他））。选 Die 时自动提交上述三字段；选 Socket 时仅提交 `Memoryinterleaving=Socket`。
- **核对**：改后重启用 `H3C-CheckAll.ps1 -MemoryInterleave Die` 核对，若 `Memoryinterleaving` 仍为 Auto 则说明内存条数不满足（不是 16/32），需加内存或改用 Socket。

---

## 4. 37 台操作流程建议（每台）

> 单台逐次执行（用户已确认不做多台批量）。账号密码每台不同，运行期输入。每台结果 CSV 自动落 `outputs/`（时间戳防覆盖），**CSV 每行含"服务器SN"列**（来自 Redfish `Systems/1.SerialNumber`，读取失败标"未知"），37 台全部完成后按 SN 筛选/合并 CSV 即为全量审计留档。

每台按以下顺序（命令见第 5 节，可直接复制）：

> **内存交错模式先选择再执行**：脚本缺省交互提示 `1=Die（MongoDB） 2=Socket（其他，默认）`；也可直接用 `-MemoryInterleave Die|Socket` 参数指定（MongoDB 机器用 Die，其余用 Socket）。

1. **演练**：`H3C-Apply-All.ps1 -NoReboot -Confirm` —— 列出变更清单（字段 当前→目标）并确认；**不重启、零 PATCH 直至你输 Y**。第一次跑建议直接输 N 先看清单。
2. **核对现状**：`H3C-CheckAll.ps1` —— 只读，确认演练前后"需改项"与"确认项"判定符合预期（特别是 rdrand 是否走 fallback、DeterminismSlider 是否可改）。
3. **正式一键**：`H3C-Apply-All.ps1`（默认末尾自动重启；建议加 `-Confirm` 再确认一次）—— 逐项 PATCH BIOS + 账号管理（先关复杂度校验再建号/改密）→ 写 CSV → ForceRestart。
4. **重启后核对**：等机器起来后重跑 `H3C-CheckAll.ps1` —— 确认"已提交待重启"项全部转为"通过"（待生效值已生效）。
5. **确认生效后**：单独执行 `H3C-SetBmcDhcp.ps1`（先做 eth1 MAC 地址保留）—— 改 DHCP，断连后到 DHCP 服务器查新地址重新连接。
6. 本台完成 → 进入下一台；两台之间的关键参数（账号密码、静态 IP）每台单独输入。

**37 台注意点**：
- 每台 BMC 静态 IP 不同，`-Base` 填对应地址；密码交互输入，勿写进命令历史；**账号密码会写入该台结果 CSV（目标值列明文），用于核对与留档，请妥善保管**。
- 若某台允许值判定异常（如 rdrand 注册表无 Enabled、DeterminismControl 存在），按脚本输出提示人工判断，**不要强行 PATCH**。
- 一键脚本默认重启：确认业务窗口后再执行正式一键；`-NoReboot` 可先只改不重启，核对待生效值后再手动重启。

---

## 5. 真机联调清单（命令可直接复制执行）

> 以快照机器 eth1 静态地址 `192.168.1.2` 为例（每台换成该台实际 BMC 地址即可）；密码一律**交互输入**，命令内不含密码。请在 `h3c-bios-config` 目录下执行。

```powershell
# 0. 进入工具目录（如尚未进入）
cd C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\h3c-bios-config
```

**① 连接测试**（菜单选 1）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-Step.ps1 -Base http://192.168.1.2 -User admin
```

**② 查询允许值**（同一脚本，菜单选 4；观察注册表/参考表返回的枚举，确认 rdrand、DeterminismSlider、XHCI 是否可改）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-Step.ps1 -Base http://192.168.1.2 -User admin
```

**③ 演练**（列变更清单 + 确认，**不重启**；首次直接输 N 看清单）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-Apply-All.ps1 -Base http://192.168.1.2 -User admin -Confirm -NoReboot
```

**④ 核对（演练前后各一次）**：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-CheckAll.ps1 -Base http://192.168.1.2 -User admin
```

**⑤ 正式一键**（确认业务窗口；默认末尾重启，`-Confirm` 再确认一次；账号密码交互输入）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-Apply-All.ps1 -Base http://192.168.1.2 -User admin -Confirm
```

**⑥ 重启后核对**（待生效值 → 生效值，确认全部"通过"）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-CheckAll.ps1 -Base http://192.168.1.2 -User admin
```

**⑦ 确认全部生效后，单独执行 DHCP**（先做 eth1 MAC `7C:6A:D7:E3:6C:A4` 地址保留；脚本会打印三方案并等 Y 确认）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-SetBmcDhcp.ps1 -Base http://192.168.1.2 -User admin
```

**⑧ 断连恢复**：到 DHCP 服务器查询 eth1 保留地址，重新用新地址执行 `H3C-CheckAll.ps1` 做最终确认。

> 说明：所有脚本均支持参数缺省时交互补全（HDM 地址/用户名/密码、admin/taobao 密码均为运行时输入），因此以上命令无占位符、可直接复制；每台机器把 `192.168.1.2` 换成该台 BMC 实际静态地址即可（该地址为快照机器 eth1 的当前值）。

---

## 6. 数据来源与参考链接（逐项可追溯）

> 每一行的"允许值/当前值/结论"都可以追溯到下面四种证据之一：**①服务器快照** `input/06_4.txt`（字段名的唯一事实源，本文所有"当前值"）、**②现场失败证据** `input/err-step(1).txt`（CorePerformanceBoost=Enabled 与 BootOrder3=USB 被 HDM 以 400 拒绝的实测记录）、**③H3C 官方文档**（下方链接）、**④脚本内置参考表/运行时注册表**（PATCH 前校验）。**字段名和当前值以①为准；允许值以③④为准；等价结论由②+③交叉印证**。

| 编号 | 文档/证据 | 支撑的结论 | 链接 |
|---|---|---|---|
| S1 | **服务器快照**（Redfish GET 输出） | 全部字段名、当前值、eth0/eth1、NetworkProtocol、KvmService、Storage(HBA) | 本地文件 `input/06_4.txt`（仓库内） |
| S2 | **现场失败证据**（err-step 日志） | CorePerformanceBoost 无 Enabled、BootOrder3 无 USB、注册表 URI 需动态发现 | 本地文件 `input/err-step(1).txt`（仓库内） |
| S3 | **H3C 服务器 AMD EPYC(Rome)处理器 BIOS 用户指南** | CorePerformanceBoost 仅 Auto/Disabled（缺省 Auto=开启）；IOMMU 允许 Auto/Enabled/Disabled；Determinism Control/Slider（Auto/Power/Performance，前置 Manual）；启动顺序枚举（Hard Disk=硬盘和 USB 启动项 / Network / CD/DVD / Other Device / Disabled） | https://www.h3c.com/cn/d_202203/1573302_30005_0.htm |
| S4 | **H3C 服务器 Hygon(海光)处理器 BIOS 用户指南 3.07.XX** | Memoryinterleaving 枚举=自动(缺省)/插槽(Socket)/裸片(Die)/通道(Channel)/没有(None)；启动项含义 | https://www.h3c.com/cn/d_202402/2056261_30005_0.htm |
| S5 | **H3C 服务器 海光处理器 BIOS 用户指南（5.51+）** | 启动项表"硬盘=硬盘和 USB 的启动项"；BIOS 界面参数结构 | https://www.h3c.com/cn/d_202503/2372385_30005_0.htm |
| S6 | **H3C HDM Redfish API Reference** | HDM 的 Redfish 接口面（BIOS 配置、账号、网络、NetworkProtocol、KvmService 等端点） | https://www.h3c.com/en/Support/Resource_Center/EN/Home/Public/00-Public/Technical_Documents/Developer_Documents/API_References/H3C_HDM_Re-13774/202401/2017521_294551_0.htm |
| S7 | **H3C HDM Redfish 技术白皮书** | HDM Redfish 支持范围（BIOS 配置管理、账号管理、网络配置） | https://www.h3c.com/cn/Service/Document_Software/Document_Center/Home/Public/00-Public/Learn_Technologies/White_Paper/H3C_HDM_Redfish_WP-15784/?CHID=951940 |
| S8 | **H3C UniServer R4930 G5 H3 服务器 软硬件用户手册** | R4930 G5 平台 BIOS 界面参数（Core Performance Boost 内核超频、SVM/SMT 等） | https://www.h3c.com/cn/Service/Document_Software/Document_Center/Server/Catalog/Rack_server/R4930_G5_H3_PKG/Installation/Installation_Manual/H3C_UM-10049/?CHID=1067426 |
| S9 | **HPE Managing HPE BIOS（Redfish 文档）** | BIOS 属性注册表（RegistryStore）的 URI 形态与检索方式——H3C HDM 注册表端点动态发现策略的依据 | https://redfish-proto.redocly.app/docs/redfishservices/ilos/supplementdocuments/biosdoc |
| S10 | **AMD EPYC HPC Tuning Guide** | NPS/内存交织概念背景（Socket/Die 交织与 NUMA 关系） | https://www.amd.com/content/dam/amd/en/documents/epyc-technical-docs/tuning-guides/high-performance-computing-tuning-guide-amd-epyc7003-series-processors.pdf |
| S11 | **H3C NPD 安装部署指导 5.2/3.1.1（2026-08）** | **Die 内存交织三字段配置步骤**（内存交错=裸片DIE + 禁用信道交错哈希 + 交错大小 2 KB）与**16/32 条内存硬性前提**（用户现场实测"只改 Die 一项不生效"与之一致） | https://www.h3c.com/cn/d_202608/2892536_30005_0.htm |
| S12 | **服务器 BIOS 一键调优方法专利（高性能场景）** | **P0 + Determinism Slider=Performance + cTDP 上调 = 高性能三件套**（延迟敏感/高频交易业务）：印证 p_state 方案（P-stateControl 前提 + DeterminismSlider=Performance） | https://zhuanli.tianyancha.com/0a255608e6f81e6d030a8d906f55d821 |

**使用说明**：
- H3C 官网链接为当前检索到的文档入口页；官网路径随版本更新，如链接失效，请在 [H3C 文档中心](https://www.h3c.com/cn/Service/Document_Software/Document_Center/Home/Server/) 检索对应文档名（勿用第三方转载）。
- **允许值以真机注册表为准**（脚本运行时动态发现，见 3.6）：本文表内允许值为 H3C 文档核实值；若某台真机注册表枚举与本文不同（如 RDSEED/XHCI），脚本按真机注册表校验并可在结果 CSV 中体现，回填更新本文。

---

## 附录：设计文档 2.1/2.2/2.3 对照（自检）

| 设计 2.1 行 | 本表位置 |
|---|---|
| aes | 2.1-bis `AESMode` |
| boot_mode | 2.1-bis `BootMode` |
| boot_order | 2.1 `BootOrder1..4`（+ 陷阱 3.2） |
| c_state | 2.1-bis `GlobalC-stateControl` |
| console_redirection | 2.1-bis `ConsoleRedirection` |
| core_performance_boost | 2.1 `CorePerformanceBoost`（+ 陷阱 3.1） |
| iommu | 2.1 `IOMMU` |
| memory_interleaving | 2.1 `Memoryinterleaving` |
| p_state | 2.1 `P-stateControl` + `DeterminismSlider` |
| pxe_boot | 2.1-bis `OCP3.0Pxe` + `NetworkBoot` |
| rdrand | 2.1 `RDSEEDandRDRANDControl` |
| smt_mode | 2.1-bis `SMTMode` |
| sr_io_v | 2.1-bis `SRIOVSupport` |
| svm_mode | 2.1-bis `SVMControl` |
| usb_3_0 | 2.1 `XHCI ×3` |
| bmc_ip_source | 2.2 `bmc_ip_source` |
| bmc_mgmt_port | 2.2 `bmc_mgmt_port` |
| terminal_bit_rate | 2.1-bis `SerialPortBaudrate` |
| terminal_flow_control | 2.1-bis `FlowControl` |
| terminal_type | 2.1 `TerminalType` |

| 设计 2.2 行 | 本表位置 |
|---|---|
| CorePerformanceBoost | 2.1（允许值 Auto/Disabled；陷阱 3.1） |
| IOMMU | 2.1（允许值 Auto/Enabled/Disabled） |
| Memoryinterleaving | 2.1（允许值 Auto/Socket/Die/Channel/None） |
| DeterminismSlider | 2.1（允许值 Auto/Power/Performance；陷阱 3.3） |
| TerminalType | 2.1（允许值 AUTO/VT100/ANSI/VT-UTF8） |
| BootOrder1..4 | 2.1（允许值无 USB；陷阱 3.2） |
| XHCI* | 2.1（允许值 Auto/Enabled/Disabled） |
| RDSEEDandRDRANDControl | 2.1（允许值以注册表为准，参考 Auto/Enabled/Disabled；陷阱 3.5） |

| 设计 2.3 行 | 本表位置 |
|---|---|
| IOMMU→Enabled | 2.1 |
| Memoryinterleaving→Socket | 2.1 |
| TerminalType→VT100 | 2.1 |
| DeterminismSlider→Performance（前置 Manual） | 2.1 |
| XHCI ×3→Enabled | 2.1 |
| RDSEED→Enabled（若允许） | 2.1 |
| eth1→DHCP | 2.2（独立脚本） |
| admin（重置密码） | 2.2 `default_account` |
| taobao（创建/重置） | 2.2 `default_account` |
| 密码复杂度校验关闭 | 2.2 `password_complexity_check` |
| 确认项（只核对） | 2.1-bis + `CorePerformanceBoost`/`BootOrder`（等价） |

I/O policy 六项（auto_rebuild / boot_drive / disk_cache_policy / raid_level / read_policy / write_policy）全部"不适用"：见 2.3。

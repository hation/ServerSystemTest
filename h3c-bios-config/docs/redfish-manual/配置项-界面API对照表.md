# 配置项-界面API对照表

> 依据：6W116（H3C G5 Hygon C86-3G BIOS 用户指南 5.51+，GUI 原文路径）+ 6W104（HDM Redfish 参考手册，API 契约）+ 真机实测（`scripts/bios-targets.json` 13 项与 `scripts/H3C-CheckAll.ps1` 内置确认项）。
> 生成：2026-12-07，Task 2（6W116 全量菜单树 → 对照表）。全量菜单树临时文件见 `tools/tmp-menu-tree.json`。
> 标注口径：
> - **实测**：字段名/值来自真机清单或内置确认项，可精确使用。
> - **6W104 §5.4**：字段名/允许值照抄 6W104 第 5.4 章（G5(Hygon) 服务器 BIOS 选项参数及说明）。
> - **待核实（需机房验证）**：有线索但无文档/实测依据，绝不臆造，需机房核对字段名。
> - **仅 GUI**：该配置项无 Redfish 对应字段或操作（含只读展示项）。
>
> 收录边界：本表收录"菜单项 + 可配置项"（已按 6W116 全部"表3-XX"表格入口逐一核对，无遗漏的同层级子菜单）；纯页面显示字段（如 Main 页固件厂商/固件版本、服务管理页 HDM 自检状态/HDM Firmware 版本/IPMI 版本等）不入表。仅菜单入口、正文无展开参数表的项（如 NTB常用选项、数据总线配置、SPI配置等）也收录一行并标"仅 GUI"，避免后续 Q&A 漏项。
>
> API 端点说明：BIOS 属性一律 `GET /redfish/v1/Systems/1/Bios`（读当前）、`GET /redfish/v1/Systems/1/Bios/Settings`（读待生效）、`PATCH /redfish/v1/Systems/1/Bios/Settings`（修改，body 为 `{"Attributes":{...}}`，需带 If-Match）。HDM 网络走 `Managers/1/EthernetInterfaces/{id}` 与 `Managers/1/NetworkProtocol`。

## 一、主页界面（Main）

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 选择语言 | Main → 选择语言 | PlatformLang | PATCH /redfish/v1/Systems/1/Bios/Settings | en-US / zh-Hans（缺省 zh-Hans） | 是（6W104 §5.4.1） | 语言模式选择 |
| 系统日期和时间 | Main → 系统日期和时间 | DateTimeLocalOffset（时区）；日期/时间本体未见独立端点 | PATCH /redfish/v1/Managers/1 | UTC±HH:MM 格式（如 "UTC-04:30"） | 待核实（需机房验证） | 时区修改见 6W104 4.4.3；系统日期/时间本体 6W104 无独立端点，需机房验证 |
| 产品序列号 | Main → 系统概述 → 产品序列号 | —（Systems.SerialNumber 无写入依据） | — | 2~20 位字母数字（6W116） | 待核实（需机房验证） | 6W104 4.3.3 仅列出 AssetTag/HostName/Boot，SerialNumber 未见可写端点 |
| 资产标签 | Main → 系统概述 → 资产标签 | AssetTag | PATCH /redfish/v1/Systems/1 | 1~48 字符 / null（清空） | 是（6W104 4.3.3） | 需带 If-Match |
| 处理器信息 | Main → 处理器信息 | （只读展示） | GET /redfish/v1/Systems/1/Processors | — | 仅 GUI（只读） | Redfish 可查处理器列表，见 6W104 4.3.5/4.3.7 |
| 内存信息 | Main → 内存信息 | （只读展示） | GET /redfish/v1/Systems/1/Memory | — | 仅 GUI（只读） | Redfish 可查内存列表，见 6W104 4.3.8/4.3.9 |
| PSP固件版本 | Main → PSP固件版本 | （只读展示） | — | — | 仅 GUI（只读） | — |

## 二、设备界面（Device）

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| PCIE唤醒 | Device → PCIE配置 → PCIE唤醒 | PCIEWake | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.2） | 启用后可通过 PCIe 设备唤醒休眠服务器 |
| PCIE最大负载 | Device → PCIE配置 → PCIE最大负载 | PCIEMaxPayloadSize | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ 128B / 256B / 512B | 是（6W104 §5.4.2） | — |
| PCIE最大读需求大小 | Device → PCIE配置 → PCIE最大读需求大小 | PCIEMaxReadRequestSize | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ 128B / 256B / 512B | 是（6W104 §5.4.2） | — |
| PCIE活动状态电源管理 | Device → PCIE配置 → PCIE活动状态电源管理 | ASPMSupport | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省，GUI 锁定）/ L1 | 是（6W104 §5.4.2） | 6W116 说明该选项已被锁定为"关闭"置灰不可修改 |
| OCP3.0 | Device → PCIE配置 → OCP3.0 | OCP3.0 | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.2） | OCP3.0 网卡功能开关 |
| RISERn_slotX | Device → PCIE配置 → RISERn_slotX（示例） | RiserXSlotX（n=槽位，X=插槽） | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.2） | 按实际 Riser 槽位动态命名 |
| PCIe槽位网络引导配置 | Device → 网络配置 → PCIe槽位网络引导配置 | RiserXPxeSlotX / RiserXSlotXPortX | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled / Disabled | 是（6W104 §5.4.2） | 对应 Riser 下接入 PCIe 设备时显示 |
| OCP3.0网络引导 | Device → 网络配置 → OCP3.0网络引导 | OCP3.0Pxe | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（实测；6W104 §5.4.2） | PXE 复合项之一（OCP3.0Pxe + NetworkBoot 均 Enabled 实测） |
| 优先显示控制器 | Device → 显示配置 → 优先显示控制器 | PrimaryGraphicsAdapter | PATCH /redfish/v1/Systems/1/Bios/Settings | IGD（缺省）/ PCIE / ALL | 是（6W104 §5.4.2） | 设置优先选择的输出显卡 |
| SATA控制器n | Device → SATA配置 → SATA控制器n | SATAControllerX | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.2） | 控制该控制器下全部端口 |
| SATAPortn | Device → SATA配置 → SATAPortn | SATAXPortX | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.2） | SATA 端口控制 |
| SATA设备信息 | Device → SATA设备信息 | （只读展示） | — | — | 仅 GUI（只读） | 显示已安装 SATA 设备信息 |
| NVMe设备 | Device → NVME设备 | （只读展示） | GET /redfish/v1/Systems/1/Storage | — | 仅 GUI（只读） | 显示 NVMe 槽位/厂商/SN/容量 |
| USB设备列表 | Device → USB配置 → USB设备列表 | （只读展示） | — | — | 仅 GUI（只读） | 查看当前接入 USB 设备 |
| PCI设备信息 | Device → PCI设备信息 | （只读展示） | GET /redfish/v1/Chassis/1/PCIeDevices | — | 仅 GUI（只读） | 槽位/BUS/DEV/FUN/厂商ID/设备ID |

## 三、高级界面（Advanced）

### 3.1 顶层选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 调试模式 | Advanced → 调试模式 | DebugMode | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled / Disabled（缺省） | 是（6W104 §5.4.3） | 启用后输出 BIOS 串口日志 |
| 4GB以上空间解码 | Advanced → 4GB以上空间解码 | Above4GDecoding | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | 关闭时显存超 4GB 的 PCIe 设备无法解码 |
| AES模式 | Advanced → AES模式 | AESMode | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.3） | 13 实测项 aes |
| 超线程 | Advanced → 超线程 | SMTMode | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.3） | 内置确认项 SMTMode→Enabled |
| CPU SVM控制 | Advanced → CPU SVM控制 | SVMControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.3） | 内置确认项 SVMControl→Enabled |
| CPU P-State控制 | Advanced → CPU P-State控制 | P-stateControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | — |
| SR-IOV支持 | Advanced → SR-IOV支持 | SRIOVSupport | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.3） | 内置确认项 SRIOVSupport→Enabled |
| NUMA | Advanced → NUMA | NUMA | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | — |

### 3.2 平台RAS管理

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| ResetCpuOnSyncFlood功能支持 | Advanced → 平台RAS管理 → ResetCpuOnSyncFlood功能支持 | ResetCpuOnSyncFlood（Mock 参考表字段名，6W104 未收录） | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 待核实（需机房验证） | SyncFlood 时 CPU 是否自动重启；字段名见 Mock 参考表，未在 6W104 收录 |
| PCIE CE阈值 | Advanced → 平台RAS管理 → PCIE CE阈值 | Pcie CE Threshold | PATCH /redfish/v1/Systems/1/Bios/Settings | 0~10000（0 缺省=禁用） | 是（6W104 §5.4.3） | — |
| APEI CPU CE注错支持 | Advanced → 平台RAS管理 → APEI CPU CE注错支持 | APEIEINJCPUCESupport | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | — |
| 平台优先错误处理 | Advanced → 平台RAS管理 → 平台优先错误处理 | PlatformFirstErrorHandle | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | — |
| MCA错误阈值启用 | Advanced → 平台RAS管理 → MCA错误阈值启用 | MCAErrorThreshEnable | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled / Disabled（缺省） | 是（6W104 §5.4.3） | — |
| MCA错误数量控制 | Advanced → 平台RAS管理 → MCA错误数量控制 | McaErrorThresholdCount | PATCH /redfish/v1/Systems/1/Bios/Settings | 1/5/10/100/1000/2000/4095（缺省） | 是（6W104 §5.4.3） | 6W116 GUI 另有 2/3/4 选项，与 6W104 允许值表略有差异，以真机注册表为准 |
| 内存CE SMI阈值 | Advanced → 平台RAS管理 → 内存CE SMI阈值 | — | — | 禁用SMI（缺省）/ 允许1条 / 允许40条 / 允许所有SMI | 待核实（需机房验证） | 6W104 未收录该字段，需机房验证注册表字段名 |
| CPU CE SMI阈值 | Advanced → 平台RAS管理 → CPU CE SMI阈值 | — | — | 禁用SMI（缺省）/ 允许1条 / 允许40条 / 允许所有SMI | 待核实（需机房验证） | 6W104 未收录，需机房验证 |
| 内存CE风暴阈值 | Advanced → 平台RAS管理 → 内存CE风暴阈值 | MemoryCeStormThreshold | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省）/ 60 / 120 / 240 / 1200 | 是（6W104 §5.4.3） | — |
| 内存CE累积阈值 | Advanced → 平台RAS管理 → 内存CE累积阈值 | MemoryCeAccumulationThreshold | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省）/ 1 / 5 / 500 / 1000 / 1200 / 2000 / 5000 / 10000 | 是（6W104 §5.4.3） | 超过阈值向 HDM 发送告警 |
| 内存CE漏斗间隔 | Advanced → 平台RAS管理 → 内存CE漏斗间隔 | MemoryLeakyBucketInterval | PATCH /redfish/v1/Systems/1/Bios/Settings | 0~24（缺省 1，0=禁用） | 是（6W104 §5.4.3） | 单位小时 |
| 内存CE漏斗的清除阈值 | Advanced → 平台RAS管理 → 内存CE漏斗的清除阈值 | MemoryLeakyBucketDropOutCount | PATCH /redfish/v1/Systems/1/Bios/Settings | 1/60/120/240/500/1000/1200/2000/3600（缺省）/5000/10000 | 是（6W104 §5.4.3） | — |

### 3.3 其他配置

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 工作负载配置文件 | Advanced → 其他配置 → 工作负载配置文件 | WorkloadProfileConfiguration | PATCH /redfish/v1/Systems/1/Bios/Settings | Custom（缺省）/ Load Defaults / Low Latency / High Performance Compute / GeneralPowerEfficientCompute / GeneralPeakFrequencyCompute / AdvancedReliablityMode / GeneralThroughputCompute / VirtualizationPowerEfficient / VirtualizationPerformance / GraphicProcessing / TransactionalApplicationProcessing / I/OThroughput / FixedTurboFrequency | 是（6W104 §5.4.3） | 应用场景配置模板，批量部署 BIOS 设置 |

### 3.4 串口重定向

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 串口重定向 | Advanced → 串口重定向 → 串口重定向 | ConsoleRedirection | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.3） | 内置确认项 ConsoleRedirection→Enabled |
| 串口波特率 | Advanced → 串口重定向 → 串口波特率 | SerialPortBaudrate | PATCH /redfish/v1/Systems/1/Bios/Settings | 9600 / 19200 / 38400 / 57600 / 115200（缺省/实测） | 是（实测；6W104 §5.4.3） | 内置确认项 SerialPortBaudrate→115200 |
| 数据位 | Advanced → 串口重定向 → 数据位 | DataBits | PATCH /redfish/v1/Systems/1/Bios/Settings | 8 | 是（6W104 §5.4.3） | — |
| 奇偶校验 | Advanced → 串口重定向 → 奇偶校验 | Parity | PATCH /redfish/v1/Systems/1/Bios/Settings | None（缺省）/ Even / Odd | 是（6W104 §5.4.3） | — |
| 停止位 | Advanced → 串口重定向 → 停止位 | StopBits | PATCH /redfish/v1/Systems/1/Bios/Settings | 1（缺省）/ 2 | 是（6W104 §5.4.3） | — |
| 流控制 | Advanced → 串口重定向 → 流控制 | FlowControl | PATCH /redfish/v1/Systems/1/Bios/Settings | None（缺省/实测）/ Hardware RTS/CTS | 是（实测；6W104 §5.4.3） | 内置确认项 FlowControl→None |
| 终端模式 | Advanced → 串口重定向 → 终端模式 | ConsoleMode | PATCH /redfish/v1/Systems/1/Bios/Settings | 100 X 31 / 80 X 25（缺省） | 是（6W104 §5.4.3） | — |
| 终端类型 | Advanced → 串口重定向 → 终端类型 | TerminalType | PATCH /redfish/v1/Systems/1/Bios/Settings | VT100（实测）/ VT100+ / VT-400 / Linux / Xterm R6 / SCO / AUTO（缺省） | 是（实测；6W104 §5.4.3） | 13 实测项 terminal_type→VT100 |

### 3.5 服务管理

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| FRB2定时器 | Advanced → 服务管理 → 定时器配置 → FRB2定时器 | FRB2WatchdogTimer | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | FRB-2 看门狗 |
| FRB2定时器策略 | Advanced → 服务管理 → 定时器配置 → FRB2定时器策略 | FRB2WatchdogTimerPolicy | PATCH /redfish/v1/Systems/1/Bios/Settings | None / Reset（缺省）/ Power Off / Power Cycle | 是（6W104 §5.4.3） | FRB2 启用时有效 |
| FRB2定时器时间 | Advanced → 服务管理 → 定时器配置 → FRB2定时器时间 | FRB2WatchdogTimerTimeout | PATCH /redfish/v1/Systems/1/Bios/Settings | 5/6/7/8/9/10/15（缺省）/30 minutes | 是（6W104 §5.4.3） | — |
| 系统定时器 | Advanced → 服务管理 → 定时器配置 → 系统定时器 | OSBootWatchdogTimer | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled / Disabled（缺省） | 是（6W104 §5.4.3） | OS 看门狗定时器 |
| 系统定时器策略 | Advanced → 服务管理 → 定时器配置 → 系统定时器策略 | OSWtdTimerPolicy | PATCH /redfish/v1/Systems/1/Bios/Settings | Reset / Power Off（缺省） | 是（6W104 §5.4.3） | — |
| 系统定时器时间 | Advanced → 服务管理 → 定时器配置 → 系统定时器时间 | OSWtdTimerTimeout | PATCH /redfish/v1/Systems/1/Bios/Settings | 5 / 10（缺省）/ 15 / 30 minutes | 是（6W104 §5.4.3） | — |
| HDM恢复默认设置 | Advanced → 服务管理 → HDM恢复默认设置 | — | — | 是 / 否 | 待核实（需机房验证） | 6W104 4.4.21 有 Manager.RollBack（回滚），非恢复出厂；恢复默认需在 HDM Web 确认 |
| 电源丢失策略 | Advanced → 服务管理 → 电源丢失策略 | — | — | 保持关闭 / 上次状态（缺省）/ 上电 | 待核实（需机房验证） | 6W104 未收录 PowerRestore 类字段，需机房验证 OEM 字段名 |
| FRU信息 | Advanced → 服务管理 → FRU信息 | （只读展示） | GET /redfish/v1/Chassis/1（Oem.Public.Mainboard 等） | — | 仅 GUI（只读） | 机箱/主板/产品 FRU 信息，Redfish 可查 Chassis |
| HDM网络配置 | Advanced → 服务管理 → HDM网络配置 | IPv4Addresses[].AddressOrigin / Oem.Public.PortMode / VLAN.VLANEnable+VLANId 等 | PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth0|eth1 | 见下方 HDM 网络明细 | 是（6W104 4.4.23/4.4.25；实测 bmc_ip_source） | 共享口/专用口网络配置，详见下文"HDM 网络配置明细" |
| HDM用户配置 | Advanced → 服务管理 → HDM用户配置 | Accounts/{id}.UserName / Password / RoleId / Enabled / Locked | GET/POST/PATCH /redfish/v1/AccountService/Accounts | RoleId：无法访问/用户/操作者/管理员；Enabled/Locked 布尔 | 是（实测；6W104 4.5.x） | 增加/删除/修改用户；实测 PATCH 必须带 RoleId、POST 必须带 Locked |

### 3.6 海光设置 · Moksha常用选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| RedirectForReturnDis | Advanced → 海光设置 → Moksha常用选项 → RedirectForReturnDis | RedirectForReturnDis | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto / 0 / 1（缺省） | 是（6W104 §5.4.3） | 返回 Dis 重定向设置 |
| L2 TLB关联性 | Advanced → 海光设置 → Moksha常用选项 → L2 TLB关联性 | L2TLBAssociativity | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ 0 / 1 | 是（6W104 §5.4.3） | — |
| 核心性能提升 | Advanced → 海光设置 → Moksha常用选项 → 核心性能提升 | CorePerformanceBoost | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.3） | 13 实测项 core_performance_boost；Auto≡Enabled（本机仅支持 Auto/Disabled） |
| 启用IBS | Advanced → 海光设置 → Moksha常用选项 → 启用IBS | EnableIBS | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| CPU C状态控制 | Advanced → 海光设置 → Moksha常用选项 → CPU C状态控制 | GlobalC-stateControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto / Enabled / Disabled（缺省/实测） | 是（实测；6W104 §5.4.3） | 内置确认项 GlobalC-stateControl→Disabled；注意 6W116 标注"禁用"缺省 |
| Opcache控制 | Advanced → 海光设置 → Moksha常用选项 → Opcache控制 | OpcacheControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| SEV-ES ASID空间限制 | Advanced → 海光设置 → Moksha常用选项 → SEV-ES ASID空间限制 | SEV-ESASIDSpaceLimit | PATCH /redfish/v1/Systems/1/Bios/Settings | 0~16（0x1~0x10，缺省 5/0x05） | 是（6W104 §5.4.3） | 十六进制缺省 0x05 |
| 核心/线程启用 | Advanced → 海光设置 → Moksha常用选项 → 核心/线程启用 | Downcorecontrol | PATCH /redfish/v1/Systems/1/Bios/Settings | TWO (1+1) / TWO (2+0) / THREE (3+0) / FOUR (2+2) / FOUR (4+0) / SIX (3+3) / Auto（缺省） | 是（6W104 §5.4.3） | 重启后生效；进入前有警告界面 |
| 流式存储控制 | Advanced → 海光设置 → Moksha常用选项 → 流式存储控制 | StreamingStoresControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| RDSEED和RDRAND控制 | Advanced → 海光设置 → Moksha常用选项 → RDSEED和RDRAND控制 | RDSEEDandRDRANDControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（实测）/ Disabled / Auto（缺省） | 是（实测；6W104 §5.4.3） | 13 实测项 rdrand→Enabled（fallback Auto 即默认启用） |
| 可使用PSP CCP VQ数量 | Advanced → 海光设置 → Moksha常用选项 → 可使用PSP CCP VQ数量 | Available PSP CCP VQ count（Mock 参考表字段名，6W104 未收录） | PATCH /redfish/v1/Systems/1/Bios/Settings | 0~4（缺省 0） | 待核实（需机房验证） | 字段名见 Mock 参考表，未在 6W104 收录 |
| SMEE控制 | Advanced → 海光设置 → Moksha常用选项 → SMEE控制 | SMEEControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | 内存安全加密 |
| 一级缓存预取 | Advanced → 海光设置 → Moksha常用选项 → Prefetcher控制选项 → 一级缓存预取 | L1StreamHWPrefetcher | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enable / Disable | 是（6W104 §5.4.3） | — |
| 二级缓存预取 | Advanced → 海光设置 → Moksha常用选项 → Prefetcher控制选项 → 二级缓存预取 | L2StreamHWPrefetcher | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enable / Disable | 是（6W104 §5.4.3） | — |
| AVS控制 | Advanced → 海光设置 → Moksha常用选项 → AVS控制 | SOCAVSControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Enable（缺省）/ Disable | 是（6W104 §5.4.3） | GUI 显示"打开/关闭"，API 值为 Enable/Disable |
| PSF控制 | Advanced → 海光设置 → Moksha常用选项 → PSF控制 | PsfControl（Mock 参考表字段名，6W104 未收录） | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省）/ Enabled | 待核实（需机房验证） | 字段名见 Mock 参考表，未在 6W104 收录 |
| TPCM控制 | Advanced → 海光设置 → Moksha常用选项 → TPCM控制 | — | — | Disabled（缺省）/ Enabled | 待核实（需机房验证） | PSF 控制设为启用后显示；6W104 未收录，需机房验证 |

### 3.7 海光设置 · DF常用选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 内存擦除时间 | Advanced → 海光设置 → DF常用选项 → 内存擦除时间 | DRAMscrubtime | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ 1 hour / 4 hours / 8 hours / 16 hours / 24 hours / 48 hours | 是（6W104 §5.4.3） | — |
| 内存重定向擦除 | Advanced → 海光设置 → DF常用选项 → 内存重定向擦除 | DRAMRedirectscrubber | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 禁用DF同步泛洪传播 | Advanced → 海光设置 → DF常用选项 → 禁用DF同步泛洪传播 | DisableDFsyncfloodpropagation | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Sync flood enabled / Sync flood disabled | 是（6W104 §5.4.3） | — |
| 出错时冻结DF模块队列 | Advanced → 海光设置 → DF常用选项 → 出错时冻结DF模块队列 | FreezeDFmodulequeuesonerror | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| GMI加密控制 | Advanced → 海光设置 → DF常用选项 → GMI加密控制 | GMIencryptioncontrol | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | GMI 链接加密 |
| xGMI加密控制 | Advanced → 海光设置 → DF常用选项 → xGMI加密控制 | xGMIencryptioncontrol | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| CC6内存区域加密 | Advanced → 海光设置 → DF常用选项 → CC6内存区域加密 | CC6memoryregionencryption | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 专用内存区域的位置 | Advanced → 海光设置 → DF常用选项 → 专用内存区域的位置 | Locationofprivatememoryregions | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Distributed / Consolidated | 是（6W104 §5.4.3） | 分散式/综合 |
| 系统探针过滤器 | Advanced → 海光设置 → DF常用选项 → 系统探针过滤器 | Systemprobefilter | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 内存交错 | Advanced → 海光设置 → DF常用选项 → 内存交错 | Memoryinterleaving | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Socket（实测）/ Die（实测）/ Channel / None | 是（实测；6W104 §5.4.3） | 13 实测项 memory_interleaving（Socket 非 MongoDB 机器；Die 需 16/32 条内存） |
| 内存交错大小 | Advanced → 海光设置 → DF常用选项 → 内存交错大小 | Memoryinterleavingsize | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ 256 Bytes / 512 Bytes（6W104）；真机实测 "2 KB"（带空格） | 是（实测；6W104 §5.4.3） | 13 实测项 memory_interleaving_size；真机注册表允许值为带空格写法 "2 KB"，与 6W104 写法不同 |
| 信道交织哈希 | Advanced → 海光设置 → DF常用选项 → 信道交织哈希 | Channelinterleavinghash | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled（实测） | 是（实测；6W104 §5.4.3） | 13 实测项 channel_interleaving_hash→Disabled（Die 模式必配） |
| 清除内存 | Advanced → 海光设置 → DF常用选项 → 清除内存 | MemoryClear | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |

### 3.8 海光设置 · UMC常用选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 允许设定内存频率 | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → DRAM时序配置 → 允许设定内存频率 | Allowsettingmemoryfrequency | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省，推荐）/ Enabled | 是（6W104 §5.4.3） | 进入 DRAM 时序配置前有警告界面 |
| 断电启用 | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → DRAM控制器配置 → DRAM电源选项 → 断电启用 | PowerDownEnable | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | DDR 下电模式 |
| 自动刷新率 | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → DRAM控制器配置 → 自动刷新率 | AutoRefreshRate | PATCH /redfish/v1/Systems/1/Bios/Settings | 1X（缺省）/ 2X / 4X | 是（6W104 §5.4.3） | — |
| 数据中毒 | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → 通用RAS → 数据中毒 | DataPoisoning | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| TSME | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → 安全 → TSME | TSME | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | 透明安全内存加密 |
| 数据扰频 | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → 安全 → 数据扰频 | DataScramble | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 芯片选择交错 | Advanced → 海光设置 → UMC常用选项 → DRAM内存映射 → 芯片选择交错 | ChipselectInterleaving | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Disabled | 是（6W104 §5.4.3） | — |
| Bank组互换 | Advanced → 海光设置 → UMC常用选项 → DRAM内存映射 → Bank组互换 | BankGroupSwap | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| Bank组互换Alt | Advanced → 海光设置 → UMC常用选项 → DRAM内存映射 → Bank组互换Alt | BankGroupSwapAlt | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 地址哈希bank | Advanced → 海光设置 → UMC常用选项 → DRAM内存映射 → 地址哈希bank | AddressHashBank | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 地址哈希CS | Advanced → 海光设置 → UMC常用选项 → DRAM内存映射 → 地址哈希CS | AddressHashCS | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 数据总线配置 | Advanced → 海光设置 → UMC常用选项 → DDR4通用选项 → 数据总线配置 | — | — | — | 仅 GUI（菜单入口，正文无展开参数表，6W104 无字段依据） | 6W116 表3-33 仅列菜单入口 |

### 3.9 海光设置 · NBIO常用选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| IOMMU | Advanced → 海光设置 → NBIO常用选项 → NB配置 → IOMMU | IOMMU | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（实测）/ Disabled（6W116 标注缺省）/ Auto（6W104 标注缺省） | 是（实测；6W104 §5.4.3） | 13 实测项 iommu→Enabled；6W116 与 6W104 缺省值标注不一致，以真机为准 |
| 确定性滑块 | Advanced → 海光设置 → NBIO常用选项 → 确定性滑块 | DeterminismSlider | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Power（节能）/ Performance（实测） | 是（实测；6W104 §5.4.3） | 13 实测项 p_state→Performance（prereq：DeterminismControl→Manual） |
| cTDP控制 | Advanced → 海光设置 → NBIO常用选项 → cTDP控制 | cTDPControl | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Manual | 是（6W104 §5.4.3） | 手动后可配 cTDP 值 |
| cTDP | Advanced → 海光设置 → NBIO常用选项 → cTDP | cTDP | PATCH /redfish/v1/Systems/1/Bios/Settings | 0~0xffffffff（0 缺省=无效） | 是（6W104 §5.4.3） | 需先启用 cTDPControl=Manual |
| 启用ACS | Advanced → 海光设置 → NBIO常用选项 → 启用ACS | ACSEnable | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enable / Disabled | 是（6W104 §5.4.3） | 启用前需先启用 AER |
| PCIE热插拔支持 | Advanced → 海光设置 → NBIO常用选项 → 热插拔标志 → PCIE热插拔支持 | PCIE Hotplug support | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto / Enabled（缺省）/ Disabled | 是（6W104 §5.4.3） | — |

### 3.10 海光设置 · FCH常用选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| Sata RAS支持 | Advanced → 海光设置 → FCH常用选项 → SATA配置选项 → Sata RAS支持 | SataRASSupport | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| Sata禁用AHCI预取功能 | Advanced → 海光设置 → FCH常用选项 → SATA配置选项 → Sata禁用AHCI预取功能 | SataDisabledAHCIPrefetchFunction | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | — |
| 积极的SATA设备睡眠端口n | Advanced → 海光设置 → FCH常用选项 → SATA配置选项 → 积极的SATA设备睡眠端口n | AggresiveSATADeviceSleepPort0 / Port1 | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | 6W104 仅列 Port0/Port1 |
| 启用XHCI控制器1（Die1） | Advanced → 海光设置 → FCH常用选项 → USB配置选项 → 启用XHCI控制器1（Die1） | XHCIController1enable(Die1) | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（实测）/ Disabled / Auto（缺省） | 是（实测；6W104 §5.4.3） | 13 实测项 usb_3_0 之一 |
| 启用XHCI2（MCM1/Die0） | Advanced → 海光设置 → FCH常用选项 → USB配置选项 → 启用XHCI2（MCM1/Die0） | XHCI2enable(MCM1/Die0) | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（实测）/ Disabled / Auto（缺省） | 是（实测；6W104 §5.4.3） | 13 实测项 usb_3_0 之一 |
| 启用XHCI3（MCM1/Die1） | Advanced → 海光设置 → FCH常用选项 → USB配置选项 → 启用XHCI3（MCM1/Die1） | XHCI3enable(MCM1/Die1) | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（实测）/ Disabled / Auto（缺省） | 是（实测；6W104 §5.4.3） | 13 实测项 usb_3_0 之一 |
| I2C X使能 | Advanced → 海光设置 → FCH常用选项 → I2C配置选项 → I2C X使能 | I2C0Enable ~ I2C5Enable | PATCH /redfish/v1/Systems/1/Bios/Settings | Auto（缺省）/ Enabled / Disabled | 是（6W104 §5.4.3） | 6W104 列出 I2C0~I2C5 |
| MCM USB启用 | Advanced → 海光设置 → FCH常用选项 → USB配置选项 → MCM USB启用 | — | — | — | 仅 GUI（菜单入口，正文无展开参数表，6W104 无字段依据） | 6W116 表3-46 仅列菜单入口（图3-49） |
| 交流电源丢失选项 | Advanced → 海光设置 → FCH常用选项 → 交流电源丢失选项 | — | — | — | 仅 GUI（菜单入口，正文无展开参数表，6W104 无字段依据） | 6W116 表3-44 仅列菜单入口 |
| UART配置选项 | Advanced → 海光设置 → FCH常用选项 → UART配置选项 | — | — | — | 仅 GUI（菜单入口，正文无展开参数表，6W104 无字段依据） | 6W116 表3-44 仅列菜单入口 |
| SPI配置 | Advanced → 海光设置 → FCH常用选项 → SPI配置 | — | — | — | 仅 GUI（菜单入口，正文无展开参数表，6W104 无字段依据） | 6W116 表3-44 仅列菜单入口 |

### 3.11 海光设置 · NTB常用选项

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| NTB常用选项 | Advanced → 海光设置 → NTB常用选项 | — | — | — | 仅 GUI（菜单入口，正文无展开参数表，6W104 无字段依据） | 6W116 表3-26 仅列菜单入口；NTB（Non-Transparent Bridging，非透明桥接） |

### 3.12 UEFI HII配置

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 驱动程序运行状况管理器 | Advanced → UEFI HII配置 → 驱动程序运行状况管理器 | （只读展示） | — | — | 仅 GUI（只读） | 显示各驱动程序健康状态 |
| 存储控制卡配置（配置RAID） | Advanced → UEFI HII配置 → 对应存储控制卡配置选项 | （RAID 卡/逻辑盘资源） | GET /redfish/v1/Systems/1/Storage、/redfish/v1/Chassis/1/...（见 6W104 4.3.10~4.3.17） | — | 仅 GUI（RAID 组建需进控制卡界面） | BIOS 内 RAID 配置仅 GUI；Redfish 可查询/建逻辑盘（6W104 4.3.14），非 BIOS 属性 |

## 四、安全界面（Security）

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 设置管理员密码 | Security → 设置管理员密码 | （Bios.ChangePassword Action） | PATCH /redfish/v1/Systems/1/Bios/Actions/Bios.ChangePassword | UserName: Admin；Password 8~20 位，含大小写/数字两类 + 特殊字符（6W104 4.3.21） | 待核实（需机房验证） | 6W104 4.3.21 给出完整请求体（UserName/Password）与响应 204；真机一致性需机房验证 |
| 设置用户密码 | Security → 设置用户密码 | （Bios.ChangePassword Action） | PATCH /redfish/v1/Systems/1/Bios/Actions/Bios.ChangePassword | UserName: User；Password 规则同上 | 待核实（需机房验证） | 6W104 4.3.21 给出完整请求体（UserName/Password）与响应 204；真机一致性需机房验证 |
| 设置开机密码 | Security → 设置开机密码 | （Bios.ChangePassword Action） | PATCH /redfish/v1/Systems/1/Bios/Actions/Bios.ChangePassword | UserName 仅支持 Admin/User（6W104 4.3.21），开机密码无对应取值 | 待核实（需机房验证） | 6W104 4.3.21 未列开机密码对应的 UserName 取值，调用方式需机房验证 |
| TPM选择 | Security → TPM选择 | TPMSelect | PATCH /redfish/v1/Systems/1/Bios/Settings | DTPM（缺省）/ FTPM / Disabled | 是（6W104 §5.4.4） | DTPM 板载芯片；FTPM 海光 CPU 提供 |
| TCG2配置 | Security → TCG2配置 | （TPM 状态只读） | — | — | 待核实（需机房验证） | 6W104 无 TCG2/TPM 状态字段；TPM 相关参数见 TPM 模块指导 |
| 硬盘密码 | Security → 硬盘密码 | — | — | 1~32 位，空密码删除 | 仅 GUI | 盘级密码（存储加密），Redfish 无 BIOS 属性对应 |
| TCM配置 | Security → TCM配置 | — | — | TCM状态：打开/关闭；等待执行的操作：无/激活所有人权限/停用/清空 | 仅 GUI | 国密 TCM 模块，6W104 无字段；选项不受恢复默认值影响 |
| 安全启动 | Security → 安全启动 | SecureBoot | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省）/ Enabled | 是（6W104 §5.4.4） | 仅 UEFI 模式支持；密钥管理（PK/KEK/DB/DBX/DBT）、模式切换、恢复出厂证书仅 GUI |

## 五、启动界面（Boot）

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 用户等待时间 | Boot → 用户等待时间 | UserWaitTime | PATCH /redfish/v1/Systems/1/Bios/Settings | 1~20 秒（缺省 5） | 是（6W104 §5.4.5） | — |
| 数字锁定键开机状态 | Boot → 数字锁定键开机状态 | BootupNumLockState | PATCH /redfish/v1/Systems/1/Bios/Settings | On（缺省）/ Off | 是（6W104 §5.4.5） | — |
| OPTION ROM信息 | Boot → OPTION ROM信息（仅 Legacy 模式显示） | — | — | 打开（缺省）/ 关闭 | 待核实（需机房验证） | 仅 Legacy 模式显示；6W104 未收录 |
| 启动模式 | Boot → 启动模式 | BootMode | PATCH /redfish/v1/Systems/1/Bios/Settings | UEFI（缺省/实测）/ LEGACY | 是（实测；6W104 §5.4.5） | 内置确认项 BootMode→UEFI |
| 内置SHELL | Boot → 内置SHELL | InternalShell | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省）/ Enabled | 是（6W104 §5.4.5） | 仅 UEFI 模式有效 |
| 网络引导 | Boot → 网络引导 | NetworkBoot | PATCH /redfish/v1/Systems/1/Bios/Settings | Enabled（缺省/实测）/ Disabled | 是（实测；6W104 §5.4.5） | PXE 复合项：OCP3.0Pxe + NetworkBoot 均 Enabled（实测） |
| 网络引导尝试次数 | Boot → 网络引导尝试次数 | PxeRetryCount | PATCH /redfish/v1/Systems/1/Bios/Settings | 0~50（缺省 1，0=始终轮询） | 是（6W104 §5.4.5） | — |
| 网络引导IP版本 | Boot → 网络引导IP版本 | NetBootIPVersion | PATCH /redfish/v1/Systems/1/Bios/Settings | IPv4（缺省）/ IPv6 / All（6W104；GUI 写"IPv4和IPv6"） | 是（6W104 §5.4.5） | 6W116 GUI 选项"IPv4和IPv6"对应 API 值 All |
| Http启动 | Boot → Http启动 | HttpBoot | PATCH /redfish/v1/Systems/1/Bios/Settings | Disabled（缺省）/ Enabled | 是（6W104 §5.4.5） | — |
| 启动顺序 | Boot → 启动顺序 → 硬盘/网络/光驱/其它启动项 | BootOrder1 / BootOrder2 / BootOrder3 / BootOrder4 | PATCH /redfish/v1/Systems/1/Bios/Settings | Hard Disk / Network / CD/DVD / Other Device | 是（实测；6W104 §5.4.5） | 13 实测项 boot_order→"Hard Disk>Network>CD/DVD"；6W104 要求 4 个启动项同时下发且值唯一 |

## 六、退出界面（Exit）

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 恢复初始值（恢复BIOS缺省设置） | Exit → 恢复初始值 | （Bios.ResetBios Action） | POST /redfish/v1/Systems/1/Bios/Actions/Bios.ResetBios | ResetType: Reset | 是（6W104 4.3.22） | 恢复 BIOS 项默认配置；等价 GUI 任意界面按 F3 |
| BIOS固件更新 | Exit → BIOS固件更新 | — | — | 选择文件更新 | 仅 GUI | BIOS 固件升级，Redfish 无对应端点（走 HDM Web/iFIST） |

## 七、HDM 网络配置明细（非 BIOS Attributes，走 Manager 资源）

> 对应 6W116"高级 → 服务管理 → HDM网络配置"界面；属性/端点来自 6W104 4.4.22~4.4.25 与真机实测。

| 配置项 | GUI 菜单路径（6W116 原文） | Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API | 备注 |
|---|---|---|---|---|---|---|
| 网口模式 | Advanced → 服务管理 → HDM网络配置 → 网口模式 | Oem.Public.PortMode | PATCH /redfish/v1/Managers/1/EthernetInterfaces | Normal / Bonding / Activestandby | 是（6W104 4.4.23） | 正常/自适应/Bonding 模式 |
| 专用/共享网口 VLAN设置 | Advanced → 服务管理 → HDM网络配置 → 专用网口VLAN设置/共享网口VLAN设置 | VLAN.VLANEnable + VLAN.VLANId | PATCH /redfish/v1/Managers/1/EthernetInterfaces/{eth0\|eth1} | VLANEnable: true/false；VLANId: 2~4094 | 是（6W104 4.4.25） | VLAN 优先级 0~7 见 6W116 |
| IPv4/IPv6 地址配置 | Advanced → 服务管理 → HDM网络配置 → IPv4地址模式/IPv4地址/IPv4子网掩码/IPv4默认网关/IPv6 等 | IPv4Addresses[].{Address,SubnetMask,Gateway,AddressOrigin}；IPv6Addresses[].{Address,PrefixLength,AddressOrigin}；Oem.Public.IPv4Enabled/IPv6Enabled | PATCH /redfish/v1/Managers/1/EthernetInterfaces/{eth0\|eth1} | AddressOrigin: Static / DHCP；DHCP 时不可同设其他参数 | 是（6W104 4.4.25；实测 bmc_ip_source→eth1 DHCP） | 13 实测项 bmc_ip_source；共享口可整体关闭（IPv4/IPv6Enabled=false） |
| BMC 管理口类型 | （HDM Web：设置→网络） | eth1.Oem.Public.ManagementNetworkPort[].Type | GET /redfish/v1/Managers/1/EthernetInterfaces/eth1 | Dedicated | 是（实测，H3C-CheckAll 核对） | bmc_mgmt_port 专用口核对项 |
| IPMI LAN 通道 | （HDM Web：设置→IPMI/DCMI） | NetworkProtocol.IPMI.ProtocolEnabled | GET/PATCH /redfish/v1/Managers/1/NetworkProtocol | true / false | 是（实测） | 13 实测项 network_protocol.ipmi_lan_access |
| iKVM 远程控制台服务 | （HDM Web：远程服务→服务设置） | NetworkProtocol.KVMIP.ProtocolEnabled | GET/PATCH /redfish/v1/Managers/1/NetworkProtocol | true / false | 是（实测，读）；license 激活状态需 HDM Web | 13 实测项 network_protocol.ikvm |

## 八、仅 GUI 项汇总（速查）

以下配置项在 6W116 中有界面入口，但**无 Redfish 字段/端点依据**，现场只能通过 BIOS 界面操作：

| 配置项 | 原因 |
|---|---|
| 处理器信息 / 内存信息 / PSP固件版本 / SATA设备信息 / NVMe设备 / USB设备列表 / PCI设备信息 / FRU信息 / 驱动程序运行状况管理器 | 只读展示项，无配置含义（部分可经 Redfish 只读查询） |
| 硬盘密码 / TCM配置（国密）/ TCG2 详情 | 盘级/可信计算模块级操作，6W104 无字段 |
| BIOS固件更新 | Redfish 无 BIOS 升级端点 |
| 安全启动密钥管理（PK/KEK/DB/DBX/DBT）、模式切换、恢复出厂证书 | 6W104 仅列 SecureBoot 开关，密钥管理无 API |
| BIOS Setup 密码（管理员/用户/开机密码） | 6W104 4.3.21 已给出 ChangePassword 请求体（UserName/Password）与响应 204，但真机一致性未实测，调用方式待机房验证 |
| 系统日期/时间本体（时区除外） | 6W104 无独立端点 |

## 附：13 实测项来源对照（bios-targets.json + 内置确认项）

| key（bios-targets.json） | 字段 | 目标值 | 状态 |
|---|---|---|---|
| aes | AESMode | Enabled | 实测（confirm/change） |
| iommu | IOMMU | Enabled | 实测 |
| memory_interleaving | Memoryinterleaving | Socket（非 MongoDB）/ Die（MongoDB） | 实测 |
| channel_interleaving_hash | Channelinterleavinghash | Disabled | 实测（Die 模式必配） |
| memory_interleaving_size | Memoryinterleavingsize | 2 KB（带空格） | 实测 |
| terminal_type | TerminalType | VT100 | 实测 |
| p_state | DeterminismSlider | Performance（prereq DeterminismControl→Manual） | 实测 |
| usb_3_0 | XHCIController1enable(Die1) / XHCI2enable(MCM1/Die0) / XHCI3enable(MCM1/Die1) | Enabled | 实测 |
| rdrand | RDSEEDandRDRANDControl | Enabled（fallback Auto） | 实测 |
| core_performance_boost | CorePerformanceBoost | Auto（equiv Enabled） | 实测 |
| boot_order | BootOrder（BootOrder1~4） | Hard Disk>Network>CD/DVD | 实测（confirm） |
| bmc_ip_source | eth1 IPv4Addresses[].AddressOrigin | DHCP | 实测 |
| ipmi_lan_access | NetworkProtocol.IPMI.ProtocolEnabled | true | 实测 |
| ikvm | NetworkProtocol.KVMIP.ProtocolEnabled | true | 实测 |
| 内置-BootMode | BootMode | UEFI | 实测 |
| 内置-GlobalC-stateControl | GlobalC-stateControl | Disabled | 实测 |
| 内置-ConsoleRedirection | ConsoleRedirection | Enabled | 实测 |
| 内置-SMTMode | SMTMode | Enabled | 实测 |
| 内置-SRIOVSupport | SRIOVSupport | Enabled | 实测 |
| 内置-SVMControl | SVMControl | Enabled | 实测 |
| 内置-SerialPortBaudrate | SerialPortBaudrate | 115200 | 实测 |
| 内置-FlowControl | FlowControl | None | 实测 |
| 内置-PXE 复合 | OCP3.0Pxe + NetworkBoot | Enabled + Enabled | 实测 |

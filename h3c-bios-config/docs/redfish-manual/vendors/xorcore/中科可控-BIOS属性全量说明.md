# 中科可控（XorcoreBMC）BIOS 属性全量说明

> 证据来源：`input/BIOSConfig/biosRegistry.json`（中科可控 HDM 导出的 BIOS 属性注册表，`AttributeRegistry=BiosAttributeRegistrySLH2041028`）与 `input/BIOSConfig/biosCurSettings.json`（同一台机器的 `GET /redfish/v1/Systems/1/Bios` 当前值快照）。
> 统计：注册表 206 条、按属性名去重后 **143 个唯一属性**（`ConsoleRedirection` 与 COM0~COM9 的 6 个串口参数各有 10 条重名条目）；导出快照 143 个键。
> **2026-12-12 实机复核（10.0.0.10）**：注册表与导出文件逐项一致（206/143）；`GET /Systems/1/Bios` **运行时只有 136 项**，缺的 7 项全是槽位属性（`B04D00*` 板载网卡、`B01D00*` HBA），说明这类属性依赖硬件在位；共同项当前值与导出快照 **0 差异**。
> 全部 143 项 `ReadOnly=false`；其中 **54 项 `Hidden=true`**、**41 项 `GrayOut=true`**。`Hidden` 表示 BIOS 设置界面不显示（不代表 API 不可写），`GrayOut` 表示界面置灰（多为取值唯一或受上游选项控制）。
> 菜单路径来自注册表 `MenuPath`，与 AMI 风格 BIOS 菜单一致（Boot / Advanced / Chipset / HYGONCBS / Security）。

## 0. 阅读说明

### 0.1 列含义

| 列 | 说明 |
|---|---|
| 属性 | Redfish `Attributes` 中的字段名，PATCH 时原样使用（大小写敏感） |
| 含义 / 解决的问题 | 该项在硬件层做什么、什么场景下需要调它 |
| 允许值（默认 → 当前） | `Enumeration` 取注册表 `Value[].ValueName`；`Integer` 取 `LowerBound~UpperBound`；`String` 取长度 |
| 建议 | `—`=保持默认；`P0~P6`=纳入对应场景档位（见第 2 节）；`禁`=不纳入自动写入 |
| 风险 | 低=仅影响显示/日志/启动体验；中=影响性能、功耗或兼容性；高=影响内存/CPU/安全，误改可能不开机或丢数据 |
| 备注 | `[H]` Hidden、`[G]` GrayOut、`[NR]` ResetRequired=false（改后不必重启）、依赖关系 |

### 0.2 三条硬结论

1. **能改 ≠ 该改**：143 项全部 `ReadOnly=false`，但其中 54 项界面隐藏、41 项置灰，且约 20 项属厂商调试/内部位掩码（`DEBUGMODE`、`HygonHBL*`、`HygonPSPLOG*`、`HotPlugflags` 等），适合"只读展示 + 人工确认"，不适合批量写入。
2. **重启生效**：除 `DebugModeControl`、`TerminalType`、`BootTypeOrder0~4` 外，其余项均 `ResetRequired=true`，PATCH 后进入 `Bios/Settings`（Pending），**掉电重启后才生效**。
3. **依赖关系真实存在**：`cTDP` 依赖 `cTDPControl=Manual`；`MemoryClockSpeed` 依赖 `Overclock=Enabled`；RTC 三个时间项依赖 `RTCWakeupControl=Fixed Time`；`ApplicationProfileConfiguration` 非 `Manual Mode` 时会覆盖手工调的单项。

---

## 1. 启动（Boot）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `BootType` | 启动模式。本机固件只暴露 UEFI，无 Legacy/CSM | UEFIBoot（UEFIBoot → UEFIBoot） | — | 低 | 唯一取值，写入等于空操作 |
| `QuietBoot` | 开机是否隐藏 POST 细节（只显示厂商 Logo）。排障时需要看到自检信息就关掉 | Disabled / Enabled（Enabled → Enabled） | — | 低 | 关掉后自检信息可见，启动观感变慢但更易排障 |
| `BootDeviceSortType` | 启动设备排序规则。`Fixed`=按接口固定优先级（SATA > RAID/SAS HBA > PCIe NVMe；网络按 PCIe Bus 号，越小越前）；`Dynamic`=按用户在启动菜单里排的顺序 | Fixed Mode / Dynamic Mode（Dynamic Mode → Dynamic Mode） | — | 中 | 批量部署想"设备增减不影响顺序"用 Fixed；想精细控制用 Dynamic |
| `EFIInternalShellBoot` | 是否允许进入内置 UEFI Shell。维护刷固件时需要，安全加固时应关 | Disabled / Enabled（Disabled → Disabled） | P5 关闭 | 中 | 开启后可在无 OS 时执行 EFI 工具，也是绕过 OS 的入口 |
| `BootTypeOrder0` | 第 1 类启动设备 | USBDrive / HardDiskDrive / PXE / DVDROMDrive / Others（空 → HardDiskDrive） | P0=HardDiskDrive | 中 | `[H]` `[NR]` 无 `Disabled` 取值，5 项需成组表达顺序 |
| `BootTypeOrder1` | 第 2 类启动设备 | 同上（空 → USBDrive） | P0=PXE | 中 | `[H]` `[NR]` 与 H3C 的 `BootOrder1` 命名不同，`USBDrive` 是独立值 |
| `BootTypeOrder2` | 第 3 类启动设备 | 同上（空 → PXE） | P0=USBDrive | 中 | `[H]` `[NR]` |
| `BootTypeOrder3` | 第 4 类启动设备 | 同上（空 → DVDROMDrive） | —（保持 DVDROMDrive） | 中 | `[H]` `[NR]` |
| `BootTypeOrder4` | 第 5 类启动设备 | 同上（空 → Others） | —（保持 Others） | 中 | `[H]` `[NR]` |

---

## 2. 高级（Advanced）

### 2.1 顶层

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `VGASelect` | 板载 VGA 与外插显卡的优先级。装 GPU 后想用外插卡输出显示时改 `External First` | Onboard and External,External First / Onboard and External,Onboard First / Onboard or External,External First（Onboard and External,Onboard First → 同） | — | 中 | `Onboard or External` 表示二者只保留一个 |
| `DynamicPowerManage` | CPU 动态功耗调节（海光专有 tuning）。开启后按负载动态调功耗 | Disabled / Enabled（Disabled → Disabled） | P3 可选 | 中 | `[H]` 节能场景可开，性能基线保持关闭 |
| `SpreadSpectrumClock` | 时钟扩频，降低 EMI 辐射，代价是频率精度与峰值性能 | Enabled / Disabled（Disabled → Disabled） | — | 中 | `[H]` 性能/基准测试场景必须关闭 |
| `ApplicationProfileConfiguration` | **一键应用档位**：按业务场景整体套用一批 BIOS 参数的预设组合 | Manual Mode / BIOS Default Mode / Balanced Mode / Power Efficiency Mode / High Performance Mode / Virtualization Mode（Manual Mode → Manual Mode） | — （改动前先切 Manual） | 高 | 非 Manual 时会覆盖手工单项；P1/P2/P3 可作为"整机档位"一键下发 |

### 2.2 BMC 配置（BIOS 侧）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `WaitforBMC` | AC 上电后 BIOS 等待 BMC 就绪（最长 130 秒）。BMC 启动慢时避免 BIOS 抢跑导致带外信息缺失；关闭可缩短启动时间 | Enabled / Disabled（Enabled → Enabled） | — | 低 | `[H]` 关闭有概率导致 BMC 侧 POST 信息缺失 |
| `TimeZoneUTCOffset` | 6 字符时区偏移，如 `+08:00`；`0x7FFF`=把 BIOS 时间当本地时间 | 6 位字符串（0x7FFF → 0x7FFF） | 中国区可设 `+08:00` | 中 | 与 `BMCTimeSyncMode` 配套，决定 BMC 收到的时间基准 |
| `BMCTimeSyncMode` | BMC 与 BIOS 时间不一致时的同步方式（本地时间/UTC） | Local Time / UTC（Local Time → Local Time） | — | 低 | 与上一项同时改，否则时区叠加会偏 8 小时 |

### 2.3 串口重定向（Console Redirection）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `SetConsoleOutputMode` | 串口控制台文本分辨率，决定 SOL 下显示行数 | 80 x 25 / 100 x 31 / 128 x 40 / Auto（Auto → Auto） | — | 低 | `[H]` |
| `ConsoleRedirection` | 串口重定向（SOL）总开关，无显卡远程运维的基础 | Enabled / Disabled（Enabled → Enabled） | P0=Enabled | 中 | 注册表有 10 条同名条目（COM0~COM9 共用），当前值只有一个，判定"一次 PATCH 是否全端口生效"需真机验证 |
| `WindowsEmergencyManagementServicesEMSConsoleRedirection` | Windows EMS 串口重定向，仅 Windows 蓝屏/启动阶段排障用 | Enabled / Disabled（Disabled → Disabled） | — | 低 | 与 SOL 同时开会抢占串口 |
| `TerminalType` | 终端仿真类型。本机只有 `VT100+` 与 `VT-UTF8`，**没有纯 VT100/ANSI** | VT100+ / VT-UTF8（VT-UTF8 → VT-UTF8） | P0 视需求定 | 低 | `[NR]` 重名 10 条；H3C 基线要的 `VT100` 在本机不存在，只能落到 `VT100+` |
| `Bitspersecond` | 串口波特率 | 9600 / 115200（115200 → 115200） | P0=115200 | 低 | 重名 10 条 |
| `DataBits` | 数据位 | 8（8 → 8） | — | 低 | `[G]` 取值唯一 |
| `Parity` | 校验位 | None（None → None） | — | 低 | `[G]` 取值唯一 |
| `StopBits` | 停止位 | 1（1 → 1） | — | 低 | `[G]` 取值唯一 |
| `FlowControl` | 流控 | None（None → None） | — | 低 | `[G]` 取值唯一 |

### 2.4 调试模式

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `DebugModeControl` | BIOS 串口调试日志开关，定位 POST/固件问题用 | Normal / Debug（Normal → Normal） | P6=Debug（仅排障） | 高 | `[NR]` 开启后日志量大、启动变慢 |
| `DEBUGMODE` | 调试模式位掩码（厂商内部编码） | 整数 0~4294967295（3221225479 → 3221225479） | 禁 | 高 | `[H]` 位掩码无语义文档，误改可能无输出或异常 |
| `DEBUGLEVEL` | 调试等级位掩码 | 整数 0~4294967295（2147483718 → 2147483718） | 禁 | 高 | `[H]` 同上 |

### 2.5 网络栈与 PXE/HTTP Boot

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `NetworkStack` | UEFI 网络协议栈总开关。关闭后 PXE/HTTP Boot 全部不可用 | Disabled / Enabled（Enabled → Enabled） | P0=Enabled | 中 | 关掉可减少攻击面，但批量装机场景必须开 |
| `IPv4PXESupport` | IPv4 PXE 启动支持 | Disabled / Enabled（Enabled → Enabled） | P0=Enabled | 低 | PXE 复合项之一 |
| `Ipv4HTTPSupport` | IPv4 HTTP(S) Boot 支持（走 HTTP 拉镜像，不依赖 TFTP） | Disabled / Enabled（Enabled → Enabled） | — | 低 | 大规模部署可替代 PXE |
| `IPv6PXESupport` | IPv6 PXE 启动支持 | Disabled / Enabled（Enabled → Enabled） | — | 低 | 纯 IPv4 环境可关 |
| `Ipv6HTTPSupport` | IPv6 HTTP(S) Boot 支持 | Disabled / Enabled（Enabled → Enabled） | — | 低 | 同上 |
| `PXEBootWaitTime` | PXE 启动时按 ESC 中止的等待秒数，给人工"改本地启动"的窗口 | 0~5（0 → 0） | — | 中 | 设为 0 时无中止窗口，网卡链路异常会反复进 PXE |
| `PXERetryCount` | PXE 重试次数；0=不重试，65535=无限重试 | 0~65535（3 → 3） | — | 中 | 无限重试在 DHCP 不可达时会"卡启动" |
| `MediaDetectCount` | 网络启动时检测介质存在性的次数 | 1~50（1 → 1） | — | 低 | 链路慢可适当加大 |

### 2.6 PCIe 配置

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `Above4GB` | 4GB 以上 MMIO 解码。大 BAR 设备（GPU、大容量 NVMe）必须开启才能分配地址 | Enabled / Disabled / Specific Mode（Enabled → Enabled） | P2=Enabled | 高 | 关闭会导致部分设备无法识别或 BAR 分配失败；`Specific Mode` 仅对特定设备列表优化 |
| `ResizableBar` | 可调整 BAR，一次性映射整块显存，提升 GPU 访问效率 | Enabled / Disabled（Enabled → Enabled） | P2=Enabled | 中 | 依赖 `Above4GB=Enabled`，否则资源冲突 |
| `GlobalSRIOVSupport` | 全局 SR-IOV 开关，虚拟化直通网卡/设备的前提 | Enabled / Disabled（Enabled → Enabled） | P0/P2=Enabled | 中 | 帮助文本提到 `Per-Port`，但本机允许值只有 Enabled/Disabled |
| `ReserveBusesforSRIOVDevice` | SR-IOV 关闭时也为 VF 预留总线号 | Enabled / Disabled（Disabled → Disabled） | — | 中 | `[H]` VF 数量大导致总线不足时才开 |
| `GlobalCTOValueSetting` | PCIe 完成超时（CTO）全局档位 | 50us-50ms ~ 17s-64s / Per-Port（65ms-210ms → 65ms-210ms） | — | 中 | `[H]` 慢设备/长链路误报 AER 超时可放宽 |
| `LinkTrainingRetry` | 链路训练失败后的重试次数 | Disabled / 2 / 3 / 5（Disabled → Disabled） | — | 中 | `[H]` 背板信号差的机型可设 2~5 |
| `LinkTrainingTimeoutuS` | 链路训练轮询超时（微秒） | 10~10000（1000 → 1000） | — | 低 | `[H]` |
| `PCIBusesNumberofSystem` | 系统可分配的 PCI 总线号数量 | 128Bus / 256Bus（128Bus → 128Bus） | — | 中 | `[H]` 多卡/多 VF 场景总线不足时改 256 |
| `DLFeature` | 设备 DL（Data Link）特性总开关，按端口可细分 | Disabled / Enabled / Per-Port（Enabled → Enabled） | — | 中 | `[H]` 具体语义以厂商定义为准，非排障不要改 |

### 2.7 PCIe UEFI 驱动策略（含板载网卡 / HBA）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `OptionROMNetwork` | 网络类设备 UEFI OpROM 是否加载。关闭可加快启动、消除不需要的 PXE 提示 | Do not launch / UEFI（UEFI → UEFI） | — | 中 | `[H]` 关掉后 PXE 启动不可用 |
| `OptionROMStorage` | 存储类设备 UEFI OpROM 是否加载 | Do not launch / UEFI（UEFI → UEFI） | — | 中 | `[H]` 关掉后 HBA/RAID 引导与配置界面不可用 |
| `OptionROMOtherPCIDevices` | 其它 PCI 设备的 OpROM 策略 | Do not launch / UEFI（UEFI → UEFI） | P5 可选关闭 | 中 | `[H]` 安全加固可关，减少非必要固件执行 |
| `B04D00NetSwiftWX1860A22port1GRJ45NIC` | 板载网卡（Net-Swift WX1860A2 双口 1G RJ45，00:04:00:00）使能 | Disabled / Enabled（Enabled → Enabled） | — | 中 | 不用板载网卡时可禁用，减少启动枚举 |
| `B04D00F00OptionRom` | 板载网卡 0 口的 UEFI 驱动策略；`Auto`=跟随"网络类"策略 | Do not launch / UEFI / Auto（Auto → Auto） | — | 低 | 仅在该网口需要独立 PXE 策略时改 |
| `B04D00F01OptionRom` | 板载网卡 1 口的 UEFI 驱动策略 | 同上（Auto → Auto） | — | 低 | 同上 |
| `B04D00SRIOVSupport` | 板载网卡按设备的 SR-IOV 开关，**仅当 Global=Per-Port 时生效**（本机 Global 无该取值，实际为无效项） | Disabled / Enabled（Enabled → Enabled） | — | 低 | 语义受限，不建议纳入写入 |
| `B01D00LD223018iTriModeHBA` | 三模 HBA（LD 2230-18i，Slot2，00:01:00:00）使能 | Disabled / Enabled（Enabled → Enabled） | — | 高 | 禁用后该卡下所有硬盘不可见，可能直接导致系统起不来 |
| `B01D00F00OptionRom` | HBA 功能 0 的 UEFI 驱动策略 | Do not launch / UEFI / Auto（Auto → Auto） | — | 中 | 关闭后 HBA 引导/配置界面不可用 |
| `B01D00F01OptionRom` | HBA 功能 1 的 UEFI 驱动策略 | 同上（Auto → Auto） | — | 中 | 同上 |

### 2.8 RTC 定时唤醒

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `RTCWakeupControl` | 定时唤醒（S5 关机状态下按 RTC 开机）。运维定时开机/夜间批处理用 | Disabled / Dynamic Time / Fixed Time（Disabled → Disabled） | — | 中 | `Fixed Time`=按下方时/分/秒；`Dynamic Time`=当前时间+N 分钟 |
| `RTCWakeupHour` | 固定唤醒小时 | 0~23（0 → 0） | 随控制项 | 低 | `[H]` 仅 Fixed Time 生效 |
| `RTCWakeupMinute` | 固定唤醒分钟 | 0~59（0 → 0） | 随控制项 | 低 | `[H]` |
| `RTCWakeupSecond` | 固定唤醒秒 | 0~59（0 → 0） | 随控制项 | 低 | `[H]` |
| `RTCDynamicWakeupMinute` | 动态唤醒的"当前时间+N 分钟"，N=1~5 | 1~5（1 → 1） | 随控制项 | 低 | `[H]` 仅 Dynamic Time 生效 |

### 2.9 SATA / USB

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `SMARTSelfTest` | POST 阶段对所有硬盘做 SMART 自检，提前暴露坏盘，代价是拖慢每次启动 | Disabled / Enabled（Enabled → Enabled） | — | 中 | 频繁重启的压测环境可关；生产建议保留 |
| `VolatileWriteCache` | SATA 设备易失写缓存。开启=性能好、掉电可能丢缓存数据；关闭=更保守 | Enabled / Disabled（Enabled → Enabled） | — | 中 | 数据库等对掉电一致性敏感的业务可关闭 |
| `SATAHotPlugModeSelect` | SATA 热插拔模式 | Enabled / Disabled（Enabled → Enabled） | — | 中 | 关闭后在线换盘/热插拔不可用 |
| `USBRemovableDisk` | BIOS 阶段 U 盘的读写能力（不只是启动） | Disabled / Enabled（Enabled → Enabled） | P5 可关闭 | 中 | 安全加固禁止 U 盘读写时关闭；关闭后无法用 U 盘刷 BIOS |

---

## 3. 芯片组（Chipset）

### 3.1 核心通用选项（CORECommonOptions）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `CorePerformanceBoost` | 核心性能加速（CPB，相当于自动超频）。`Auto`=开启，本机无 `Enabled` | Disabled / Auto（Auto → Auto） | P0=Auto | 中 | 需求要"开启"时写 `Auto`，写 `Enabled` 会 400 |
| `CPUCstateControl` | 核心 C-state（空闲睡眠）。关闭降低唤醒延迟，代价是功耗上升 | Disabled / Auto（Disabled → Disabled） | P0=Disabled；P3=Auto | 中 | H3C 基线即"关闭 C-state" |
| `SMTControl` | 同时多线程（超线程）。`Disabled`=1 线程/核 | Disabled / Enabled（Enabled → Enabled） | P0=Enabled | 中 | 关闭后逻辑核数减半，影响虚拟化密度 |
| `CoreBistHaltControl` | 核心自检（BIST）失败时：`Enabled`=停机报错；`Disabled`=跳过坏核继续启动 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 可用性优先保持 Auto；排障想看坏核可 Enabled |
| `RDSEEDandRDRANDControl` | 硬件随机数指令（RDSEED/RDRAND） | Disabled / Enabled / Auto（Auto → Auto） | P0=Enabled | 低 | `Auto` 即默认启用；合规检查按 Enabled 核对时需注意等价性 |
| `SMEEControl` | AMD SME 安全内存加密使能（需 OS/内核支持） | Disabled / Enabled（Enabled → Enabled） | — | 高 | 关闭后内存明文，安全合规场景不可关 |
| `MMIOLimitBitSet` | 4GB 以上 MMIO 地址位数上限（43/44/45 bit） | 43BIT / 44BIT / 45BIT（43BIT → 43BIT） | — | 高 | 多 GPU/大 BAR 设备地址不够时提到 45BIT |
| `SVMControl` | AMD 安全虚拟机（虚拟化指令集） | Disabled / Enabled（Enabled → Enabled） | P0=Enabled | 中 | 关闭后无法跑 KVM/Hyper-V |
| `LocalAPICMode` | 本地 APIC 模式。逻辑核数 >255 必须 x2APIC | xAPIC / x2APIC / Auto（Auto → Auto） | — | 高 | 老 OS/老驱动可能只支持 xAPIC，误改会无法启动 |
| `CoreWatchdogControl` | 核心看门狗（卡死检测/复位） | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 保持 Auto |
| `TPCMControl` | 可信平台控制模块（国密 TCM）使能 | Disabled / Enabled / Auto（Enabled → Enabled） | P5=Enabled | 高 | 未装 TPCM 模块的机器开启可能报错，需按整机配置 |
| `PspSecureFirmwareControl` | PSP 安全固件校验（平台安全处理器固件签名/度量） | Disabled / Enabled / Auto（Enabled → Enabled） | P5=Enabled | 高 | 关闭降低安全等级，不建议改 |
| `FixPState` | 锁定最低 P-State。`P0`=锁最高性能档（不降频）；`Disabled`=允许 P0/P1/P2 动态切换 | Disabled / P0 / P1 / P2（P0 → P0） | P1=P0 | 高 | 锁 P0 后功耗与温度上升，需确认散热余量 |

### 3.2 降核与预取

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `Downcorecontrol` | 每个 CDD 保留的核心数（2~7），用于降功耗、按许可降核或屏蔽坏核 | 2/3/4/5/6/7 (per CDD) / Auto（Auto → Auto） | — | 高 | 首次改动后必须**断电重启（power cycle）**才生效，且不可逆感很强 |
| `L1StreamHWPrefetcher` | L1 流式硬件预取。顺序访存场景开启提升带宽；随机访存/数据库场景关闭有时更稳 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 性能调优项，无实测数据不要动 |
| `L2StreamHWPrefetcher` | L2 流式硬件预取 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 同上 |

### 3.3 数据互联（DFCommonOptions）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `NUMAMode` | NUMA 开关。开启后每个 Socket/Die 是独立 NUMA 节点，数据库/虚拟化可按亲和调度；关闭=单节点视图 | Disabled / Enabled（Enabled → Enabled） | P1/P2=Enabled | 高 | 关闭会改变内存延迟/带宽特征，老 OS 兼容场景才关 |
| `CC6memoryregionencryption` | CC6 保存/恢复内存区是否加密 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 与 SME/TSME 联动，保持 Auto |
| `Locationofprivatememoryregions` | PSP/SMU/CC6 私有内存放在 DRAM 顶部还是分散 | Distributed / Consolidated / Auto（Auto → Auto） | — | 高 | 分散要求每个 Die 都插内存，否则自动回落到顶部 |
| `MemoryInterleaving` | 内存交织粒度：`None`/`Channel`/`Die`/`Socket`/`Portion Die`/`Auto`。决定跨通道/跨 Die/跨 Socket 的带宽与 NUMA 粒度 | 见左（Auto → Auto） | P0=Socket（常规）/ Die（MongoDB） | 高 | 选中值不满足内存条数要求时会被忽略（帮助文本明示） |
| `MemoryInterleavingSize` | 交织大小。**本机允许值只有 256B/512B/Auto，无 2KB** | 256 Bytes / 512 Bytes / Auto（Auto → Auto） | — | 中 | H3C 的 Die 三件套（2KB + 信道哈希禁用）在本机不成立 |
| `MCABankControl` | MCA Bank 呈现模式（Normal/Legacy） | Normal Mode / Legacy Mode / Auto（Auto → Auto） | — | 中 | 老 OS 或老诊断工具只认 Legacy 时可临时切 |
| `DFCstateControl` | 数据互联（Infinity Fabric）C-state。关闭=低延迟高功耗 | Disabled / Enabled / Auto（Disabled → Disabled） | P1=Disabled；P3=Enabled | 中 | 延迟敏感业务保持关闭 |

### 3.4 内存控制器（UMC）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `PowerDownEnable` | DDR Power Down（空闲时进入低功耗态），代价是访问延迟 | Disabled / Enabled / Auto（Auto → Auto） | — （P1 可 Disabled） | 中 | 延迟敏感场景关闭 |
| `Overclock` | 内存超频总开关 | Auto / Enabled（Auto → Auto） | — | 高 | 生产环境不要开；开启后才能改 `MemoryClockSpeed` |
| `MemoryClockSpeed` | 内存频率档位 | Auto / 3200~5200 MT/s（Auto → Auto） | 禁 | 高 | `[H]` 超频项，误设可能无法点亮 |
| `TSME` | 透明安全内存加密（无需 OS 支持） | Disabled / Enabled / Auto（Auto → Auto） | P5=Enabled | 高 | 与 `SMEEControl` 叠加；开启有少量带宽开销 |
| `DataScramble` | 数据/地址加扰，增加物理探测与 Rowhammer 类攻击难度 | Enabled / Disabled / Auto（Auto → Auto） | — | 中 | 保持 Auto，关闭仅为极致性能排查 |
| `ChipselectInterleaving` | 片选级交织，提升单通道内带宽 | Disabled / Auto（Auto → Auto） | — | 中 | 保持 Auto |
| `BankGroupSwap` | Bank Group 交换，影响特定访存模式的命中率 | Enabled / Disabled / Auto（Auto → Auto） | — | 中 | 保持 Auto |
| `AddressHashBank` | Bank 地址哈希 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | `[H]` 内存性能调优项 |
| `AddressHashCS` | Chip Select 地址哈希 | Auto / Enabled / Disabled（Auto → Auto） | — | 中 | `[H]` 同上 |

### 3.5 RAS（可靠性）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `FaultCoreIsolationValidation` | 故障核隔离校验（验证隔离逻辑是否生效） | Enabled / Disabled（Disabled → Disabled） | — | 中 | 研发/验证场景用，生产保持关闭 |
| `DataPoisoning` | 数据中毒：不可纠正错误时标记数据为"毒"，防止脏数据被继续使用 | Disabled / Enabled / Auto（Auto → Auto） | P4=Enabled | 中 | 需 ECC 与固件协同，保持 Auto/Enabled |
| `PostPackageRepairEnable` | PPR 封装后修复：启动时尝试修复失效内存行，减少换条 | Enabled / Disabled（Disabled → Disabled） | P4=Enabled | 中 | 会略微延长启动时间 |
| `SDDC1` | SDDC+1，单设备数据纠正增强（可纠正整颗 DRAM 器件失效） | Enabled / Disabled / Manual（Disabled → Disabled） | P4=Enabled | 中 | 依赖内存颗粒组织（x4），不满足时可能无效 |
| `DRAMECCSymbolSize` | ECC 符号大小（x4/x8） | x4 / x8 / Auto（Auto → Auto） | — | 高 | 与内存颗粒绑定，误设可能无法纠错 |
| `DRAMECCEnable` | DRAM ECC 总开关 | Disabled / Enabled / Auto（Auto → Auto） | P4=Enabled | 高 | 关闭 ECC 会导致内存错误不可纠正 |

### 3.6 错误管理（ErrorManagement）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `PlatformFirstErrorHandling` | PFEH，平台优先处理错误（再由 OS 介入） | Disabled / Enabled（Enabled → Enabled） | — | 中 | 与 OS 侧错误处理策略联动 |
| `MemoryCEAccumulationThreshold` | 内存可纠正错误（CE）累积到多少条触发告警 | 1~65534（60000 → 60000） | P4 保持 | 中 | 阈值过低会告警风暴 |
| `MemoryLeakyBucketInterval` | 内存 CE 泄漏桶窗口（小时），0=禁用 | 0~24（1 → 1） | — | 中 | 控制"单位时间内的 CE 计数" |
| `SeparateDIMMECCLog` | 内存 ECC 日志只给 BMC，还是 BMC+OS 都给 | Disabled / Enabled（Enabled → Enabled） | — | 中 | `[H]` 排查 OS 侧内存错误时可 Disabled |
| `MemoryDQErrorAction` | 内存 DQ（数据质量）错误时挂起还是忽略 | Do Nothing / Hang Action（Do Nothing → Do Nothing） | — | 高 | 生产不要改 Hang |
| `MCAErrorThresholdCount` | MCA 错误阈值，0=禁用 | 0 / 1 / 4 / 16 / 128 / 1024（16 → 16） | — | 中 | 与上面的 CE 阈值共同决定上报节奏 |
| `PCIeCorrectedErrorThreshold` | PCIe 可纠正错误阈值 | 1~65535（5000 → 5000） | — | 中 | 链路质量差时误报多，可适当调高 |
| `PcieLeakyBucketInterval` | PCIe 泄漏桶窗口（小时），0=禁用 | 0~24（1 → 1） | — | 中 | — |
| `PcieLeakyBucketDropOutCnt` | 每个窗口丢弃的 PCIe CE 数量 | 1~65535（200 → 200） | — | 中 | — |
| `SeparateAERLog` | AER 日志只给 BMC 还是 BMC+OS | Disabled / Enabled（Enabled → Enabled） | — | 中 | `[H]` OS 侧要看 AER 时改 Disabled |
| `OSNativeAERSupport` | OS 原生 AER 支持（OS 层 PCIe 错误处理/诊断） | Enabled / Disabled（Enabled → Enabled） | — | 中 | Linux `aer` 驱动依赖此项 |
| `CpuValidateDFxFeature` | CPU DFx 校验特性（研发/诊断） | Enabled / Disabled（Disabled → Disabled） | — | 高 | `[H]` 生产保持关闭 |

### 3.7 NBIO（IO 与 PCIe 通用）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `IOMMU` | IO 内存管理单元，设备直通/SR-IOV 的前提。帮助文本注明：>256 核时关闭 IOMMU 会导致 OS 侧 x2APIC 被禁用 | Disabled / Enabled / Auto（Enabled → Enabled） | P0/P2=Enabled | 高 | 关闭后 GPU/网卡直通不可用 |
| `cTDPControl` | cTDP 控制方式：Auto=用 CPU 熔丝值；Manual=用户指定瓦数 | Manual / Auto（Auto → Auto） | — （P1 限功耗时 Manual） | 高 | 改 `cTDP` 前必须先置 Manual |
| `cTDP` | 自定义 TDP 瓦数，0=无效 | 0~4294967295（0 → 0） | 禁 | 高 | `[H]` 需按机型散热能力给值，给错会降频或过热 |
| `TDPBoost` | 按运行环境动态调整 TDP，平衡功耗与散热 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 保持 Auto |
| `PCIeMaxPayloadSize` | PCIe 最大负载大小。大包提升吞吐，但要求全链路一致 | Auto / 128 / 256 / 512 Bytes（Auto → Auto） | — | 高 | `[H]` 不匹配会降级或链路异常，非调优不要动 |

### 3.8 热插拔标志（HotPlugflags）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `IgnoreSideband` | 忽略边带信号（解决部分背板边带异常导致的热插拔误报） | Disabled / Enabled / Auto（Disabled → Disabled） | — | 高 | 平台变通项，非厂商指导不要改 |
| `DisableL1wa` | 关闭 L1 变通（workaround） | Disabled / Enabled / Auto（Disabled → Disabled） | — | 高 | 同上 |
| `DisableBridgeDis` | 不依据边带更新 BridgeDis | Disabled / Enabled / Auto（Disabled → Disabled） | — | 高 | 同上 |
| `DisableirqPolling` | HPC 保持根端口 IRQ 直到 DL_Active | Disabled / Enabled / Auto（Disabled → Disabled） | — | 高 | 同上 |
| `IRQSetsBridgeDis` | BridgeDis 仅跟随 DL_Active | Disabled / Enabled / Auto（Disabled → Disabled） | — | 高 | 同上 |
| `PCIeHotplugSupport` | PCIe 热插拔总开关 | Disabled / Enabled / Auto（Enabled → Enabled） | — | 中 | 需热插拔的机型保持 Enabled |

---

## 4. 海光 CBS（HYGONCBS）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `SATAController0` | SATA 控制器 0 使能 | Disabled / Enabled / Auto（Auto → Auto） | — | 中 | 与 `SATAController1~3` 同组 |
| `SATAController1` | SATA 控制器 1 | 同上（Auto → Auto） | — | 中 | `[H]` |
| `SATAController2` | SATA 控制器 2 | 同上（Auto → Auto） | — | 中 | `[H]` |
| `SATAController3` | SATA 控制器 3 | 同上（Auto → Auto） | — | 中 | `[H]` |
| `HygonHBLControl` | 海光 HBL 调试链路使能（研发调试用） | Disabled / Enabled（Disabled → Disabled） | P6 可选 | 高 | 生产必须关闭 |
| `HygonHBLDebugDieType` | HBL 调试目标 Die 类型 | IOD / Full IOD / CDD（CDD → CDD） | 禁 | 高 | `[H]` 依赖 HBL |
| `HygonHBLDebugSOCKETID` | HBL 目标 Socket | SOCKET ID 0~7（0 → 0） | 禁 | 高 | `[H]` |
| `HygonHBLDebugIODID` | HBL 目标 IOD | IOD ID 0~3（0 → 0） | 禁 | 高 | `[H]` |
| `HygonHBLDebugCDDID` | HBL 目标 CDD | CDD ID 0/1/2/4/5/6（0 → 0） | 禁 | 高 | `[H]` |
| `HygonPSPLOGCATEGORY` | PSP 日志类别（全开/全关/UMC/DF/HSIO） | All Disable / All Enable / UMC / DF / HSIO（All Enable → All Enable） | 禁 | 高 | `[H]` 日志开关，排障时人工调 |
| `HygonPSPLOGLEVEL` | PSP 日志等级 | Error / Warn / Info / Debug（Debug → Debug） | 禁 | 高 | `[H]` |
| `SerialPortSelect` | 串口（UART）选择与使能 | Disabled / Uart 0 Enable / Uart 1 Enable（Uart 0 → Uart 0） | — | 中 | `[H]` 改串口控制台物理口时用 |

---

## 5. 安全（Security）

| 属性 | 含义 / 解决的问题 | 允许值（默认 → 当前） | 建议 | 风险 | 备注 |
|---|---|---|---|---|---|
| `PasswordUnlockTime` | BIOS 密码连续错误后的锁定时长（秒），0=禁用 | 0~36000（8 → 8） | P5 保持/加大 | 低 | 防暴力破解 |
| `ScreenLockTime` | BIOS 设置界面无操作自动锁屏 | Disabled / 1~45 分钟 / 1~5 小时（Disabled → Disabled） | P5=5 minutes | 低 | 机房物理安全场景 |
| `SecureFlash` | 仅允许签名 ROM 通过工具刷写 | Enabled / Disabled（Disabled → Disabled） | — | 高 | `[G]` 界面置灰；开启后未签名刷写工具会失败，改动前必须确认刷写链 |
| `OptionROM` | 安全启动违规时，Option ROM 类镜像的执行策略 | Always Execute / Always Deny / Deny execute（Always Execute → Always Execute） | — | 高 | `[H]` Secure Boot 策略项，误改会导致卡起不来 |
| `RemovableMedia` | 安全启动违规时，可移动介质镜像的执行策略 | Always Execute / Always Deny / Deny execute（Deny execute → Deny execute） | — | 高 | `[H]` 同上 |
| `FixedMedia` | 安全启动违规时，固定介质（硬盘）镜像的执行策略 | Always Execute / Always Deny / Deny execute（Deny execute → Deny execute） | — | 高 | `[H]` 同上 |

---

## 6. 场景档位建议（P0~P6）

> 档位只是"一组建议目标值"，不是强制策略。实际下发仍以用户在 CLI/GUI 里给出的目标值为准。

| 档位 | 目标 | 主要项 |
|---|---|---|
| **P0 基线合规** | 对齐现有 26 项语义需求 | `IOMMU`、`SMTControl`、`SVMControl`、`RDSEEDandRDRANDControl`、`CPUCstateControl=Disabled`、`CorePerformanceBoost=Auto`、`MemoryInterleaving=Socket/Die`、`GlobalSRIOVSupport`、`NetworkStack`+`IPv4PXESupport`、`ConsoleRedirection`、`Bitspersecond=115200`、`BootTypeOrder0~2` |
| **P1 高性能（数据库/HPC）** | 降延迟、稳频率 | `FixPState=P0`、`DFCstateControl=Disabled`、`CPUCstateControl=Disabled`、`NUMAMode=Enabled`、`PowerDownEnable=Disabled`、预取保持 Auto、`TDPBoost=Auto` |
| **P2 虚拟化/云** | 直通与密度 | `IOMMU`、`SVMControl`、`SMTControl`、`GlobalSRIOVSupport`、`Above4GB`、`ResizableBar`、`NUMAMode=Enabled`、必要时 `MMIOLimitBitSet=45BIT`、`PCIBusesNumberofSystem=256Bus` |
| **P3 节能** | 降功耗 | `ApplicationProfileConfiguration=Power Efficiency Mode`、`CPUCstateControl=Auto`、`DFCstateControl=Auto/Enabled`、`PowerDownEnable=Auto`、`DynamicPowerManage=Enabled` |
| **P4 RAS 运维** | 错误可纠正、可观测 | `DRAMECCEnable=Enabled`、`SDDC1=Enabled`、`DataPoisoning=Enabled`、`PostPackageRepairEnable=Enabled`、`PlatformFirstErrorHandling=Enabled`、`OSNativeAERSupport=Enabled`、阈值项保持默认 |
| **P5 安全加固** | 收缩执行面 | `EFIInternalShellBoot=Disabled`、`USBRemovableDisk=Disabled`、`ScreenLockTime=5 minutes`、`PasswordUnlockTime=8`、`TPCMControl=Enabled`、`TSME=Auto/Enabled`、`OptionROMOtherPCIDevices=Do not launch` |
| **P6 排障/调试** | 采集证据 | `DebugModeControl=Debug`、`SeparateAERLog=Disabled`、`SeparateDIMMECCLog=Disabled`、`SerialPortSelect`、`PXEBootWaitTime` 调大；`HygonHBL*`/`DEBUGMODE`/`DEBUGLEVEL` 仅人工按厂商指导改 |

---

## 7. 与 H3C 基线清单的差异（不能照搬的地方）

| H3C 字段/目标 | 中科可控实际情况 | 处理 |
|---|---|---|
| `AESMode` | 注册表无该属性 | 判"本机不支持" |
| `Memoryinterleaving` / `Memoryinterleavingsize=2 KB` | 字段名为 `MemoryInterleaving`；Size 只有 256B/512B/Auto | 映射到新字段；2KB 目标不成立 |
| `Channelinterleavinghash` | 无该属性 | Die 三件套不成立，判"不可用" |
| `TerminalType=VT100` | 只有 `VT100+` / `VT-UTF8` | 落到 `VT100+`，需业务确认 |
| `DeterminismSlider=Performance` | 无该项，只有 `FixPState=P0` | 语义近似，标"需确认" |
| `XHCIController1enable(Die1)` 等 3 项 | 无 XHCI 控制器属性 | USB 3.0 需求判"不支持" |
| `BootOrder1~4` | `BootTypeOrder0~4`，`USBDrive` 是独立值 | 字段与语义都要重映射 |
| `RDSEEDandRDRANDControl` 允许值 Auto/Enabled | 同为 Auto/Enabled/Disabled | 可直写 Enabled |

---

## 8. 待真机确认清单（影响能否"实测"定性）

1. ~~`PATCH /Bios/Settings` 是否存在、是否需要 `If-Match`~~ **已实测通过**：PATCH 200；必须带 `If-Match: W/"<Settings ETag>"`（弱 ETag 且保留双引号，否则 412）；`QuietBoot` 改 `Disabled` 上电后生效，改回 `Enabled` 重启后复核通过。
2. 54 个 `Hidden=true` 项（尤其 `BootTypeOrder*`、`PCIeMaxPayloadSize`、`AddressHash*`、`OptionROM*`）PATCH 是否被接受、是否真正生效（需上电）。
3. `ConsoleRedirection`/`TerminalType`/`Bitspersecond` 等 10 条重名属性，一次 PATCH 是否作用于全部 COM 口。
4. 注册表 `MemoryInterleaving` 帮助文本提到 1K/2K，但允许值只有 256B/512B/Auto —— 以 PATCH 返回为准。
5. `BootTypeOrder*` 与 BIOS 启动菜单的"启动顺序"界面是否双向同步（避免界面一改就覆盖 API 值）。
6. `ApplicationProfileConfiguration` 非 Manual 时，是否会覆盖同一批次 PATCH 的单项。
7. `PowerCycle` 类项（`Downcorecontrol`）与普通 `ResetRequired` 项的生效边界。
8. 中科可控 BMC 是否提供 Task/Job 资源（写入是同步还是异步），以及写入失败的 `MessageId` 语义。
9. 槽位属性（`B04D00*`/`B01D00*`）的缺项规律：是否只随硬件在位出现、上电后是否补齐。

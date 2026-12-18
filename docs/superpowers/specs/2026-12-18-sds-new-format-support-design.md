# 2026-12-18 sds-log-parser 支持新格式（R4970 G7 / HDM 2.22）日志包 — 设计文档

## 背景与意图（Why）

现有工具（见 `docs/superpowers/specs/2026-11-18-sds-log-parser-design.md`）只认 H3C 旧格式 SDS 包：`static/hardware_info.ini`、`static/firmware_version.ini`、`user/test.csv`、`.sbe`、`event/*.tar.gz`、`sdmmc0p4/log/visible.log`。

2026-12-18 拿到一份 **H3C UniServer R4970 G7**（Phytium S5000C ARM 平台，HDM 2.22.02）的 SDS 包，目录结构与旧格式完全不同。用现工具解析时：事件 0 条、CPU/内存/PCIe/网卡/背板/电源 = 0/0/0/0/0/0，报告几乎为空，却仍输出"未发现异常组件"——这是**数据没解析出来造成的假阴性**，比解析失败更危险。

目标：让同一工具**自动识别并解析这套新格式**，产出与旧格式**同构的四章体检报告**，同时**完全不影响旧格式既有行为**。

## 目标（Goals）

- 同一 CLI：`python sds_parser.py <xxx.sds>`，自动识别新/旧格式，新格式产出四章报告（整机信息 / 硬件健康状态 / 异常详情 / 修复建议）+ AI 材料包。
- 新旧格式并存，旧格式行为与现有 45 项测试**完全不变**。
- 新格式从以下文件还原数据：

| 数据 | 新格式文件 |
| --- | --- |
| 整机（机型/SN/部件号） | `static/FRUInfo.ini`（+`static/board_cfg.ini` 兜底） |
| 固件版本 BIOS/HDM/CPLD | `static/firmware_version.json` |
| CPU | `static/CPUDetailInfo.xml` |
| 内存 | `static/MemoryDetailInfo.xml` |
| PCIe 卡 | `static/pcie_info.ini` |
| 电源 | `static/psu_cfg.ini` |
| 背板 | `static/board_info.ini` |
| 物理盘在位 | `static/storage_disk.ini` |
| 传感器 | `static/sensor_info.ini`（格式与旧一致）+ `user/sdr_elist.txt`（补充） |
| 事件（SEL） | `user/sel_list.txt` |
| 操作日志 | `user/OperateLog.json`、`user/OperateLogNonAuthLog.json` |

- 新 SEL **无严重级别列**，需按关键词推断级别后复用 health 判定。

## 非目标 / 反目标（Non-goals / Anti-goals）

- **不解码 `dump/dump.dup`**：实测为 7.77MB 高熵（≈7.998 bit/byte）私有二进制，换字节序后头部虽是合法 gzip 头但各种方式均无法 inflate，无标准容器可解。报告中对它显式标注"未知/无法解析"，不编造。
- **本期不纳入 `user/sensors.tar`**（嵌套 tar + 45 个 SQLite 时序库）的历史曲线——见"留给实现者/后续增量"。
- 不做 Web/HTML 输出，仍 Markdown。
- **不改 health/report/ai 的对外数据契约与章节标题**（保持旧格式验收锚点字符串不变）。
- 不做自动修复。

## 约束（Constraints）

- 仅 Python 3 标准库（`tarfile`/`json`/`configparser`/`re`/`csv`/`argparse`/`xml.etree`/`html.parser`），Windows/Linux 均可。
- 新格式解析器必须产出与旧格式**同一组 dataclass**（`InventoryData` / `EventRecord` / `SensorReading`），使 `assess_health` / `render_report` / `build_ai_payload` 零改动复用——这是本设计的核心边界。
- 兼容既有 `_FILE_SUFFIXES` / `_locate_files` 机制：新键为**增量**，旧键一律不动。
- 文本编码沿用 UTF-8 → GBK 回退（`read_text_file`）。
- 中文输出。

## 关键事实：扩展边界（来自代码侦察）

扩展只需改两类地方，其余层零改动（最稳）：

1. **文件键→路径映射**：`sds_extract.py` 的 `_FILE_SUFFIXES`（L36）与 `_locate_files`（L108）。`_extract_nested_events`（L89）只处理 `event/*.tar.gz`，新包无该嵌套，不改。
2. **各解析器入口**：`sds_inventory.py::parse_inventory`、`sds_events.py::parse_event_csv/parse_sbe`、`sds_sensors.py::parse_sensors`。新格式在**新增解析函数**中实现，`sds_parser.py::_run` 按格式探测选择。

`assess_health(inv, sensors, events, raid_bp_text)`、`render_report(...)`、`build_ai_payload(...)`、`main` 全部复用。

### 新格式包结构真相（侦察结论）

**文件级替换（旧 → 新）**

| 旧包 | 新包 |
| --- | --- |
| `static/hardware_info.ini`（20KB 全量 INI） | 拆为 `hardwareinfo.xml` + `CPUDetailInfo.xml` + `MemoryDetailInfo.xml`（含 hex 字段） |
| `static/firmware_version.ini` | `static/firmware_version.json` |
| `static/fruinfo.ini`（`[BaseBoard]`） | `static/FRUInfo.ini`（`[Baseboard]`，键名 `Product Product Name` 等，**大小写归一后旧键 `fru_info_ini` 仍能命中**） |
| `static/hdm.json` | `static/bmc.json`（配置字典，非告警） |
| `static/nvme_info.ini` | `static/NVMe_info.txt`（占位 `[NOTE: no NVMe info]`） |
| `user/test.csv`（10 列含 Severity/Suggestion） | `user/sel_list.txt`（6 列**无级别、无建议**） |
| `event/*.tar.gz` + `.sbe` + `visible.log` | 无（改为 `user/OperateLog*.json`） |
| `hdm/pack.info` | `bmc/pack.info`（同格式） |
| — | **新增**：`board_info.ini`、`storage_disk.ini`、`pcie_info.ini`、`psu_cfg.ini`、`sdr_elist.txt`、`sensors.tar`、`devicetree.json`、`raid.json`、PSU 黑盒等 |

**需要十六进制解码的字段（统一 `int(v,16)`）**

| 文件 | 字段 | 原值 → 十进制 | 含义 |
| --- | --- | --- | --- |
| CPUDetailInfo.xml | TotalCores/EnableCores/TotalThreads | 0x30 → 48 | 核/线程 |
| CPUDetailInfo.xml | ProcessorSpeed | 0x834 → 2100 | MHz |
| CPUDetailInfo.xml | TDP | 0x14a → 330 | W |
| MemoryDetailInfo.xml | DIMMSize | 0x8000 → 32768 | 推断 **MB**（→32GB/条，见风险） |
| MemoryDetailInfo.xml | CurFreq/MaxFreq | 0xfa0/0x15e0 → 4000/5600 | MHz |
| hardwareinfo.xml | CPU/Memory/PCIe Max Number | 0x2/0x10/0x8 → 2/16/8 | 槽位数 |

**XML 解析约束**：`MemoryDetailInfo.xml` 为**合法 XML**（`ET` 可解）；`hardwareinfo.xml`、`CPUDetailInfo.xml` 标签名含空格（如 `<CPU Max Number>`、`<CHIP ID>`），`ET` 报 `invalid token`、ConfigParser 报 `MissingSectionHeaderError` → 必须用**容错方案**（正则 `<tag>value</tag>` 或 `html.parser`）。

## 方案设计（How）

### 1. 格式探测（`detect_format`）

新增 `detect_format(files: dict) -> str`：
- 含新格式特征键（`hardwareinfo_xml` / `firmware_version_json` / `sel_list` 任一）→ `"new"`
- 否则含旧格式特征键（`hardware_info_ini` / `event_csv` 任一）→ `"old"`
- 都不含 → 默认 `"old"`（保持兼容回退）

### 2. extract 扩展（`sds_extract.py`，增量为准）

`_FILE_SUFFIXES` 新增键（旧键不动）：

```
hardwareinfo_xml       → static/hardwareinfo.xml
cpu_detail_xml         → static/cpudetailinfo.xml
memory_detail_xml      → static/memorydetailinfo.xml
pcie_info_ini          → static/pcie_info.ini
storage_disk_ini       → static/storage_disk.ini
psu_cfg_ini            → static/psu_cfg.ini
board_info_ini         → static/board_info.ini
firmware_version_json  → static/firmware_version.json
sel_list               → user/sel_list.txt
sdr_elist              → user/sdr_elist.txt
operate_log            → user/operatelog.json
operate_log_auth       → user/operatelognonauthlog.json
```

`_locate_files`（大小写归一后后缀匹配，多命中取最短路径）逻辑不变；新键与旧键路径互不冲突。

**注意（builder check 后补记）**：`_locate_files` 以 `_FILE_SUFFIXES` 全量为键初始化 `files`，故新键会让 `ExtractionResult.files` 的**键集合扩大**。现有 `tests/run_tests.py::test_extract_basic` 断言"精确键集合相等"，需同步更新其 `expected_keys`。**我的决策：更新该断言**，而非另建一套查找机制——旧格式的解析结果与报告输出不变（这是"旧格式零回归"的确切含义）。

### 3. 新增独立模块 `sds_new_formats.py`（我的决策）

承载全部新格式解析，与旧逻辑隔离，降低回归风险。对外只暴露产出同构 dataclass 的函数，内部实现：

- `_hex_int(v)`：`0xNN` → int，非 hex 容错返回原串/None
- `_xml_tolerant_text(path)`：容错读取含空格标签名的 XML（正则 `<tag>value</tag>`；`MemoryDetailInfo.xml` 走 `ET`）
- `parse_new_machine(files) -> dict`：`FRUInfo.ini [Baseboard]` → `{product_name, serial_number, product_part_number, baseboard}`。（`board_cfg.ini` 只含 `Board Type`/`Board Version`，**无 SN/部件号**，故**不作为兜底**——builder check 后修正）
- `parse_new_firmware(files) -> dict`：`firmware_version.json` → `{BIOS(←BIOS), HDM(←BMCP，Firmware Name=HDM), CPLD(←CPLD1 = **V00A**，缺则回退 BMCCPLD)}`。**不取 `BMCCPLD`**（它是 HDM 自身 CPLD=V005，非主板 CPLD；验收要求 `V00A`）
- `parse_new_inventory(files) -> InventoryData`：聚合 CPU / 内存 / PCIe / 电源 / 背板 / 盘在位 / NVMe（占位→空）为同一 `InventoryData`。**状态值归一化**：源里的 `Presence` → `Present`（`sds_health._field_status` 白名单含 `present` 但**不含 `presence`**，不归一会被误判为「异常」，直接违反验收 #8）。归一化在本模块内完成，**不动 `sds_health`**
- `parse_sel_list(path) -> list[EventRecord]`：`记录ID | 日期 | 时间 | 传感器名(#0xNN) | 描述 | Asserted/Deasserted`；`sensor_name` 去 `#0xNN`；`timestamp = 日期+时间`；`source='newsel'`
- `parse_operate_log(files) -> list[EventRecord]`：`OperateLog*.json` → 事件（`source='operate'`），**仅保留"上下电 / 重启 / 硬件变更(replaced)"类**（关键词过滤，避免 1658 条噪音）。`sensor_name` 置空（`_attribute` 返回 None → 归入报告「其他事件」）。**并入主 events 流**（在 `_run` 内 merge），使附录"其他事件/操作日志摘录"与 AI 材料包时间线能看到带外操作上下文
- `parse_sdr_elist(path) -> list[SensorReading]`（可选，补充 `sensor_info.ini`）

### 4. 新 SEL 严重级别推断（模型无级别列）

- 描述含 `fail|fault|error|disabled|missing|lost|loss|critical|not present|degraded` → `Major`
- 描述含 `replaced|inserted|removed|reset|restart|power|boot|button|off|on` 或传感器为 `Button`/`System Boot Initiated`/`Event Logging Disabled` → `Info`
- 默认 → `Info`
- `Deasserted` 行视为恢复类，产出但级别降为 `Info`（避免把恢复当成故障）

### 5. health / report / ai

- **不改**：新解析器产出同构 dataclass，直接复用。
- 若新格式传感器名（`Button`/`System Boot Initiated`/`Power Unit`/`Memory`/`Drive Slot` 等）在样例中造成误报或漏报，允许在 `sds_health.py` 的 `_attribute` 中**增量新增少量映射**（不改旧规则）；先跑样例再决定是否必要（见"留给实现者"）。

### 6. CLI

`_run` 内按 `detect_format` 选择解析路径（new → `sds_new_formats`，old → 现有路径）。新增可选 `--format auto|old|new`（默认 `auto`）便于调试；其余参数不变。

## 验收标准

用新样例 `test-souce-data/log/log-mission-1/210235A4VBN26B0M0001_20261218T131537+0800.sds` 运行：

1. 报告生成成功，四章节齐全，无 Traceback。
2. 整机信息正确：`H3C UniServer R4970 G7`、SN `210235A4VBN26B0M0001`、BIOS `7.60.28`、HDM `2.22.02`、CPLD `V00A`。
3. CPU：2× `Phytium S5000C B-EN48-C`，各 48 核/48 线程，状态 `Present`（源值 `Presence` 归一化）。
4. 内存：16×32GB = 512GB，全部 `Present`（源值 `Presence` 归一化）。
5. PCIe：5 张，Status 全 `Normal`（含 `RAID-LSI-9560`）。
6. 电源：2× `CRPS1300G`，`Present`。
7. 传感器：约 124 条，温度/风扇/电源状态 `ok`。
8. 健康：**无异常组件**（SEL 仅重启/按钮类事件）；温度/风扇/电源不被误报。
9. AI 材料包 `<basename>-ai-facts.md` 落盘。

回归与容错：
- 旧样例：现有 45 项测试全绿，旧报告锚点（`H3C UniServer`/`F23`/`module information not obtained`/`PSU1（电源）`/`状态：异常`/建议含「更换」「换槽」）不变。
- 删掉 `sel_list.txt` → 事件章节标"无事件数据"，仍出报告。
- 传非 tar 文件 → 友好中文报错、退出码非 0。

## 设计决策记录（我的决定，可推翻）

- **扩展边界 = 只改「键映射 + 解析入口」，dataclass 契约不变**（旧格式回归风险最小）。
- **新键为增量加入 `_FILE_SUFFIXES`**，旧键不动。
- **新增独立模块 `sds_new_formats.py` 承载新格式解析**（不与旧逻辑混写），`_run` 按探测分支。
- **不把新格式分支塞进 health/report**：靠同构 dataclass 复用；仅必要时增量新增传感器名映射，不改旧规则。
- **新 SEL 级别由关键词推断**（模型无级别列 + 无 Suggestion 列 → 修复建议走 `_SUGGESTION_RULES` 关键词映射）。
- **sensors.tar 历史时序 / dump.dup / raid.json / devicetree.json / PSU 黑盒 本期不做**（out-of-scope，后续增量）。
- 新增 `--format auto|old|new` 调试开关（默认 `auto`）。

## 决策补记（builder check 后，我的决策，可推翻）

独立 builder 复查提出 5 个"猜错会改计划"的点，分类处理如下：

1. **`_FILE_SUFFIXES` 加新键会让 `test_extract_basic` 的精确键断言失败** → 决策：**更新该断言的 `expected_keys`**（旧格式解析结果/报告不变）。
2. **CPLD 来源矛盾（`BMCCPLD`=V005 vs 验收 V00A）** → 决策：**取 `firmware_version.json['CPLD1']`=V00A** 为 `firmware['CPLD']`，`BMCCPLD` 仅作回退；文档 §3 已修正为笔误。
3. **`Status=Presence` 被 `_field_status` 判「异常」** → 决策：在 `sds_new_formats` 内**归一化 `Presence`→`Present`**，不改 `sds_health`；验收措辞已同步为"源值 Presence 归一化"。
4. **`board_cfg.ini` 被写成整机兜底却无 extract 键** → 决策：**取消该兜底**（该文件无 SN/部件号，无兜底价值）。
5. **OperateLog 事件是否并入主 events** → 决策：**并入（关键词过滤后的子集）**，`sensor_name` 置空归入「其他事件」，用于呈现带外上下电/重启/换件上下文。

已核实无需澄清：探测三键在本样例唯一成立；`sel_list.txt` 6 列格式与设计一致；`sensor_info.ini` 可直接复用 `parse_sensors`；`pcie_info.ini`/`psu_cfg.ini`/`storage_disk.ini`/`board_info.ini` 字段与设计吻合；新 SEL 传感器名经 `_attribute` 大多返回 None，**不会误报异常**。

## 决策补记（最终整支复查后）

- **R12（采纳复查 Important）**：新格式 SEL 的硬盘/电源故障事件传感器名（`Drive Slot / Bay`、`Power Supply`）经 `sds_health._attribute` 前缀匹配返回 None → 事件不参与健康判定，存在**假阴性**风险（与"数据没解析出来造成假阴性"同源）。依 §5 授权，在 `_attribute` **增量新增**少量映射（`drive slot`/`bay`→硬盘、`power supply`/`power unit`→电源、`processor`→CPU、`thermal`→温度），**仅新增、不改旧规则**。这不算违反"health 零改动"（该约束指"不改旧规则"，§5 明确允许增量新增映射）。
- **R13**：OperateLog 过滤关键词去掉裸 `reset`（保留 restart/power-off/power on/poweroff/replaced），避免把 `Reset the configuration to defaults` 等配置类消息误纳入"上下电/重启/换件"。
- **R14**：修 `detect_format` 冗余旧键分支；移除测试未用的 `_FILE_SUFFIXES` 导入；缺 `FRUInfo.ini` 时 `machine['baseboard']` 归 `{}`；`socket_id` 回退分支并入序号保唯一；`operate_log`/`operate_log_auth` 合并去重。

## 风险与不确定性

- **`DIMMSize=0x8000` 单位**：按 MB 解读为 32GB/条（16 槽 × 32GB = 512GB，与部件名 `CXMR...32R...` 吻合）；SMBIOS 另有 bit15 含义可能冲突。需用样例实测确认（若不符则回退）。**已知风险，登记在案。**
- `hardwareinfo.xml` / `CPUDetailInfo.xml` 非标准 XML，容错解析需覆盖 `<tag >value`、多空格、单行多标签等情况。
- 新包 `static/NVMe_info.txt` 为占位、`nic_sfp.txt` 仅表头、`gpu_info.ini` 0 字节 → 对应字段留空，报告标"未知"，不编造。
- 新格式的排他性判定若某包新旧特征键同时命中，以 `new` 优先（新键更专有）。

## 留给实现者（Left to the builder）

- XML 容错解析的具体实现（纯正则 vs `html.parser`）——按 `<标签>值</标签>` 提取，标签名允许含空格。
- `DIMMSize` 单位最终确认方式（样例实测 + 与 `Memory Max Number`、部件名交叉验证）。
- 新传感器名是否需要新增 health 映射：先跑样例，观察是否出现误报/漏报，再决定。
- 报告排版细节（新格式整机信息表的列宽、事件条数上限沿用现有常量）。
- `tests/run_tests.py` 新格式 fixture 的组织方式（建议不依赖外部样例的纯标准库合成 fixture + 一个指向真实新样例的集成用例）。

## 后续增量（本期不做，登记）

- `user/sensors.tar`：嵌套 tar（`r:*`）内 45 个 SQLite（表结构 `ID,CurValue,MinValue,MaxValue,AvgValue,TimeStamp,State,EnergySwitch,EnergyFactor`），可做压测期温度/风扇时序曲线；编号与 `sdr_elist.txt` 的 1 字节传感器号映射关系待确认。
- `static/raid.json`（RAID 配置 + PD 清单）、`static/devicetree.json`（槽位拓扑）、PSU 黑盒（`psu_cfg.ini`/`psu*_blackbox.json`）的结构化呈现。
- `dump/dump.dup` 需 H3C 提供解封装/解密工具后方可解析。

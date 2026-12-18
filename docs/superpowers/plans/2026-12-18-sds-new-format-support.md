# sds-log-parser 支持新格式（R4970 G7 / HDM 2.22）日志包 — 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 `sds-log-parser` 自动识别并解析 H3C R4970 G7 / HDM 2.22 新格式 SDS 包，产出与旧格式同构的四章体检报告，且旧格式行为零回归。

**Architecture:** 在 `sds_extract.py` 增量加入新格式「文件键→路径」映射与 `detect_format`；新增独立模块 `sds_new_formats.py` 承载全部新格式解析，产出与旧格式**同一组 dataclass**（`InventoryData`/`EventRecord`/`SensorReading`）；`sds_parser.py::_run` 按格式探测选择解析路径，`assess_health`/`render_report`/`build_ai_payload` 零改动复用。

**Tech Stack:** Python 3 标准库（`tarfile`/`json`/`configparser`/`re`/`csv`/`argparse`/`xml.etree.ElementTree`/`html.parser`）；无第三方依赖。

**Spec:** `docs/superpowers/specs/2026-12-18-sds-new-format-support-design.md`

## Global Constraints

- 仅 Python 3 标准库，Windows/Linux 均可运行。
- 新格式解析器必须产出**同一组 dataclass**：`InventoryData` / `EventRecord` / `SensorReading`；`sds_health.py` / `sds_report.py` / `sds_ai.py` **零改动**。
- `_FILE_SUFFIXES` 新键为**增量**，旧键一律不动；旧格式报告输出不变。
- 文本编码沿用 `read_text_file`（UTF-8 → GBK → replace 回退）。
- 中文输出；报告章节标题与旧验收锚点字符串保持不变。
- 关键实值（来自真实样例，验收须匹配）：机型 `H3C UniServer R4970 G7`、SN `210235A4VBN26B0M0001`、部件号 `0235A4VB`、BIOS `7.60.28`、HDM `2.22.02`、CPLD `V00A`、CPU `Phytium S5000C B-EN48-C`×2（各 48 核/48 线程）、内存 16×32GB、PCIe 5 张 Status 全 `Normal`、电源 `CRPS1300G`×2。
- 旧格式样例（回归用）：`c:\Users\ganxin01\.trae-cn\attachments\561c8ecb-f478-478c-a9b8-c0e9250fb527_035beacd-9c0e-42d3-93a4-39ccbe348f36_HDM210235A566526AN0000P_20261118.sds`（已解包于 `sds_extract/`）。
- 新格式样例（验收用）：`c:\Users\ganxin01\Documents\trae-work\ServerSystemTest\test-souce-data\log\log-mission-1\210235A4VBN26B0M0001_20261218T131537+0800.sds`。

## Review Focus

下列场景无对应 spec 章节明确约束，但用户最可能撞上，必须在拥有该代码的任务里各加一条测试：

1. **新包缺 `sel_list.txt` / `sensor_info.ini`** → 报告仍生成，事件章节标「无事件数据」、传感器标「未知」，不抛异常。
2. **`hardwareinfo.xml` / `CPUDetailInfo.xml` 标签名含空格**（如 `<CPU Max Number>`）→ 容错解析不崩且字段取值正确。
3. **非十六进制/空值**（如 `0x`、空串、`N/A`）→ `_hex_int` 返回 None 而非抛异常。
4. **新旧特征键同时命中**（合成包）→ `detect_format` 返回 `"new"`；纯旧包仍返回 `"old"`。
5. **状态归一化不误伤**：`Presence`→`Present` 后判「正常」，而 `Normal`/`ok` 也保持「正常」，`Fault` 仍判「异常」。

---

### Task 1: extract 层——新增文件键、格式探测、更新键集合断言

**Files:**
- Modify: `sds-log-parser/sds_extract.py`（`_FILE_SUFFIXES` 常量；新增 `detect_format`）
- Test: `sds-log-parser/tests/run_tests.py`（更新 `test_extract_basic`，新增 `test_detect_format`）

**Interfaces:**
- Produces: `detect_format(files: dict) -> str`（`"new"`/`"old"`）；`ExtractionResult.files` 新增以下键（值可能为 `None`）：
  `hardwareinfo_xml`、`cpu_detail_xml`、`memory_detail_xml`、`pcie_info_ini`、`storage_disk_ini`、`psu_cfg_ini`、`board_info_ini`、`firmware_version_json`、`sel_list`、`sdr_elist`、`operate_log`、`operate_log_auth`。

- [ ] **Step 1: 加失败测试**——在 `tests/run_tests.py` 新增：

```python
def test_detect_format():
    assert detect_format({"hardwareinfo_xml": "x", "cpu_detail_xml": None}) == "new"
    assert detect_format({"event_csv": "x", "sensor_info_ini": "x"}) == "old"
    assert detect_format({"sensor_info_ini": "x"}) == "old"  # 都缺 → 默认 old
    # 新旧同时命中 → new 优先
    assert detect_format({"hardwareinfo_xml": "x", "event_csv": "x"}) == "new"
```
（顶部 `from sds_extract import detect_format, _FILE_SUFFIXES`，沿用现有 import 风格）

- [ ] **Step 2: 运行确认失败**——`python sds-log-parser/tests/run_tests.py`，`test_detect_format` 报 ImportError/FAIL。

- [ ] **Step 3: 实现**——在 `sds_extract.py` 的 `_FILE_SUFFIXES` 增补 12 个新键（后缀全小写，供 `_locate_files` 复用）：

```python
"hardwareinfo_xml": "static/hardwareinfo.xml",
"cpu_detail_xml": "static/cpudetailinfo.xml",
"memory_detail_xml": "static/memorydetailinfo.xml",
"pcie_info_ini": "static/pcie_info.ini",
"storage_disk_ini": "static/storage_disk.ini",
"psu_cfg_ini": "static/psu_cfg.ini",
"board_info_ini": "static/board_info.ini",
"firmware_version_json": "static/firmware_version.json",
"sel_list": "user/sel_list.txt",
"sdr_elist": "user/sdr_elist.txt",
"operate_log": "user/operatelog.json",
"operate_log_auth": "user/operatelognonauthlog.json",
```
新增 `detect_format(files)`：含 `hardwareinfo_xml`/`firmware_version_json`/`sel_list` 任一 → `"new"`；否则含 `hardware_info_ini`/`event_csv` 任一 → `"old"`；都不含 → `"old"`。判定只看「值非 None」。

- [ ] **Step 4: 更新既有断言**——`test_extract_basic` 的 `expected_keys` 补上 12 个新键（旧格式解析结果不变）。

- [ ] **Step 5: 运行确认通过**——`python sds-log-parser/tests/run_tests.py`，`test_detect_format`、`test_extract_basic` PASS，其余旧的仍 PASS。

- [ ] **Step 6: 提交**——`git add sds-log-parser/sds_extract.py sds-log-parser/tests/run_tests.py`；`git commit -m "feat(sds-parser): extract 层新增新格式文件键与 detect_format"`

---

### Task 2: `sds_new_formats.py` 骨架 + 整机信息 + 固件

**Files:**
- Create: `sds-log-parser/sds_new_formats.py`
- Test: `sds-log-parser/tests/run_tests.py`（新增 `_build_new_sample_sds` fixture + `test_new_machine_and_firmware`）

**Interfaces:**
- Consumes: `files` 键 `hardwareinfo_xml`/`firmware_version_json`/`fru_info_ini`/`board_info_ini`（来自 Task 1）。
- Produces:
  - `_hex_int(v) -> int | None`：`"0x30"`→48；非 hex/空→`None`。
  - `_xml_field(text: str, tag: str) -> str | None`：容错取 `<tag>value</tag>`（tag 可含空格）。
  - `parse_new_machine(files: dict) -> dict`：`FRUInfo.ini [Baseboard]`（键 `Product Product Name`/`Product Serial Number`/`Product Part Number`/`Board Part Number`）→ `{product_name, serial_number, product_part_number, baseboard}`。
  - `parse_new_firmware(files: dict) -> dict`：`firmware_version.json` → `{BIOS, HDM, CPLD}`。

- [ ] **Step 1: 加 fixture 与失败测试**——`_build_new_sample_sds()` 在临时目录合成一个 tar（含 `static/FRUInfo.ini`、`static/firmware_version.json`、`static/hardwareinfo.xml`、`static/CPUDetailInfo.xml`、`static/MemoryDetailInfo.xml`、`static/pcie_info.ini`、`static/psu_cfg.ini`、`static/board_info.ini`、`static/storage_disk.ini`、`static/sensor_info.ini`、`user/sel_list.txt`），内容参照真实样例字段（值可用小规模，如 1 路 CPU、2 DIMM）。测试：

```python
def test_new_machine_and_firmware():
    ext = extract_sds(_build_new_sample_sds())   # 返回 ExtractionResult
    inv = parse_new_inventory(ext.files)          # Task 3 提供；本任务先断言以下两项
    assert inv.machine["product_name"] == "H3C UniServer R4970 G7"
    assert inv.machine["serial_number"] == "210235A4VBN26B0M0001"
    assert inv.firmware["BIOS"] == "7.60.28"
    assert inv.firmware["HDM"] == "2.22.02"
    assert inv.firmware["CPLD"] == "V00A"
```
另加 `test_hex_int`：`_hex_int("0x30")==48`、`_hex_int("0x") is None`、`_hex_int("N/A") is None`。
另加 `test_xml_field_spaced_tag`：`_xml_field("<CPU Max Number>0x2</CPU Max Number>", "CPU Max Number") == "0x2"`。

- [ ] **Step 2: 运行确认失败**——`python sds-log-parser/tests/run_tests.py`，新用例 ImportError/FAIL。

- [ ] **Step 3: 实现**——新建 `sds_new_formats.py`：`_hex_int`（`re.match(r"0x[0-9a-fA-F]+", v)` 命中才转 int，否则 None）；`_xml_field`（正则 `<{tag}>([^<]*)</{tag}>`，tag 用 `re.escape` 保留空格）；`parse_new_machine`（用 `_read_ini` 同级思路，ConfigParser `delimiters=('=', ':')`，取 `[Baseboard]` 段；缺键→空串）；`parse_new_firmware`（`json.load`，键 `BIOS`→`Firmware Version`、`BMCP`→`Firmware Version` 作 HDM、`CPLD1`→`Firmware Version` 作 CPLD，`CPLD1` 缺则回退 `BMCCPLD`）。

- [ ] **Step 4: 运行确认通过**——`test_new_machine_and_firmware`、`test_hex_int`、`test_xml_field_spaced_tag` PASS。

- [ ] **Step 5: 提交**——`git commit -m "feat(sds-parser): 新增 sds_new_formats 模块与整机/固件解析"`

---

### Task 3: 新格式硬件清单解析（CPU/内存/PCIe/电源/背板/盘在位）

**Files:**
- Modify: `sds-log-parser/sds_new_formats.py`（新增 `parse_new_inventory` 及子解析）
- Test: `sds-log-parser/tests/run_tests.py`（扩展 `test_new_machine_and_firmware` → `test_new_inventory`）

**Interfaces:**
- Consumes: `InventoryData`（`sds_inventory.py`）、`_hex_int`/`_xml_field`（Task 2）。
- Produces: `parse_new_inventory(files: dict) -> InventoryData`，字段填充：
  - `machine`/`firmware` ← Task 2 的函数。
  - `cpus`: `[{model(←CPUName), status(←Status 归一), cores(←_hex_int(TotalCores)), threads(←_hex_int(TotalThreads))}]`
  - `memories`: `[{location(←Name), socket_id(←_hex_int(CPUIndex)), size(←_hex_int(DIMMSize) 的值，单位 MB), status(←Status 归一), part_number(←PartNumber)}]`
  - `pcie_cards`: `[{location(←Description 或 PCIe Slot), product_name(←Product Name), vendor_id(←Device Manufacturer), status(←Status 归一), current_speed(←Negotiated Speed), current_bandwidth(←Negotiated Bandwidth)}]`
  - `psus`: `[{id(←_hex_int(Power_ID)), model(←Model), sn(←SN), power_status(←Present_Status 归一)}]`
  - `backplanes`: `[{name(←段名，如 FrontBackplane1), part_number(←BoardPartNum), board_type(←BoardProductName), health_status(←Health_status)}]`
  - `nics`: `[]`（新包无光模块数据）；`nvme_disks`: `[]`（`NVMe_info.txt` 为占位）。
  - `_norm_status(v) -> str`：`"presence"→"Present"`（大小写不敏感），其余原样返回。

- [ ] **Step 1: 加失败测试**（扩展 fixture 为多 CPU/多 DIMM，并断言）：

```python
def test_new_inventory():
    inv = parse_new_inventory(extract_sds(_build_new_sample_sds()).files)
    assert len(inv.cpus) == 2 and inv.cpus[0]["model"] == "S5000C B-EN48-C"
    assert inv.cpus[0]["cores"] == 48 and inv.cpus[0]["threads"] == 48
    assert inv.cpus[0]["status"] == "Present"
    assert len(inv.memories) == 16 and inv.memories[0]["size"] == 32768
    assert inv.memories[0]["status"] == "Present"
    assert len(inv.pcie_cards) == 5 and inv.pcie_cards[0]["status"] == "Normal"
    assert len(inv.psus) == 2 and inv.psus[0]["model"] == "CRPS1300G"
    assert inv.nics == [] and inv.nvme_disks == []
```
另加 `test_norm_status`：`_norm_status("Presence")=="Present"`、`_norm_status("Normal")=="Normal"`、`_norm_status("Fault")=="Fault"`。

- [ ] **Step 2: 运行确认失败**。

- [ ] **Step 3: 实现**——`MemoryDetailInfo.xml` 用 `ET.fromstring`（合法 XML，逐 `<DIMM*>` 节点取值）；`CPUDetailInfo.xml`/`hardwareinfo.xml` 用 `_xml_field` 容错；`pcie_info.ini`/`psu_cfg.ini`/`board_info.ini`/`storage_disk.ini` 用 ConfigParser（`delimiters=('=', ':')`，`board_info.ini` 段名如 `[System board]`/`[FrontBackplane1]`，跳过 `System board`/`BMCCard` 以外的段按需归类）。`parse_new_inventory` 顺序组装后返回 `InventoryData`。

- [ ] **Step 4: 运行确认通过**——`test_new_inventory`、`test_norm_status` PASS。

- [ ] **Step 5: 提交**——`git commit -m "feat(sds-parser): 新格式硬件清单解析（CPU/内存/PCIe/电源/背板）"`

---

### Task 4: 新格式事件解析（SEL + OperateLog）

**Files:**
- Modify: `sds-log-parser/sds_new_formats.py`（新增 `parse_sel_list`、`parse_operate_log`、`_infer_severity`）
- Test: `sds-log-parser/tests/run_tests.py`（`test_parse_sel_list`、`test_parse_operate_log`）

**Interfaces:**
- Consumes: `EventRecord`（`sds_events.py`，字段 `timestamp/severity/sensor_name/desc/suggestion/source`）、`read_text_file`。
- Produces:
  - `_infer_severity(desc: str, sensor_name: str) -> str`：含 `fail|fault|error|disabled|missing|lost|loss|critical|not present|degraded` → `"Major"`；否则 → `"Info"`。
  - `parse_sel_list(path: str | None) -> list[EventRecord]`：`记录ID | 日期 | 时间 | 传感器名(#0xNN) | 描述 | Asserted/Deasserted`；`sensor_name` 去 `#0xNN`；`timestamp = "日期 时间"`；`desc=第5列`；`suggestion=""`；`source="newsel"`；末列 `Deasserted` 时 `severity="Info"`。
  - `parse_operate_log(files: dict) -> list[EventRecord]`：读 `operate_log`/`operate_log_auth` 的 JSON 数组；仅保留 message 命中 `restart|power-off|power off|power on|replaced|reset`（大小写不敏感）的条目；`timestamp=createtime`、`sensor_name=""`、`desc=message`、`severity="Info"`、`source="operate"`。

- [ ] **Step 1: 加失败测试**：

```python
def test_parse_sel_list():
    ev = parse_sel_list(_new_fixture_path("user/sel_list.txt"))
    assert ev[0].sensor_name == "Event Logging Disabled"
    assert ev[0].source == "newsel"
    assert any(e.sensor_name == "Button" and "Reset Button" in e.desc for e in ev)

def test_parse_operate_log():
    ev = parse_operate_log({"operate_log": _new_fixture_path("user/OperateLog.json"), "operate_log_auth": None})
    assert all(e.source == "operate" for e in ev)
    assert any("immediate restart" in e.desc for e in ev)
```
另加 `test_infer_severity`：`_infer_severity("Drive Fault","Drive Slot")=="Major"`、`_infer_severity("Reset Button pressed","Button")=="Info"`。

- [ ] **Step 2: 运行确认失败**。

- [ ] **Step 3: 实现**——按行 `split("|")`（6 列，`strip`）；OperateLog 用 `json.load` 遍历数组，按关键词过滤。

- [ ] **Step 4: 运行确认通过**。

- [ ] **Step 5: 提交**——`git commit -m "feat(sds-parser): 新格式 SEL 与 OperateLog 事件解析"`

---

### Task 5: `_run` 编排接入 + `--format` 开关 + 事件合并

**Files:**
- Modify: `sds-log-parser/sds_parser.py`（`_run` 分支；`main` 增加 `--format`）
- Modify: `sds-log-parser/sds_new_formats.py`（如需要，暴露 `parse_new_inventory`/事件函数聚合入口）
- Test: `sds-log-parser/tests/run_tests.py`（`test_cli_new_format`）

**Interfaces:**
- Consumes: `detect_format`（Task 1）、`parse_new_inventory`/`parse_sel_list`/`parse_operate_log`（Task 2-4）、既有 `assess_health`/`render_report`/`build_ai_payload`/`print_summary`。
- Produces: `_run(args) -> int`；`main` 新增 `--format {auto,old,new}`（默认 `auto`）。

- [ ] **Step 1: 加失败测试**——用 `_run_cli`（subprocess 调 `sds_parser.py`）对新样例跑：

```python
def test_cli_new_format():
    rc, out = _run_cli(_NEW_SDS_DEFAULT, extra=["--format", "auto"])
    assert rc == 0
    report = ...  # 读取 <basename>-report.md
    assert "H3C UniServer R4970 G7" in report
    assert "210235A4VBN26B0M0001" in report
    assert "S5000C B-EN48-C" in report
    assert "## 1. 整机信息" in report
```

- [ ] **Step 2: 运行确认失败**。

- [ ] **Step 3: 实现**——`_run` 开头：`fmt = args.format if args.format in ("old","new") else detect_format(ext.files)`；`fmt=="new"` 时：`inv = parse_new_inventory(ext.files)`、`sensors = parse_sensors(ext.files.get("sensor_info_ini")) + parse_sdr_elist(...)`、`events = parse_sel_list(ext.files.get("sel_list")) + parse_operate_log(ext.files)`、`raid_bp_text = read_text_file(files.get("raid_bp_conf_ini"))`；其余（health/report/ai/summary）走既有代码。`_print_verbose` 的 `source_desc` 置 `"new"`。`--format` 为 `argparse` `choices=["auto","old","new"]`。

- [ ] **Step 4: 运行确认通过**——`test_cli_new_format` PASS，旧集成用例仍 PASS。

- [ ] **Step 5: 提交**——`git commit -m "feat(sds-parser): 编排接入新格式分支与 --format 开关"`

---

### Task 6: 真实新样例集成用例 + 容错 + 全量回归

**Files:**
- Test: `sds-log-parser/tests/run_tests.py`（新增 `_NEW_SDS_DEFAULT`、`test_integration_new_sds`、`test_new_format_missing_files`）
- 若存在说明文档则同步更新（本目录无 README，跳过）

**Interfaces:**
- Consumes: Task 1-5 全部。

- [ ] **Step 1: 加集成与容错测试**：

```python
_NEW_SDS_DEFAULT = r"c:\Users\ganxin01\Documents\trae-work\ServerSystemTest\test-souce-data\log\log-mission-1\210235A4VBN26B0M0001_20261218T131537+0800.sds"

def test_integration_new_sds():
    rc, out = _run_cli(_NEW_SDS_DEFAULT)
    assert rc == 0
    report = _read_report(_NEW_SDS_DEFAULT)
    for anchor in ["H3C UniServer R4970 G7", "210235A4VBN26B0M0001",
                   "S5000C B-EN48-C", "CRPS1300G", "V00A"]:
        assert anchor in report
    assert "## 2. 硬件健康状态" in report and "## 4. 修复建议" in report
    assert glob(_NEW_SDS_DEFAULT + "*.md")  # 材料包 -ai-facts.md 落盘

def test_new_format_missing_files():   # Review Focus #1
    tar = _build_new_sample_sds(omit=["user/sel_list.txt", "static/sensor_info.ini"])
    rc, out = _run_cli(tar)
    assert rc == 0
    assert "无事件数据" in _read_report(tar)
```

- [ ] **Step 2: 运行确认失败/按需实现补漏**。

- [ ] **Step 3: 全量回归**——`python sds-log-parser/tests/run_tests.py`（旧 + 新全部用例）；必要时 `python sds-log-parser/tests/run_tests.py --sds <旧样例>` 复核旧集成。

- [ ] **Step 4: 提交**——`git commit -m "test(sds-parser): 新格式集成与容错用例，全量回归通过"`

---

## Self-Review

**Spec coverage:** 整机（Task 2）/固件（Task 2）/CPU+内存+PCIe+电源+背板+盘在位（Task 3）/SEL+OperateLog（Task 4）/探测+编排（Task 1、5）/验收与容错（Task 6）——spec 各「目标」行均有对应任务。非目标（dump.dup/sensors.tar/raid.json 等）明确不实现。

**Step scan:** 每步单一动作，"更新 expected_keys"（Task1 S4）与"归一化 Presence"（Task3）均在 spec 决策补记中有依据，非空泛断言行。

**Type consistency:** `detect_format`/`parse_new_inventory`/`parse_sel_list`/`parse_operate_log`/`_hex_int`/`_xml_field`/`_norm_status`/`_infer_severity` 在跨任务 Interfaces 中名称与签名一致；`InventoryData`/`EventRecord` 字段沿用既有 dataclass 定义。

**Review Focus:** 5 条已分别落到 Task 6（#1、缺文件）、Task 2（#2、#5 片段）、Task 2（#3 hex 容错）、Task 1（#4 探测优先级）、Task 3（#5 归一化）的测试步骤。

**Proportion:** 计划仅钉接口/实值/断言，未抄写函数体；篇幅小于 spec。

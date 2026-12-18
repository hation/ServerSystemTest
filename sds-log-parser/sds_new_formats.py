"""新格式 HDM SDS 日志（H3C R4970 G7 / HDM2.22）解析模块。

承载新格式（hardwareinfo.xml / CPUDetailInfo.xml / MemoryDetailInfo.xml /
pcie_info.ini / psu_cfg.ini / board_info.ini / storage_disk.ini /
firmware_version.json / FRUInfo.ini / sel_list.txt / OperateLog.json 等）的解析，
与旧格式（sds_inventory / sds_events）隔离，降低回归风险。

本模块按任务递增实现：当前含整机信息 / 固件版本 / 硬件清单 / 事件
（SEL + OperateLog）解析。运行时零第三方依赖，仅用 Python 标准库。
"""

import configparser
import json
import re
import xml.etree.ElementTree as ET

from sds_events import EventRecord
from sds_extract import read_text_file
from sds_inventory import InventoryData

# .ini 键值分隔：新格式兼有 'Key : Value'（board_info.ini）与 'Key=Value'（FRUInfo.ini），
# 统一用 ('=', ':') 双分隔符适配。
_INI_DELIMITERS = ('=', ':')


def _hex_int(value) -> int | None:
    """把 '0xNN' 十六进制串转为 int；非 hex / 空 / 非法值一律返回 None。"""
    if not isinstance(value, str):
        return None
    match = re.match(r'0x[0-9a-fA-F]+', value.strip())
    if not match:
        return None
    try:
        return int(match.group(0), 16)
    except ValueError:
        return None


def _xml_field(text, tag: str) -> str | None:
    """从 XML 文本容错取 <tag>value</tag> 的 value；tag 可含空格。

    仅做简单标签匹配（不解析嵌套 / 属性），未命中或文本为空返回 None。
    """
    if not text:
        return None
    pattern = '<{0}>([^<]*)</{0}>'.format(re.escape(tag))
    match = re.search(pattern, text)
    if not match:
        return None
    return match.group(1)


def _read_ini(path) -> dict:
    """读取 .ini 文本，返回 {段名: {小写键: 值}}；空 / 缺失 / 损坏返回空 dict。"""
    if not path:
        return {}
    try:
        text = read_text_file(path)
    except OSError:
        return {}
    if not text.strip():
        return {}
    parser = configparser.ConfigParser(
        delimiters=_INI_DELIMITERS,
        strict=False,          # 容忍重复选项
        interpolation=None,    # 值中的 % 不做插值，避免误报
    )
    try:
        parser.read_string(text)
    except (configparser.Error, ValueError):
        return {}
    return {section: dict(parser.items(section)) for section in parser.sections()}


def _find_section(sections: dict, name: str) -> dict:
    """按段名（大小写不敏感）查找段，返回其选项 dict；未找到返回空 dict。"""
    for section, opts in sections.items():
        if section.lower() == name.lower():
            return opts
    return {}


def _load_json(path):
    """读取 JSON 文本；缺失 / 空 / 损坏返回 None。"""
    if not path:
        return None
    try:
        text = read_text_file(path)
    except OSError:
        return None
    if not text.strip():
        return None
    try:
        return json.loads(text)
    except (json.JSONDecodeError, ValueError):
        return None


def _json_fw_version(entry) -> str | None:
    """取 firmware_version.json 条目中的 'Firmware Version'；非 dict / 缺键返回 None。"""
    if not isinstance(entry, dict):
        return None
    value = entry.get('Firmware Version')
    return value if isinstance(value, str) else None


def parse_new_machine(files: dict) -> dict:
    """解析整机信息：FRUInfo.ini [Baseboard] → 产品名 / SN / 部件号 / baseboard。

    产品名 / SN / 部件号缺键返回空串；`baseboard` 归一为 dict
    `{'part_number': <Board Part Number>}`，取不到部件号（含 FRUInfo.ini 缺失 /
    损坏、无 [Baseboard] 段）时为 `{}`，与 `InventoryData.machine` 契约默认 `{}`
    一致。绝不抛异常。
    """
    sections = _read_ini((files or {}).get('fru_info_ini'))
    base = _find_section(sections, 'Baseboard')
    board_part_number = base.get('board part number', '')
    return {
        'product_name': base.get('product product name', ''),
        'serial_number': base.get('product serial number', ''),
        'product_part_number': base.get('product part number', ''),
        'baseboard': {'part_number': board_part_number} if board_part_number else {},
    }


def parse_new_firmware(files: dict) -> dict:
    """解析固件版本：firmware_version.json → {BIOS, HDM, CPLD}。

    BIOS ← BIOS['Firmware Version']；HDM ← BMCP['Firmware Version']；
    CPLD ← CPLD1['Firmware Version']（缺则回退 BMCCPLD）。缺失 / 损坏时字段为 None。
    """
    firmware = {'BIOS': None, 'HDM': None, 'CPLD': None}
    data = _load_json((files or {}).get('firmware_version_json'))
    if not isinstance(data, dict):
        return firmware
    firmware['BIOS'] = _json_fw_version(data.get('BIOS'))
    firmware['HDM'] = _json_fw_version(data.get('BMCP'))
    cpld = _json_fw_version(data.get('CPLD1'))
    if cpld is None:
        cpld = _json_fw_version(data.get('BMCCPLD'))
    firmware['CPLD'] = cpld
    return firmware


def _norm_status(value) -> str | None:
    """状态归一化：'Presence'（大小写不敏感、允许首尾空白）→ 'Present'；其余原样返回。

    新包源值为 `Presence`，而 `sds_health._field_status` 白名单只认 `present`
    不认 `presence`，不归一会被误判为「异常」；归一只在本模块内完成，不改 health。
    """
    if isinstance(value, str) and value.strip().lower() == 'presence':
        return 'Present'
    return value


def _child_text(node, tag: str) -> str | None:
    """取 XML 节点的直接子标签 <tag> 文本；缺失返回 None。"""
    child = node.find(tag)
    if child is None:
        return None
    return child.text


def _parse_new_cpus(path) -> list:
    """解析 CPUDetailInfo.xml（标签名含空格的非标准 XML，用 _xml_field 容错）。

    逐 `<CPU N>…</CPU N>` 块取值：model(←CPUName) / status(←Status 归一) /
    cores(←_hex_int(TotalCores)) / threads(←_hex_int(TotalThreads))。
    缺失 / 空 / 无 CPU 块返回空列表，绝不抛异常。
    """
    if not path:
        return []
    try:
        text = read_text_file(path)
    except OSError:
        return []
    if not text.strip():
        return []
    cpus = []
    for match in re.finditer(r'<CPU(\d+)>(.*?)</CPU\1>', text, re.DOTALL):
        block = match.group(2)
        cpus.append({
            'model': _xml_field(block, 'CPUName'),
            'status': _norm_status(_xml_field(block, 'Status')),
            'cores': _hex_int(_xml_field(block, 'TotalCores')),
            'threads': _hex_int(_xml_field(block, 'TotalThreads')),
        })
    return cpus


def _parse_new_memories(path) -> list:
    """解析 MemoryDetailInfo.xml（合法 XML，用 ET 逐 <DIMM*> 节点取值）。

    每条：location(←Name) / socket_id(←Name，字符串且逐条唯一；Name 缺失时回退并入
    该 DIMM 遍历序号的 `f'{CPUIndex}-{index}'`（CPUIndex 亦缺失则 `str(index)`），
    保证回退串逐条唯一) / size(←_hex_int(DIMMSize)，单位 MB) / status(←Status
    归一) / part_number(←PartNumber)。缺失 / 空 / 损坏返回空列表。
    socket_id 取字符串而非 int：health 以之为内存组件名（旧格式该字段为字符串契约），
    用 int 会与事件组件名（如 'Memory'）混排触发排序 TypeError，且同一 CPU 下多条
    DIMM 会归一（'1'/'2'）被 `_upsert` 合并成一行。
    """
    if not path:
        return []
    try:
        text = read_text_file(path)
    except OSError:
        return []
    if not text.strip():
        return []
    try:
        root = ET.fromstring(text)
    except ET.ParseError:
        return []
    memories = []
    for index, node in enumerate(root):
        if not node.tag.upper().startswith('DIMM'):
            continue
        name = _child_text(node, 'Name')
        cpu_index = _hex_int(_child_text(node, 'CPUIndex'))
        if name:
            socket_id = name
        elif cpu_index is not None:
            socket_id = f'{cpu_index}-{index}'
        else:
            socket_id = str(index)
        memories.append({
            'location': name,
            'socket_id': socket_id,
            'size': _hex_int(_child_text(node, 'DIMMSize')),
            'status': _norm_status(_child_text(node, 'Status')),
            'part_number': _child_text(node, 'PartNumber'),
        })
    return memories


def _parse_new_pcie(path) -> list:
    """解析 pcie_info.ini（[PCIe #N] 段落）→ PCIe 卡列表。

    每条：location(←Description，缺则回退 PCIe Slot) / product_name(←Product Name) /
    vendor_id(←Device Manufacturer) / status(←Status 归一) / current_speed(←Negotiated Speed) /
    current_bandwidth(←Negotiated Bandwidth)。缺失 / 空 / 损坏返回空列表，绝不抛异常。
    """
    cards = []
    for section, opts in _read_ini(path).items():
        if not section.lower().startswith('pcie'):
            continue
        cards.append({
            'location': opts.get('description') or opts.get('pcie slot'),
            'product_name': opts.get('product name'),
            'vendor_id': opts.get('device manufacturer'),
            'status': _norm_status(opts.get('status')),
            'current_speed': opts.get('negotiated speed'),
            'current_bandwidth': opts.get('negotiated bandwidth'),
        })
    return cards


def _power_id(value):
    """电源编号归一：'0x..' → `_hex_int`；十进制数字串 → int；其余原样返回。

    新包 `psu_cfg.ini` 的 `Power_ID` 为十进制（如 `1`/`2`），直接 `_hex_int` 会得 None
    使 health 侧渲染退化为 `PSU?`；故十进制按 int、十六进制按 int、非常规原样保留，
    与旧格式 `sds_inventory._parse_boards` 用原始串的口径等价（渲染 `PSU1`/`PSU2`）。
    """
    if not isinstance(value, str):
        return value
    hex_value = _hex_int(value)
    if hex_value is not None:
        return hex_value
    stripped = value.strip()
    if stripped.isdigit():
        return int(stripped)
    return value


def _parse_new_psus(path) -> list:
    """解析 psu_cfg.ini（[PsuN] 段落，跳过 [Redundant-Num] 等非电源段）→ 电源列表。

    每条：id(←`_power_id`(Power_ID)) / model(←Model) / sn(←SN) /
    power_status(←Present_Status 归一)。缺失 / 空 / 损坏返回空列表，绝不抛异常。
    """
    psus = []
    for section, opts in _read_ini(path).items():
        if not section.lower().startswith('psu'):
            continue
        psus.append({
            'id': _power_id(opts.get('power_id')),
            'model': opts.get('model'),
            'sn': opts.get('sn'),
            'power_status': _norm_status(opts.get('present_status')),
        })
    return psus


def _parse_new_backplanes(path) -> list:
    """解析 board_info.ini → 背板 / 转接卡列表（跳过 [System board]、[BMCCard]）。

    每条：name(←段名，如 FrontBackplane1) / part_number(←BoardPartNum) /
    board_type(←BoardProductName) / health_status(←Health_status)。
    缺失 / 空 / 损坏返回空列表，绝不抛异常。
    """
    backplanes = []
    for section, opts in _read_ini(path).items():
        if section.lower() in ('system board', 'bmccard'):
            continue
        backplanes.append({
            'name': section,
            'part_number': opts.get('boardpartnum'),
            'board_type': opts.get('boardproductname'),
            'health_status': opts.get('health_status'),
        })
    return backplanes


def parse_new_inventory(files: dict) -> InventoryData:
    """解析新格式硬件清单，返回 InventoryData（与旧格式同一 dataclass）。

    machine / firmware ← `parse_new_machine` / `parse_new_firmware`；cpus ← CPUDetailInfo.xml；
    memories ← MemoryDetailInfo.xml；pcie_cards ← pcie_info.ini；psus ← psu_cfg.ini；
    backplanes ← board_info.ini；nics / nvme_disks 恒为空（新包无光模块数据，
    `NVMe_info.txt` 为占位）。`machine['baseboard']` 取 `parse_new_machine` 归一后的
    dict（`{'part_number': <Board Part Number>}`，缺失时为 `{}`），与
    `InventoryData.machine` 契约一致。缺失 / 空 / 损坏文件返回空列表与 None 字段，
    绝不抛异常。
    """
    files = files or {}
    raw_machine = parse_new_machine(files)
    machine = {
        'product_name': raw_machine.get('product_name'),
        'serial_number': raw_machine.get('serial_number'),
        'product_part_number': raw_machine.get('product_part_number'),
        'baseboard': raw_machine.get('baseboard', {}),
    }
    return InventoryData(
        machine=machine,
        firmware=parse_new_firmware(files),
        cpus=_parse_new_cpus(files.get('cpu_detail_xml')),
        memories=_parse_new_memories(files.get('memory_detail_xml')),
        pcie_cards=_parse_new_pcie(files.get('pcie_info_ini')),
        nics=[],
        backplanes=_parse_new_backplanes(files.get('board_info_ini')),
        psus=_parse_new_psus(files.get('psu_cfg_ini')),
        nvme_disks=[],
    )


# 新 SEL 无级别列，按描述关键词推断严重级别（见设计 §4）。
_MAJOR_KEYWORDS = (
    'fail', 'fault', 'error', 'disabled', 'missing',
    'lost', 'loss', 'critical', 'not present', 'degraded',
)

# OperateLog 仅保留上下电 / 重启 / 硬件变更类（其余为上千条配置类噪音，见设计 §3）。
# 不含裸 'reset'，避免把 'Reset the configuration to defaults' 等配置类消息误纳入。
_OPERATE_KEYWORDS = re.compile(
    r'restart|power-off|power off|power on|poweroff|replaced', re.IGNORECASE,
)

# SEL 传感器名末尾的通道编号（如 `#0x3d`），解析时去除。
_SEL_SENSOR_CHANNEL = re.compile(r'#0x[0-9a-fA-F]+')


def _infer_severity(desc: str, sensor_name: str) -> str:
    """推断新格式 SEL 事件严重级别：描述含故障类关键词 → 'Major'，否则 'Info'。

    新格式 SEL 无级别列（见设计 §4）。`sensor_name` 为接口预留参数——故障类
    关键词只按 `desc` 判定（传感器名相关的粒度归因由 `sds_health` 负责；
    设计 §4 中 `Button`/`System Boot Initiated`/`Event Logging Disabled` 等
    传感器归 `Info`，与该默认返回一致，故无需在此额外分支）。
    """
    text = (desc or '').lower()
    if any(keyword in text for keyword in _MAJOR_KEYWORDS):
        return 'Major'
    return 'Info'


def parse_sel_list(path) -> list[EventRecord]:
    """解析 user/sel_list.txt（6 列：记录ID | 日期 | 时间 | 传感器名(#0xNN) | 描述 | Asserted/Deasserted）。

    逐行 `split('|')` 后 strip：`sensor_name` 去掉末尾 `#0xNN`；`timestamp = "日期 时间"`；
    `desc = 第 5 列`；`suggestion` 恒为空；`source='newsel'`。末列 `Deasserted` 为恢复类，
    级别固定 `'Info'`；否则按 `_infer_severity(desc, sensor_name)` 推断。
    空行 / 不足 6 列的行跳过；缺文件（None）/ 空文件 / 损坏一律返回空列表，绝不抛异常。
    """
    if not path:
        return []
    try:
        text = read_text_file(path)
    except OSError:
        return []
    records = []
    for line in text.splitlines():
        if not line.strip():
            continue
        cells = [cell.strip() for cell in line.split('|')]
        if len(cells) < 6:
            continue
        _record_id, date, time_, sensor_raw, desc, status = cells[:6]
        sensor_name = _SEL_SENSOR_CHANNEL.sub('', sensor_raw).strip()
        if status.lower() == 'deasserted':
            severity = 'Info'
        else:
            severity = _infer_severity(desc, sensor_name)
        records.append(EventRecord(
            timestamp='{} {}'.format(date, time_).strip(),
            severity=severity,
            sensor_name=sensor_name,
            desc=desc,
            suggestion='',
            source='newsel',
        ))
    return records


def parse_operate_log(files: dict) -> list[EventRecord]:
    """解析 OperateLog*.json（HDM 带外操作日志），返回 source='operate' 的 EventRecord。

    读取 `operate_log` / `operate_log_auth` 两键指向的 JSON 数组，逐条取 `message`，
    仅保留命中上下电 / 重启 / 硬件变更类关键词（`restart|power-off|power off|power on|
    poweroff|replaced`，大小写不敏感）的条目（避免上千条配置类噪音，见设计 §3）。
    `timestamp ← createtime`、`sensor_name` 置空（归入报告「其他事件」）、`desc ← message`、
    `severity` 恒为 `'Info'`、`suggestion` 恒为空。两文件合并后按 `(timestamp, message)`
    去重（同一操作在 OperateLog*.json 间可能重复，避免时间线重复展示）。缺键 / 缺文件 /
    空 / 损坏 / 非数组 / 非 dict 条目一律跳过，绝不抛异常。
    """
    records = []
    for key in ('operate_log', 'operate_log_auth'):
        data = _load_json((files or {}).get(key))
        if not isinstance(data, list):
            continue
        for entry in data:
            if not isinstance(entry, dict):
                continue
            message = entry.get('message')
            if not isinstance(message, str) or not _OPERATE_KEYWORDS.search(message):
                continue
            timestamp = entry.get('createtime')
            records.append(EventRecord(
                timestamp=timestamp if isinstance(timestamp, str) else '',
                severity='Info',
                sensor_name='',
                desc=message,
                suggestion='',
                source='operate',
            ))
    deduped = []
    seen = set()
    for record in records:
        key = (record.timestamp, record.desc)
        if key in seen:
            continue
        seen.add(key)
        deduped.append(record)
    return deduped

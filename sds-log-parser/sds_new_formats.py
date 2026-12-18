"""新格式 HDM SDS 日志（H3C R4970 G7 / HDM2.22）解析模块。

承载新格式（hardwareinfo.xml / CPUDetailInfo.xml / MemoryDetailInfo.xml /
pcie_info.ini / psu_cfg.ini / board_info.ini / storage_disk.ini /
firmware_version.json / FRUInfo.ini / sel_list.txt 等）的解析，与旧格式
（sds_inventory / sds_events）隔离，降低回归风险。

本模块按任务递增实现：当前仅含骨架与整机信息 / 固件版本解析，
硬件清单、事件解析等在后续任务追加。运行时零第三方依赖，仅用 Python 标准库。
"""

import configparser
import json
import re

from sds_extract import read_text_file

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

    缺键返回空串；FRUInfo.ini 缺失 / 损坏时各字段为空串，绝不抛异常。
    """
    sections = _read_ini((files or {}).get('fru_info_ini'))
    base = _find_section(sections, 'Baseboard')
    return {
        'product_name': base.get('product product name', ''),
        'serial_number': base.get('product serial number', ''),
        'product_part_number': base.get('product part number', ''),
        'baseboard': base.get('board part number', ''),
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

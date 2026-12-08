#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
多品牌厂商手册 PDF → Markdown 文字版提取工具
=============================================
用法（cwd = h3c-bios-config）:
    python tools/extract_vendor_pdfs.py             # 提取 5 份厂商文档为 Markdown 文字版
    python tools/extract_vendor_pdfs.py --selftest  # 提取 + 内嵌自检（产物/页标记/关键词/乱码）

依赖: Python 3.12 + pdfplumber 0.11
输出（全部 UTF-8，位于 docs/redfish-manual/vendors/ 下）:
    华为 iRM Redfish 接口说明 02
    联想 XCC REST API Guide 7th（SR650）
    联想 XCC REST API Guide 5th（留档）
    浪潮 BMC 规格书 2017
    Dell Redfish 白皮书 2018

行为说明:
    * 逐页 extract_text，页间插入 "<!-- PDF 第 N 页 -->" 标记，保留全部页面；
    * 目录识别复用 tools/extract_pdfs.py 的点线（目录引导线）逻辑；点线目录缺失或
      解析不出条目时，退化为编号标题识别（多级 "11.3.xxx" / 单级 "6. xxx"，
      避免把页脚与表格行误判为标题）；仍未识别则保留全文；
    * pages_expected 做断言；关键词缺失只输出 WARN（仅 U+FFFD、页数、空文件判失败）。
"""

import argparse
import re
import sys
from pathlib import Path

import pdfplumber

sys.path.insert(0, str(Path(__file__).resolve().parent))
from extract_pdfs import find_toc_pages, parse_toc  # noqa: E402  复用点线目录逻辑

BASE = Path(__file__).resolve().parents[1]  # h3c-bios-config
PDF_ROOT = BASE.parents[1] / "ServerRedfishApi"  # 与 ServerSystemTest 同级
OUT_ROOT = BASE / "docs" / "redfish-manual" / "vendors"

PAGE_MARK = "<!-- PDF 第 {n} 页 -->"
PAGE_MARK_RE = re.compile(r"<!-- PDF 第 \d+ 页 -->")
# 编号标题兜底：单级必须带点（如 "6. Smashclp CLI"），多级允许编号紧贴标题
# （如浪潮 "11.3.BMC Watchdog for System"）；标题须以字母/汉字开头，
# 避免把页脚 "4 Lenovo ... Guide"、表格行 "0 RAKP ..." 误判为标题。
MULTI_NUM_HEADING_RE = re.compile(r"^(\d+(?:\.\d+){1,2})[.．]?\s*([A-Za-z\u4e00-\u9fff].*)$")
SINGLE_NUM_HEADING_RE = re.compile(r"^(\d+)[.．]\s+([A-Za-z\u4e00-\u9fff].*)$")

# 文档清单：5 份本地厂商手册（只读，源 PDF 不复制进仓库）
DOCS = [
    {
        "name": "huawei",
        "src": PDF_ROOT / "huawei" / "华为 iRM Redfish 接口说明 02.pdf",
        "out": OUT_ROOT / "huawei" / "华为iRM-Redfish接口说明02-文字版.md",
        "pages_expected": 892,
        "keywords": ["AccountService", "Bios"],
        "toc_strategy": "dots",
    },
    {
        "name": "lenovo7",
        "src": PDF_ROOT / "lenovo" / "Lenovo__SR650__xcc_restapi_book.pdf",
        "out": OUT_ROOT / "lenovo" / "Lenovo-SR650-XCC-REST-API-Guide-7th-文字版.md",
        "pages_expected": 330,
        "keywords": ["Bios", "Pending"],
        "toc_strategy": "numbered",
    },
    {
        "name": "lenovo5",
        "src": PDF_ROOT / "lenovo" / "REST_API_user_manual.pdf",
        "out": OUT_ROOT / "lenovo" / "Lenovo-XCC-REST-API-Guide-5th-留档.md",
        "pages_expected": 290,
        "keywords": ["Bios", "Pending"],
        "toc_strategy": "numbered",
    },
    {
        "name": "inspur",
        "src": PDF_ROOT / "inspur.pdf",
        "out": OUT_ROOT / "inspur" / "浪潮-BMC规格书2017-文字版.md",
        "pages_expected": 73,
        "keywords": ["FRU", "AccountService"],
        "toc_strategy": "dots",
    },
    {
        "name": "dell",
        "src": PDF_ROOT / "dell" / "dell-management-solution-resources_white-papers11_en-us.pdf",
        "out": OUT_ROOT / "dell" / "Dell-Redfish-白皮书-2018-文字版.md",
        "pages_expected": 43,
        "keywords": ["Redfish", "BIOS"],
        "toc_strategy": "dots",
    },
]


NUM_SPLIT_RE = re.compile(r"^(\d+(?:\.\d+){0,2})[.\s]\s*(.+)$")


def norm_title(s):
    """归一化标题：压缩空白、去掉尾部点线残渣，便于跨行比对。"""
    return re.sub(r"\s+", " ", s).strip().rstrip(".．· ").strip()


def match_heading(line, num_titles, use_numbered):
    """返回 (level, 显示文本) 或 None。

    优先与点线目录条目精确匹配（忽略编号后的点/空格差异）；目录缺失时
    按编号标题兜底（规则见 MULTI/SINGLE_NUM_HEADING_RE）。
    """
    m = NUM_SPLIT_RE.match(line)
    if m and num_titles:
        num, rest = m.group(1), m.group(2)
        title = num_titles.get(num)
        if title and norm_title(rest) == norm_title(title):
            level = min(num.count(".") + 1, 3)
            return level, f"{num} {title}"
    if use_numbered and len(line) <= 80 and not line.endswith(("。", "；", "：", ".", ";", ":")):
        nm = MULTI_NUM_HEADING_RE.match(line) or SINGLE_NUM_HEADING_RE.match(line)
        if nm:
            num = nm.group(1)
            level = min(num.count(".") + 1, 3)
            return level, line
    return None


def process_page(page, num_titles, use_numbered):
    """处理一页正文：识别章节标题并转为 Markdown 标题，其余行原样保留。"""
    out = []
    text = page.extract_text() or ""
    for raw in text.splitlines():
        line = re.sub(r"\s+", " ", raw).strip()
        if not line:
            continue
        heading = match_heading(line, num_titles, use_numbered)
        if heading:
            level, display = heading
            out.append("#" * level + " " + display)
        else:
            out.append(line)
    return out


def extract_one(doc):
    """提取单份手册为 Markdown，返回 (源 PDF 页数, 输出路径)。"""
    name, src, out = doc["name"], doc["src"], doc["out"]
    expected = doc["pages_expected"]

    if not src.exists():
        raise SystemExit(f"[缺失] {name} 源 PDF 不存在: {src}")

    with pdfplumber.open(str(src)) as pdf:
        actual = len(pdf.pages)
        print(f"[页数断言] {name}: 实际 {actual} / 预期 {expected}", end=" ")
        if actual != expected:
            print("→ 不一致！")
            raise SystemExit(f"{name} 页数与预期不一致: {actual} != {expected}")
        print("→ 一致 ✓")

        toc_pages = find_toc_pages(pdf) if doc["toc_strategy"] == "dots" else []
        headings, entries = parse_toc(pdf, toc_pages) if toc_pages else ({}, [])
        if toc_pages and not entries:
            print(f"[目录] {name}: 点线目录 {len(toc_pages)} 页但未解析出条目，"
                  f"回退为全文+编号标题识别")
            toc_pages = []
        num_titles = {num: title for num, (_lvl, title) in headings.items()}
        use_numbered = not num_titles
        if toc_pages:
            print(f"[目录] {name}: 点线目录 {len(toc_pages)} 页，条目 {len(entries)} 条")
        else:
            print(f"[目录] {name}: 未使用点线目录，编号标题识别"
                  f"（{'启用' if use_numbered else '不适用'}）")
        body_start = (toc_pages[-1] + 1) if toc_pages else 0

        out.parent.mkdir(parents=True, exist_ok=True)
        with open(out, "w", encoding="utf-8", newline="\n") as f:
            f.write(
                f"<!-- 生成信息: 源文件 {src.name} | PDF 页数 {actual} | "
                f"提取工具 tools/extract_vendor_pdfs.py | 编码 UTF-8 -->\n"
            )
            f.write("<!-- 说明: 本文件为可搜索文字版，逐页保留原文；若源 PDF 含点线目录则"
                    "结构化为 Markdown 标题与目录条目，供后续 API 路径比对任务消费。 -->\n")
            # 1) 目录前的封面/版权/前言等前页
            front_end = toc_pages[0] if toc_pages else body_start
            for i in range(0, front_end):
                f.write(PAGE_MARK.format(n=i + 1) + "\n")
                f.write((pdf.pages[i].extract_text() or "") + "\n\n")
            # 2) 结构化目录（点线目录页原文以条目形式呈现，仍保留页标记）
            if toc_pages:
                f.write("# 目录\n\n")
                for i in toc_pages:
                    f.write(PAGE_MARK.format(n=i + 1) + "（目录页，内容已结构化为本节条目）\n")
                for level, num, title in entries:
                    f.write(f"{'  ' * (level - 1)}- {num} {title}\n")
                f.write("\n")
            # 3) 正文
            for i in range(body_start, actual):
                f.write(PAGE_MARK.format(n=i + 1) + "\n")
                for ln in process_page(pdf.pages[i], num_titles, use_numbered):
                    f.write(ln + "\n")
                f.write("\n")
        print(f"[完成] {name} → {out}")
        return actual, out


def selftest(results):
    """内嵌自检：产物存在/非空、U+FFFD=0、页标记数=源 PDF 页数、关键词命中。

    results: [(name, out_path, actual_pages, expected_pages, keywords)]
    返回退出码（0=全部通过）。
    """
    print("\n==== 内嵌自检 ====")
    fails = 0
    for name, out, actual, expected, keywords in results:
        if not out.exists() or out.stat().st_size == 0:
            print(f"[FAIL] {name} 产物缺失或为空: {out}")
            fails += 1
            continue
        content = out.read_text(encoding="utf-8")
        print(f"[INFO] {name} 产物大小 {out.stat().st_size} 字节: {out}")

        bad = content.count("\ufffd")
        ok = bad == 0
        print(f"[{'PASS' if ok else 'FAIL'}] {name} 替换符 U+FFFD 数量 = {bad}")
        if not ok:
            fails += 1

        markers = len(PAGE_MARK_RE.findall(content))
        ok = markers == expected and actual == expected
        print(f"[{'PASS' if ok else 'FAIL'}] {name} 页标记数 {markers} / "
              f"源 PDF 页数 {actual} / 预期 {expected}")
        if not ok:
            fails += 1

        for kw in keywords:
            if kw in content:
                print(f"[PASS] {name} 含关键词 {kw}")
            else:
                # 关键词缺失只提示，不判失败（仅 U+FFFD/页数/空文件判失败）
                print(f"[WARN] {name} 未命中关键词 {kw}（源 PDF 可能无此串，不判失败）")

    print(f"\n自检结论: {'全部通过 ✓' if fails == 0 else f'{fails} 项失败'}")
    return 1 if fails else 0


def main():
    parser = argparse.ArgumentParser(description="多品牌厂商手册 PDF → Markdown 文字版提取")
    parser.add_argument("--selftest", action="store_true", help="提取后运行内嵌自检")
    args = parser.parse_args()

    results = []
    for doc in DOCS:
        actual, out = extract_one(doc)
        results.append((doc["name"], out, actual, doc["pages_expected"], doc["keywords"]))
    if args.selftest:
        sys.exit(selftest(results))
    print("\n全部提取完成。可用 --selftest 运行内嵌自检。")


if __name__ == "__main__":
    main()

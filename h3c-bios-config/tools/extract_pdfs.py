#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
H3C 手册 PDF → Markdown 文字版提取工具
=======================================
用法（cwd = h3c-bios-config）:
    python tools/extract_pdfs.py             # 提取两份手册为 Markdown 文字版
    python tools/extract_pdfs.py --selftest  # 提取 + 内嵌自检（页数断言/产物/关键词/章节数/乱码）

依赖: Python 3.12 + pdfplumber
输出（全部 UTF-8）:
    docs/redfish-manual/6W104-Redfish参考手册-文字版.md
    docs/redfish-manual/6W116-BIOS用户指南-文字版.md

行为说明:
    * 逐页 extract_text，页间插入 "<!-- PDF 第 N 页 -->" 标记；
    * 用原书目录页（点线引导行）识别章节标题（一级/二级/三级），正文按标题切分为
      Markdown 标题（# / ## / ###）；表格行保持原样；
    * 大字号章编号（约 40pt，区别于表格单元格约 9pt）用于识别一级章标题；
    * 页数断言：打印实际页数并断言与预期一致（6W104=549、6W116=109）。
"""

import argparse
import re
import sys
from collections import defaultdict
from pathlib import Path

import pdfplumber

BASE = Path(__file__).resolve().parents[1]  # h3c-bios-config

# 源 PDF 与输出路径（常量，全部 UTF-8）
SOURCES = [
    {
        "name": "6W104",
        "src": BASE / "input" / "H3C G3&G5系列服务器 HDM Redfish参考手册-6W104-整本手册.pdf",
        "out": BASE / "docs" / "redfish-manual" / "6W104-Redfish参考手册-文字版.md",
        "pages_expected": 549,
    },
    {
        "name": "6W116",
        "src": BASE / "input" / "H3C G5系列服务器 Hygon C86-3G处理器 BIOS用户指南（5.51及以上版本）-6W116-整本手册.pdf",
        "out": BASE / "docs" / "redfish-manual" / "6W116-BIOS用户指南-文字版.md",
        "pages_expected": 109,
    },
]

HEADING_MARK = {1: "#", 2: "##", 3: "###"}
MIN_HEADING_SIZE = 30.0  # 大字号一级章编号阈值（实测 40pt vs 表格 9pt）
MAX_FRAGMENTS = 3        # 大字号标题后的碎片行最多吞掉行数
LEADER_RE = re.compile(r"[·．.]{8,}")           # 目录点线（正文约定符号 "..." 仅 3 个点，需排除）
TOC_NUM_RE = re.compile(r"^(\d+(?:\.\d+){0,2})\s+(.+)$")  # "编号 标题"
PAGE_MARK = "<!-- PDF 第 {n} 页 -->"


def find_toc_pages(pdf):
    """返回目录页索引（0 基）列表：含 >=2 行点线的连续起始段。"""
    toc_pages = []
    started = False
    for i, page in enumerate(pdf.pages):
        text = page.extract_text() or ""
        dot_lines = sum(1 for line in text.splitlines() if LEADER_RE.search(line))
        if dot_lines >= 2:
            toc_pages.append(i)
            started = True
        elif started:
            break  # 目录区结束
    return toc_pages


def parse_toc(pdf, toc_pages):
    """解析目录，返回 (headings, entries)。
    headings: {编号: (level, title)}
    entries:  [(level, num, title)] 有序列表
    无编号的目录行（如"修订记录"）不产出标题。
    """
    headings = {}
    entries = []
    for i in toc_pages:
        text = pdf.pages[i].extract_text() or ""
        for line in text.splitlines():
            line = line.strip()
            m = LEADER_RE.search(line)
            if not m:
                continue
            head = line[: m.start()].strip()
            m2 = TOC_NUM_RE.match(head)
            if not m2:
                continue  # 无编号条目跳过
            num = m2.group(1)
            title = re.sub(r"\s+", " ", m2.group(2)).strip()
            level = num.count(".") + 1
            if level > 3:
                continue
            if num not in headings:
                headings[num] = (level, title)
                entries.append((level, num, title))
    return headings, entries


def line_groups(page):
    """按 top 将 chars 聚行为 [(top, text, maxsize)]，用于字体大小判定。"""
    groups = defaultdict(list)
    for ch in page.chars:
        groups[round(ch["top"])].append(ch)
    out = []
    for top, chars in sorted(groups.items()):
        chars.sort(key=lambda c: c["x0"])
        text = "".join(c["text"] for c in chars).strip()
        if not text:
            continue
        size = max(c["size"] for c in chars)
        out.append((top, text, size))
    return out


def is_fragment(s):
    """大字号标题碎片行判定：短行、无句末标点、非数字开头。"""
    return (
        bool(s)
        and len(s) <= 25
        and not re.match(r"^\d", s)
        and not re.search(r"[。；：！？,.!?;:）】]$", s)
    )


def process_body_page(page, headings, num2title, level1_nums, emitted):
    """处理一页正文：识别标题并切分 Markdown，返回行列表。"""
    out = []
    text = page.extract_text() or ""
    lines = [re.sub(r"\s+", " ", l).strip() for l in text.splitlines() if l.strip()]
    # 字体大小表（用于大字号裸编号判定）；同一文本可能同时出现大字号标题与小字号表格，取最大值
    size_map = {}
    for _, t, s in line_groups(page):
        size_map[t] = max(size_map.get(t, 0.0), s)

    i = 0
    while i < len(lines):
        line = lines[i]
        # 1) 内联编号标题（与目录条目精确匹配）：2.1 命令格式说明 / 4.1.1 查询...
        hit = num2title.get(line)
        if hit:
            num, level = hit
            if num not in emitted:
                out.append(f"{HEADING_MARK[level]} {num} {headings[num][1]}")
                emitted.add(num)
            i += 1
            continue
        # 2) 大字号裸编号（一级章标题）：如单独一行的 "1" / "5"
        if line in level1_nums and size_map.get(line, 0) >= MIN_HEADING_SIZE:
            num = line
            title = headings[num][1]
            # 吞掉其后 1~3 行标题碎片（须为目录标题的子串）
            j = i + 1
            while j < len(lines) and j - i <= MAX_FRAGMENTS:
                frag = lines[j]
                if is_fragment(frag) and frag in title:
                    j += 1
                else:
                    break
            if num not in emitted:
                out.append(f"# {num} {title}")
                emitted.add(num)
            i = j
            continue
        out.append(line)
        i += 1
    return out


def extract_one(source, emitted):
    """提取单份手册为 Markdown，返回 (page_count, out_path)。"""
    name = source["name"]
    src = source["src"]
    out = source["out"]
    expected = source["pages_expected"]

    with pdfplumber.open(str(src)) as pdf:
        actual = len(pdf.pages)
        print(f"[页数断言] {name}: 实际 {actual} / 预期 {expected}", end=" ")
        if actual != expected:
            print("→ 不一致！")
            raise SystemExit(f"{name} 页数与预期不一致: {actual} != {expected}")
        print("→ 一致 ✓")

        toc_pages = find_toc_pages(pdf)
        headings, entries = parse_toc(pdf, toc_pages)
        level1_nums = {n for n, (lvl, _t) in headings.items() if lvl == 1}
        num2title = {f"{n} {headings[n][1]}": (n, headings[n][0]) for n in headings}
        body_start = (toc_pages[-1] + 1) if toc_pages else 0

        out.parent.mkdir(parents=True, exist_ok=True)
        with open(out, "w", encoding="utf-8", newline="\n") as f:
            f.write(
                f"<!-- 生成信息: 源文件 {src.name} | PDF 页数 {actual} | "
                f"提取工具 tools/extract_pdfs.py | 编码 UTF-8 -->\n"
            )
            f.write("<!-- 说明: 本文件为可搜索文字版，由原书目录识别章节标题（#/##/###），供对照表与 API 文档等后续任务消费。 -->\n")
            # 1) 封面/版权/前言等前页
            for i in range(0, toc_pages[0] if toc_pages else body_start):
                f.write(PAGE_MARK.format(n=i + 1) + "\n")
                f.write((pdf.pages[i].extract_text() or "") + "\n\n")
            # 2) 结构化目录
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
                for ln in process_body_page(pdf.pages[i], headings, num2title, level1_nums, emitted):
                    f.write(ln + "\n")
                f.write("\n")
        print(f"[完成] {name} → {out}")
        return actual, out


def selftest(results):
    """内嵌自检：产物、关键词、章节数、乱码。返回退出码。"""
    print("\n==== 内嵌自检 ====")
    fails = 0
    for name, out, actual, expected in results:
        p = out
        if not p.exists() or p.stat().st_size == 0:
            print(f"[FAIL] {name} 产物缺失或为空: {p}")
            fails += 1
            continue
        content = p.read_text(encoding="utf-8")
        # 中文关键词（抽查）
        if name == "6W104":
            for kw in ["AccountService", "Memoryinterleaving", "修订记录"]:
                ok = kw in content
                print(f"[{'PASS' if ok else 'FAIL'}] {name} 含 {kw}")
                if not ok:
                    fails += 1
        else:
            for kw in ["简介", "进入BIOS界面"]:
                ok = kw in content
                print(f"[{'PASS' if ok else 'FAIL'}] {name} 含 {kw}")
                if not ok:
                    fails += 1
            # 6W116 源 PDF 无 "Memoryinterleaving"（已在探测阶段确认），仅提示不判失败
            if "Memoryinterleaving" in content:
                print(f"[PASS] {name} 含 Memoryinterleaving")
            else:
                print(f"[WARN] {name} 不含 Memoryinterleaving（源 PDF 6W116 中本无此串；"
                      f"该属性名在 6W104 中可检索到，见 task-1-report）")
        # 章节数
        heading_count = sum(1 for l in content.splitlines() if re.match(r"^#{1,3} ", l))
        threshold = 20 if name == "6W104" else 8
        ok = heading_count > threshold
        print(f"[{'PASS' if ok else 'FAIL'}] {name} 章节数 {heading_count} > {threshold}")
        if not ok:
            fails += 1
        # 乱码检查
        bad = content.count("\ufffd")
        ok = bad == 0
        print(f"[{'PASS' if ok else 'FAIL'}] {name} 替换符 U+FFFD 数量 = {bad}")
        if not ok:
            fails += 1
    print(f"\n自检结论: {'全部通过 ✓' if fails == 0 else f'{fails} 项失败'}")
    return 1 if fails else 0


def main():
    parser = argparse.ArgumentParser(description="H3C 手册 PDF → Markdown 文字版提取")
    parser.add_argument("--selftest", action="store_true", help="提取后运行内嵌自检")
    args = parser.parse_args()

    results = []
    for src in SOURCES:
        actual, out = extract_one(src, set())
        results.append((src["name"], out, actual, src["pages_expected"]))
    if args.selftest:
        sys.exit(selftest(results))
    print("\n全部提取完成。可用 --selftest 运行内嵌自检。")


if __name__ == "__main__":
    main()

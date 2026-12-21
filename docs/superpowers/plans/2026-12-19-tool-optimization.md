# 工具优化（按序 6 项）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development。每任务独立 subagent 实现 + 独立 reviewer 复查；脚本底层改动（T3/T4）必须单独独立复审。

**Goal:** 按述职整理出的短板顺序，逐项做低风险、复用现有资产的优化。

**Spec（依据）:** `docs/superpowers/specs/2026-12-19-tool-portfolio-review-design.md` §6.2 / §7.3。

**Tech Stack:** Bash（offline-stress / server-wipe）、Python 3.12（sds）、PowerShell/C#（server-restore、firpe 构建）、Markdown。

## Global Constraints

- 不动各工具已有对外接口/参数名/默认值语义；只做本清单内的改动。
- 脚本改动必须保持「入口 + 同名 lib」拆分结构；改函数体要同步对应 lib。
- 中文文件 UTF-8 无 BOM；`.ps1` UTF-8 带 BOM。
- 开发期不打包、不递增 VERSION，除非该任务本身就是版本治理。
- 每项完成后跑对应工具的**定向验证**（见各任务），不做无脑全量。

## Review Focus

1. **脚本底层行为漂移**：offline-stress / server-wipe 的默认行为（尤其压测强度、清盘动作）不得被无意改变。
2. **报告兼容性**：sds 报告新增来源标识后，旧调用方（测试里 `render_report(...)`）不得被破坏。
3. **回归门禁误伤**：T5 的"干跑"门禁绝不允许真写真盘/真删数据。
4. **版本治理一致性**：firpe 文档与 README 引用的版本必须落到同一个权威值（v43）。
5. **ARM64/信创**：改动不得破坏已有 aarch64 分支逻辑。

---

### Task 1: firpe-cleaner-native 版本信号统一（无逻辑风险）

**Files:**
- Create: `firpe-cleaner-native/VERSION`（内容 = 权威版本，见下）
- Modify: `firpe-cleaner-native/docs/产品文档/00_要素字典.md`（`{{当前版本}}`、`{{发布包名称}}` 两处占位改齐）
- Modify: `firpe-cleaner-native/dist/README.txt`（首行版本标注与"当前版本"一致；变更史保留）
- Modify: `firpe-cleaner-native/docs/产品文档/05_构建发布流程SOP.md`（版本取值指向 VERSION）

- [ ] Step 1: 以 **v43** 为权威版本（依据：`dist/README.txt` 变更记录到 v43，为最高且为发布说明）。创建 `VERSION` 文件，内容单行 `4.3.0` 或 `v43`（与既有命名风格一致，选 `v43`）。
- [ ] Step 2: 把 `00_要素字典.md` 的 `{{当前版本}}` 由 `v23` 改为 `v43`；`{{发布包名称}}` 由 `FirpeCleaner-Native-v23.zip` 改为 `FirpeCleaner-Native-v43.zip`（并核对体积描述是否需保留原样，保持不改）。
- [ ] Step 3: `dist/README.txt` 首行 `v43` 保持不变（已是权威）；在文首或末尾追加一行"版本以 `../VERSION` 为准"。
- [ ] Step 4: `05_构建发布流程SOP.md` 增补"版本唯一来源 = `firpe-cleaner-native/VERSION`"一句。
- [ ] Step 5: 验证：`Get-ChildItem firpe-cleaner-native -Recurse -Filter VERSION` 命中 1 个；grep 确认 `00_要素字典.md` 不再出现 `v23` 作为当前版本。
- [ ] Step 6: commit。

### Task 2: sds-log-parser 补版本位与报告来源标识

**Files:**
- Create: `sds-log-parser/VERSION`
- Modify: `sds-log-parser/sds_report.py`（报告页脚/头部加"工具版本 + 生成时间 + 输入包名"）
- Modify: `sds-log-parser/sds_parser.py`（把输入包名（basename）传给 `render_report`）

- [ ] Step 1: 创建 `VERSION`（`1.0.0`）。
- [ ] Step 2: `render_report(...)` 增加**可选参数** `source_name=None`（默认 None，保证旧调用不破）；在报告末尾（附录之后）追加来源行：`- 生成工具：sds-log-parser v<ver>；生成时间：<report_time>；输入包：<source_name or 未知>`。
- [ ] Step 3: `sds_parser.py::_run` 调用处传入 `source_name=base`。
- [ ] Step 4: 验证：`python sds_parser.py --help` 正常；用 `tests/run_tests.py` 定向跑与 `render_report` 相关的用例（`-k`/筛选渲染测试）全绿。
- [ ] Step 5: commit。

### Task 3: offline-stress-pkg 报告三项改进（脚本底层→独立复审）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-commands.sh`（info-before.txt 增加 hostname 与 dmidecode -t 1 段）
- Modify: `offline-stress-pkg/stress-lib-monitor.sh`（monitor.csv 增加按设备过滤的每盘吞吐列）
- Modify: `offline-stress-pkg/stress-lib-report.sh`（报告读取并展示每盘吞吐；设备标识优先 SN）
- （3c）`FULL_VMBYTES` 余量：**暂不改**，见下方 Ruling。

- [ ] Step 1（3a）: 在 info-before 生成块（`stress-lib-commands.sh` 约 605–626）**开头**插入：
  ```
  echo "==== hostname ===="
  hostname 2>&1
  echo "==== dmidecode -t 1 ===="
  if ! "$DMI_BIN" -t 1 2>&1; then echo "dmidecode 不可用（$DMI_BIN）"; fi
  ```
  （报告侧 `rp_hostname()` 已支持 `==== hostname ====` 段，无需改报告即可生效。）
- [ ] Step 2（3a 验证）: 语法检查 `bash -n stress-lib-commands.sh`；构造样例 info-before.txt 验证 `rp_device_id` 返回 hostname。
- [ ] Step 3（3b）: `monitor.csv` 在整机汇总列之后追加**按 devices.txt 目标盘逐盘**的 read/write MBps 列（设备集取 `$dir/devices.txt`；无该文件时退化为仅整机列，保持兼容）。
- [ ] Step 4（3b 报告）: `stress-lib-report.sh` 读取新列并展示每盘吞吐（无新列时仍按旧整机列展示）。
- [ ] Step 5: 语法检查 `bash -n` 三个改动文件；跑 `verify.sh`（只读五项检查）确认未破坏。
- [ ] Step 6: commit。**独立复审**：脚本底层改动，单独派 reviewer。

### Task 4: server-wipe-pkg 擦除合规报告（脚本底层→独立复审）

**Files:**
- Modify: `server-wipe-pkg/self-wipe.sh`、`server-wipe-pkg/wipe-live.sh`（新增 `--report <file>`：写清已执行的擦除方式、盘清单、时间、结果，并映射 NIST SP 800-88 语义：fast clean→Clear；`--secure`→Purge）

- [ ] Step 1: 设计并实现 `--report` 输出（默认不写，不给参数则行为完全不变）。
- [ ] Step 2: 语法检查 `bash -n`；构造 mock 环境干跑确认报告内容正确、且**不加 `--report` 时零行为变化**。
- [ ] Step 3: commit。**独立复审**。

### Task 5: 重操作工具最小回归门禁

**Files:**
- Create: `offline-stress-pkg/tests/run-dryrun.ps1`（或对应 `server-wipe-pkg/tests/`）— 只跑语法检查 + `verify.sh` 只读项 + 脚本 `-n` 受检；绝不真写盘。

- [ ] Step 1: 写只读门禁脚本：`bash -n` 全部 `*.sh` + `verify.sh`（如可无副作用执行）+ diag 只读项。
- [ ] Step 2: 本地跑通，输出 PASS/FAIL。
- [ ] Step 3: commit。

### Task 6: server-restore M1 收尾（脱敏 + 证据可导出）

**Files:**
- 依 `server-restore/` 现有 CLI/Core 现状确定（先读 `README.md`、`docs/使用手册-命令版.md`、`src/ServerRestore.Cli`）

- [ ] Step 1: 侦察结论：明确 M1 已有能力 vs 缺"报告脱敏/证据导出"。
- [ ] Step 2: 实现"报告不含口令/网段脱敏"与"证据（原始响应）可导出"。
- [ ] Step 3: `build.ps1 -Target restore -Test` 定向跑通。
- [ ] Step 4: commit。M2 写设备**不动**。

---

## Rulings

- **T3-3c（FULL_VMBYTES 26G→25G）暂不改**：该值由脚本按本机实测**自动推导**（非硬编码常量），改"默认值"无从落地；且下调会改变压测内存强度，属行为变更。按项目硬规则（压测参数按实测动态生成、禁止硬编码）与"行为变更需确认"，先只在报告"改进项"里保留建议，是否改为推导余量公式属**独立评审项**，暂缓。

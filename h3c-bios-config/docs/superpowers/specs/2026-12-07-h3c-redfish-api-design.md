# H3C HDM Redfish API 知识库与 Mock 平台 — 设计文档

日期：2026-12-07
工具目录：`h3c-bios-config/`
作者：superpowers 流程（brainstorm → design → plan → subagent 实现）

## 1. 意图（为什么做）

用户手上有两份官方手册，需要"随时快速查、问我即答"：
- **6W116**（109 页）：H3C G5 Hygon C86-3G BIOS 界面配置指南（GUI 怎么点）。
- **6W104**（549 页）：HDM Redfish 参考手册（API 怎么调）。

现状痛点：PDF 无法快速搜索；界面路径与 API 端点两本手册互相独立；用户不记得哪些操作 API 能不能做、正确调法是什么。目标：把两份手册变成"可搜索的知识库 + 界面↔API 关联 + 可调用的 mock 服务"，让用户后续问"如何配置 xxx"，即得界面步骤 + API 步骤 + 能否用 API。

## 2. 目标 / 非目标 / 反目标

**目标**
1. 两份 PDF 提取为文字版（Markdown，可搜索），提取脚本入库可复现。
2. 生成「配置项 → 界面路径 + API 端点/属性」对照表（后续 Q&A 的依据 + 用户可查）。
3. 把 6W104 整理成结构化 API 文档：端点/方法/请求/响应/参数（Markdown 源 + 单文件可搜索 HTML）。
4. 建立独立 mock 服务器并部署到本机（可 curl 调试），覆盖文档中常用端点。
5. 能力核实报告：哪些操作 API 做不了、正确调用方法是什么（如账号改密、密码策略、license、ipmi/ikvm、factory_default 等现场已知项）。

**非目标**
- 不修改现有生产脚本（H3C-Apply/Step/Check/Rev/Dhcp）的行为。
- 不把 mock 部署到任何真实服务器（仅本机 127.0.0.1）。
- 不逐页搬运 549 页正文（产出结构化摘要 + 全量文字版留档搜索）。

**反目标（失败的样子）**
- 对照表不准确 → 误导现场操作。所有映射以 6W116 原文路径 + 6W104 端点 + 真机注册表字段名为准。
- mock 与真实 HDM 行为偏离太多 → 调试结果不可信。mock 只做"已核实字段/端点"。

## 3. 约束与已有基础

- 运行环境：Windows + PowerShell 5.1（mock 复用现有 HttpListener 模式）；Python 3.12 + pdfplumber（提取，已装）。
- 复用：`tests/Mock-Redfish-Server.ps1`（HttpListener mock 基础）、`scripts/bios-targets.json`（真机字段名/允许值）、`scripts/H3C-Redfish-Lib.ps1`（端点契约）。
- 版本/打包惯例：`VERSION` + `pack.ps1`（每次改动递增版本，产出使用版+备份版 zip）；新文档/脚本同步进手册。
- 执行方式（用户固定）：Subagent-driven（每任务独立 subagent 实现 + 新 reviewer 复查 + 整支复查）。

## 4. 交付物与结构（全部在 h3c-bios-config 下）

```
h3c-bios-config/
├── VERSION / pack.ps1            （版本与打包，新增产物纳入）
├── tools/
│   ├── extract-pdfs.ps1          （调 python 提取两份 PDF → 文字版 md）
│   └── extract_pdfs.py           （pdfplumber 提取脚本，按目录/标题切章）
│   └── mock/
│       ├── HDM-Mock-Server.ps1   （独立 mock 服务器，覆盖常用端点，端口可配）
│       ├── mock-sample-data/     （各端点的样本 JSON，从 6W104 契约整理）
│       └── start-mock.ps1        （一键启动 + 自检 curl）
├── docs/
│   └── redfish-manual/
│       ├── 6W104-Redfish参考手册-文字版.md      （549 页全量文字，按章分节）
│       ├── 6W116-BIOS用户指南-文字版.md          （109 页全量文字，按章分节）
│       ├── 配置项-界面API对照表.md                （核心：GUI 路径 ↔ Redfish 属性/端点）
│       ├── 配置项-界面API对照表.xlsx              （同内容 Excel，便于筛选）
│       ├── HDM-Redfish-API文档.md                 （结构化 API 文档：端点/方法/参数/响应）
│       ├── HDM-Redfish-API文档.html               （单文件可搜索 HTML，浏览器打开即用）
│       └── API能力核实.md                         （哪些操作 API 做不了 + 正确调法）
```

## 5. 各部分如何构建（留给 subagent 的任务边界）

### 5.1 PDF 提取（tools/extract_pdfs.py + extract-pdfs.ps1）
- pdfplumber 逐页 `extract_text`；按目录页识别章节标题切分；输出 UTF-8 Markdown（保留章节层级 `#`）。
- 两张表/代码块（curl 示例、属性表）尽量用固定宽度文本保留可读性。
- 输出到 `docs/redfish-manual/`；脚本提交，可重跑。
- 验收：两份 md 生成、页数与 PDF 一致（抽样比对）、可按关键词 grep 命中。

### 5.2 配置项-界面API对照表（核心）
- **行：6W116 全量菜单树**（用户已拍板：不限于现有清单，把 6W116 里所有 BIOS 配置项都纳入，预计几十到上百项）。
- 列：配置项 | GUI 菜单路径（6W116 原文，逐级路径）| Redfish 属性名（真机注册表字段名）| API 端点+方法（6W104）| 允许值（注册表/参考表）| 能否用 API（是/否/待核实+原因）| 备注。
- 来源优先级：6W116 原文路径 > 真机注册表 > 6W104 > 参考表；**无实测依据的新项一律标"待核实（需机房验证）"**，绝不臆造。
- 全量菜单树按 6W116 章节组织（处理器/内存/启动/安全/网络/外设等分类），便于与 GUI 一一对应。
- 附带一张"仅 GUI 能做"清单（如部分只读项、BIOS Setup 密码等）。

### 5.3 API 文档（Markdown + HTML）
- 从 6W104 目录结构提取端点清单：认证、SessionService、Systems(1)/Bios、Bios/Settings、Registries、AccountService/Accounts、PasswordPolicy、Managers(1)/NetworkProtocol、EthernetInterfaces、Actions/Reset、Storages、Chassis 等。
- 每个端点：资源路径 | 方法 | 用途 | 请求体字段 | 响应要点 | curl 示例（真实命令）。
- HTML：单文件自包含（内联 CSS/JS），顶部搜索框过滤端点/字段，表格展示，浏览器直接打开。

### 5.4 Mock 服务器（tools/mock/）
- 基于 `tests/Mock-Redfish-Server.ps1` 扩展成独立模块：覆盖上述端点，行为对齐 6W104 契约（含 400 校验：允许值、RoleId 必填、密码策略等真机行为）。
- 端口默认 19080（可配 -Port）；`start-mock.ps1` 启动 + 自检（GET root / Bios / PATCH 允许值/非法值 400）。
- 认证：Basic + Session 双模式（对齐真机）。
- 部署说明：写入 `tools/mock/README.md`（本机启动、curl 示例、与真机差异说明）。

### 5.5 API 能力核实报告（docs/redfish-manual/API能力核实.md）
- **证据口径（用户已拍板）：以已有实测 + 文档为准；没有实测依据的项标"待核实（需机房验证）"，构建期间不连真机。**
- 逐项核实（依据 6W104 + 现场证据）：
  - 账号改密：PATCH Accounts/{id}，**必须带 RoleId**（现场 400 实测）→ 能做。
  - 密码复杂度策略：API 可探测/关闭（字段名变体多），部分型号仅 HDM Web。
  - 创建账号：POST 必带 Locked（实测）。
  - ipmi/ikvm 协议开关：NetworkProtocol PATCH → 能做；**ikvm license 激活状态 API 查不了**（需 HDM Web）。
  - factory_default_configuration_accounts：组合判定（账号启用+IPMI+SOL）→ 部分 API 可读、完整性需 Web。
  - BIOS 属性：凡出现在 Bios.Attributes 的字段均可 PATCH；**不在 Attributes 的（如 BootOrder USB 项）只能 GUI**。
  - 结论表：配置项 | API 能做？| 正确调法 | 仅 GUI 说明。

## 6. 我的决策（builder 可自行落地，无需再问）
1. mock 用 PowerShell 5.1 HttpListener（与工具同栈、Windows 直跑），不用 Python。
2. API 文档 HTML 用单文件静态页（无后端），Python 脚本生成或手工整理均可。
3. 提取脚本提交入库；PDF 源文件不入库（在 input/ 本地，git 忽略与否按仓库现状）。
4. 对照表先 Markdown 交付，Excel 为导出便利版（列同 Markdown）。
5. 版本：全部完成后递增 VERSION 并打包（使用版+备份版），新增文档进 zip。

## 7. 交给 builder 的自由度
- 6W104 549 页：API 文档/Mock 只覆盖"常用 + 现场涉及"端点（上面 5.3 清单），非全量搬页；全量文字版 md 留档供搜索。
- **对照表行 = 6W116 全量菜单树（用户拍板）**；某配置项在真机注册表/6W104 无对应时，标"仅 GUI"或"待核实"，不强行编造 API 字段名。
- 全量菜单树的"待核实"项按 6W116 章节分组呈现，便于用户后续在机房按表逐项验证。

## 8. 验收标准
- 两份文字版 md 生成，grep 关键词（如 Memoryinterleaving、AccountService）可命中。
- **对照表覆盖 6W116 全量菜单树（预计几十~上百项）**，每项含 GUI 路径；能 API 的给出属性/端点，不能的标"仅 GUI"或"待核实（需机房验证）"；现有清单 13 项 + 内置确认项必须精确（实测证据）。
- API 文档 ≥ 10 个端点，curl 示例可直接执行；HTML 搜索可用。
- mock 启动后：GET Bios、PATCH 合法值 200、非法值 400、账号 PATCH 缺 RoleId 400——与真机行为一致。
- API能力核实.md 覆盖 ≥ 8 个"现场相关"操作（含改密、建号、复杂度、ikvm/ipmi、factory_default、BootOrder），无实测依据的项标"待核实"。

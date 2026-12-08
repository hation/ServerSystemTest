# H3C Redfish API 知识库与 Mock 平台 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development（用户已固定执行方式）实现本计划。步骤用复选框（`- [ ]`）跟踪。

**Goal:** 把 6W104（Redfish API 手册，549 页）与 6W116（BIOS 界面指南，109 页）变成可搜索文字版 + 界面↔API 全量对照表 + 结构化 API 文档（Markdown+HTML）+ 本机可调 mock + API 能力核实报告。

**Architecture:** PDF 用 Python pdfplumber 提取为按章 Markdown（工具入库可重跑）；对照表/API 文档基于 6W104/6W116 文字版 + 现有 `bios-targets.json`（真机字段名）+ 已实测证据构建，无实测依据标"待核实"；mock 复用 `tests/Mock-Redfish-Server.ps1` 扩展为独立模块（PS5.1 HttpListener，端口可配，行为对齐真机）。

**Tech Stack:** Python 3.12 + pdfplumber（提取）；PowerShell 5.1 HttpListener（mock）；Markdown + 单文件 HTML（文档）。

**Spec:** `docs/superpowers/specs/2026-12-07-h3c-redfish-api-design.md`

## Global Constraints

- 对照表行 = 6W116 全量菜单树；无实测依据的项一律标"待核实（需机房验证）"，绝不臆造 API 字段名。
- 证据口径：以已有实测 + 文档为准，构建期间不连真机。
- 不修改现有生产脚本（H3C-Apply/Step/Check/Rev/Dhcp）行为。
- 所有新文档/脚本输出为 UTF-8；PS5.1 读取中文脚本需 UTF-8 BOM（写入后补 BOM）。
- mock 仅本机 127.0.0.1；不部署到真实服务器。
- 版本/打包：完成后 VERSION 递增 + pack.ps1 纳入新产物，产出使用版+备份版 zip。
- 提交消息格式 `type(scope): 一句话` + body 三要素（原因/改动/影响）。

## Review Focus

1. **提取不完整/乱码**：两份 md 页数应与 PDF 一致（6W104=549、6W116=109），关键词可 grep 命中 → 在 Task 1 验证步骤固定页数断言。
2. **对照表臆造字段**：无实测依据的项若编造 API 字段名会误导现场 → Task 2 要求"仅 GUI/待核实"标注，13 实测项精确。
3. **mock 与真机 400 语义偏差**：允许值/缺 RoleId/带地址字段切换 DHCP 等 400 行为要复刻 → Task 4 自检含非法值 400 断言。
4. **中文编码损坏**：Python 写 md、PS 写 mock 均可能 GBK 污染 → Task 1/4 验收 grep 中文关键词。
5. **HTML 依赖外网/JS**：搜索失效会废 → Task 3 HTML 单文件自包含、无外链，本地双击可用。

---

### Task 1: PDF 提取工具（文字版手册）

**Files:**
- Create: `tools/extract_pdfs.py`
- Create: `tools/extract-pdfs.ps1`
- Create: `docs/redfish-manual/6W104-Redfish参考手册-文字版.md`（生成物）
- Create: `docs/redfish-manual/6W116-BIOS用户指南-文字版.md`（生成物）
- Test: `tools/extract_pdfs.py` 内嵌自检参数

**Interfaces:**
- Produces: 两份 Markdown 文字版手册；`extract-pdfs.ps1`（无参运行，输出路径固定）；供 Task 2（6W116 菜单树）与 Task 3（6W104 端点）消费。

- [ ] **Step 1: 写提取脚本（先实现，后按生成物验收）**

`tools/extract_pdfs.py`：pdfplumber 打开两份 PDF；逐页 `extract_text`；用第 3-6 页目录识别章节标题，按一级/二级标题切分，输出 Markdown（`# 章节` / `## 小节`）；表格行尽量保持原样。源 PDF 路径与输出路径写成常量（input/ 下两文件 → docs/redfish-manual/ 两 md）。注意 `&`、`#` 等特殊字符（pdfplumber 原样输出即可）。全部 UTF-8。

`tools/extract-pdfs.ps1`：`python tools/extract_pdfs.py`；检查 $LASTEXITCODE 与产物存在；失败退出码非 0。头部注释含用法。

- [ ] **Step 2: 运行提取，生成两份文字版**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools/extract-pdfs.ps1`（cwd=h3c-bios-config）
Expected: 退出 0；两个 md 生成。

- [ ] **Step 3: 验收（页数与关键词）**

Run: python 一行脚本读取两份 md 中的"第 X 页/页码"标记或按章节数抽查；另 `Select-String` 关键词。
Expected: `Select-String -Path "docs/redfish-manual/6W116-BIOS用户指南-文字版.md" -Pattern "Memoryinterleaving"` 命中；`6W104...md` 中 `AccountService` 命中；两份 md 章节数 > 20（6W104）/> 8（6W116）。中文无乱码（抽查行首标题）。

- [ ] **Step 4: 提交**

```bash
git add tools/extract_pdfs.py tools/extract-pdfs.ps1 docs/redfish-manual/6W104-Redfish参考手册-文字版.md docs/redfish-manual/6W116-BIOS用户指南-文字版.md
git commit -m "feat(h3c-bios): PDF 手册提取为可搜索文字版（6W104/6W116）"
```

---

### Task 2: 6W116 全量菜单树 → 配置项-界面API对照表

**Files:**
- Create: `docs/redfish-manual/配置项-界面API对照表.md`
- Create: `docs/redfish-manual/配置项-界面API对照表.xlsx`
- Test: 校验脚本（一次性）

**Interfaces:**
- Consumes: Task 1 的 6W116 文字版；`scripts/bios-targets.json`（13 项 + dieMode/prereq 标记）；真机注册表字段名（bios-targets + 内置确认项）。
- Produces: 对照表 md（后续 Q&A 依据）+ xlsx。

- [ ] **Step 1: 从 6W116 文字版提取全量菜单树**

读 `docs/redfish-manual/6W116-BIOS用户指南-文字版.md`，按章节列出全部 BIOS 配置项（处理器/内存/启动/安全/网络/外设/高级等分类），每条记录 GUI 逐级路径（如 "Advanced → CPU Configuration → ..."）。产出清单写入任务内临时文件 `tools/tmp-menu-tree.json`。

- [ ] **Step 2: 生成对照表 Markdown**

列：配置项 | GUI 菜单路径（6W116 原文）| Redfish 属性名 | API 端点+方法 | 允许值 | 能否用 API（是/否/待核实+原因）| 备注。
映射规则：属性名/允许值优先取 `bios-targets.json` + 内置确认项（13 项精确、实测）；其余项查 6W116/6W104 文字版，查不到 API 对应标"仅 GUI"；能推断但不实测的标"待核实（需机房验证）"。绝不编造字段名。
输出 `docs/redfish-manual/配置项-界面API对照表.md`。

- [ ] **Step 3: 导出 Excel 便利版**

用 Python（openpyxl，若无则 pip install openpyxl）从 md 表格生成 `配置项-界面API对照表.xlsx`（列同 md，自动列宽，冻结表头）。

- [ ] **Step 4: 验收**

Run: 临时脚本断言——md 表格行数 ≥ 40（全量菜单树）；含"Advanced"、'Memoryinterleaving' 等关键词行；13 实测项行中 Redfish 属性名非空；出现"仅 GUI"与"待核实（需机房验证）"标注至少各 1 处；xlsx 行数 = md 行数。
Expected: 全部通过。

- [ ] **Step 5: 提交**

```bash
git add docs/redfish-manual/配置项-界面API对照表.md docs/redfish-manual/配置项-界面API对照表.xlsx tools/tmp-menu-tree.json
git commit -m "docs(h3c-bios): 6W116 全量菜单树对照表（界面↔API）"
```

---

### Task 3: 结构化 API 文档（Markdown + 单文件 HTML）

**Files:**
- Create: `docs/redfish-manual/HDM-Redfish-API文档.md`
- Create: `docs/redfish-manual/HDM-Redfish-API文档.html`
- Test: 临时校验脚本

**Interfaces:**
- Consumes: Task 1 的 6W104 文字版；现有端点契约（H3C-Redfish-Lib 端点）。
- Produces: API 文档 md + html（Task 4 mock 的端点范围依据）。

- [ ] **Step 1: 从 6W104 提取端点清单并结构化**

读 `docs/redfish-manual/6W104-Redfish参考手册-文字版.md`，整理 ≥ 10 个端点：认证（Basic/Session）、SessionService/Sessions、Systems/1、Systems/1/Bios、Systems/1/Bios/Settings、Registries、AccountService/Accounts（CRUD）、AccountService/PasswordPolicy、Managers/1、Managers/1/NetworkProtocol、EthernetInterfaces/eth0|eth1、Actions/ComputerSystem.Reset、Storages、Chassis/1。
每端点：资源路径 | 方法 | 用途 | 请求体字段（含必填，如 Password 需 RoleId）| 响应要点 | curl 示例（`curl -sk --http1.1 --noproxy "*" -u admin:PASS ...`）。
输出 `docs/redfish-manual/HDM-Redfish-API文档.md`。

- [ ] **Step 2: 生成单文件可搜索 HTML**

自包含 HTML（内联 CSS/JS，无外链）：顶部搜索框（实时过滤端点/字段），端点表格 + 详情区，浏览器双击即用。数据与 md 一致。输出 `docs/redfish-manual/HDM-Redfish-API文档.html`。

- [ ] **Step 3: 验收**

Run: 临时脚本断言 md 端点行 ≥ 10；curl 示例均含 `-u admin`；HTML 文件包含 `<input`（搜索框）且无 `http` 外链（除示例 curl 文本）；用 Select-String 抽查"RoleId"、"PasswordPolicy" 命中 md。
Expected: 全部通过。

- [ ] **Step 4: 提交**

```bash
git add docs/redfish-manual/HDM-Redfish-API文档.md docs/redfish-manual/HDM-Redfish-API文档.html
git commit -m "docs(h3c-bios): 结构化 Redfish API 文档（Markdown+可搜索 HTML）"
```

---

### Task 4: 独立 Mock 服务器（本机部署）

**Files:**
- Create: `tools/mock/HDM-Mock-Server.ps1`
- Create: `tools/mock/mock-sample-data/`（bios/settings/registry/accounts/password_policy/eth0/eth1/networkprotocol/storages 样本 JSON，从 6W104 契约整理）
- Create: `tools/mock/start-mock.ps1`（启动 + 自检 curl）
- Create: `tools/mock/README.md`（部署说明）
- Test: `start-mock.ps1` 自检内置断言

**Interfaces:**
- Consumes: `tests/Mock-Redfish-Server.ps1` 的路由/行为模式；Task 3 端点清单。
- Produces: 可独立启动的 mock（默认 127.0.0.1:19080，-Port 可配），供用户 curl 调试。

- [ ] **Step 1: 移植并扩展 mock**

复制 `tests/Mock-Redfish-Server.ps1` 核心（HttpListener、StateFile、LogFile、AuthMode Basic/Session401）到 `tools/mock/HDM-Mock-Server.ps1`，扩展端点覆盖 Task 3 清单：Systems/1/Bios(+Settings 缺 Attributes 变体)、Registries(含 .json 本体 + 壳)、AccountService/Accounts（POST 需 Locked、PATCH 需 RoleId）、PasswordPolicy、Managers/1/NetworkProtocol、EthernetInterfaces eth0/eth1（DHCP 最小 body、带地址字段 400）、Reset、Storages、Chassis/1。样本数据放 `mock-sample-data/`。写 BOM。

- [ ] **Step 2: 写 start-mock.ps1 自检**

`start-mock.ps1 -Port 19080`：启动 mock（后台作业）→ 自检 curl：GET root 200；GET Bios 200；PATCH 合法值 200；PATCH 非法值 400（PropertyValueNotInList）；PATCH 账号缺 RoleId 400；PATCH eth1 DHCP 带地址字段 400。全部通过输出"自检通过"并保持 mock 运行（-Stop 关闭）。

- [ ] **Step 3: 验收**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19081`
Expected: 退出 0，输出"自检通过"；另手动 curl 一条 `curl -sk --noproxy "*" http://127.0.0.1:19081/redfish/v1/Systems/1/Bios` 返回 JSON（含 Memoryinterleaving）。
再跑 `start-mock.ps1 -Port 19081 -Stop` 确认停止。

- [ ] **Step 4: 提交**

```bash
git add tools/mock/
git commit -m "feat(h3c-bios): 独立 HDM Redfish mock 服务器（本机可 curl 调试）"
```

---

### Task 5: API 能力核实报告

**Files:**
- Create: `docs/redfish-manual/API能力核实.md`
- Test: 临时校验脚本

**Interfaces:**
- Consumes: 已有实测证据（RoleId/Locked 必填、DHCP 400、复杂度字段变体、ikvm license 不可查等）+ 6W104 文字版。
- Produces: 结论表（配置项 | API 能做？| 正确调法 | 仅 GUI 说明）。

- [ ] **Step 1: 逐项核实并写报告**

覆盖 ≥ 8 项：账号改密（PATCH Accounts/{id} 带 Password+RoleId，实测）；创建账号（POST 带 Locked+Enabled，实测）；密码复杂度策略（API 探测/关闭字段名变体，部分仅 Web）；ipmi 协议开关（NetworkProtocol PATCH，实测）；ikvm 开关（PATCH 能做）与 **ikvm license 激活状态（API 查不了，仅 HDM Web）**；factory_default_configuration_accounts（组合判定：账号启用+IPMI+SOL，完整性需 Web）；BIOS 属性 PATCH（Attributes 内可改）；**BootOrder USB（不在 Attributes，仅 GUI）**；DHCP 切换（PATCH 最小 body，实测）。无实测依据的标"待核实（需机房验证）"。输出 md。

- [ ] **Step 2: 验收**

Run: 临时脚本断言 md 含"账号改密"、"ikvm license"、"BootOrder"、"RoleId"、"Locked"、"DHCP"关键词；"待核实"标注 ≥ 2 处。
Expected: 全部通过。

- [ ] **Step 3: 提交**

```bash
git add docs/redfish-manual/API能力核实.md
git commit -m "docs(h3c-bios): API 能力核实报告（能做/不能做+正确调法）"
```

---

### Task 6: 收尾（版本/打包/手册同步/推送）

**Files:**
- Modify: `VERSION`（1.0.21 → 1.1.0，新增功能+次版本）
- Modify: `pack.ps1`（docs/redfish-manual/ 循环拷贝、tools/ 纳入 zip）
- Modify: `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`（新增"知识库与 Mock"章节：文字版手册/对照表/API 文档/mock 启动用法）
- Modify: `docs/superpowers/notes/2026-12-05-h3c-bios-config.md`（记录本次交付）

- [ ] **Step 1: 更新 VERSION 与 pack.ps1**

VERSION → `1.1.0`；pack.ps1 增加 `docs/redfish-manual/` 与 `tools/mock/` 拷贝进 zip。

- [ ] **Step 2: 手册新增章节 + 交付记录**

两份手册加"知识库与 Mock"章节（含 mock 启动命令、文档位置）；notes 记录。

- [ ] **Step 3: 全量回归 + 打包**

Run: `tests/run-all.ps1` Expected: 10/10 通过（生产脚本未动，应全绿）。
Run: `pack.ps1` Expected: 使用版+备份版 zip（版本 1.1.0），zip 内含新文档与 mock。

- [ ] **Step 4: 提交并推送**

```bash
git add -A
git commit -m "feat(h3c-bios): Redfish 知识库与 Mock 平台交付；版本 1.1.0"
git push origin main
```

---

## 自审结论（对照 Spec §5/§8）

- 5.1 提取 → Task 1；5.2 全量菜单树对照表 → Task 2；5.3 API 文档 md+html → Task 3；5.4 mock+部署 → Task 4；5.5 能力核实 → Task 5；§6 版本打包 → Task 6。无缺口。
- Review Focus 每条均落在对应任务验证步骤（页数断言→T1、臆造字段→T2、400 语义→T4、中文编码→T1/T4、HTML 无外链→T3）。

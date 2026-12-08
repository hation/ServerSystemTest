# 多品牌 Redfish 适配 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在不改变 H3C 现有行为与 CLI/GUI 契约的前提下，把 BIOS/账号/网络/重启/快照/发现/FRU 适配到 Dell、HPE、华为、联想、浪潮、中科可控，并建立“加品牌只加配置”的适配层。

**Architecture:** 新增 `scripts/H3C-Brand-Lib.ps1`（品牌识别、资源解析、钩子调度）与 `scripts/brands/*.brand.json`（声明式 profile）；所有入口脚本改为消费 `$script:RfRes` 统一资源路径。非 H3C 的 BIOS 语义清单在运行时编译成现有 manifest 行，复用现有 plan/verdict 逻辑。新品牌接入只加 profile + 映射 + Mock + 文档。

**Tech Stack:** Windows PowerShell 5.1、curl.exe、pdfplumber（仅文档提取）、现有 Mock Redfish 服务器与 PowerShell 断言测试。

**Spec:** `docs/superpowers/specs/2026-12-08-multi-brand-redfish-adaptation-design.md`

## Global Constraints

- 仅 Windows PowerShell 5.1；不得引入除 `curl.exe`、现有 `ipmitool.exe` 之外的新运行时依赖。
- 不重命名、不删除、不改变任何既有参数的类型/顺序/默认值；新参数只能追加在参数块末尾。
- `H3C-FRU.ps1` 的 `-Yes/-OutDir/-BackupFile` 与 `result.json` / `progress.jsonl` 字段不变；`mode` 只允许新增值。
- H3C 现有 20 项测试必须全绿；H3C 默认输出、错误消息、交互流程不变。
- 所有输出/日志/快照不得包含密码或 Token；FRU 写前备份、写后回读、跨机 SN 校验保持。
- 文档文字版 UTF-8、无 U+FFFD、保留 `<!-- PDF 第 N 页 -->` 页标记。
- 版本号最终为 `1.7.0`，产出 `dist/h3c-bios-config.zip` 与 `dist/h3c-bios-config-v1.7.0.zip`，两者内容一致。

## Review Focus

1. **非 `1` 系统 ID 的真机**（Dell `System.Embedded.1`、浪潮 `System1`）：连接、BIOS、账号、网络、重启、快照都必须走解析结果，不能 404 或退回 `/Systems/1`。
2. **待生效资源不是 `Bios/Settings` 的品牌**（联想 `Bios/Pending`）：读取、写入、快照、恢复都必须使用解析出的 `BiosSettings`，不能硬编码 Settings。
3. **FRU 只读字段**：Redfish 标准/OEM 模式下，提交非 `asset_tag` 字段必须在写设备前拒绝，不能静默忽略或整块覆盖 EEPROM。
4. **H3C 回归**：任何改造后，H3C 的变更清单、核对结论、CSV 列、FRU 结果必须与改造前一致。
5. **未知/混合品牌**：识别失败时回退通用 profile；未确认的 BIOS 项只核对不写；错误信息必须指出品牌与候选路径，不能盲 PATCH。

---

## File Structure

```
h3c-bios-config/
├── scripts/
│   ├── H3C-Redfish-Lib.ps1              # 修改：dot-source 品牌库；Connect 探测改集合；账号/网络/FRU 用 RfRes
│   ├── H3C-Brand-Lib.ps1                # 新增：profile 加载、品牌识别、资源解析、钩子调度、manifest 编译
│   ├── H3C-Apply-All.ps1                # 修改：Get-ActiveManifest + RfRes + -Brand/-MapPath
│   ├── H3C-CheckAll.ps1                 # 修改：同上 + profile checkItems
│   ├── H3C-Step.ps1                     # 修改：同上 + profile menuExtras
│   ├── H3C-Step-Rev.ps1                 # 修改：RfRes
│   ├── H3C-SetBmcDhcp.ps1               # 修改：管理口解析 + Set-BrandDhcp
│   ├── H3C-Bios-Snapshot.ps1            # 修改：快照 v2 + 品牌护栏 + RfRes
│   ├── H3C-FRU.ps1                      # 修改：品牌 FRU 映射 + 标准/OEM 模式
│   ├── H3C-IpmiFru.ps1                  # 不改（仅确认接口）
│   ├── H3C-Discover.ps1                 # 不改（输出字段不变）
│   ├── brands/
│   │   ├── _default.brand.json / _template.brand.json / _template.brand.ps1
│   │   ├── h3c.brand.json + h3c.brand.ps1
│   │   ├── xorcore.brand.json
│   │   ├── dell.brand.json + dell.brand.ps1
│   │   ├── hpe.brand.json + hpe.brand.ps1
│   │   ├── huawei.brand.json
│   │   ├── lenovo.brand.json
│   │   └── inspur.brand.json
│   └── bios-profiles/
│       ├── requirements.json
│       ├── h3c.map.json / dell.map.json / hpe.map.json / huawei.map.json / lenovo.map.json / inspur.map.json / xorcore.map.json
│       └── dell.fru.json / hpe.fru.json / huawei.fru.json / lenovo.fru.json / inspur.fru.json / xorcore.fru.json
├── tools/
│   ├── extract_vendor_pdfs.py           # 新增：通用 PDF→Markdown
│   └── vendor-docs/                     # 新增：联网补抓的源文档（打包排除）
├── docs/redfish-manual/vendors/
│   ├── README.md                        # 新增：文档索引
│   ├── 多品牌能力矩阵.md                 # 新增
│   └── <brand>/*-文字版.md               # 新增
├── tests/
│   ├── Mock-Redfish-Server.ps1          # 修改：-Brand + 多品牌路由
│   ├── test-doc-coverage.ps1            # 新增
│   ├── test-brand-detect.ps1            # 新增
│   ├── test-brand-resolver.ps1          # 新增
│   ├── test-bios-profiles.ps1           # 新增
│   ├── test-multibrand-bios.ps1         # 新增
│   ├── test-multibrand-accounts.ps1     # 新增
│   ├── test-multibrand-network.ps1      # 新增
│   ├── test-multibrand-snapshot.ps1     # 新增
│   ├── test-multibrand-fru.ps1          # 新增
│   └── run-all.ps1                      # 修改：登记新测试
└── gui/src/H3CFruGui.Core/ResultParser.cs # 修改：两个 mode 标签
```

---

### Task 1: 通用 PDF 提取器与本地品牌文档文字版

**Files:**
- Create: `tools/extract_vendor_pdfs.py`
- Create: `docs/redfish-manual/vendors/huawei/华为iRM-Redfish接口说明02-文字版.md`
- Create: `docs/redfish-manual/vendors/lenovo/Lenovo-SR650-XCC-REST-API-Guide-7th-文字版.md`
- Create: `docs/redfish-manual/vendors/lenovo/Lenovo-XCC-REST-API-Guide-5th-留档.md`
- Create: `docs/redfish-manual/vendors/inspur/浪潮-BMC规格书2017-文字版.md`
- Create: `docs/redfish-manual/vendors/dell/Dell-Redfish-白皮书-2018-文字版.md`
- Test: `python tools/extract_vendor_pdfs.py --selftest`

**Interfaces:**
- Consumes: 无（独立脚本，Python 3.12 + pdfplumber 0.11）。
- Produces: `DOCS` 列表结构 `{name, src, out, pages_expected, keywords[], toc_strategy}`；`extract_one(doc) -> (pages, out_path)`；`selftest(results) -> int`。

- [ ] **Step 1: 写失败自检**

在 `extract_vendor_pdfs.py` 的 `selftest()` 中先写断言：每个输出文件存在、非空、`U+FFFD` 计数为 0、页标记数等于源 PDF 页数、关键词命中（华为 `AccountService`/`Bios`，联想 `Bios`/`Pending`，浪潮 `FRU`/`AccountService`，Dell `Redfish`/`BIOS`）。此时文件不存在，运行应非零退出。

- [ ] **Step 2: 运行确认失败**

Run: `python tools/extract_vendor_pdfs.py --selftest`
Expected: 非零退出，输出“产物缺失”。

- [ ] **Step 3: 实现提取器**

配置 `DOCS` 指向 `ServerRedfishApi` 下 5 份本地文档（华为 892 页、联想 7 版 330 页、联想 5 版 290 页、浪潮 73 页、Dell 白皮书 43 页）。逐页 `extract_text()`，写 `<!-- PDF 第 N 页 -->`；目录识别复用 `extract_pdfs.py` 的点线逻辑，失败时改用 `^\d+(\.\d+){0,2}\s+` 编号标题，仍失败则保留全文；输出 UTF-8、`\n`。`pages_expected` 做断言，关键词缺失时输出 WARN 不失败（仅 `U+FFFD`、页数、空文件失败）。

- [ ] **Step 4: 运行自检通过**

Run: `python tools/extract_vendor_pdfs.py --selftest`
Expected: 全部 PASS，退出码 0。

- [ ] **Step 5: 提交**

```powershell
git add tools/extract_vendor_pdfs.py docs/redfish-manual/vendors
git commit -m "docs: 新增通用 PDF 提取器与华为/联想/浪潮/戴尔文档文字版"
```

---

### Task 2: 联网补抓 HPE/Dell/浪潮最新文档并转文字

**Files:**
- Create: `tools/vendor-docs/`（下载源文件）
- Create: `docs/redfish-manual/vendors/hpe/iLO5-REST-API-文字版.md`
- Create: `docs/redfish-manual/vendors/dell/Dell-iDRAC9-Redfish-API-Guide-文字版.md`
- Create: `docs/redfish-manual/vendors/inspur/浪潮-Redfish接口-补充-文字版.md`
- Create: `tools/vendor-docs/SOURCES.md`
- Modify: `tools/extract_vendor_pdfs.py`（追加联网文档到 `DOCS`，标记 `optional=True`）
- Modify: `pack.ps1`（打包时排除 `tools/vendor-docs`）

**Interfaces:**
- Consumes: Task 1 的 `extract_one` / `selftest`。
- Produces: `DOCS[*].optional` 字段；可选文档缺失时 selftest 输出 `SKIP` 且不失败。

- [ ] **Step 1: 写失败自检**

在 `selftest` 增加：`optional=True` 且源文件不存在 → 输出 `SKIP`，但要求 `SOURCES.md` 存在并记录该文档的尝试结果与替代方案。

- [ ] **Step 2: 运行确认失败**

Run: `python tools/extract_vendor_pdfs.py --selftest`
Expected: FAIL “SOURCES.md 缺失”。

- [ ] **Step 3: 抓取与转换**

用 `curl.exe`/WebFetch 抓取：
- HPE：`https://hewlettpackard.github.io/ilo-rest-api-docs/ilo5/`（HTML → 文字；若站点为 JS SPA，抓同仓库 `docs/` 的 Markdown 或直接记录“文档不足”）
- Dell：iDRAC9 Redfish API Guide（官方 PDF；若 403，使用本地白皮书 + `iDRAC-Redfish-Scripting` 示例定位，记录“文档不足”）
- 浪潮：官方 Redfish 手册（若找不到，使用 `inspur.pdf` + 通用 Redfish 标准，记录“文档不足”）

下载源文件放 `tools/vendor-docs/`，`SOURCES.md` 记录 URL、日期、结果（成功/失败/替代）。HTML 用 `html.parser` 提取正文，套用页标记可选。

- [ ] **Step 4: 运行自检**

Run: `python tools/extract_vendor_pdfs.py --selftest`
Expected: 成功文档 PASS，失败文档 SKIP，退出码 0。

- [ ] **Step 5: 打包排除**

`pack.ps1` 复制 `tools` 后删除 staging 内的 `tools/vendor-docs`，并断言 zip 内不含该目录。

- [ ] **Step 6: 提交**

```powershell
git add tools/vendor-docs tools/extract_vendor_pdfs.py docs/redfish-manual/vendors pack.ps1
git commit -m "docs: 补抓 HPE/戴尔/浪潮 Redfish 文档并转文字，打包排除源文件"
```

---

### Task 3: 文档索引与多品牌能力矩阵

**Files:**
- Create: `docs/redfish-manual/vendors/README.md`
- Create: `docs/redfish-manual/vendors/多品牌能力矩阵.md`
- Test: `tests/test-doc-coverage.ps1`

**Interfaces:**
- Consumes: Task 1/2 的输出文件。
- Produces: 矩阵表固定列 `品牌 | 认证 | 资源发现 | BIOS读 | 待生效资源 | BIOS写 | 注册表 | Job | 账号 | 密码策略 | 管理口/DHCP | 重启 | FRU读 | AssetTag写 | IPMI全字段 | 已知限制`。

- [ ] **Step 1: 写失败测试**

`tests/test-doc-coverage.ps1` 断言：
- `README.md` 存在，且包含每个已生成文字版的相对路径；
- 矩阵包含 8 个品牌行（H3C/XorcoreBMC/Dell/HPE/Huawei/Lenovo/Inspur/Unknown）；
- 矩阵包含上述 16 列；
- 每个“支持/部分”单元格在同页有出处（`p.` 或 `§` 或“示例”）；
- 文档不足的单元格含“文档不足”。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-doc-coverage.ps1`
Expected: exit 1（文件不存在）。

- [ ] **Step 3: 写索引与矩阵**

索引列出：品牌、文档名、版本/日期、源、页数、输出路径、状态（可用/留档/文档不足）。矩阵按设计 §10.3 填写；已核实事实写页码，未核实写“文档不足/待真机”。

- [ ] **Step 4: 运行测试通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-doc-coverage.ps1`
Expected: exit 0，输出“文档覆盖检查通过”。

- [ ] **Step 5: 登记测试**

把 `test-doc-coverage.ps1` 追加到 `tests/run-all.ps1` 的 `$script:testFiles` 末尾，并加入 `$script:fastTests`。

- [ ] **Step 6: 提交**

```powershell
git add docs/redfish-manual/vendors tests/test-doc-coverage.ps1 tests/run-all.ps1
git commit -m "docs: 新增品牌文档索引与多品牌能力矩阵"
```

---

### Task 4: 品牌 profile、加载器与品牌识别

**Files:**
- Create: `scripts/H3C-Brand-Lib.ps1`
- Create: `scripts/brands/_default.brand.json`、`_template.brand.json`、`_template.brand.ps1`
- Create: `scripts/brands/h3c.brand.json`、`xorcore.brand.json`、`dell.brand.json`、`hpe.brand.json`、`huawei.brand.json`、`lenovo.brand.json`、`inspur.brand.json`
- Modify: `scripts/H3C-Redfish-Lib.ps1`（文件末尾 dot-source `H3C-Brand-Lib.ps1`；扩展 `ConvertTo-HdmVendorName`）
- Test: `tests/test-brand-detect.ps1`

**Interfaces:**
- Produces（后续任务依赖，签名固定）：
  ```powershell
  function Get-RfBrandProfile { param([string]$Brand) }   # -> PSCustomObject（未知返回 _default）
  function Resolve-RfBrand {
      param($RootDoc, $SystemDoc, $ManagerDoc, [string]$Override = '')
  }                                                       # -> 'H3C'|'XorcoreBMC'|'Dell'|'HPE'|'Huawei'|'Lenovo'|'Inspur'|'Unknown'
  function Get-RfBrandHook { param([string]$Brand, [string]$Name) }  # -> scriptblock 或 $null
  function Invoke-RfBrandHook {
      param([string]$Name, [hashtable]$Arguments, [scriptblock]$Default)
  }                                                       # -> 钩子返回对象；异常转 @{Success=$false;Error=...}
  ```
- Consumes: 无（纯 JSON + 内存对象）。

- [ ] **Step 1: 写失败测试**

`test-brand-detect.ps1`（纯逻辑，加入 `-Fast`）：
- 对每个品牌构造最小 `{RootDoc; SystemDoc; ManagerDoc}`（含 `Oem.<Vendor>` / `Manufacturer` / `Id`），断言 `Resolve-RfBrand` 返回预期品牌；
- `-Override 'Dell'` 时强制返回 Dell；
- 未知文档返回 `Unknown`；
- `Get-RfBrandProfile 'Dell'` 的 `brand` 为 `Dell`，`Get-RfBrandProfile 'NoSuch'` 返回 `_default`；
- 所有 `brands/*.brand.json` 可 `ConvertFrom-Json` 且含 `brand/identity/resources/capabilities`。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-detect.ps1`
Expected: exit 1（`H3C-Brand-Lib.ps1` 不存在）。

- [ ] **Step 3: 实现 profile 与识别**

`_default.brand.json` 用集合枚举 + 链接跟随，无 OEM 假设。各品牌 profile 按设计 §4.1/§6 填 identity/resources/capabilities；已知事实：
- Dell：`system.idPattern='System.Embedded.1'`，`biosSettings={bios}/Settings`，`biosRegistry=[{bios}/BiosRegistry]`，`accountService.scope='manager'`，`capabilities.biosJob=true`。
- HPE：`biosSettings` 优先 `@Redfish.Settings/SettingsObject`，fallback `{bios}/Settings`；`accountService.scope='root'`；`capabilities.dhcpWrite='patch+ilo-reset'`。
- Lenovo：`biosSettings={bios}/Pending`；`accountService.scope='root'`；EthernetInterfaces 成员含 `NIC`/`ToHost`。
- Huawei：`accountService.scope='root'`；`biosSettings={bios}/Settings`；注册表含 Registries/RegistryStore。
- Inspur：全部走 default 链，`capabilities` 标 `documented=false`。
- H3C：`system.idPattern='1'`，`biosSettings={bios}/Settings`，`accountService.scope='root'`，`managementInterface='eth1'`。
- Xorcore：identity 走 `Oem.BMC.Fru` + FruInfo 结构校验。

`Resolve-RfBrand` 优先级：Override → OEM 键 → Manufacturer/Product 正则 → System Id 正则 → `Unknown`。`Get-RfBrandProfile` 按 `scripts/brands/<brand>.brand.json` 读取并缓存；文件缺失回落 `_default`。`Get-RfBrandHook` 用 `&` 加载 `<brand>.brand.ps1`（文件存在时）并缓存返回的 hashtable，取指定键。

- [ ] **Step 4: 运行测试通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-detect.ps1`
Expected: exit 0。

- [ ] **Step 5: 回归 H3C 连接测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1`
Expected: PASS（dot-source 新增库不破坏现有函数）。

- [ ] **Step 6: 登记并提交**

把 `test-brand-detect.ps1` 加入 `run-all.ps1` 的 `$testFiles` 与 `$fastTests`。

```powershell
git add scripts/H3C-Brand-Lib.ps1 scripts/brands scripts/H3C-Redfish-Lib.ps1 tests/test-brand-detect.ps1 tests/run-all.ps1
git commit -m "feat(brand): 新增品牌 profile 加载与识别层"
```

---

### Task 5: 资源解析器与品牌无关引导探测

**Files:**
- Modify: `scripts/H3C-Brand-Lib.ps1`（新增 `Resolve-RfResources`）
- Modify: `scripts/H3C-Redfish-Lib.ps1:694-777`（`Get-HdmRedfishIdentity` 用集合）
- Modify: `scripts/H3C-Redfish-Lib.ps1:1098`、`:1131`（Basic/缓存校验用 `/redfish/v1/Systems`）
- Modify: `scripts/H3C-Redfish-Lib.ps1:1037-1210`（`Connect-HDM` 末尾解析资源并缓存到 `$script:RfRes`）
- Test: `tests/test-brand-resolver.ps1`

**Interfaces:**
- Produces:
  ```powershell
  function Resolve-RfResources {
      param([string]$Brand = '', [string]$SystemId = '', [string]$ManagerId = '', [string]$ChassisId = '')
  }
  ```
  返回并写入 `$script:RfRes`：
  ```
  Brand, SystemId, ManagerId, ChassisId,
  System, Bios, BiosSettings, BiosRegistry,
  AccountService, Accounts, PasswordPolicy,
  EthernetInterfaces (string[]), ManagementInterface,
  ResetAction, StorageCollection, Capabilities, ProfilePath
  ```
  单字段解析失败 → 该字段为 `$null`，不抛；`System`/`Bios` 失败才抛（调用方需要）。
- Consumes: Task 4 的 `Get-RfBrandProfile`、`Resolve-RfBrand`。

- [ ] **Step 1: 写失败测试**

`test-brand-resolver.ps1` 用现有 Mock（先 H3C）断言解析结果等于当前硬编码路径：
`System='/redfish/v1/Systems/1'`、`Bios='.../Bios'`、`BiosSettings='.../Bios/Settings'`、`AccountService='/redfish/v1/AccountService'`、`ManagementInterface='.../Managers/1/EthernetInterfaces/eth1'`、`ResetAction='.../Actions/ComputerSystem.Reset'`。再断言 `Connect-HDM` 后 `$script:RfRes` 非空且 `Brand='H3C'`。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-resolver.ps1`
Expected: exit 1（`Resolve-RfResources` 未定义）。

- [ ] **Step 3: 实现解析器与探测改造**

按设计 §5 实现集合枚举、首成员/ID 匹配、链接跟随、模板变量展开、候选链探测、连接级缓存。`Connect-HDM` 在认证成功后调用 `Resolve-RfResources`（`-Brand` 由 `Resolve-RfBrand` 决定）。`Get-HdmRedfishIdentity` 先读 `/redfish/v1/Systems` 取首成员再读成员；集合 404 回退 `/Systems/1`。Basic 校验与会话缓存校验改用 `/redfish/v1/Systems`。

- [ ] **Step 4: 运行解析测试通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-resolver.ps1`
Expected: exit 0。

- [ ] **Step 5: 回归 H3C 核心测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1; powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-connect-cache.ps1; powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover.ps1`
Expected: 全部 PASS。

- [ ] **Step 6: 提交**

```powershell
git add scripts/H3C-Brand-Lib.ps1 scripts/H3C-Redfish-Lib.ps1 tests/test-brand-resolver.ps1 tests/run-all.ps1
git commit -m "feat(brand): 新增统一资源解析并与品牌无关引导探测"
```

---

### Task 6: H3C 入口脚本切换到资源解析（行为不变）

**Files:**
- Modify: `scripts/H3C-Apply-All.ps1:78,85,95,100,211,294,301,315,347`
- Modify: `scripts/H3C-CheckAll.ps1:102,107,141,147,257-259,382`
- Modify: `scripts/H3C-Step.ps1`（所有 `/redfish/v1/Systems/1`、`/Managers/1`）
- Modify: `scripts/H3C-Step-Rev.ps1:76,80,86`
- Modify: `scripts/H3C-SetBmcDhcp.ps1:72,85`
- Modify: `scripts/H3C-Bios-Snapshot.ps1:400,401,410,411,414,459,465,518,526,541,553,582,608,634,653`
- Test: 现有 H3C 测试全量

**Interfaces:**
- Consumes: Task 5 的 `$script:RfRes`。
- Produces: 入口脚本不再含 `/redfish/v1/Systems/1`、`/Managers/1` 字面量（仅可在 fallback 常量或注释中出现）。

- [ ] **Step 1: 写失败静态测试**

`tests/test-h3c-resolver-parity.ps1` 用 `Select-String` 断言上述脚本中业务代码不含 `/redfish/v1/Systems/1`、`/redfish/v1/Managers/1` 字面量（排除注释行与 `H3C-Redfish-Lib.ps1`），并断言 H3C Mock 下各脚本仍能完成只读操作。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-h3c-resolver-parity.ps1`
Expected: exit 1，列出仍有硬编码的文件。

- [ ] **Step 3: 逐脚本替换**

把路径替换为 `$script:RfRes.System` / `.Bios` / `.BiosSettings` / `.AccountService` / `.Accounts` / `.ResetAction` / `.StorageCollection` / `.EthernetInterfaces` 中对应项；`Chassis/1` 用 `.ChassisId` 拼接。`H3C-Bios-Snapshot.ps1` 的 `eth0/eth1` 用 `.EthernetInterfaces` 按 Id 匹配（H3C profile 仍为 eth0/eth1）。不改任何参数与输出列。

- [ ] **Step 4: 运行 H3C 定向测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-apply.ps1; ... test-check.ps1; test-step.ps1; test-rev.ps1; test-dhcp.ps1; test-bios-snapshot.ps1`
Expected: 全部 PASS。

- [ ] **Step 5: 提交**

```powershell
git add scripts tests/test-h3c-resolver-parity.ps1 tests/run-all.ps1
git commit -m "refactor: H3C 入口脚本改用统一资源解析，行为不变"
```

---

### Task 7: FRU 标准/OEM 映射、写入能力与 GUI 标签

**Files:**
- Create: `scripts/bios-profiles/{dell,hpe,huawei,lenovo,inspur,xorcore}.fru.json`
- Modify: `scripts/H3C-FRU.ps1`（品牌探测后按 `fru.mapFile` 读取；新增 `Get-StandardFru` 调用）
- Modify: `scripts/H3C-Redfish-Lib.ps1:2338-2562`（`Get-FruWritableKeys` 新模式；`Get-FruInfo` 品牌分派；`Set-FruInfo` 仅 asset_tag + ETag）
- Modify: `gui/src/H3CFruGui.Core/ResultParser.cs:27`（`RedfishStandard/RedfishOem` → “Redfish”）
- Test: `tests/test-multibrand-fru.ps1`、现有 `test-fru*.ps1`

**Interfaces:**
- Consumes: Task 5 的 `$script:RfRes`；Task 4 的 `Get-RfBrandProfile`。
- Produces:
  ```powershell
  function Get-StandardFru { param($Profile) }  # -> @{chassis=@{}; board=@{}; product=@{}}
  function Get-BrandFru {
      param([string]$Brand, $Context)
  }                                             # -> 同上嵌套结构
  ```
  `$script:FruWriteMode` 新增 `RedfishStandard`、`RedfishOem`；`Get-FruWritableKeys` 对两者返回 `@('asset_tag')`。

- [ ] **Step 1: 写失败测试（Mock 品牌）**

先给 `Mock-Redfish-Server.ps1` 增加 `-Brand` 最小路由（HPE/Dell/Huawei/Lenovo/Inspur）：
- 根/Systems/Managers 成员 ID 与 OEM 键按品牌返回；
- System 返回 `Manufacturer/Model/PartNumber/SerialNumber/AssetTag/SKU`；
- Chassis 返回 `Manufacturer/Model/PartNumber/SerialNumber`；
- PATCH System 只接受 `AssetTag`，其他字段返回 400。

`test-multibrand-fru.ps1` 断言：
- 每个品牌 `-Action Show` 的 `product_serial_number`/`asset_tag`/`product_name` 非空且映射正确；
- `-Action Set -Set asset_tag=ASSET-001` 成功并回读；
- `-Action Set -Set product_serial_number=X` 在标准模式被拒绝且日志无该 PATCH；
- 未知字段显示 `N/A` 不报错；
- `result.json` 的 `mode` 为 `RedfishStandard`（或 OEM），`writable=@('asset_tag')`。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-fru.ps1`
Expected: exit 1（`-Brand` 未实现 / mode 未知）。

- [ ] **Step 3: 实现 FRU 映射与写入**

按设计 §8.2 实现 `Get-StandardFru`：读取 `{system}`/`{chassis}` 文档，按 `fru.json` 的 `read` 路径取值，缺失留空。`Get-FruInfo` 分派：H3C/Xorcore 走现有逻辑；其他品牌标准/OEM。`Get-FruWritableKeys` 按模式返回。`Set-FruInfo` 标准模式只组装 `{AssetTag: value}`，有 ETag 带 `If-Match`，无则不带；写后回读。`H3C-FRU.ps1` 的 `Resolve-FruKey` 与 13 友好键不变。

- [ ] **Step 4: 运行 FRU 测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-fru.ps1; ... test-fru.ps1; test-fru-contract.ps1; test-fru-ipmi.ps1`
Expected: 全部 PASS。

- [ ] **Step 5: GUI 标签**

`ResultParser.cs` 的 mode→工具标签映射增加 `RedfishStandard`、`RedfishOem` → `Redfish`；未知值仍回退。运行 GUI 单测（若存在）或 `dotnet build gui\H3CFruGui.Core`。

- [ ] **Step 6: 提交**

```powershell
git add scripts/bios-profiles/*.fru.json scripts/H3C-FRU.ps1 scripts/H3C-Redfish-Lib.ps1 tests/Mock-Redfish-Server.ps1 tests/test-multibrand-fru.ps1 tests/run-all.ps1 gui/src/H3CFruGui.Core/ResultParser.cs
git commit -m "feat(fru): 新增标准/OEM FRU 读取与资产标签写入，覆盖新品牌"
```

---

### Task 8: BIOS 语义清单与品牌映射编译

**Files:**
- Create: `scripts/bios-profiles/requirements.json`
- Create: `scripts/bios-profiles/{h3c,dell,hpe,huawei,lenovo,inspur,xorcore}.map.json`
- Modify: `scripts/H3C-Brand-Lib.ps1`（新增 `Get-ActiveManifest`）
- Test: `tests/test-bios-profiles.ps1`

**Interfaces:**
- Produces:
  ```powershell
  function Get-ActiveManifest {
      param([string]$Brand, [string]$ManifestPath = '', [string]$MapPath = '')
  }
  ```
  返回统一结构：
  ```
  Mode='Legacy'|'Semantic'
  bios = @( @{ key; field; target; mode; prereq?; fallback?; note?; dieMode? } )
  accounts = @( @{ username; mode } )
  account_policy = @{ password_complexity_check = $bool }
  bmc_network = @( @{ key; interface; addressOrigin } )
  unsupported = @( @{ key; label; status; reason } )
  ```
- Consumes: Task 4 的 `Get-RfBrandProfile`。

- [ ] **Step 1: 写失败测试（纯逻辑）**

`test-bios-profiles.ps1`（加入 `-Fast`）：
- `requirements.json` 可解析，`items` 含 `aes/iommu/memory_interleaving/smt/usb3/sr_iov/c_state/rdrand/terminal_type/boot_order/bmc_ip_source`；
- `Get-ActiveManifest -Brand 'H3C' -ManifestPath scripts/bios-targets.json` 返回 `Mode='Legacy'` 且 `bios` 数量等于原清单；
- `Get-ActiveManifest -Brand 'HPE'` 返回 `Mode='Semantic'`，`bios` 行的 `field/target/mode` 完整；`needs-confirm` 项 `mode='confirm'`；`unsupported` 进入 `unsupported` 且不在 `bios`；
- H3C `bios-targets.json` 的每个 `key` 都能在 `requirements.json` 找到（一致性）；
- 非 H3C 未传 `-ManifestPath` 时不读取该文件。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1`
Expected: exit 1。

- [ ] **Step 3: 写清单与映射**

`requirements.json` 按设计 §7.1，补齐 `p_state`、`core_performance_boost`、`console_redirection`、`svm`、`pxe`、`boot_order`、`raid_*`（标 `not-applicable` 的条目）。各品牌 map 按任务 1-3 的文档与能力矩阵填：有把握的 `mapped`，不确定的 `needs-confirm`，无等价的 `unsupported`。H3C map 仅做一致性声明（运行时仍用 `bios-targets.json`）。

- [ ] **Step 4: 实现编译**

`Get-ActiveManifest`：H3C → `Get-Manifest` 原样返回并补 `Mode/unsupported`；非 H3C → 读 requirements + `scripts/bios-profiles/<brand>.map.json`（或 `-MapPath`），按设计 §7.2 编译规则生成行；accounts 用 requirements 默认；bmc_network 用 profile 的 `managementInterface` + `DHCP`。误传参数打印“已忽略”。

- [ ] **Step 5: 运行测试通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1`
Expected: exit 0。

- [ ] **Step 6: 登记并提交**

```powershell
git add scripts/bios-profiles scripts/H3C-Brand-Lib.ps1 tests/test-bios-profiles.ps1 tests/run-all.ps1
git commit -m "feat(bios): 新增语义需求清单与品牌映射编译"
```

---

### Task 9: Apply / Check / Step 多品牌接入

**Files:**
- Modify: `scripts/H3C-Apply-All.ps1`（`Get-Manifest` → `Get-ActiveManifest`；参数末尾加 `-Brand/-MapPath`；`Invoke-BrandBiosWrite`）
- Modify: `scripts/H3C-CheckAll.ps1`（同上；profile `checkItems` 替代 H3C 内置确认项）
- Modify: `scripts/H3C-Step.ps1`（同上；profile `menuExtras` 替代固定尾项）
- Create: `scripts/brands/h3c.brand.ps1`（`InvokeBiosWrite` 默认；`checkItems`/`menuExtras` 由 JSON 声明）
- Create: `scripts/brands/dell.brand.ps1`（Job 轮询）、`hpe.brand.ps1`（BiosSettings 回退）
- Test: `tests/test-multibrand-bios.ps1`

**Interfaces:**
- Consumes: Task 5 `$script:RfRes`、Task 8 `Get-ActiveManifest`、Task 4 `Invoke-RfBrandHook`。
- Produces: 所有 BIOS 写路径经 `Invoke-RfBrandHook -Name 'InvokeBiosWrite'`；返回统一 `{Success,Written,Skipped,Warnings,Error}`。

- [ ] **Step 1: 写失败测试**

`test-multibrand-bios.ps1` 在 Mock 各品牌上：
- `CheckAll` 能读取并输出“通过/已提交待重启/不符合/需确认/查询失败/不适用”；
- `Apply-All -Confirm -NoReboot` 只写 `Action=change` 且模式允许的字段；`needs-confirm` 不写；
- Lenovo 写入打到 `Bios/Pending`；
- Dell 返回 202+Job 时轮询到成功；Job 失败时该项失败、其余继续；
- H3C 输出与现有 `test-apply.ps1` 断言一致。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-bios.ps1`
Expected: exit 1。

- [ ] **Step 3: 接入**

Apply/Check/Step 用 `Get-ActiveManifest`；BIOS 读/写用 `$script:RfRes.Bios` / `.BiosSettings`；写经钩子。Check 的 H3C 内置项（BootMode/C-State/Console/SMT/SR-IOV/SVM/串口/PXE/NetworkProtocol/管理口/Storages）迁到 `h3c.brand.json` 的 `checkItems`，H3C 渲染顺序与文案不变；其他品牌只渲染 profile 声明项。Step 菜单用 `menuExtras`。`unsupported` 在 Check 末尾单列“未支持项”，Apply 不写。

- [ ] **Step 4: 运行多品牌与 H3C 测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-bios.ps1; ... test-apply.ps1; test-check.ps1; test-step.ps1; test-verdict.ps1; test-plan.ps1`
Expected: 全部 PASS。

- [ ] **Step 5: 提交**

```powershell
git add scripts/H3C-Apply-All.ps1 scripts/H3C-CheckAll.ps1 scripts/H3C-Step.ps1 scripts/brands tests/test-multibrand-bios.ps1 tests/run-all.ps1
git commit -m "feat(bios): Apply/Check/Step 支持多品牌与 Dell Job/联想 Pending"
```

---

### Task 10: 账号管理多品牌适配

**Files:**
- Modify: `scripts/H3C-Redfish-Lib.ps1:1621-1862`（`Get-AccountList`、`Disable-PasswordComplexity`、`Ensure-Account`）
- Modify: `scripts/brands/{hpe,dell}.brand.ps1`（`GetRoleId`、`SetPasswordPolicy`）
- Test: `tests/test-multibrand-accounts.ps1`

**Interfaces:**
- Consumes: `$script:RfRes.Accounts`、`.PasswordPolicy`、`.AccountService`。
- Produces: `Ensure-Account` 使用解析出的 Accounts；角色经 `Invoke-RfBrandHook -Name 'GetRoleId'`。

- [ ] **Step 1: 写失败测试**

Mock 各品牌：
- Dell 账户集合在 Manager 下，`POST/PATCH` 成功；
- HPE 标准 RoleId 成功；
- 华为/联想根 AccountService 成功；
- 密码策略不支持时输出手动步骤、不阻断账号操作；
- H3C 账号结果与现有 `test-accounts.ps1` 一致。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-accounts.ps1`
Expected: exit 1。

- [ ] **Step 3: 接入**

`Get-AccountList` 用 `$script:RfRes.Accounts`；`Disable-PasswordComplexity` 优先 `$script:RfRes.PasswordPolicy`，其次 AccountService OEM，再其次 profile 钩子；`Ensure-Account` 用 `$script:RfRes.Accounts` 与 `GetRoleId` 钩子。错误消息保持现有措辞。

- [ ] **Step 4: 运行测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-accounts.ps1; ... test-accounts.ps1`
Expected: PASS。

- [ ] **Step 5: 提交**

```powershell
git add scripts/H3C-Redfish-Lib.ps1 scripts/brands tests/test-multibrand-accounts.ps1 tests/run-all.ps1
git commit -m "feat(accounts): 账号与密码策略按品牌资源解析适配"
```

---

### Task 11: BMC 网络/DHCP 多品牌适配

**Files:**
- Modify: `scripts/H3C-SetBmcDhcp.ps1`（`-InterfaceId` 追加；管理口解析；`SetDhcp` 钩子）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（新增 `Get-ManagementInterfaces` / `Select-ManagementInterface`）
- Modify: `scripts/brands/hpe.brand.ps1`（iLO reset 提示/动作）
- Modify: `scripts/H3C-CheckAll.ps1`（网络核对用 RfRes）
- Test: `tests/test-multibrand-network.ps1`

**Interfaces:**
- Produces:
  ```powershell
  function Get-ManagementInterfaces { }                 # -> @({Path,Id,Mac,AddressOrigin,Address,Enabled,IsManagement})
  function Select-ManagementInterface {
      param([string]$PreferredId = '')
  }                                                     # -> 单个接口对象
  ```
- Consumes: `$script:RfRes.EthernetInterfaces`、profile `managementInterface`。

- [ ] **Step 1: 写失败测试**

Mock 各品牌管理口形态，断言：
- 选择结果：H3C eth1、联想 NIC、Dell 长 ID、HPE 首个启用口；
- `-InterfaceId` 覆盖生效；
- `-Action` 改 DHCP 只 PATCH 目标口，body 只含 `AddressOrigin=DHCP`（HPE 允许 OEM 分支）；
- HPE 打印 iLO reset 提示；
- `H3C_AUTO_YES=N` 时不写。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-network.ps1`
Expected: exit 1。

- [ ] **Step 3: 实现**

按设计 §9.2 实现接口枚举与选择；`SetBmcDhcp` 用 `SetDhcp` 钩子（默认 PATCH AddressOrigin）；展示所有接口信息；H3C 安全提示与 `-ManifestPath` 语义不变。

- [ ] **Step 4: 运行测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-network.ps1; ... test-dhcp.ps1`
Expected: PASS。

- [ ] **Step 5: 提交**

```powershell
git add scripts tests/test-multibrand-network.ps1 tests/run-all.ps1
git commit -m "feat(network): 管理口解析与 DHCP 写入按品牌适配"
```

---

### Task 12: 重启、快照 v2、自动发现品牌化

**Files:**
- Modify: `scripts/H3C-Bios-Snapshot.ps1`（v2 格式、品牌护栏、RfRes）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`ConvertTo-HdmVendorName` 全品牌；identity 品牌）
- Modify: `scripts/H3C-Discover.ps1`（仅确认输出；若 identity vendor 已扩展则无需改）
- Test: `tests/test-multibrand-snapshot.ps1`、`tests/test-discover-vendors.ps1`

**Interfaces:**
- Consumes: Task 5 `$script:RfRes`；Task 4 `Resolve-RfBrand`。
- Produces: 快照 `version=2`，新增 `brand`、`resources{system,bios,biosSettings,accountService,managementInterface}`；v1 快照按 H3C 兼容。

- [ ] **Step 1: 写失败测试**

- 各品牌 Snapshot 生成 v2 且 `brand/resources` 正确；
- Restore 跨品牌 → exit 3；`-Force` 可跳过；
- v1 快照（无 brand）在 H3C 上仍可 Restore；
- Lenovo Snapshot 的 `settings` 来自 `Bios/Pending`；
- Discover 在 Mock 各品牌返回对应 `vendor`，字段不变。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-snapshot.ps1`
Expected: exit 1。

- [ ] **Step 3: 实现**

Snapshot 写 v2；Restore/Verify 读 v1/v2；护栏比较 `brand`；`ResetAction` 用 RfRes；`ConvertTo-HdmVendorName` 扩展为 8 值；Discover 输出统一 vendor 名称。

- [ ] **Step 4: 运行测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-snapshot.ps1; ... test-bios-snapshot.ps1; test-discover.ps1; test-discover-script.ps1; test-auto-discover-e2e.ps1; test-discover-vendors.ps1`
Expected: PASS。

- [ ] **Step 5: 提交**

```powershell
git add scripts/H3C-Bios-Snapshot.ps1 scripts/H3C-Redfish-Lib.ps1 tests tests/run-all.ps1
git commit -m "feat(snapshot): 快照 v2 品牌护栏与多品牌发现"
```

---

### Task 13: 文档同步、GUI 打包清单与版本 1.7.0

**Files:**
- Modify: `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`、`docs/BIOS-BMC-参数说明.md`、`docs/测试指南.md`、`cmd.txt`、`docs/cmd.txt`
- Modify: `gui/pack-gui.ps1`（纳入 `H3C-Brand-Lib.ps1`、`brands/`、`bios-profiles/`；打包后断言）
- Modify: `VERSION` → `1.7.0`
- Test: 全量回归 + 打包校验

**Interfaces:**
- Consumes: 所有前序任务。
- Produces: 两个 zip；文档中的命令对新品牌可用。

- [ ] **Step 1: 文档更新**

命令版新增“多品牌”章节：支持品牌、自动识别、`-Brand` 覆盖、`-MapPath`、各品牌 FRU 可写字段、DHCP 注意项、快照 v2。详细讲解版补架构与加品牌步骤。参数说明补各品牌映射状态。测试指南补真机联调清单。`cmd.txt` 增 3 条示例（Dell CheckAll、HPE FRU Show、联想 Snapshot）。

- [ ] **Step 2: GUI 打包清单**

`gui/pack-gui.ps1` 的文件清单加入 `H3C-Brand-Lib.ps1` 与 `brands\*`、`bios-profiles\*`；打包后断言这些路径存在；同步更新 `README`/手册中的 5 个 ps1 描述（数量变化）。

- [ ] **Step 3: 全量回归**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1`
Expected: 全部 PASS（含新增测试），exit 0。

- [ ] **Step 4: 版本与打包**

`VERSION` 改 `1.7.0`；Run: `powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1`
Expected: 生成 `dist/h3c-bios-config.zip` 与 `dist/h3c-bios-config-v1.7.0.zip`；两者文件列表一致；不含 `tools/vendor-docs`。

- [ ] **Step 5: 提交**

```powershell
git add docs cmd.txt VERSION gui/pack-gui.ps1
git commit -m "docs: 多品牌适配文档同步与 v1.7.0 打包"
```

---

## Self-Review

**1. Spec coverage:**
- 文档文字版 → Task 1/2；索引与能力矩阵 → Task 3。
- 品牌适配层/加品牌步骤 → Task 4；资源解析 → Task 5；H3C 迁移 → Task 6。
- FRU 兼容与适配 → Task 7；IPMI 兜底复用现有实现（Task 7 测试覆盖）。
- BIOS/账号/网络/重启/快照/发现 → Task 8-12。
- 兼容性、GUI、打包、版本 → Task 6/7/13。
- 设计 §11 的 GUI 契约、§12 的测试、§13 的交付物均有对应任务。

**2. Step scan:** 每个任务的首步是失败测试（文档任务为 selftest），末步是提交；没有“TBD/适当处理”类步骤。接口签名在 Task 4/5/7/8/11 的 Interfaces 中固定，后续任务只引用。

**3. Type consistency:** `Get-ActiveManifest` 返回的 `bios` 行沿用现有 `New-BiosPlan` 的 `{key,field,target,mode,prereq,fallback}`；`$script:RfRes` 字段在 Task 5 定义、Task 6-12 统一引用；`Invoke-RfBrandHook` 的 `{Success,Written,Skipped,Warnings,Error}` 在 Task 4 定义、Task 7/9/10/11 复用。

**4. Review Focus:** 五个高风险输入分别由 Task 5（非 1 系统 ID）、Task 9/12（Pending）、Task 7（只读 FRU）、Task 6/9（H3C 回归）、Task 4/8（未知品牌不盲写）覆盖。

**5. Proportion:** 计划以接口、测试断言和文件清单为主，未包含完整函数体；代码块仅为签名与测试断言。

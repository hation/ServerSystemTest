# H3C R4930 G5 BIOS/BMC 批量配置工具 — 交付记录

日期：2026-12-05
状态：交付完成（SDD 全流程 9 任务 + 整支复查通过）

## 交付物

| 文件 | 说明 |
|---|---|
| `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1` | 公共库：连接（Basic→Session）、Redfish 请求、注册表动态发现、允许值判定（注册表优先/参考表兜底）、`New-BiosPlan` 变更计划、账号函数、`Get-Verdict`、`Read-YesNo` |
| `h3c-bios-config/scripts/bios-targets.json` | 共享修改清单（单一事实源；账号密码每台运行时输入，不落清单） |
| `h3c-bios-config/scripts/H3C-Apply-All.ps1` | 一键全改：BIOS 修改 + 账号管理 + 默认重启；`-NoReboot`/`-Confirm`/`-IncludeConfirm`/`-AdminPassword`/`-TaobaoPassword` |
| `h3c-bios-config/scripts/H3C-Step.ps1` | 单步修改（菜单逐项，含账号/DHCP/重启） |
| `h3c-bios-config/scripts/H3C-CheckAll.ps1` | 只读核对：逐项判定 通过/已提交待重启/不符合/需确认/不适用/查询失败，输出时间戳 CSV |
| `h3c-bios-config/scripts/H3C-SetBmcDhcp.ps1` | BMC eth1→DHCP 独立脚本（MAC 地址保留/eth0 保底/控制台兜底三方案提示） |
| `h3c-bios-config/docs/BIOS-BMC-参数说明.md` | 字段解释文档：逐字段说明 + 等价值与陷阱 + 37 台操作流程 + 真机联调清单 |
| `h3c-bios-config/tests/`（9 个测试文件 + Mock 服务器 + run-all.ps1） | 全流程 mock 集成测试，`run-all.ps1` 9/9 PASS |

## 核实结论要点（联网核实 + 现场证据）

- `CorePerformanceBoost` 无 `Enabled` 值，仅 Auto/Disabled；需求"Enabled"等价 **Auto**（缺省即开启）。
- `OCP3.0Pxe` 是 OCP 网卡槽位 PXE 启动开关（pxe_boot 项）；USB 3.0 正确字段 = XHCI 控制器 ×3（XHCIController1enable(Die1)/XHCI2enable(MCM1/Die0)/XHCI3enable(MCM1/Die1)）。
- BootOrder 的 `USB` 不可独立设项（H3C 文档：硬盘=硬盘和 USB 的启动项），需求"HDD>Network>USB"由 Hard Disk 含 USB 满足。
- `DeterminismSlider=Performance` 合法；`DeterminismControl` 本机不存在则无需前置。
- IOMMU=Enabled / Memoryinterleaving=Socket / TerminalType=VT100 / XHCI×3=Enabled 均合法。
- 实际需要修改项：IOMMU、Memoryinterleaving、TerminalType、DeterminismSlider、XHCI×3、账号 admin/taobao（每台密码不同）、BMC eth1→DHCP（独立脚本）。
- 6 个 I/O policy 项（auto_rebuild/boot_drive/disk_cache_policy/raid_level/read_policy/write_policy）：服务器为 HBA-LSI-9500-LP-8i 直通卡，全部不适用。

## 测试与验证

- `tests/run-all.ps1`：9/9 测试文件全 PASS（集成测试走本地 Mock Redfish 服务器，断言落在 LogFile/StateFile/CSV）。
- 语法校验：scripts/ 下 5 个脚本 Parser::ParseFile 零错误。
- 整支复查（final code review）：3 个 Important 已修复（允许值注册表优先修复 rdrand 盲 400、Basic 改密后重连、零变更跳过重启），re-review 全部通过。

## 关键 Rulings（控制器裁决，见 ledger）

| # | 裁决 | 影响 |
|---|---|---|
| A | taobao 在 Basic 认证 + admin 重置密码后仍用旧凭据 401（账号循环在重连点之前） | 仅 Basic 模式触发；Session 路径不受影响。真机若 Basic，先处理 taobao 或改用 Session |
| B | apply 步骤 7b 重连用 BaseUser+AdminPassword 无 try/catch | 标准流程用 `-User admin` 不触发；罕见路径写后可能无 CSV 无重启 |
| C | H3C-Step.ps1 账号菜单后 Basic 旧凭据问题 | 菜单人工交互，可重跑/重连 |
| D | CheckAll 展示用并集与 registry-first 语义不一致 | 只读展示，无功能风险 |
| E | Read-YesNo env 大小写敏感为误报（PS -eq 大小写不敏感） | 关闭该条 |

## 使用流程（每台服务器）

1. 演练：`powershell -ExecutionPolicy Bypass -File scripts\H3C-Apply-All.ps1 -Base https://<BMC地址> -User admin -NoReboot -Confirm`
2. 核对现状：`powershell -ExecutionPolicy Bypass -File scripts\H3C-CheckAll.ps1 -Base https://<BMC地址> -User admin`
3. 正式一键（默认重启）：`powershell -ExecutionPolicy Bypass -File scripts\H3C-Apply-All.ps1 -Base https://<BMC地址> -User admin -AdminPassword <密码> -TaobaoPassword <密码>`
4. 重启后核对（确认生效）：`powershell -ExecutionPolicy Bypass -File scripts\H3C-CheckAll.ps1 ...`
5. 确认生效后，单独执行 DHCP：`powershell -ExecutionPolicy Bypass -File scripts\H3C-SetBmcDhcp.ps1 -Base https://<BMC地址> -User admin`（先做 MAC 地址保留）

CSV 结果默认输出到 `h3c-bios-config/outputs/`（时间戳文件名，37 台不覆盖；**每行含"服务器SN"列**，取自 `Systems/1.SerialNumber`，读取失败标"未知"）。**2026-12-06 变更：账号密码落盘**——一键脚本结果 CSV 的"目标值"列含 admin/taobao 明文密码（便于核对），CSV 末尾含安全提醒行；密码不落清单、不落屏幕，但请妥善保管/加密存储 outputs/ 下的 CSV。

**2026-12-06 追加变更：内存交错双模式**——一键/单步/核对脚本新增 `-MemoryInterleave Die|Socket`（缺省交互选择 1=Die(MongoDB) 2=Socket(其他)）。Die 模式（用户现场实测"只改 Die 一项不生效"）按 H3C NPD 文档（S11）提交三字段：`Memoryinterleaving=Die` + `Channelinterleavinghash=Disabled` + `Memoryinterleavingsize=2KB`，且需 16/32 条内存；Socket 模式仅 `Memoryinterleaving=Socket`（实测生效）。清单新增 3 个 dieMode 标记行（dieMode=true/false/无标记，脚本按模式过滤）。

**2026-12-06 修复（v1.0.10）：真机 /Bios/Settings 无待生效变更时文档缺 Attributes 导致脚本崩溃**——单步脚本真机实测"选 IOMMU 修改项 → 操作失败：无法将参数绑定到参数 Settings"。根因：HDM 在无待生效变更时返回的 Settings 文档没有 `Attributes` 字段，`$settings=$null` 传入 `New-BiosPlan`（Mandatory 参数拒绝 null）即崩溃；mock 恒带 Attributes，此前测试未覆盖。修复：① `New-BiosPlan` 的 `Current/Settings/Allowed` 参数加 `[AllowNull()]`，$null 按"无待生效值"正常判定；② 一键/单步脚本对 Settings 读取一律 try/catch 容错为 $null（真机 404 也不中断）；③ 单步"查看待生效值"菜单在无待生效值时提示"（当前无待生效值）"。新增 mock 开关 `-NoSettingsAttributes`（GET Settings 返回缺 Attributes 文档）复现该场景，test-plan/test-step/test-apply 各加回归用例，全量 9/9 PASS。

**2026-12-06 修复（v1.0.11）：① 认证误报 + ② 网络请求慢**
① 认证误报：Connect-HDM 原仅探测根服务 `/redfish/v1/`（部分 HDM 根服务不鉴权，错误密码也 200）即显示"已连接（Basic）"，首个受保护资源读取才暴露 401。修复：根 200 后用 Basic 再读受保护资源 `/Systems/1` 验证凭据（200→Basic；401→转 Session 登录）；登录失败明确报错"认证失败：账号或密码错误，或账号被锁定/禁用，请到 HDM Web 确认/解锁"。新增 mock 开关 `-ProtectedAuthRequired`（根开放但资源须 Session Token），test-http-layer 加回归用例。
② 网络请求慢：原 `Get-BiosRegistry` 先枚举 `/Registries` 集合，再对每个候选 id 依次探测 7 个 URI 变体——真机集合含十几个非 BIOS 注册表，每个先吃一串 404（HDM 对未知路径响应慢），累积成分钟级等待。修复：优先读 `/Systems/1/Bios.AttributeRegistry` 权威 id，用精确 URI `/redfish/v1/Registries/{id}` 探测，命中即返回（单请求，与真机快速路径一致）；集合枚举仅在权威路径未命中时兜底，且只试精确 URI。test-registry 加回归用例（断言权威路径命中时不再枚举集合/不探测 RegistryStore 变体）。

**2026-12-06 修复（v1.0.12）：真机选 6 仍慢的二次加固**——上机实测 v1.0.11 选修改项仍超 1 分钟。二次加固：① `Get-BiosRegistry` 支持传 `-BiosDoc`（复用调用方已读到的 `/Systems/1/Bios` 文档），一键/单步/核对脚本都在读取当前值后立即预热注册表缓存，消除重复读大文档；② 主探测只试精确 URI + 尾斜杠两个变体（去掉 RegistryStore/…/.json/en/… 慢 404 变体）；③ 集合兜底探测上限 3 个成员，且本会话只尝试一次（`BiosRegistryAttempted` 标记，失败即回退参考表，不反复慢探测）。若仍慢，用 `H3C-Diag-Speed.ps1` 逐请求计时定位。

**2026-12-06 修复（v1.0.13）：注册表未命中→回退参考表盲发 400**——上机实测选"修改 Memoryinterleavingsize → 2KB"被真机 400（PropertyValueNotInList）。根因：本机 `AttributeRegistry` 字段探测落慢 404、注册表未命中，工具回退内置参考表（参考表含 2KB）→ 盲发 2KB → 真机拒绝。修复：注册表发现改为**已知可用 id `BiosAttributeRegistryH65.5.97` 优先探测**（R4930 G5 真机实测可达，用户脚本同款地址），命中后按注册表真实允许值判定，不再盲发；`AttributeRegistry` 字段值作次优先兜底。若注册表允许值确无 2KB，工具将标记 skip-invalid 并列出真实允许值，不会盲目提交。

**2026-12-06 修复（v1.0.14）：真机注册表结构适配（根因修复）**——上机实测+抓取真机注册表（用户提供 entry.txt）确认：① `Memoryinterleavingsize` 真实值名是 **`2 KB`（带空格）**，清单/参考表写的 `2KB` 必 400；② 真机注册表本体在 **`/redfish/v1/Registries/{id}.json`**（`/Registries/{id}` 只是 MessageRegistryFile 壳，含 Location→.json）；③ 真机 `Attributes` 为**数组格式**（`AttributeName`+`Value`），工具此前按对象格式解析，即使找到也取不到值。修复：清单目标改 `2 KB`；注册表发现支持 `.json` URI + 跟随壳 Location；允许值解析兼容数组/对象两种格式；mock 样本注册表改为真机数组格式并模拟"壳+.json"路由；新增回归（2 KB/2KB 判定、.json 跟随、数组允许值）。其余字段全部对照真机注册表核实：Memoryinterleaving 含 Die、Channelinterleavinghash 含 Disabled、IOMMU/DeterminismSlider/RDSEED/XHCI×3/AESMode 目标值均合法、CorePerformanceBoost 仅 Auto|Disabled、BootOrder 无 USB。

**2026-12-06 修复（v1.0.15）：Excel 对照表同步 2 KB**——`docs/BIOS-BMC-参数对照表.xlsx` 中 `Memoryinterleavingsize` 相关单元格（目标值及意义 D6、目标值（核对）E6、允许值 F6、等价值与陷阱 C7、操作说明 B12）由 `2KB` 修正为 `2 KB`，允许值列对齐真机注册表真实列表（Auto/256 Bytes/512 Bytes/1 KB/2 KB）。

**2026-12-06 修复（v1.0.16）：账号改密/建号失败修复 + 密码策略校验**——一键脚本真机实测账号段失败：① `-AdminPassword admin`（5 位）被 HDM 400 `PropertyValueFormatError`（密码短于策略最小长度 8）；② taobao 建号 POST 被 400 `PropertyValueTypeError`（HDM 要求创建账号必带 `Locked` 布尔字段）；③ 改密失败后脚本仍用新密码重连 → 401 → 整次运行崩溃（无 CSV、无重启）。修复：`Ensure-Account` POST 补 `Locked=false + Enabled=true`；新增 `Get-PasswordMinLength`（读 PasswordPolicy.MinPasswordLength，失败回退 8）并在一键/单步账号流程改前校验，过短直接记录失败不发请求；改密失败不重连、运行不中断（CSV 照写、重启照发）；Basic 模式下 admin 改密**成功后立即**用新密码重连（旧实现重连在循环后，taobao 仍用旧凭据 401）。mock 新增 `-EnforceAccountPolicy` 开关模拟真机策略并加回归。**admin 新密码统一 `admin123456`（11 位 ≥ 8）**，taobao 用 `9ijn0okm`。

**2026-12-06 新增（v1.0.17）：密码复杂度 API 关闭扩展 + 本地密码文件免输密码**——① `Disable-PasswordComplexity` 扩展候选：字段名覆盖 `Enabled/RequireComplexity/PasswordComplexityCheck/ComplexityEnabled/EnableComplexity/PasswordComplexityEnabled/PasswordStrengthCheck/PasswordPolicyEnabled`、`Oem.Public/Oem.H3C` 扩展、嵌套 `{PasswordPolicy:{Enabled:false}}`，提高真机 API 关闭成功率（仍关不掉时保留 HDM Web 手动提示）；② 新增 `passwords.json`（工具根目录，含 admin/taobao 明文密码），一键/单步/核对/DHCP 脚本在 `-Pass/-AdminPassword/-TaobaoPassword` 缺省时自动读取，不再交互输入；`-PasswordFile <路径>` 可指定其他文件。passwords.json 随 zip 打包在根目录（用户可直接改值），已加入 .gitignore 不入库。mock 加字段变体与文件读取回归。

**2026-12-06 新增（v1.0.18）：Die→Socket 误配还原脚本 H3C-Step-Rev.ps1 + 账号 RoleId 修复**——用户误将 Socket 机器配成 Die（SN 210235A566526AN0000C：Memoryinterleaving=Die、Channelinterleavinghash=Disabled、Memoryinterleavingsize=2 KB）。新增还原脚本 `H3C-Step-Rev.ps1`：还原三件套为 Socket 原值（Memoryinterleaving→Socket、Channelinterleavinghash→Auto、Memoryinterleavingsize→Auto），允许值校验 + 确认清单 + 默认重启 + 结果 CSV（outputs/H3C-rev-<时间戳>.csv）。同时修复账号 bug：真机改密 PATCH 也**必须带 RoleId**（否则 400 PropertyMissing，现场实测），`Ensure-Account` 已带上现有账号的 RoleId；mock 同步加 RoleId 必填校验与回归。新增 tests/test-rev.ps1（3 场景）并接入 run-all。

**2026-12-06 修复（v1.0.19）：taobao 登录 401 + DHCP 切换 400 双修复**——① taobao 登录 401 根因：脚本从 passwords.json 读登录密码时**写死 'admin'**，`-User taobao` 未传 `-Pass` 时拿 admin 密码去登 taobao 必 401；已改为按 `$User` 读取（5 脚本：Apply/Step/Check/Rev/Dhcp）。② DHCP 切换 400 根因（ip.txt）：PATCH eth1 带 `Address/Gateway/SubnetMask` 地址字段被真机拒 `IPMI.1.0.DHCPEnabled`（"Disable DHCP to perform this operation"），切换 DHCP 只能带 `AddressOrigin`；已改为最小 body（Apply/Step 两处）。mock 同步：eth1 PATCH 拒全量 body（400 IPMI.1.0.DHCPEnabled）+ IPv4Addresses 深度合并保留地址字段；test-dhcp/test-step 断言更新并加回归场景。

## 提交

13 个 commit，范围 `1ad009d..e0d6aba`（全部在 main，沿用本仓库惯例）。

---

## 2026-12-07 追加交付：Redfish 知识库与 Mock 平台（v1.1.0）

SDD 计划 `2026-12-07-h3c-redfish-api-plan`（Task 1~6）新增交付物：

| 新增文件 | 说明 |
|---|---|
| `docs/redfish-manual/6W104-Redfish参考手册-文字版.md` | 6W104《HDM Redfish 参考手册》PDF 文字版提取（T1） |
| `docs/redfish-manual/6W116-BIOS用户指南-文字版.md` | 6W116《BIOS 用户指南》PDF 文字版提取（5.51 及以上版本，T1） |
| `docs/redfish-manual/配置项-界面API对照表.md` / `.xlsx` | 全量菜单树 → BIOS 配置项 ↔ 界面 ↔ Redfish API 字段对照表（T2） |
| `docs/redfish-manual/HDM-Redfish-API文档.md` / `.html` | 结构化 API 文档（端点清单+详情+curl 示例，真机实测契约标【实测】；html 可搜索版无外链）（T3） |
| `docs/redfish-manual/API能力核实.md` | API 能力核实：能做/不能做 + 正确调法（T5） |
| `tools/mock/`（start-mock.ps1 + HDM-Mock-Server.ps1 + mock-sample-data + README.md） | 独立 HDM Redfish mock（本机 curl 调试；Basic/Session401 两模式；自检断言 Basic 9 项 / Session401 10 项；默认 127.0.0.1:19080）（T4） |
| `tools/extract-pdfs.ps1` / `extract_pdfs.py` | PDF → 文字版手册提取脚本（T1） |
| `VERSION 1.0.21 → 1.1.0` | 新增功能次版本号 +1 |
| `pack.ps1` | 打包清单新增 `docs/redfish-manual/`（循环拷贝）与 `tools/`（含 mock） |

版本行为与回归：
- 全量回归 `tests/run-all.ps1` 10/10 PASS（生产脚本未动；T6 顺带修正仅触及 API 文档措辞与 mock 脚本）；
- mock 自检重跑：Basic 9/9、Session401 10/10 全 PASS，输出"自检通过"；
- T6 顺带修正：① API 文档 PasswordPolicy 总表方法列改"GET（PATCH 见详情）"（PATCH 目标实为 /AccountService）、NetworkProtocol PATCH 字段表占位字段 ServerType 改"服务类型名（如 IPMI，作顶层键）"、Accounts POST 示例用户名 taobao → newuser（md/html 同步）；② start-mock.ps1 Session 登录 JSON 改 ConvertTo-Json 拼接、Basic 错误密码断言改基于配置凭据；HDM-Mock-Server.ps1 StateFile 落盘加 try/catch；③ 删除 tests/tmp-pdfinfo.py 遗留临时脚本；
- 打包验证：使用版+备份版 zip（v1.1.0），zip 内含 docs/redfish-manual/ 与 tools/mock/。

提交：base `7e0c8e9` → `feat(h3c-bios): Redfish 知识库与 Mock 平台交付；版本 1.1.0`（精确文件清单提交，未含用户并行改动 H3C-Redfish-Lib.ps1 / H3C-FRU.ps1）。

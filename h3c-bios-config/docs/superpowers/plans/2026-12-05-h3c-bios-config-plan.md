# H3C UniServer R4930 G5 BIOS/BMC 批量配置工具 — 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 H3C R4930 G5 服务器（HDM Redfish）交付一套 PowerShell 工具：一键全改、单步修改、只读核对、BMC DHCP 独立脚本、共享修改清单与字段解释文档。

**Architecture:** 5 个脚本共享一个公共库 `H3C-Redfish-Lib.ps1`（连接/请求/注册表发现/允许值判定/清单/账号），以 `bios-targets.json` 为单一事实源。无真实服务器时用本地 HttpListener mock 服务器做 TDD。

**Tech Stack:** PowerShell 5.1（Windows 运维机）、curl.exe（`-sk --http1.1 --noproxy *`）、Redfish 标准端点、JSON 清单。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-05-h3c-bios-config-design.md`

## Global Constraints

- 脚本运行在 Windows PowerShell 5.1；HTTP 用 `curl.exe`（`-sk --http1.1 --noproxy *`，超时 connect 10 / max 30-60）。
- 脚本与清单放 `h3c-bios-config/scripts/`；文档放 `h3c-bios-config/docs/`；测试放 `h3c-bios-config/tests/`。
- 字段名唯一事实源 = `input/06_4.txt` 的 Redfish 快照（注意 `GlobalC-stateControl`、`OCP3.0Pxe`、`XHCI2enable(MCM1/Die0)` 等含连字符/点/括号的属性名，一律用字符串成员访问 `$attrs.$name`）。
- `mode=change` 一键与单步都改；`mode=confirm` 默认只核对（仅 `-IncludeConfirm` 时写入）。
- 目标值不在允许值内 → 用 `fallback`；无 fallback → 跳过该项并给出等价值提示。
- `prereq` 仅当前置字段真实存在（注册表或当前属性中）且允许值含目标值时才生效。
- 注册表发现失败（全部候选 URI 404）→ **不中止**，回退内置参考表。
- 逐项单独 PATCH `/Systems/1/Bios/Settings`；单项失败记录原因，继续下一项。
- 账号密码每台不同：运行期 `-AdminPassword`/`-TaobaoPassword` 参数或交互输入，**不写入清单**。
- 一键脚本不含 BMC DHCP；DHCP 独立脚本 `H3C-SetBmcDhcp.ps1`。
- 一键默认末尾 ForceRestart；`-NoReboot` 跳过。
- 无批量模式，单台逐次执行。
- CSV 默认输出 `h3c-bios-config/outputs/`，文件名含 `YYYYMMDD-HHmmss` 时间戳（`H3C-apply-*.csv` / `H3C-check-*.csv`），多台多次执行不覆盖；`-OutCsv` 显式指定时用指定路径。

## Review Focus

- 注册表全部候选 URI 不可达时，脚本不得中止，必须回退参考表继续（Task 2 测试 `test-registry.ps1::registry_fallback`）。
- 目标值不在允许值内（如 CorePerformanceBoost=Enabled）时，不得发出 PATCH，改用 fallback 或跳过并提示（Task 3 `test-plan.ps1::invalid_target_uses_fallback`）。
- 单项 PATCH 返回 400 时，记录该项失败并继续处理其余项（Task 4 `test-apply.ps1::patch_400_continues`）。
- 含特殊字符的属性名（括号/点/连字符）必须能正确读写，否则 XHCI/OCP3.0Pxe/GlobalC-stateControl 全挂（Task 3 `test-plan.ps1::special_char_attributes`）。
- 核对脚本必须区分"已提交待重启"与"不符合"（用 Settings 待生效值），否则改完重启前会误报（Task 6 `test-check.ps1::pending_verdict`）。
## 任务总览与公共接口

**公共库 `H3C-Redfish-Lib.ps1` 函数签名（后续任务统一使用）：**

```
Connect-HDM -Base <string> -User <string> -Pass <string>          # 设置 $script:Base/Token/AuthMode；失败 throw
Invoke-Rf -Method <string> -Path <string> [-Json <string>]        # 返回解析后对象或 $null；>=400 时 throw（含响应体）
Get-Rf -Path <string>  /  Patch-Rf -Path -Json  /  Post-Rf -Path [-Json]
Get-BiosRegistry                                             # 返回注册表对象或 $null（全部失败不 throw）
Get-AllowedValues -Name <string>                              # string[]；注册表取，未知返回 @()
Test-ValueAllowed -Name <string> -Value <string>              # bool
Get-ReferenceAllowed -Name <string>                           # string[]；内置参考表（CorePerformanceBoost=Auto|Disabled 等）
Get-Manifest -Path <string>                                   # 返回 manifest 对象（bios/accounts/account_policy/bmc_network）
New-BiosPlan -Manifest -Current -Settings -Allowed            # PSCustomObject[] {Key,Field,Current,Target,Action,Note}
Get-AccountList                                                # PSCustomObject[] {Id,UserName,RoleId,Enabled}
Disable-PasswordComplexity                                     # bool（true=已通过 API 关闭；false=需手动）
Ensure-Account -Username <string> -Password <string>           # 'created' | 'reset'
Get-Verdict -Current -Pending -Target -Allowed                 # 通过/已提交待重启/不符合/需确认/不适用/查询失败
Read-YesNo                                                     # bool；优先 $env:H3C_AUTO_YES（Y/N），否则 Read-Host
```

**Mock 服务器 `tests/Mock-Redfish-Server.ps1` 契约（Task 1 实现，后续任务依赖）：**

```
参数：-Port 19080 -StateFile <json> -LogFile <txt> -AuthMode Basic|Session401 -NoRegistry -NoComplexity
端点：/redfish/v1(GET 200|401)  /SessionService/Sessions(POST 201+X-Auth-Token)
  /Systems/1/Bios(GET)  /Systems/1/Bios/Settings(GET/PATCH，PATCH 逐字段按 db.allowed 校验，非法→400 PropertyValueNotInList)
  /Registries/{id}(GET；-NoRegistry→404)  /AccountService(GET)  /AccountService/Accounts(GET/POST)
  /AccountService/Accounts/{id}(PATCH)  /AccountService/PasswordPolicy(GET/PATCH；-NoComplexity→404)
  /Systems/1/Actions/ComputerSystem.Reset(POST 204)  /Managers/1/EthernetInterfaces/eth1(GET/PATCH)
每次请求追加一行 LogFile：`METHOD PATH STATUS`；写操作后 StateFile 持久化。
```

---

### Task 1: Mock 服务器 + 公共库 HTTP 层

**Files:**
- Create: `tests/Mock-Redfish-Server.ps1`
- Create: `tests/sample-data/sample-bios.json`（06_4.txt 的 Bios 响应，含全部 Attributes 字段名）
- Create: `tests/sample-data/sample-settings.json`（初始待生效 = 当前值）
- Create: `tests/sample-data/sample-registry.json`（`RegistryEntries.Attributes`，CorePerformanceBoost 仅 Auto|Disabled，BootOrder3 无 USB，RDSEEDandRDRANDControl 含 Enabled）
- Create: `tests/test-http-layer.ps1`
- Create: `scripts/H3C-Redfish-Lib.ps1`

**Interfaces:**
- Consumes: 无
- Produces: Mock 服务器 + `Connect-HDM`/`Invoke-Rf`/`Get-Rf`/`Patch-Rf`/`Post-Rf`/`Read-YesNo`

- [ ] **Step 1: 写失败测试**（Basic 连接 + 通用请求）

```powershell
# tests/test-http-layer.ps1（Assert-Equal 为轻量断言 helper，输出失败即非零退出）
Start-Mock -AuthMode Basic
Connect-HDM -Base $MockBase -User admin -Pass admin
Assert-Equal $script:AuthMode 'Basic'
$bios = Get-Rf "/redfish/v1/Systems/1/Bios"
Assert-Equal $bios.Attributes.IOMMU 'Disabled'
```

- [ ] **Step 2: 运行确认失败** — `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1`，预期 FAIL（函数未定义）
- [ ] **Step 3: 实现 `tests/Mock-Redfish-Server.ps1`** 按契约（Start-Process 启动后台进程；提供 `Start-Mock`/`Stop-Mock` 辅助函数供测试使用）
- [ ] **Step 4: 在 `H3C-Redfish-Lib.ps1` 实现 `Connect-HDM`（Basic 探测→Session 登录）与 `Invoke-Rf`/`Get-Rf`/`Patch-Rf`/`Post-Rf`（curl.exe，`-sk --http1.1 --noproxy *`，>=400 throw 含响应体）、`Read-YesNo`（env 优先）**
- [ ] **Step 5: 运行测试通过** — 预期 PASS
- [ ] **Step 6: 追加 Session 流与 400 分支测试**（AuthMode Session401 → 拿到 token；Patch-Rf 非法值 → throw 且消息含 `PropertyValueNotInList`）→ 失败 → 实现 → 通过
- [ ] **Step 7: Commit** — `git add tests scripts` + `git commit -m "feat: redfish http lib + mock server"`

---

### Task 2: 注册表发现 + 允许值 + 参考表

**Files:**
- Create: `tests/test-registry.ps1`
- Modify: `scripts/H3C-Redfish-Lib.ps1`

**Interfaces:**
- Consumes: `Get-Rf`、Mock（`-NoRegistry` 开关）
- Produces: `Get-BiosRegistry` / `Get-AllowedValues` / `Test-ValueAllowed` / `Get-ReferenceAllowed`

- [ ] **Step 1: 写失败测试**：① 直连 `/Registries/BiosAttributeRegistryH65.5.97` 成功时 `Get-AllowedValues CorePerformanceBoost` 返回 `@("Auto","Disabled")`；② `-NoRegistry` 时 `Get-BiosRegistry` 返回 `$null` 且 `Get-ReferenceAllowed CorePerformanceBoost` 含 `Auto`；③ `Test-ValueAllowed -Name CorePerformanceBoost -Value Enabled` 为 `$false`
- [ ] **Step 2: 运行确认失败**
- [ ] **Step 3: 实现** `Get-BiosRegistry`：先枚举 `/redfish/v1/Registries` 集合，再按设计 4.3 候选 URI 列表逐个 GET（含 `.json` 变体与 `en/` 子目录），判定含 `IOMMU`/`BootMode`/`BootOrder1` 任一属性即返回；全部失败返回 `$null`。实现 `Get-AllowedValues`/`Test-ValueAllowed`/`Get-ReferenceAllowed`（参考表固定值：CorePerformanceBoost→Auto|Disabled、Memoryinterleaving→Auto|Socket|Die|Channel|None、DeterminismSlider→Auto|Power|Performance、TerminalType→AUTO|VT100|ANSI|VT-UTF8、IOMMU→Auto|Enabled|Disabled、BootOrder→Hard Disk|Network|CD/DVD|Other Device|Disabled、XHCI*→Auto|Enabled|Disabled、RDSEEDandRDRANDControl→Auto|Enabled|Disabled）
- [ ] **Step 4: 运行通过**
- [ ] **Step 5: Commit**

---

### Task 3: 共享清单 + 变更计划 + 账号函数

**Files:**
- Create: `scripts/bios-targets.json`（按设计 4.2：bios 含 prereq/fallback，accounts 仅用户名+mode，account_policy，bmc_network）
- Create: `tests/test-plan.ps1`、`tests/test-accounts.ps1`
- Create: `tests/sample-data/sample-accounts.json`（含 admin 账号、无 taobao）
- Modify: `scripts/H3C-Redfish-Lib.ps1`

**Interfaces:**
- Consumes: `Get-Rf`/`Patch-Rf`/`Post-Rf`、Mock AccountService 端点、`Test-ValueAllowed`
- Produces: `Get-Manifest` / `New-BiosPlan` / `Get-AccountList` / `Disable-PasswordComplexity` / `Ensure-Account`

- [ ] **Step 1: 写失败测试（plan，纯函数不依赖 HTTP）**：以 sample-bios 当前值调用 `New-BiosPlan`，断言——`IOMMU` Action=change、`AESMode`=skip-satisfied、`CorePerformanceBoost`=skip-satisfied、3 个 XHCI=change、`RDSEEDandRDRANDControl`（允许值含 Enabled）=change、`DeterminismControl` 不存在时 `DeterminismSlider` 无前置项、字段名 `XHCI2enable(MCM1/Die0)`/`OCP3.0Pxe`/`GlobalC-stateControl` 均正确取值（特殊字符）
- [ ] **Step 2: 运行确认失败**
- [ ] **Step 3: 实现 `Get-Manifest`**（JSON 解析+必填字段校验）与 `New-BiosPlan`（按 Global Constraints：allowed 校验→fallback→prereq 条件→skip-satisfied）
- [ ] **Step 4: 运行通过**；追加注入"allowed 无 Enabled"断言 rdrand 走 fallback=Auto（Action=change、Target=Auto）
- [ ] **Step 5: 写失败测试（accounts，走 Mock）**：`Get-AccountList` 返回 admin；`Ensure-Account admin <pwd>` → 'reset'（PATCH）；`Ensure-Account taobao <pwd>` → 'created'（POST，RoleId=Administrator）；`Disable-PasswordComplexity` 在存在 PasswordPolicy 端点时返回 `$true`
- [ ] **Step 6: 运行确认失败**
- [ ] **Step 7: 实现账号函数**（`Get-AccountList`、`Disable-PasswordComplexity` 按设计 4.6 候选端点探测、`Ensure-Account` 存在 PATCH 密码/不存在 POST 创建）
- [ ] **Step 8: 运行通过**
- [ ] **Step 9: Commit**

---

### Task 4: 一键脚本 H3C-Apply-All.ps1

**Files:**
- Create: `scripts/H3C-Apply-All.ps1`
- Create: `tests/test-apply.ps1`
- Modify: `scripts/H3C-Redfish-Lib.ps1`（如需）

**Interfaces:**
- Consumes: lib 全部函数、`bios-targets.json`（脚本默认 `-ManifestPath`，可传测试清单）
- Produces: 一键流程（BIOS PATCH → 账号 → CSV → 默认重启）

- [ ] **Step 1: 写失败测试（全流程）**：Mock 起服务，跑 `H3C-Apply-All.ps1 -Base <mock> -User admin -Pass admin -AdminPassword p1 -TaobaoPassword p2 -OutCsv <tmp>`，断言 LogFile 含：7 个 BIOS PATCH（IOMMU、Memoryinterleaving、TerminalType、DeterminismSlider、XHCI×3）、复杂度 PATCH 先于账号操作、taobao POST、admin PATCH、Reset POST；CSV 存在且含 `通过` 行
- [ ] **Step 2: 运行确认失败**
- [ ] **Step 3: 实现 `H3C-Apply-All.ps1`**（按设计 4.4：连接→读当前/待生效→计划→`-Confirm` 时 `Read-YesNo`→逐项 PATCH→账号→CSV→默认 `Reset` 除非 `-NoReboot`；`-IncludeConfirm` 时 confirm 项也写入）
- [ ] **Step 4: 运行通过**
- [ ] **Step 5: 追加失败分支测试**：Mock 拒绝 XHCI 某值（400）→ 其余项仍 PATCH、CSV 标记该项失败；`-NoReboot` 无 Reset POST；`$env:H3C_AUTO_YES=N` 且 `-Confirm` → 零 PATCH；`-IncludeConfirm` + 测试清单中含"confirm 且当前≠目标"的项 → 被写入；**不指定 `-OutCsv` 时默认生成 `outputs/H3C-apply-<时间戳>.csv` 且再次执行不覆盖** → 失败 → 实现 → 通过
- [ ] **Step 6: Commit**

---

### Task 5: 单步脚本 H3C-Step.ps1

**Files:**
- Create: `scripts/H3C-Step.ps1`
- Create: `tests/test-step.ps1`

**Interfaces:**
- Consumes: lib 全部函数、清单（菜单从 manifest 生成）
- Produces: 菜单逐项修改（每项确认；账号管理；DHCP；重启）

- [ ] **Step 1: 写失败测试**（piped stdin 驱动菜单）：`"选择修改IOMMU的项号`nY`n0`n" | & script` → LogFile 含该 PATCH；账号菜单项 → 先复杂度后账号；DHCP 菜单项 → 展示 eth1 MAC 并 PATCH eth1；重启项 → Reset POST；含特殊字符字段的菜单项可正确执行
- [ ] **Step 2: 运行确认失败**
- [ ] **Step 3: 实现 `H3C-Step.ps1`**（菜单号从 manifest 顺序生成；每项复用计划校验逻辑；账号/DHCP/重启为固定尾项）
- [ ] **Step 4: 运行通过**
- [ ] **Step 5: Commit**

---

### Task 6: 核对脚本 H3C-CheckAll.ps1

**Files:**
- Create: `scripts/H3C-CheckAll.ps1`
- Create: `tests/test-check.ps1`
- Modify: `scripts/H3C-Redfish-Lib.ps1`（新增 `Get-Verdict`）

**Interfaces:**
- Consumes: `Get-Rf`、lib、manifest
- Produces: `Get-Verdict` + 只读核对流程 + CSV

- [ ] **Step 1: 写失败测试（Get-Verdict 纯函数）**：`Get-Verdict -Current <v> -Pending <p> -Target <t>` → current=target=`通过`；current≠target 且 pending=target=`已提交待重启`；两者均≠=`不符合`；字段缺失=`查询失败`；HBA 存储项=`不适用`
- [ ] **Step 2: 运行确认失败**
- [ ] **Step 3: 实现 `Get-Verdict`** 于 lib；实现 `H3C-CheckAll.ps1`（设计 4.8：读 Bios/Settings/BMC 网络/账号/NetworkProtocol，修复 `GlobalC-stateControl` 属性名，输出 CSV）
- [ ] **Step 4: 运行通过**；追加全流程测试断言 LogFile 全为 GET（无 PATCH/POST），且**不指定 `-OutCsv` 时默认输出 `outputs/H3C-check-<时间戳>.csv`**
- [ ] **Step 5: Commit**

---

### Task 7: DHCP 独立脚本 H3C-SetBmcDhcp.ps1

**Files:**
- Create: `scripts/H3C-SetBmcDhcp.ps1`
- Create: `tests/test-dhcp.ps1`

**Interfaces:**
- Consumes: `Get-Rf`/`Patch-Rf`/`Read-YesNo`、manifest.bmc_network
- Produces: eth1→DHCP 安全流程

- [ ] **Step 1: 写失败测试**：展示 eth1 当前地址与 MAC `7C:6A:D7:E3:6C:A4`；`$env:H3C_AUTO_YES=Y` → PATCH body 为 `IPv4Addresses[0].{AddressOrigin=DHCP,Address/Gateway/SubnetMask=0.0.0.0}`；`=N` → 无 PATCH；全程无 Reset POST
- [ ] **Step 2: 运行确认失败**
- [ ] **Step 3: 实现**（设计 4.5：读 eth1/eth0 现状→打印安全建议（MAC 保留/eth0 静态保底/控制台兜底）→确认→PATCH→断连提示）
- [ ] **Step 4: 运行通过**
- [ ] **Step 5: Commit**

---

### Task 8: 字段解释文档 + 联调清单

**Files:**
- Create: `docs/BIOS-BMC-参数说明.md`

**Interfaces:**
- Consumes: 设计 2.x 核实表、脚本行为
- Produces: 字段解释文档（含等价值与陷阱、37 台操作流程建议、真实服务器联调清单、H3C 文档出处链接）

- [ ] **Step 1: 撰写文档**：逐字段（含义/目标值/允许值/当前值/是否需改/影响/注意），覆盖设计 2.1/2.2 全部行；"等价值与陷阱"节（CorePerformanceBoost=Auto≡Enabled、BootOrder USB 归 Hard Disk、Determinism 前置、DHCP 断连）；"37 台操作流程"（每台：一键 `-NoReboot -Confirm` 演练→核对→正式一键→确认生效→独立 DHCP）；"真机联调清单"
- [ ] **Step 2: 自检**：逐项核对设计 2.1/2.2 每行均在文档中出现；命令均可直接复制执行（无占位符）
- [ ] **Step 3: Commit**

---

### Task 9: 整支复查与打包

**Files:**
- Create: `tests/run-all.ps1`（顺序调用全部 test-*.ps1，任一失败即非零退出并汇总）

- [ ] **Step 1: 创建 `tests/run-all.ps1` 并全量回归**：运行后全部 PASS
- [ ] **Step 2: 语法校验**：对 5 个脚本与 lib 逐个 `[System.Management.Automation.Language.Parser]::ParseFile`，零错误
- [ ] **Step 3: 独立 reviewer 整支复查**（subagent-driven-development 流程收尾），重点核对 Global Constraints 每一条在代码中落实
- [ ] **Step 4: Commit**

---

## 真实服务器联调（交付后用户执行，非本计划任务）

连接 → `H3C-CheckAll.ps1` 核对现状 → `H3C-Step.ps1` 查询允许值 → `H3C-Apply-All.ps1 -NoReboot -Confirm` 演练 → 核对"待生效值" → 正式一键 → 重启后核对 → 确认生效后再单独执行 `H3C-SetBmcDhcp.ps1`（先做 MAC 地址保留）。


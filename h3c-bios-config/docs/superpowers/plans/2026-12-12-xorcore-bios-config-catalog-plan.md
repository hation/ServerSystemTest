# 中科可控 BIOS 配置目录与目标表 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让工具对中科可控（`XorcoreBMC`）可完整展示 143 个 BIOS 属性、按用户目标表（CSV/JSON）核对与写入，并修复品牌识别与写入门控缺陷。

**Architecture:** 新增"品牌目录（元数据）+ 用户目标表（可变核对依据）"两层数据，由 `Get-ActiveManifest` 合并为与现有 `bios` 行同形结构，复用现有 plan/verdict/apply 链路；H3C 继续走 Legacy，行为不变。写入链路补齐 `If-Match`（实测 412 根因）、Integer 类型转换、账号能力门控与 MAC 派生管理口识别。

**Tech Stack:** PowerShell 5.1、curl.exe、Redfish、现有 `tests/*.ps1` 脚本式测试与 `tests/Mock-Redfish-Server.ps1`。

**Spec:** `docs/superpowers/specs/2026-12-12-xorcore-bios-config-catalog-design.md`（属性含义见 `docs/redfish-manual/vendors/xorcore/中科可控-BIOS属性全量说明.md`）

## Global Constraints

- 不得修改任何既有参数名、类型、顺序、默认值；只能新增可选参数。
- H3C 必须继续走 `bios-targets.json` Legacy 分支；`Get-ActiveManifest -Brand H3C` 的输出、CSV 列、`CheckAll`/`Apply` 结果必须零差异。
- CSV 只允许在末尾追加列，既有列顺序与名称不变。
- `status=needs-confirm` 的行默认永不写，只有显式 `-AllowNeedsConfirm` 才放行。
- BIOS 写入必须带 `If-Match`，值为**弱 ETag 且保留双引号**（`W/"1797052706"`）；必须通过 `Invoke-CurlRaw -Headers` 的临时头文件发送，禁止直接拼 `curl.exe -H`。
- 每次 PATCH 后 ETag 会变，下一次写前必须重新读取。
- 只读项（`readonly=true`）默认不写；目标表显式点名并可写时才算"专家操作"。
- 运行时缺项（如 `B04D00*`/`B01D00*`）只跳过该项，不中断整批。
- 测试按影响面跑：改公共层跑全量，改单文件跑定向；打包前才跑全量。
- 版本号按语义化递增，打包同时产出 `h3c-bios-config.zip` 与 `h3c-bios-config-vX.Y.Z.zip`。

## Review Focus

1. **目标表字段名拼错/大小写不符** —— 期望：明确报"未知字段"并跳过，不静默忽略、不误写相似字段。
2. **目标表 CSV 带 BOM/中文/逗号/空行** —— 期望：正确读取，`apply` 兼容 `true/True`，空行不产生行。
3. **槽位属性运行时缺项** —— 期望：只跳过该项（`state=unavailable`），其余项照常写入。
4. **ETag 并发变化（410/412）** —— 期望：重新取 ETag 后重试一次；仍失败则只该行失败。
5. **H3C 回归** —— 期望：`-Brand H3C` 时不读取 catalog/target，Preview/Apply/Check 输出与改动前完全一致。
6. **同字段互斥（MemoryInterleaving）** —— 期望：目标表只写一行；两行冲突时报错整批拒绝。
7. **账号能力门控** —— 期望：`accountsWrite=false` 的品牌 Apply 时不发任何账号请求。

---

### Task 1: 品牌识别修正（GreatWall / 两阶段匹配）

**Files:**
- Modify: `scripts/brands/xorcore.brand.json`（`identity.manufacturerPatterns`）
- Modify: `scripts/H3C-Brand-Lib.ps1:235-258`（`Resolve-RfBrand` 匹配段）
- Test: `tests/test-brand-detect.ps1`

**Interfaces:**
- Consumes: 无
- Produces: `Resolve-RfBrand` 签名不变；新行为 = 先只匹配 `manufacturerPatterns`（全部品牌），全部未命中再匹配 `modelPatterns`；`GreatWall` + `RH5260V6` 解析为 `XorcoreBMC`；`Huawei` + `RH2288H V5` 仍为 `Huawei`。

- [ ] **Step 1: 追加失败用例**

在 `tests/test-brand-detect.ps1` 末尾追加（沿用文件内既有 `Assert-Equal` 风格）：

```powershell
# 中科可控：制造商 GreatWall + 型号 RH5260V6（实测）
$doc = [pscustomobject]@{
    Root    = [pscustomobject]@{ Vendor = 'GreatWall' }
    System  = [pscustomobject]@{ Manufacturer = 'GreatWall'; Model = 'RH5260V6' }
    Manager = [pscustomobject]@{ Manufacturer = 'GreatWall' }
}
Assert-Equal (Resolve-RfBrand -RootDoc $doc.Root -SystemDoc $doc.System -ManagerDoc $doc.Manager) 'XorcoreBMC' 'GreatWall RH5260V6 应识别为中科可控'

# Huawei 不能被 GreatWall 规则抢走
$doc2 = [pscustomobject]@{
    Root    = [pscustomobject]@{ Vendor = 'Huawei' }
    System  = [pscustomobject]@{ Manufacturer = 'Huawei'; Model = 'RH2288H V5' }
    Manager = [pscustomobject]@{ Manufacturer = 'Huawei' }
}
Assert-Equal (Resolve-RfBrand -RootDoc $doc2.Root -SystemDoc $doc2.System -ManagerDoc $doc2.Manager) 'Huawei' 'Huawei RH2288H V5 不应被改判'
```

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-detect.ps1`
Expected: FAIL，第一条实际值为 `Huawei`（或 `Unknown`），期望 `XorcoreBMC`。

- [ ] **Step 3: 实现两阶段匹配**

`Resolve-RfBrand` 中把"每个 profile 同时匹配 manufacturer 与 model"改为两轮：第一轮只用 `manufacturerPatterns` 拼出的文本（`Manager.Manufacturer`、`System.Manufacturer`、`Root.Vendor`）；第二轮再用 `System.Model`/`Root.Product`。命中即返回，保持原有 `ConvertTo-RfBrandName` 归一化。

同时 `scripts/brands/xorcore.brand.json` 的 `identity.manufacturerPatterns` 增加 `"(?i)GreatWall"`，保留 `Xorcore`/`Sugon`/`中科可控`。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-detect.ps1`
Expected: PASS（无输出，退出码 0）。

- [ ] **Step 5: 提交**

```bash
git add scripts/brands/xorcore.brand.json scripts/H3C-Brand-Lib.ps1 tests/test-brand-detect.ps1
git commit -m "fix(brand): 中科可控 GreatWall 机型识别为 XorcoreBMC

- 原因：Manufacturer=GreatWall、Model=RH5260V6 会先命中 Huawei 的 RH\\d 规则
- 改动：Resolve-RfBrand 改为 manufacturer 优先两阶段匹配；xorcore 增加 GreatWall 规则
- 影响：品牌识别；H3C/Huawei 既有用例保持通过"
```

---

### Task 2: Mock 支持 Xorcore（BIOS 样本 + 注册表壳 + If-Match）

**Files:**
- Modify: `tests/Mock-Redfish-Server.ps1`（`-Brand` ValidateSet、BIOS 样本、注册表路由、`-RequireIfMatch`）
- Test: `tests/test-multibrand-bios.ps1`

**Interfaces:**
- Consumes: Task 1 的 `XorcoreBMC` 识别
- Produces:
  - `Start-Mock -Brand Xorcore`：`GET /Systems/1/Bios` 返回 21 个样本字段；`GET /Registries/BiosAttributeRegistrySLH2041028` 返回壳 `{ Location = @(@{ Uri = '/redfish/v1/RegistryStore/AttributeRegistries/en/BiosAttributeRegistrySLH2041028.json' }) }`；该 RegistryStore 路径返回 21 项的 `RegistryEntries[0].Attributes` 数组。
  - `Start-Mock -RequireIfMatch`：`PATCH /Systems/1/Bios/Settings` 缺 `If-Match` 或值不等于当前 ETag → 412；成功 → 200 且 ETag 递增。

- [ ] **Step 1: 追加失败用例**

在 `tests/test-multibrand-bios.ps1` 末尾追加（Mock 是单端口单进程，沿用文件内既有 `Start-Mock`/`Stop-Mock`）：

```powershell
# Xorcore：BIOS 可读、注册表壳可跟随、PATCH 需要 If-Match
Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch
try {
    $hdr = @{ Authorization = ('Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('admin:admin'))) }
    $bios = Invoke-RestMethod -Uri "$MockBase/redfish/v1/Systems/1/Bios" -Headers $hdr
    Assert-Equal ([string]$bios.Attributes.IOMMU) 'Enabled' 'Xorcore BIOS 样本'
    $reg = Invoke-RestMethod -Uri "$MockBase/redfish/v1/Registries/BiosAttributeRegistrySLH2041028" -Headers $hdr
    Assert-Equal (@($reg.Location).Count) 1 '注册表壳应带 Location'

    # 连接后走真实解析链，确认 Resolve-RegistryDoc 跟随 Location
    Connect-HDM -Base $MockBase -User 'admin' -Pass 'admin'
    $regDoc = Get-BiosRegistry
    Assert-Equal (@($regDoc.RegistryEntries[0].Attributes).Count -ge 21) $true '注册表本体应被解析到'
} finally {
    Stop-Mock
}
```

> `Connect-HDM`/`Get-BiosRegistry` 已在文件第 17 行 dot-source 的 `H3C-Redfish-Lib.ps1` 中导出；若参数名不同，按该文件既有签名调用，不要改签名。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-bios.ps1`
Expected: FAIL（`-Brand Xorcore` 不在 ValidateSet 或被拒绝）。

- [ ] **Step 3: 扩展 Mock**

1. `Start-Mock` 与服务器参数块的 `-Brand` ValidateSet 都增加 `Xorcore`。
2. 新增 `$script:XorcoreBiosSample`（哈希表，21 项）：`BootType=UEFIBoot`、`IOMMU=Enabled`、`MemoryInterleaving=Auto`、`SMTControl=Enabled`、`GlobalSRIOVSupport=Enabled`、`CPUCstateControl=Disabled`、`RDSEEDandRDRANDControl=Auto`、`TerminalType=VT-UTF8`、`Bitspersecond=115200`、`FlowControl=None`、`ConsoleRedirection=Enabled`、`FixPState=P0`、`CorePerformanceBoost=Auto`、`SVMControl=Enabled`、`NetworkStack=Enabled`、`IPv4PXESupport=Enabled`、`BootTypeOrder0=HardDiskDrive`、`BootTypeOrder1=USBDrive`、`BootTypeOrder2=PXE`、`BootTypeOrder3=DVDROMDrive`、`BootTypeOrder4=Others`。
3. `-Brand Xorcore` 时用它生成 `db.bios.Attributes`，并让 `Bios.AttributeRegistry='BiosAttributeRegistrySLH2041028'`；`/Registries` 的 Members 列出该 id；注册表路由返回壳 + RegistryStore 本体（每项 `Value` 至少覆盖上述字段的允许值）。
4. 新增 `[switch]$RequireIfMatch`：PATCH 校验 `If-Match` 是否等于当前 ETag（初始 `W/"1"`，成功后 `W/"2"`、`W/"3"`…），不等返回 412。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-bios.ps1`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add tests/Mock-Redfish-Server.ps1 tests/test-multibrand-bios.ps1
git commit -m "test(mock): 增加 Xorcore BIOS 样本与 If-Match 强校验

- 原因：后续目录/目标表/写入链路需要可复现的中科可控 Mock
- 改动：Brand 增加 Xorcore；注册表壳 + RegistryStore；-RequireIfMatch
- 影响：仅测试，不影响生产脚本"
```

---

### Task 3: 品牌目录 `xorcore.catalog.json`（143 项全量）

**Files:**
- Create: `scripts/bios-profiles/xorcore.catalog.json`
- Test: `tests/test-bios-profiles.ps1`

**Interfaces:**
- Consumes: `input/BIOSConfig/biosRegistry.json`（只读事实源）
- Produces: 目录 JSON，结构 `{ brand, source, registryId, groups[], items[] }`；`items[]` 每项含 `key/label/group/menu/field/type/values|lowerBound+upperBound/curated/priority/risk/readonly/note`。

- [ ] **Step 1: 追加失败用例**

在 `tests/test-bios-profiles.ps1` 末尾追加：

```powershell
$catPath = Join-Path $productRoot 'scripts/bios-profiles/xorcore.catalog.json'
Assert-Equal (Test-Path $catPath) $true '目录文件应存在'
$cat = Get-Content -Raw $catPath | ConvertFrom-Json
Assert-Equal @($cat.items | Where-Object { $_.field -eq 'IOMMU' }).Count 1 'IOMMU 应唯一'
$groups = @($cat.groups | ForEach-Object { $_.key })
Assert-Equal ($groups -contains 'perf') $true '缺少 perf 分组'
$fields = @($cat.items.field | Sort-Object -Unique)
Assert-Equal $fields.Count 143 '目录应覆盖 143 个唯一属性'
Assert-Equal (@($cat.items | Where-Object { $_.readonly -eq $true }).Count -gt 0) $true '应标出只读项'
```

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1`
Expected: FAIL（文件不存在）。

- [ ] **Step 3: 生成目录**

以 `input/BIOSConfig/biosRegistry.json` 为源，按去重后的 143 个属性逐项生成；字段值照抄注册表：

- `type`、`values`（`Value[].ValueName`）、`lowerBound`/`upperBound`、`menu`（`MenuPath`）、`label`（`DisplayName`，空则用属性名）。
- `group` 按 §7.2 的 8 组映射（perf/mem/ras/pcie/boot/io/sec/dbg）。
- `curated: true` 仅限 P0~P5 涉及的项（约 45 项）；其余 false。
- `priority`：精选项 10~99，可写项 100~199，只读项 200+。
- `readonly: true` 固定清单：`DEBUGMODE`、`DEBUGLEVEL`、`HygonHBLDebugDieType`、`HygonHBLDebugSOCKETID`、`HygonHBLDebugIODID`、`HygonHBLDebugCDDID`、`HygonPSPLOGCATEGORY`、`HygonPSPLOGLEVEL`、`IgnoreSideband`、`DisableL1wa`、`DisableBridgeDis`、`DisableirqPolling`、`IRQSetsBridgeDis`、`B04D00SRIOVSupport`、`MemoryClockSpeed`、`cTDP`、`SecureFlash`、`OptionROM`、`RemovableMedia`、`FixedMedia`。
- `risk`：RAS/内存/安全/CPU 关键项 `high`；串口/启动/显示 `low`；其余 `medium`。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/bios-profiles/xorcore.catalog.json tests/test-bios-profiles.ps1
git commit -m "feat(bios): 增加中科可控 143 项属性目录

- 原因：26 项语义之外需要全量元数据支撑展示与校验
- 改动：新增 xorcore.catalog.json（分组/允许值/风险/只读/优先级）
- 影响：仅数据文件，运行时尚未读取"
```

---

### Task 4: 目标表解析与 manifest 合并

**Files:**
- Modify: `scripts/H3C-Brand-Lib.ps1`（新增 `Read-BiosTargetTable`、`Get-BiosCatalogPath`、`Merge-BiosCatalogWithTargets`；`Get-ActiveManifest` 增加 `-TargetPath`）
- Existing（已完成，本任务直接使用）: `scripts/bios-profiles/xorcore.targets.default.json`、`scripts/bios-profiles/xorcore.targets.default.csv`
- Test: `tests/test-bios-profiles.ps1`

**Interfaces:**
- Consumes: Task 3 目录；`scripts/bios-profiles/xorcore.targets.default.json|.csv`
- Produces:
  - `Read-BiosTargetTable -Path <string>` → `[pscustomobject]@{ brand; version; items = @([pscustomobject]@{ field; target; apply; group; note }) }`；按扩展名分流 JSON/CSV；CSV `apply` 兼容 `true/True/TRUE/1/false/False/0`。
  - `Get-BiosCatalogPath -Brand <string>` → 目录绝对路径或 `''`。
  - `Merge-BiosCatalogWithTargets -Catalog $c -Targets $t` → 行数组，字段：`key,label,field,target,mode,status?,group,risk,type,values,bounds,readonly,curated,priority,configured,note?`。
  - `Get-ActiveManifest -Brand <string> -ManifestPath <string> -MapPath <string> -TargetPath <string>` → 返回对象新增 `groups`；`bios` 行含上述字段。

- [ ] **Step 1: 追加失败用例**

```powershell
# JSON 目标表
$m = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath (Join-Path $productRoot 'scripts/bios-profiles/xorcore.targets.default.json')
Assert-Equal $m.Mode 'Semantic' '仍走 Semantic'
Assert-Equal @($m.bios).Count 143 '目录全量 143 行'
$iommu = @($m.bios | Where-Object { $_.field -eq 'IOMMU' })[0]
Assert-Equal $iommu.mode 'change' 'IOMMU 应可写'
Assert-Equal $iommu.target 'Enabled' 'IOMMU 目标值'
Assert-Equal (@($m.bios | Where-Object { $_.configured -eq $true }).Count) 21 '默认目标表 21 行'

# CSV 目标表（含 BOM 与大小写）
$csv = Join-Path $env:TEMP ('t-' + [guid]::NewGuid().ToString('N') + '.csv')
"field,target,apply,group`r`nIOMMU,Enabled,True,pcie`r`n" | Set-Content $csv -Encoding UTF8
$t = Read-BiosTargetTable -Path $csv
Assert-Equal $t.items[0].apply $true 'CSV apply 大小写兼容'

# 未知字段
$bad = Join-Path $env:TEMP ('b-' + [guid]::NewGuid().ToString('N') + '.json')
'{ "items": [ { "field": "NotARealAttr", "target": "X" } ] }' | Set-Content $bad -Encoding UTF8
$m2 = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $bad
Assert-Equal (@($m2.unsupported | Where-Object { $_.status -eq 'unknown-field' }).Count) 1 '未知字段进 unsupported'
```

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1`
Expected: FAIL（`Read-BiosTargetTable` 不存在）。

- [ ] **Step 3: 实现读取与合并**

`Read-BiosTargetTable`：读文件 → 按扩展名解析 → 逐项校验 `field` 非空；`apply` 缺省 `true`；返回统一对象。
`Merge-BiosCatalogWithTargets`：
1. 目录每项生成一行，`mode='confirm'`、`configured=$false`；
2. 目标表按 `field` 覆盖（大小写不敏感匹配），`configured=$true`，`mode = if ($apply) {'change'} else {'confirm'}`；
3. 目标表命中只读项 → `mode='change'` 且 `readonly` 保持 `true`；
4. 目标表 `field` 不在目录 → 追加到 `unsupported`（`status='unknown-field'`），不产生 bios 行；
5. 同字段冲突：目标表中同一 `field` 出现两行且 `target` 不同 → 抛错（信息含 field 与两个值）；`target` 相同则合并为一行。
6. `ApplicationProfileConfiguration` 非 `Manual Mode` 且同批包含被档位覆盖的项（目录中 `profiles` 与档位重叠的性能/功耗项）→ 抛错（"档位覆盖冲突"），不静默选边。
7. `Get-ActiveManifest`：H3C 分支不变；非 H3C 有目录时用合并结果替换语义行，并把目录 `groups` 挂到返回值；`-TargetPath` 缺省时用 `<brand>.targets.default.json`，该文件也不存在则回退现有语义行。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-Brand-Lib.ps1 tests/test-bios-profiles.ps1
git commit -m "feat(bios): 支持用户目标表并与属性目录合并

- 原因：核对项会变，不能写死在映射里
- 改动：Read-BiosTargetTable（CSV/JSON）、Merge-BiosCatalogWithTargets、Get-ActiveManifest -TargetPath
- 影响：非 H3C 且有目录时生效；H3C Legacy 输出不变"
```

---

### Task 5: `H3C-Config.ps1` 清单品牌化 + 分组/状态 + 离线列出

**Files:**
- Modify: `scripts/H3C-Config.ps1`（`Build-Catalog`、`Add-Row`、参数块、`Write-ConfigResult`）
- Create: `tests/test-xorcore-config.ps1`
- Test: `tests/test-config-preview.ps1`（H3C 回归，不加新断言）

**Interfaces:**
- Consumes: Task 4 的 manifest（含 `groups`、行扩展字段）
- Produces: Preview `rows[]` 追加 `group/risk/type/menu/values/bounds/state/curated`；新增参数 `-TargetPath/-CatalogPath/-Items/-Groups/-RiskMax/-AllowNeedsConfirm/-ListCatalog`；`-ListCatalog` 在未连接设备时输出目录并退出。

- [ ] **Step 1: 新建失败用例 `tests/test-xorcore-config.ps1`**

照 `tests/test-config-preview.ps1` 的骨架写（`$script:configScript`、`Invoke-ConfigScript`、`Start-Mock`、端口预检），并在文件顶部定义：

```powershell
$productRoot = Split-Path -Parent $PSScriptRoot
$targetPath = Join-Path $productRoot 'scripts\bios-profiles\xorcore.targets.default.json'
$script:mockLogFile = Join-Path $env:TEMP ('xorcore-mock-' + [guid]::NewGuid().ToString('N') + '.log')
```

核心断言：

```powershell
# 1) 离线列目录：不连接设备
$r0 = Invoke-ConfigScript @('-Action','Preview','-ListCatalog','-Json')
Assert-Equal $r0.ExitCode 0 'ListCatalog 应 exit 0'
Assert-True ($r0.Output -match 'IOMMU') '目录应含 IOMMU'
Assert-True ($r0.Output -match 'MemoryInterleaving') '目录应含 MemoryInterleaving'

# 2) Xorcore Preview：分 143 行、带 group/state
Start-Mock -AuthMode Basic -Brand Xorcore -LogFile $script:mockLogFile
$r1 = Invoke-ConfigScript @('-Base',$script:MockBase,'-User','admin','-Pass','admin',
        '-Action','Preview','-TargetPath',$targetPath,'-Json')
$doc = ConvertFrom-JsonOutput $r1.Output
$rows = @($doc.rows | Where-Object { $_.type -eq 'bios' })
Assert-Equal $rows.Count 143 '应展示全量 143 行'
Assert-True ($rows[0].PSObject.Properties.Name -contains 'state') '行应带 state'
Assert-True (@($rows | Where-Object { $_.state -eq 'change' }).Count -ge 10) '应有将修改行'
Assert-Equal ($rows[0].curated) $true '排序：精选项在最前'
Assert-Equal ($rows[-1].readonly) $true '排序：只读项在最后'
Assert-True (-not [string]::IsNullOrWhiteSpace([string]$rows[0].group)) '行应带分组'
```

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`
Expected: FAIL（`-ListCatalog` 未识别 / `state` 缺失）。

- [ ] **Step 3: 实现**

1. 参数块追加（全部可选）：`[string]$TargetPath=''`、`[string]$CatalogPath=''`、`[string]$Items=''`、`[string]$Groups=''`、`[ValidateSet('low','medium','high')][string]$RiskMax='high'`、`[switch]$AllowNeedsConfirm`、`[switch]$ListCatalog`。
2. `-ListCatalog`：不连接设备，`Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $TargetPath`，按 `curated > 可写 > 只读`、组 `order`、`priority` 排序输出 JSON/文本，退出 0。
3. `Build-Catalog`：清单来源改为 `Get-ActiveManifest -Brand $script:RfRes.Brand -TargetPath $TargetPath`；**H3C 必须保留原有 `Get-Manifest $TargetsPath` 分支与 `BootOrder` 复合只读行逻辑**，即 `if ($script:RfRes.Brand -eq 'H3C') { 原逻辑 } else { Get-ActiveManifest }`。
4. `Add-Row` 增加可选 `-Group/-Risk/-State/-Menu/-Curated`，默认值与旧行为一致；BIOS 行 `Group` 取 `$row.group`，空则 `BIOS`。
5. `state` 计算（优先级从高到低）：`invalid`（目标不在允许值/越界）> `readonly` > `unavailable`（字段不在当前 Bios 值集合）> `unsupported`（目录外或品牌不支持）> `pending`（`@Redfish.Settings` 已有同值）> `ok`（当前值=目标）> `change`（其余）> `unset`（无目标）。
6. `Write-ConfigResult` 输出对象追加 `groups` 与上述行字段；既有字段不变。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1`；再跑 `tests/test-config-preview.ps1`（H3C 回归）。
Expected: 均 PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-Config.ps1 tests/test-xorcore-config.ps1
git commit -m "feat(config): Preview 支持品牌目录、分组与修改状态

- 原因：GUI 需要全量展示并按精选项/可写/只读排序
- 改动：非 H3C 改走 Get-ActiveManifest；新增 -ListCatalog/-TargetPath 等可选参数；rows 追加 group/risk/state
- 影响：H3C 分支逻辑与输出不变"
```

---

### Task 6: 写入链路（If-Match / 类型转换 / 账号门控 / 管理口）

**Files:**
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Invoke-Rf`、`Patch-Rf`、新增 `Get-RfEtag`）
- Modify: `scripts/H3C-Config.ps1`（`Invoke-BiosWrites`、`Invoke-AccountWrites`、网络行）
- Test: `tests/test-xorcore-config.ps1`（新增 Apply 用例）、`tests/test-http-layer.ps1`（Patch-Rf 透传）

**Interfaces:**
- Consumes: Task 2 `-RequireIfMatch` 的 Mock；Task 5 行 `type`
- Produces:
  - `Get-RfEtag -Path <string>` → `'W/"..."'` 或 `''`
  - `Patch-Rf -Path <string> -Json <string> [-Headers <string[]>]`
  - `Invoke-Rf -Method -Path [-Json] [-Headers]`

- [ ] **Step 1: 追加失败用例**

`tests/test-http-layer.ps1` 末尾：

```powershell
# Patch-Rf 透传 If-Match（Mock 强校验）
Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch
try {
    Connect-HDM -Base $MockBase -User 'admin' -Pass 'admin'
    $etag = Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ($etag -like 'W/*') $true '应取到弱 ETag'
    Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Disabled"}}' -Headers @("If-Match: $etag")
    $threw = $false
    try { Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}' } catch { $threw = $true }
    Assert-Equal $threw $true '缺 If-Match 应 412'
} finally { Stop-Mock }
```

`tests/test-xorcore-config.ps1` 追加 Apply 用例（先做快照，Apply 强制要求 `-BackupPath`）：

```powershell
$script:snapshotPath = Join-Path $env:TEMP ('xorcore-snap-' + [guid]::NewGuid().ToString('N') + '.json')
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $productRoot 'scripts\H3C-Bios-Snapshot.ps1') `
    -Action Snapshot -Base $script:MockBase -User admin -Pass admin -SnapshotPath $script:snapshotPath | Out-Null
Assert-Equal $LASTEXITCODE 0 '快照应成功'

# Apply：不出现 412；账号被门控；只写目标表命中项
$r2 = Invoke-ConfigScript @('-Base',$script:MockBase,'-User','admin','-Pass','admin',
        '-Action','Apply','-TargetPath',$targetPath,'-BackupPath',$script:snapshotPath,'-Yes','-Json')
$doc2 = ConvertFrom-JsonOutput $r2.Output
Assert-True ($r2.Output -notmatch 'HTTP 412') '不应出现 412'
Assert-True ($r2.Output -notmatch 'AccountService') 'Xorcore 不应发账号请求'
$log = Get-Content -Raw $script:mockLogFile
Assert-True ($log -notmatch 'PATCH /redfish/v1/AccountService') '不应 PATCH 账号'
Assert-True ($log -match 'PATCH /redfish/v1/Systems/1/Bios/Settings') '应写 BIOS Settings'
```

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1`
Expected: FAIL（`Get-RfEtag` 不存在）。

- [ ] **Step 3: 实现**

1. `Invoke-Rf` 增加 `[string[]]$Headers=@()` 并传给 `Invoke-CurlRaw`；`Patch-Rf` 增加同名参数。
2. 新增 `Get-RfEtag`：`Invoke-CurlRaw -Method GET -Path $Path` → 从 `$resp.Headers` 正则 `(?im)^ETag:\s*(.+)$` 取第一组，`Trim()` 返回。
3. `Invoke-BiosWrites` 每次写前：`$etag = Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings'`；body 值按行 `type` 转换（`Integer` → `[long]`，其余字符串）；`Patch-Rf -Headers @("If-Match: $etag")`；捕获 412 → 重新取 ETag 重试一次，仍失败则记录该行失败继续。
4. Apply 的清单来源：`-ConfigPath` 存在时沿用现有逻辑；未传 `-ConfigPath` 且传了 `-TargetPath` 时，按目标表中 `apply=true` 的行构建写入清单（字段/目标/类型取自 manifest）。`-BackupPath` 仍为强制项。
5. 写前门控：`readonly=true` 且未被目标表显式点名 → 跳过；`status=needs-confirm` 且未传 `-AllowNeedsConfirm` → 跳过。
6. `Invoke-AccountWrites` 开头：`if ($null -ne $script:RfRes -and $script:RfRes.Capabilities -and -not $script:RfRes.Capabilities.accountsWrite) { warn; return }`。
7. 网络行：接口名优先 `$script:RfRes.Resources.managementInterface`；为空再回退品牌 profile 的 `fallbackId`/字面量 `idPattern`；最后 `eth1`。
8. 缺项：写前若 `field` 不在 `Bios.Attributes` → 标 `unavailable` 跳过，不报错。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1`；`tests/test-xorcore-config.ps1`。
Expected: 两个均 PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-Redfish-Lib.ps1 scripts/H3C-Config.ps1 tests/test-http-layer.ps1 tests/test-xorcore-config.ps1
git commit -m "fix(config): BIOS 写入补齐 If-Match、类型转换与账号门控

- 原因：实测缺 If-Match 会 412；Integer 按字符串下发会被拒；Xorcore 不支持 API 建号
- 改动：Patch-Rf/Invoke-Rf 支持 Headers，新增 Get-RfEtag，写入前取 ETag 并按类型转换
- 影响：H3C 写入请求新增 If-Match（同源 ETag），账号请求按能力门控"
```

---

### Task 7: `CheckAll` / `Apply-All` 透传目标表

**Files:**
- Modify: `scripts/H3C-CheckAll.ps1`、`scripts/H3C-Apply-All.ps1`
- Test: `tests/test-check.ps1`、`tests/test-apply.ps1`

**Interfaces:**
- Consumes: Task 4 `Get-ActiveManifest -TargetPath`
- Produces: 两脚本新增可选 `-TargetPath`、`-AllowNeedsConfirm`；不传时行为与输出不变。

- [ ] **Step 1: 追加失败用例**

```powershell
# 不传 TargetPath：H3C 输出与基线一致（沿用文件内既有整段比对断言）
# 传 TargetPath：Xorcore 行数 143，将修改行数 > 0
Start-Mock -AuthMode Basic -Brand Xorcore
try {
    $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
            '-Brand', 'XorcoreBMC', '-TargetPath', $targetPath)
    Assert-Equal ($r.ExitCode) 0 'CheckAll 应 exit 0'
    Assert-True ($r.Output -match '将修改') '应出现“将修改”分组'
} finally { Stop-Mock }
```

> `test-check.ps1` 顶部已有 `$MockBase` 与 `Invoke-CheckAll`；`$targetPath` 需在文件顶部按 Task 5 方式定义。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-check.ps1`
Expected: FAIL（参数未识别）。

- [ ] **Step 3: 实现**

在两脚本参数块各追加 `[string]$TargetPath=''`、`[switch]$AllowNeedsConfirm`；调用 `Get-ActiveManifest` 时透传 `-TargetPath`；应用层过滤 `status=needs-confirm` 时同时看 `$AllowNeedsConfirm`（未传则维持原"永不写"）。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-check.ps1`；`tests/test-apply.ps1`。
Expected: 均 PASS。

- [ ] **Step 5: 提交**

```bash
git add scripts/H3C-CheckAll.ps1 scripts/H3C-Apply-All.ps1 tests/test-check.ps1 tests/test-apply.ps1
git commit -m "feat(check): CheckAll/Apply-All 支持用户目标表

- 原因：核对项由目标表决定，不能固定 26 项
- 改动：新增可选 -TargetPath/-AllowNeedsConfirm 并透传
- 影响：不传时行为与输出完全不变"
```

---

### Task 8: 文档、版本与打包

**Files:**
- Modify: `README.md`、`docs/使用手册-命令版.md`、`docs/BIOS-BMC-参数说明.md`、`docs/redfish-manual/vendors/多品牌能力矩阵.md`、`VERSION`
- Test: `tests/test-doc-coverage.ps1`
- Package: `pack.ps1`

- [ ] **Step 1: 更新文档**

补充：`-TargetPath` 用法（CSV/JSON 两种）、`-ListCatalog`、`-AllowNeedsConfirm`、状态含义（未配置/已满足/将修改/待生效/只读/不支持/不允许值）、`If-Match` 规则、Xorcore 能力矩阵（`accountsWrite=false`、BIOS 可写）。

- [ ] **Step 2: 递增版本并打包**

`VERSION` 由 `1.13.0` 改为 `1.14.0`；执行 `powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1`，确认同时产出 `h3c-bios-config.zip` 与 `h3c-bios-config-v1.14.0.zip`。

- [ ] **Step 3: 运行文档测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-doc-coverage.ps1`
Expected: PASS。

- [ ] **Step 4: 全量回归**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1`
Expected: 全部 PASS（打包后执行，符合项目约定）。

- [ ] **Step 5: 提交**

```bash
git add README.md docs VERSION
git commit -m "docs: 补充中科可控目标表与全量属性说明

- 原因：新增目标表机制与只读/状态语义需要对外文档
- 改动：README/命令手册/参数说明/能力矩阵；版本 1.14.0
- 影响：文档与发布包"
```

---

### Task 9: 真机联调（V3/V4/V7，人工窗口）

**Files:**
- Create: `docs/redfish-manual/vendors/xorcore/中科可控-BIOS实测记录.md`
- Evidence: `outputs/xorcore-bios-verify-20261212/`

**Interfaces:**
- Consumes: Task 6 写入链路
- Produces: 实测结论（Hidden 可写性 / 重名属性作用范围 / 启动顺序双向同步）

- [ ] **Step 1: 备份**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 -Action Snapshot -Base https://10.0.0.10 -User root -Pass 0penBmc -SnapshotPath outputs/xorcore-bios-verify-20261212/snapshot.json
```

- [ ] **Step 2: V3 隐藏项可写性**

用 Task 6 的 Preview/Apply 分别改 `BootTypeOrder1=USBDrive→PXE→USBDrive`、`PCIeMaxPayloadSize=Auto→256→Auto`、`AddressHashBank=Auto→Enabled→Auto`，每次记录 PATCH 状态与 Pending；只保留实测通过的项为可写。

- [ ] **Step 3: V4 重名属性**

`Bitspersecond` `115200→9600` → 回读 Settings/Bios → 再改回；记录是否一次作用于全部 COM。

- [ ] **Step 4: V7 启动顺序**

写 `BootTypeOrder0~4` 后重启，进 BIOS 界面核对顺序；确认是否被界面覆盖。结束后恢复原顺序并复核。

- [ ] **Step 5: 记录并提交**

把每项结论写入 `中科可控-BIOS实测记录.md`（接受/拒绝/接受但不生效），并更新设计文档 §12 状态。

```bash
git add docs/redfish-manual/vendors/xorcore/中科可控-BIOS实测记录.md docs/superpowers/specs/2026-12-12-xorcore-bios-config-catalog-design.md
git commit -m "docs(xorcore): 补充 BIOS 实测记录（Hidden/重名/启动顺序）"
```

---

## 执行说明

- **依赖顺序**：Task 1 → 2 → 3 → 4 → 5 → 6 → 7 → 8 → 9；Task 3 与 Task 2 可并行（互不依赖）。
- **Task 9 需人工窗口**：涉及重启与 BIOS 界面核对，执行前确认机器可重启。
- **GUI 不在本计划内**：按设计稿 §11 另起一份计划（阶段 D）。
- **`-EmitTarget P1~P6` 不在本计划内**：默认目标表（21 行）已提供，档位模板生成留待 GUI 阶段一并做。
# 多品牌 Redfish 适配 交付记录

- 日期：2026-12-08
- 版本：1.7.0
- 分支：`feat/multi-brand-redfish`
- 设计：`docs/superpowers/specs/2026-12-08-multi-brand-redfish-adaptation-design.md`
- 计划：`docs/superpowers/plans/2026-12-08-multi-brand-redfish-adaptation-plan.md`

## 1. 交付内容

| 能力 | 结果 |
|---|---|
| 品牌文档文字版 | 华为/联想 7 版/联想 5 版/浪潮规格书/浪潮 Redfish 补充/戴尔白皮书/戴尔 iDRAC9/HPE iLO5 共 11 份可搜索 Markdown；H3C 复用现有 V3.53 文字版 |
| 文档索引与能力矩阵 | `docs/redfish-manual/vendors/README.md`、`多品牌能力矩阵.md`（8 品牌 × 16 能力列，带出处） |
| 品牌适配层 | `scripts/H3C-Brand-Lib.ps1` + `scripts/brands/*.brand.json`（9 个 profile）+ 钩子；品牌识别完全由 profile 驱动，新增品牌只需加 profile/映射/Mock/文档 |
| 资源解析 | `Resolve-RfResources` 统一解析 System/Manager/Chassis/Bios/Settings/AccountService/网卡/Reset；Basic/缓存/identity 改为品牌无关集合探测 |
| BIOS | H3C 继续用 `bios-targets.json`；非 H3C 由 `requirements.json + <brand>.map.json` 编译为同形 manifest，复用现有 plan/verdict；Dell 202+Job、联想 `Bios/Pending` |
| 账号 | `accountsWrite` / `accountsCreate`（post / patch-empty-slot / manual / unsupported）；Dell 空槽 PATCH、联想 manual、HPE Gen9 OEM 重试、Inspur POST |
| 网络/DHCP | 管理口枚举与选择、`-InterfaceId`、HPE iLO reset 提示；H3C 提示与 body 不变 |
| FRU | 13 友好键不变；标准/OEM 只读映射 + `asset_tag` 写 + IPMI 12 字段兜底；H3C Web `/api/fru`、Xorcore FruInfo 行为不变 |
| 快照 | v2（brand + resources），v1 兼容；跨品牌 Restore exit 3，`-Force` 跳过；Reset 用 RfRes |
| 发现 | 8 品牌 vendor 值；输出字段不变 |
| 打包 | `VERSION=1.7.0`；主包 89 项、GUI 包 39 项；两个 zip 内容一致；主包排除 `tools/vendor-docs`；GUI 包含 `H3C-Brand-Lib.ps1`、`brands/`、`bios-profiles/` |

## 2. 各品牌能力现状

| 品牌 | BIOS 映射 | 账号 | 网络/DHCP | FRU 读 | AssetTag 写 | IPMI 全字段 |
|---|---|---|---|---|---|---|
| H3C | 完整（legacy 清单） | 完整 | 完整 | 标准字段 + Web /api/fru | Web 13 字段 | 支持 |
| XorcoreBMC | 0 mapped（needs-confirm） | 门控关闭 | 通用 | FruInfo | 支持（现有） | 支持 |
| Dell | 0 mapped（needs-confirm） | patch-empty-slot | 支持 | 标准字段 | 尝试写入，待真机 | 支持 |
| HPE | 10 mapped / 7 needs-confirm / 3 unsupported | post（Gen9 OEM 重试） | 支持 + iLO reset 提示 | 标准字段 | 支持（文档部分） | 支持 |
| Huawei | 0 mapped（needs-confirm） | post | 支持 | 标准字段 | 尝试写入，待真机 | 支持 |
| Lenovo | 1 mapped / 17 needs-confirm / 2 unsupported | manual（仅重置已有账号） | 支持（NIC/ToHost） | 标准字段 | 支持（文档部分） | 支持 |
| Inspur | 0 mapped（needs-confirm） | post | 支持 | 标准字段（文档不足） | 尝试写入，待真机 | 支持 |
| Unknown | 需 `-MapPath` | 门控关闭 | 通用 | 通用 | 不支持 | 支持 |

> BIOS 映射为 0 的品牌是因为本地手册未列出 BIOS 属性名；按设计一律 `needs-confirm`，核对时显示“待确认”，Apply 不写。补齐方式：在对应 `<brand>.map.json` 增加 `mapped` 属性，或真机导出 AttributeRegistry 后生成。

## 3. 测试与验证

- 全量回归：`tests/run-all.ps1` → **31/31 通过**（最终修复后独立复跑）。
- 最终整支复查：6 个跨模块 Important 已修复并复查通过——`-Brand` 强制重解析资源与能力、`needs-confirm` 即便 `-IncludeConfirm` 也不写、核心库去除硬编码品牌清单、识别补读 Root/Manager 并接受发现提示、标准密码策略仅用复杂度语义字段且写后回读、非 H3C 账号核对按 `accountsWrite` 执行。
- 语义修正：`make-sure` 编译为 `mode=change`（确保写入，已满足则跳过）；`needs-confirm` 编译为 `confirm` + `Status` 标记，永不写。
- 新增测试：`test-brand-detect`、`test-brand-resolver`、`test-bios-profiles`、`test-multibrand-bios`、`test-multibrand-accounts`、`test-multibrand-network`、`test-multibrand-snapshot`、`test-multibrand-fru`、`test-discover-vendors`、`test-h3c-resolver-parity`、`test-doc-coverage`。
- H3C 既有 20 项测试保持通过；H3C 参数、CSV、菜单编号、提示文案不变。
- 真机联调清单：见 `docs/测试指南.md` “多品牌真机联调”一节（连接 → 解析 → CheckAll → Apply -NoReboot → 真改 → 重启 → CheckAll）。
- 最终代码已重新打包：主包 89 项、GUI 包 39 项，均含 `H3C-Brand-Lib.ps1`、`brands/`、`bios-profiles/`；主包不含 `tools/vendor-docs`；两个 zip 文件列表一致。

## 4. 已知限制

1. Dell/Huawei/Inspur/Xorcore 的 BIOS 映射首版为 0 mapped（needs-confirm），CheckAll 显示“待确认”，Apply 不写（即使 `-IncludeConfirm`）；需真机 AttributeRegistry 或后续补映射。HPE mapped 的 `make-sure` 项默认会写入，首次上机建议先用 `-Confirm -NoReboot` 演练。
2. Dell/Huawei/Inspur 的 `asset_tag` Redfish 写未获文档确认，脚本会尝试写入并以回读为准；失败时用 IPMI 兜底。
3. HPE Gen9 的 `Oem.Hp.LoginName` 建号体仅 Mock 验证；Dell 空槽数量/Id 规则、HPE iLO DHCP 生效方式需真机确认。
4. 非 H3C 快照的网络段仍按 eth0/eth1 回退，可能产生 warning；不影响 BIOS 快照主体。
5. v1 快照在 XorcoreBMC 上会按 H3C 处理并被品牌护栏拦截，需 `-Force`。
6. 没有真机；所有新品牌结论基于文档 + Mock。首次上线前必须按真机清单逐台验证。
7. `-SystemId/-ManagerId/-ChassisId` 在解析器内部支持，但未暴露为入口参数（首版按自动解析；多成员设备需后续补 CLI）。

## 5. 决策记录（Rulings）

| # | 决策 | 代价（若错） |
|---|---|---|
| 1 | Task 4 一次性实现 8 品牌 `ConvertTo-HdmVendorName`，Task 12 只验证 | Task 12 需小改 |
| 2 | 非 H3C BIOS 语义映射编译为现有 manifest 行，复用现有 plan/verdict | 个别语义项需在编译层特殊处理 |
| 3 | 在 `feat/multi-brand-redfish` 分支执行，不直接改 main | 最终合并多一步 |
| 4 | 用户既有 `test-auto-discover-e2e.ps1` 改动作为基线，不混入任务提交 | 该测试本地改动需单独处理 |
| 5 | Task 5 同时实现 `Resolve-BiosRegistry` 并消费 `managerIdPatterns` 与 `{registryStore}/{schemas}` | Task 8/9 需回头补解析 |
| 6 | `Resolve-RfResources` 容错不抛，字段置 `$null` 并记 `Errors`，由入口自行报错 | 个别入口需显式检查字段 |
| 7 | Task 5 允许把旧探测路径测试从 `/Systems/1` 更新为 `/Systems`，但不弱化断言 | 若误判为弱化，需回滚测试改动 |
| 8 | 最终复查的 6 个 Important 采用“单一批次修复 + 一次范围复查” | 若有遗漏，需再开一轮修复 |
| 9 | `make-sure` 编译为 `change`（确保写入，已满足跳过）；`needs-confirm` 编译为 `confirm` + `Status` 标记且永不写 | 若不希望 mapped 确保项默认写入，需改回并重测 |

## 6. 遗留 Minor（最终评审可择机处理）

- Task 1/2：页标记只校验总数；`extract_md` 无内容校验；HPE 源未固定 commit SHA；仓库体积/源产物重复。
- Task 4/5：profile 解析失败未真正回落 `_default`；Errors 覆盖不完整；空模板变量生成畸形路径；每次 Connect 多 7-9 次资源 GET。
- Task 6/7：`Get-RfManagerPath/Get-RfEthPath` 四份复制；标准 FRU 写入未读 `fru.json.write` 契约。
- Task 9：Dell Job Location 缺失回退 `JID_1`；默认 BIOS 写实现重复；非 H3C 文案仍含 H3C 脚本名/CSV 前缀；CSV 新增 `Verdict=未支持` 枚举。
- Task 10/11：钩子 `$Ctx` 未统一；管理口枚举重复 GET；非 H3C `-ManifestPath` 静默；DHCP 失败仍 exit 0；`H3C-Step.ps1` 交互式 DHCP 仍硬编码 eth1。
- Task 12/13：`-SystemId/-ManagerId/-ChassisId` 未暴露 CLI；pack-gui 断言失败时 staging 未清理；`@Redfish.Settings` 仅 HPE 行标注；测试指南耗时口径未校准。

## 7. 产物位置

- 主包：`dist/h3c-bios-config.zip`、`dist/h3c-bios-config-v1.7.0.zip`
- GUI 包：`dist/h3c-fru-gui.zip`、`dist/h3c-fru-gui-v1.7.0.zip`
- 文档：`docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`、`docs/BIOS-BMC-参数说明.md`、`docs/测试指南.md`
- 知识库：`docs/redfish-manual/vendors/`
- 适配层：`scripts/H3C-Brand-Lib.ps1`、`scripts/brands/`、`scripts/bios-profiles/`

# H3C UniServer R4930 G5 BIOS/BMC 配置工具

以 Redfish 为核心的服务器 BIOS/BMC 配置工具：既覆盖 H3C R4930 G5 的一键核对/一键配置，也支持 Dell、Huawei、Inspur、Lenovo、Sugon、xFusion、H3C、中科可控（XorcoreBMC）等多品牌 BIOS 属性预览与写入。

当前版本：**1.15.0**（见 `VERSION`）。

## 目录结构

```text
h3c-bios-config/
├── scripts/        PowerShell 脚本；清单、品牌目录与默认目标表（bios-profiles/、brands/）
├── docs/           使用手册、参数说明、Redfish 知识库、测试指南
├── tools/          Mock Redfish 平台、PDF 提取等辅助脚本
├── tests/          脚本式测试；run-all.ps1 为全量门禁
├── input/          现场快照与厂商资料（只读）
├── outputs/        运行结果 CSV（gitignore）
└── dist/           打包产物 zip（gitignore）
```

## 快速开始

```powershell
cd h3c-bios-config

# 一键核对（只读，默认输出 outputs/H3C-check-日期-时间.csv）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-CheckAll.ps1 -Base https://10.0.0.10 -User admin

# 一键配置（演练 + 确认）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-Apply-All.ps1 -Base https://10.0.0.10 -User admin -Confirm -NoReboot

# 离线查看中科可控 BIOS 属性目录（不连设备，也不需要 -User）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\H3C-Config.ps1 -ListCatalog -Brand XorcoreBMC -Groups sec
```

## 文档索引

| 文档 | 内容 |
|---|---|
| `docs/使用手册-命令版.md` | 按命令逐条说明参数与输出，含第十二节「中科可控 BIOS 属性目录与目标表」 |
| `docs/使用手册-详细讲解版.md` | 从原理到流程的完整讲解 |
| `docs/BIOS-BMC-参数说明.md` | BIOS/BMC 参数清单、字段与写入规则（含 2.5 节目录与目标表） |
| `docs/测试指南.md` | 测试组织、Mock 平台与全量门禁 |
| `docs/redfish-manual/vendors/README.md` | 分品牌 Redfish 文字版入口与能力矩阵索引 |

## v1.15.0 主要变化

- FRU 新增 `-Action List` 多设备枚举：`devices[]` 固定 8 键，`-OutDir` 另落 `fru-devices-<ts>.json`；`-DeviceId` 贯通 Show/Set/Interactive 与 IPMI 库层 `-FruId`，List 不选中设备。
- IPMI 写入停用 `ipmitool fru edit`（本机版本会崩溃），改为「`fru read` 镜像 → 本地备份 → 改写 board/product 区 → 自检 → `fru write` → 回读比对，失败自动回滚」；可写字段收窄为 board 4 + product 6（chassis 区只读）。
- 新增 SN 身份链 `scripts/H3C-Fru-Identity.ps1`：`<备份目录>\fru-identity.json`、`-Action Link` 关联旧 SN、`-Action Migrate` 存量迁移（默认 dry-run，`-Apply` 才写盘，不改名不删除备份）。
- GUI：主窗口顶部 FRU 设备下拉（`名称（ID n）` + 制造商/序列号 + 「刷新设备」）、切换设备自动只读 Show；备份列表新增「设备」列与「关联旧备份」「迁移旧备份」；改 SN 提交成功后默认提示关联旧备份。
- `gui/pack-gui.ps1` 打包清单加入 `H3C-Fru-Identity.ps1`（缺它 GUI 的关联/迁移会报找不到脚本）。

详细用法见 `docs/使用手册-命令版.md` 第三节 ⑨ 与第八节 ⑧、`docs/使用手册-详细讲解版.md` 4.9 / 4.10。

## v1.14.0 主要变化

- 新增中科可控（XorcoreBMC）BIOS 属性目录 `scripts/bios-profiles/xorcore.catalog.json`：143 项、8 组（perf/mem/ras/pcie/boot/io/sec/dbg）。
- 新增默认目标表 `scripts/bios-profiles/xorcore.targets.default.json` / `.csv`：21 行，按 `field` 大小写不敏感匹配。
- 新增参数：`-TargetPath`、`-CatalogPath`、`-Items`、`-Groups`、`-RiskMax`、`-AllowNeedsConfirm`、`-ListCatalog`（离线列目录）。
- BIOS 写入链路补齐 `If-Match` 弱 ETag（保留双引号）、412 重读重试一次、`dataType=Integer` 按 `[long]` 下发。
- 能力矩阵：XorcoreBMC `accountsWrite=true`（标准 Redfish POST 建号 / PATCH 改密；复杂度无法关闭时给 Web 手动步骤但不阻断），BIOS 可写；H3C 走 Legacy 清单，行为与输出零差异。

详细用法见 `docs/使用手册-命令版.md` 第十二节。

## 版本与打包

```powershell
cd h3c-bios-config
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1                  # 产出 dist/h3c-bios-config.zip 与 dist/h3c-bios-config-v1.15.0.zip
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1         # 全量回归
```

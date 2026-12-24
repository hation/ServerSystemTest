# 手机拍码批量汇总 v2 —— 实现计划

依据：`docs/superpowers/specs/2026-12-24-barcode-scan-v2-design.md`（绑定权威）
执行方式：Subagent-driven development（每任务独立 subagent 实现、独立 reviewer 复查；批次内并行；末尾整支复查）

已确认口径（2026-12-24）：默认画质=原图（桌面不缩放，手机 16MP 兜底）；清理=图片 30 天 / 整批 90 天 / 自动清理默认开，手动按 7/14/30/60/180 天选、预览记录数、可跳转核实、删除进回收站；并发=worker 上限 8 + 在途预算 64MP。

## 批次总览

| 批次 | 任务 | 并行 |
| --- | --- | --- |
| 1 | T1 错位定位与修复 | 单独（需要真实数据复核 + 构建） |
| 2 | T2 解码增强、T3 上传上限与流式落盘、T4 清理策略、T5 双 Tab 界面骨架 | 4 个并行（只写文件，不跑构建/git） |
| 3 | T6 设置与偏好、T7 清理界面接线、T8 手机页档位、T9 诊断日志与统计、T1b 聚合与导出保留每图序号 | 5 个并行 |
| 4 | T10 集成接线（ScanSession/MainWindow）、T11 文档与打包契约 | 2 个并行 |
| 5 | T12 整支复查 + 打包 + 部署 | 单独 |

并行约束（沿用 v1 经验）：批次内 implementer **只写文件，不运行 dotnet/git**；由 controller 统一构建、按任务分路径提交、生成审查包后再派 reviewer。

---

## Task 1：定位并修复「码 ↔ 来源图片」错位

**输入**：真实批次 `C:\barcode-scan-gui\output\20261224-102657\`（14 张图 + `扫码结果-20261224-102832.xlsx`），示例码 `WFKCXN72`。

**步骤**
1. 解开 xlsx（`Expand-Archive` → `xl\worksheets\sheet1.xml`），逐行取出「序号/码内容/码类型/来源图片/图内序号/状态」。
2. 在仓库外用临时工具（`%TEMP%\bsc-diagnose\`，`net8.0-windows`，引用仓库已编译的 `BarcodeScanGui.Core.dll`）对每张图跑 `BarcodeDecoder.Decode`，得到每张图真实码文本。
3. 逐图与 Excel 对照，列出「Excel 声称来自图 A 但图 A 不含该码」的行。
4. 判定根因，候选按可能性：手机 `seq` 与文件对应错 / `UploadOrder` 与 `ImageName` 跨请求错配 / 回调按文件名匹配错误 / 界面与导出的行插序造成误读。
5. 修复后补回归测试（至少覆盖"同名文件、并发上传、跨批次在途"三种组合）。

**验收**：真实批次复核清单 + 根因说明 + 修复提交 + 新测试全绿。

**诊断结论（2026-12-24，已用真实批次复核）**：不是真错位。14 张图独立重解共 78 命中，与 Excel 75 行完全闭合（3 处合并）；`WFKCXN72` 确在 `IMG_4602` 的第 2 个位置，「来源图片」没有错。真正的问题是**去重合并行只保留首个来源图的「图内序号」**（如 `WFKD37BE` 标 `IMG_4609；IMG_4602` 却只给序号 2，而它在 4602 里是第 4 个），叠加按 `UploadOrder` 排序，观感上就像码贴错了图。

---

## Task 1b：聚合与导出保留「每张图的图内序号」

**产出**
- `Core\Aggregation\ResultAggregator`：`DraftRow.Sources` 改为 `(string Image, int Index)` 列表；`AggregatedRow` 新增 `SourceIndexes`（与 `SourceImages` 一一对应）。
- `Core\Excel\ExcelExporter`：「来源图片」列输出成对信息，如 `IMG_4609.jpg#2；IMG_4602.jpg#4`；保留「图内序号」列（多来源时显示对首图的序号，并在状态列不新增歧义）。
- 界面：Tab2「按图片分组」视图用同一对信息展示；「按码排序」保持现状。
- 测试：同一码在两图不同位置（2 / 4）合并后两个序号都保留；合并行不得出现"同一来源图两个不同图内序号"。

**验收**：真实批次重新导出后，任一行都能自证"哪个码在哪张图的第几个位置"。

---

## Task 2：解码增强（灰度 + 多尺度 + 内存预算）

**产出**
- `Core\Scanning\GrayLuminanceSource.cs`：由 8bit 灰度数组构造的 `LuminanceSource`。
- `Core\Scanning\DecodeOptions.cs`：`MaxDecodeEdge=12000`、`ScaleLadder`（1/2 → 全图 → 2×2 → 3×3，15% 重叠）、`GridTileMinPixels=24`。
- `Core\Scanning\BarcodeDecoder`：新增 `Decode(ReadOnlySpan<byte> gray, int w, int h, DecodeOptions)` 入口；保留 v1 的 BGRA32 入口（测试与兼容用）并内部转灰度。
- `GUI\Imaging\ImagePixelLoader`：新增 `LoadForDecode(path, maxEdge)`，WIC 按需缩放（`TransformedBitmap`/`BitmapFrame` 目标尺寸），一次转灰度返回；BGRA 用完即弃。
- `Core\Pipeline\ScanPipeline`：`DefaultWorkerCount` → `Math.Clamp(processorCount, 2, 8)`；新增 `PixelBudget`（默认 64MP，`SemaphoreSlim` 加权：按 `w*h` 申请、释放）。
- 测试：灰度源等价性（同图 BGRA/灰度结果一致）、缩放阶梯命中顺序、预算串行化（大图不同时进入）、16MP 合成图耗时上限（宽松阈值只断言不超时）。

**验收**：同一批真实图，灰度路径与旧路径命中数一致；预算参数生效；Core 无 WPF 依赖。

---

## Task 3：上传上限与流式落盘

**产出**
- `ScanSession.MaxBodyBytes` 20MB → **80MB**（常量改为可配 `UploadLimits`）。
- `Core\Server\UploadServer`：body 改为**流式写盘**（`FileStream` + 边读边写 + 超限中止并删残留），不再整块 `new byte[contentLength]`；保留 `Content-Length` 校验与 413 语义。
- 手机页并发 3 → **4**（`upload.html` 的 `CONCURRENCY`），并在页面显示"同时上传 4 张"。
- 测试：80MB 边界（用 1MB 与超限各一次）、流式写盘失败清理、并发 4 上传不丢文件、超限后目录无残留。

**验收**：单张 40MB 可上传成功；超 80MB 返回 413 且无残留文件；内存不随并发线性增长（记录前/后 GC 内存作为说明，不作硬断言）。

---

## Task 4：清理策略与偏好存储

**产出**
- `Core\Storage\RetentionPolicy.cs`：纯逻辑，输入（批次目录列表含时间、`now`、`imageDays`、`batchDays`、`protectBatchId`）→ 输出 `RetentionPlan{ImagesToClear[], BatchesToDelete[], ProtectedCount}`；`0` 关闭；当天批次保护；**记录数口径 = 一个批次目录算一个记录**。
- `Core\Storage\RetentionCleaner.cs`：执行清理，逐条 try/catch 记录 `RetentionResult{DeletedImages, DeletedBatches, Failures[]}`；删除动作通过可注入的 `IDeleteStrategy` 完成，默认实现为**回收站删除**（`SHFileOperation` P/Invoke + `FOF_ALLOWUNDO`，零依赖，`[SupportedOSPlatform("windows")]`），测试只注入假实现。
- `Core\Storage\AppPreferences.cs` + `AppPreferencesStore.cs`：`preferences.json`（`imageRetentionDays`、`batchRetentionDays`、`autoCleanupEnabled`、`maxEdge`、保存原图/自动导出开关），损坏文件回退默认值，`0/负数` 归一处理。
- 测试：天数边界（29/30/31）、`0` 关闭、保护当天、保护当前批次、Execute 幂等、坏 JSON 回退、写盘原子；回收站策略以假实现验证调用次数与路径。

**验收**：纯逻辑测试覆盖上述边界；删除动作只在指定目录内，绝不永久删除，不触碰 `output` 之外的路径。

---

## Task 5：双 Tab 界面骨架

**产出**
- `MainWindow.xaml`：`TabControl` 两个页签——
  - `Tab1 概览`：二维码 240、链接 + 复制、网卡下拉 + 重新检测、状态灯、统计 5 项、导出与设置区（去重、画质、保存原图、自动导出、防火墙、清理设置、主题）。
  - `Tab2 识别情况`：精简汇总条 + 搜索框 + 视图切换（按图片分组/按码内容）+ 占满高度的 `DataGrid` + 右键菜单 + 导出按钮。
- `MainWindow.xaml.cs`：搜索过滤（`ICollectionView.Filter`）、视图切换、Tab 间状态同步（统计与状态栏共用一套数据）。
- 解耦：把可测的过滤/分组/汇总逻辑放 `Core\Presentation\ScanUiLogic`（新增 `FilterRows`、`GroupKey`、`Summarize`）。

**验收**：窗口最小 900×560 下两页均可完整操作，Tab2 表格高度 ≥ 窗口 60%；不过度重排（搜索时增量过滤）。

---

## Task 6：设置与偏好接线

**产出**：概览页设置区读写 `AppPreferencesStore`；启动加载、修改即保存（防抖 500ms）；画质档位改为 原图（默认）/6000/4000/3000（`ScanUiLogic.QualityProfiles`、`NormalizeMaxEdge` 同步）；worker/预算不下放 UI（固定按 T2 默认）。

**验收**：改设置后重启保持；非法值（负数/超大）被归一；`preferences.json` 不含凭据。

---

## Task 7：手动/自动清理界面

**产出**
- 「立即清理」弹窗：天数选择按钮组 **7 / 14 / 30 / 60 / 180 天** → 实时显示「将清理 N 份记录（整批目录）」，并提供「打开输出目录核实」按钮（资源管理器打开 `output` 根）→「确认清理」/「取消」。
- 执行后提示「清理成功，已移入回收站（可从回收站恢复）」，并在概览页「上次清理结果」显示时间与数量。
- 概览页「清理设置」区块：图片保留天数、整批保留天数、自动清理开关（默认开）；启动后静默自动清理一次并写 `%AppData%\BarcodeScanGui\cleanup.log`。
- 可测逻辑（天数→计划→文案）放 Core，WPF 只做弹窗与按钮。

**验收**：当前批次与当天批次永不进计划；确认框可取消；预览数字与实际删除一致；删除后文件可在回收站找到（手工验收项，代码层只验证调用策略）。

---

## Task 8：手机页档位与并发

**产出**
- `upload.html`：`MAX_CANVAS_PIXELS` 保持 16000000（iOS 硬限制）并在页面文案说明"上限约 4600px 长边"；`CONCURRENCY=4`；档位接受 `0/3000/4000/6000`（`maxEdge=0` 不缩放）；页面显示实际上传尺寸与缩放说明。
- `UploadPageTemplate`/测试同步（占位与契约断言）。

**验收**：手机页在 iPhone 与 Android 均能取到"最高可用分辨率"，且不产生空白图。

---

## Task 9：解码诊断日志与统计

**产出**：每张图一条 `decode.log`（时间、批次、文件名、原尺寸、解码尺寸、各阶段命中数、耗时、是否走网格）；Tab2 汇总条增加"平均单张耗时"「未识别图片数」。日志按天滚动（保留 7 天，超出删除）。

**验收**：日志可回答"这张图是否被缩小/裁剪、命中几个码"；日志不含 token。

---

## Task 10：集成接线与回归

**产出**：`ScanSession` 接线新解码入口、像素预算、80MB 上限、清理启动调用；`MainWindow` 接线双 Tab 与新设置；`ResultAggregator`/`ExcelExporter` 保持列不变（若 T1 修复涉及排序键，同步更新导出顺序）。

**验收**：`build.ps1 -Target barcode -Test` 全绿；两 Tab 手工可走完"手机上传 → 识别 → 导出 → 清理"。

---

## Task 11：文档与打包契约

**产出**：更新 `barcode-scan\docs\使用手册.md`（新档位、清理设置、双 Tab 操作路径、最大分辨率说明）、`barcode-scan\README.md`、`docs\superpowers\notes\2026-12-24-barcode-scan-v2.md`；`pack-gui.ps1`/`Test-PackContract.ps1` 无需改（如新增文件不在包内则确认禁项不变）。

**验收**：`pack-gui.ps1` 实跑 + 契约 PASSED。

---

## Task 12：整支复查、打包与部署

**产出**：两路独立 reviewer（Spec 覆盖 / 工程质量），findings 修完；`pack-gui.ps1` + `Test-PackContract.ps1`；`deploy.ps1 -Target barcode -Force` 部署到 `C:\barcode-scan-gui`。

**验收**：构建+测试全绿、契约 PASSED、部署目录 exe 时间更新、真实批次可用新功能（清理预览、双 Tab）。

---

## 风险与对策

| 风险 | 对策 |
| --- | --- |
| 高分辨率解码变慢 | 灰度 + 1/2 预扫 + 命中即止；诊断日志给出每阶段耗时 |
| 内存峰值 | 8bit 灰度 + 在途像素预算 64MP + 上传流式落盘 |
| 清理误删 | 纯逻辑计划先行、确认框、当天/当前批次保护、失败不中断 |
| iOS 画布上限 | 保持 16MP 兜底并在页面明示实际长边 |
| 错位误判 | 先独立重解真实批次再改代码，避免"改错方向" |

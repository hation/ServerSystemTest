# 2026-12-23 手机拍码批量汇总工具（barcode-scan）交付记录

## 1. 关联文档

- 设计：`docs\superpowers\specs\2026-12-23-mobile-barcode-scan-design.md`
- 计划：`docs\superpowers\plans\2026-12-23-mobile-barcode-scan.md`
- 交付文档：`barcode-scan\README.md`、`barcode-scan\docs\使用手册.md`

## 2. 交付物清单

| 类别 | 位置 | 说明 |
|---|---|---|
| 程序 | `barcode-scan\gui\src\BarcodeScanGui`（WPF 壳）、`barcode-scan\gui\src\BarcodeScanGui.Core`（Core，net8.0） | 单文件自包含 exe，解压即用，管理员权限（防火墙规则） |
| 单测 | `barcode-scan\gui\tests\BarcodeScanGui.Tests` | xUnit，覆盖 Core 协议/端口/解码/聚合/xlsx/服务/导出静默/防火墙解析 |
| 打包 | `barcode-scan\gui\pack-gui.ps1` → `barcode-scan\dist\barcode-scan-gui.zip` | 包根直接放 `Barcode-Scan-Gui.exe`、`VERSION`、`README.md`、`docs\使用手册.md` |
| 包契约 | `barcode-scan\gui\tests\Test-PackContract.ps1` | 校验包内必需项与禁项（不带照片/Excel/日志/开发脚本） |
| 冒烟 | `barcode-scan\gui\tests\e2e\upload-smoke.ps1` | 开发期端到端：合成多码 JPEG → 上传 → `/done` → 断言 `images\`、`扫码结果-*.xlsx` 与 Excel 内码文本；纯 ASCII、不打包 |
| 文档 | `barcode-scan\README.md`、`barcode-scan\docs\使用手册.md` | 面向现场同事；手册含手机连接、画质、去重、导出、故障排查 |

## 3. 批次划分（据计划中各任务的依赖/并行标注整理）

| 批次 | 任务 | 并行说明 |
|---|---|---|
| 1 | Task 1 工程骨架 + 增量构建入口 | 阻塞全部后续任务，必须单独先做 |
| 2 | Task 2 上传协议/token/文件名、Task 3 网络候选与端口、Task 4 xlsx、Task 5 解码器、Task 6 结果模型与聚合 | 同批并行；Task 6 依赖 Task 5 的 `ScanStatus`/`BarcodeHit`，只以 Task 5 先钉死的类型契约为界 |
| 3 | Task 7 并行扫描管线、Task 8 极简 HTTP 服务 | 两任务文件不重叠（Pipeline 与 Server），接口由 Task 2/5/6 的契约确定 |
| 4 | Task 9 GUI 图片解码 + 内嵌手机页、Task 12 打包/部署/工程登记 | 上传页与打包脚本互不依赖，可并行 |
| 5 | Task 10 界面 + 会话接线 | 依赖 Task 8、Task 9，必须串行 |
| 6 | Task 11 导出/自动导出/防火墙/批次运维 | 依赖 Task 10，必须串行 |
| 7 | Task 13 冒烟脚本 + 交付文档 | 最后做；完成后整支复查 |

## 4. 并行 ruling（执行约定）

- 执行方式按用户既定：**Subagent-driven development**——每个任务由独立 implementer 实现、由独立 reviewer 复查，通过后才进入下一任务；每任务最多 5 轮修复循环。
- 允许并行的判据：文件集合不重叠、跨任务接口已在计划「Interfaces」段钉死、不共用同一份共享状态；不满足其中任一条即串行。
- 必须串行的落点：跨层接口链（Task 5 → 6 → 7）、会话接线（Task 10）、导出规则（Task 11）——它们都会改同一批文件或依赖对方刚定下的行为。
- 单独复审（不并入末尾整支复查）：HTTP 上传服务（本工具无加密/持久化层）、xlsx 原子写入、打包/部署脚本底层改动。

## 5. 审查中落实的关键点（可在代码中逐条核对）

| 风险 | 落点 |
|---|---|
| 同名照片互相覆盖 | `FileNameNormalizer` 重名 `(2)` 递增；落盘由服务串行完成 |
| 网格回退重复计数 | 解码侧按「码文本 + 中心点容差」去重键合并同一码 |
| Excel 文本转义 | `XlsxWriter` 写 `inlineStr` 并对文本做 XML 转义，中文/`<`/`&`/`"` 均可正常打开 |
| 导出时仍有在途上传/识别 | 导出前 `WaitIdleAsync`，再 `ExportSettle` 前后双采样静默窗口，30 秒上限兜底；导出闸门保证同一时刻只导一次 |
| iPhone 大图转出空白 JPEG | 手机页画布面积硬性限制 16MP（即使选「原图」也降采样）；原图 >1MB 却转出 <20KB 判为异常并提示重试 |
| HEIC 无法在手机端转码 | 退化为原文件直传 + 页面提示「电脑端可能显示格式不支持」；电脑端标记「格式不支持」 |
| 端口被占用 | 8765~8775 依次尝试；全占用时状态灯「服务不可用，请点新批次重试」 |
| 防火墙规则 | 规则名 `BarcodeScan-<端口>`，幂等；失败只提示不阻塞使用，可手工放行 |
| 令牌泄漏/复用到旧链接 | 每次启动与新批次重新生成随机 token，链接与二维码同步刷新 |
| 换肤误清结果 | 换肤前弹确认；确认后把旧批次目录追加到 `%AppData%\BarcodeScanGui\batch.log` |

## 6. 验证记录

自动化（已具备入口）：

- `tools\dev\build.ps1 -Target barcode -Test`（构建 + 单测）
- `barcode-scan\gui\tests\Test-PackContract.ps1`（包内容契约）
- `barcode-scan\gui\tests\e2e\upload-smoke.ps1`（端到端冒烟）

本任务实际执行：只跑了冒烟脚本，针对本机临时 HttpListener 桩（模拟 `/ping`、`/upload`、`/done`，用 ZXing.Net net48 程序集做真实多码解码并写最小 xlsx）。两轮结果：

- 合成图路径：`Rows: 5 (>= 3)`、`All 4 expected barcode texts found`、`Archived images: 2`、`PASS in 2.7s`，退出码 0；
- 失败路径：批次目录不存在、服务未启动均以退出码 1 结束并给出原因。

需人工目视（真机验收，冒烟脚本不覆盖）：二维码扫码跳转、手机拍照/相册多选上传、iPhone HEIC 提示、Excel 用 Excel/WPS 实际打开、防火墙放行生效、深色主题显示。

## 7. 偏差清单

1. 冒烟脚本路径按计划为 `barcode-scan\gui\tests\e2e\upload-smoke.ps1`（与计划一致、不打包）；任务口述写作 `barcode-scan\tests\e2e\`，未采用。
2. 冒烟是「附着模式」：主程序不支持命令行参数，token 只出现在界面链接里，故需手工 `-BaseUrl`/`-Token`；未为此给 GUI 增加启动参数（超出本任务范围，列入后续可选项）。
3. 合成二维码使用 ZXing.Net 的 net48 程序集（取自本机 NuGet 缓存），仅开发期使用，不进入运行时与打包产物；缓存缺失时脚本会明确报错，可用 `-Images` 传真实样本。`barcode-scan\samples\` 被 `.gitignore` 忽略且仓库内为空，缺省走合成图。
4. 行数断言取 `rows >= count + 1`（表头 + 至少每图一行），而非精确相等：同一批次可能已有更早的上传/导出，精确断言会误报。
5. 本任务未执行 `dotnet build/test/publish`、未打 zip、未部署、未提交 git（受任务约束）；因此「真实 GUI 进程」下的端到端仍待真机验收。

## 8. 后续可选项

- GUI 增加启动参数（如 `--port`、把链接与 token 写入指定文件），冒烟即可全自动，不再人工读界面。
- 把冒烟接入 `tools\dev\build.ps1`（如 `-Target barcode -E2E`），作为验收前的固定一步。
- 在开发仓放一组脱敏样例图（`barcode-scan\samples\`，不进包），让冒烟默认走真实图片而非合成图。
- iPhone HEIC 原生解码：需引入新依赖，先评估体积、离线携带与许可，再决定是否做。
- 批次历史列表（跨批次切换查看）、上传断点续传、多人上传按手机分组。
- 结果表手工补录/编辑码内容（适合码面磨损、只剩人工可读的场景）。
- Excel 追加写同一文件（当前是每次导出生成带时间戳的新文件）。
- 局域网 HTTPS 与访问口令（当前仅靠随机 token + 同网段隔离）。

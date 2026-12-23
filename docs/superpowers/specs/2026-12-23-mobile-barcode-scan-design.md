# 手机拍码批量汇总工具 设计文档

日期：2026-12-23
状态：待用户评审

## 1. 背景与目标

同事需要逐个扫描条形码/二维码，一次只能扫一个，效率低。他要的做法是：用手机把待扫描的物体（每张照片 5~10 个码）拍下来，一次拍 20 张左右，然后把照片传到电脑，电脑自动识别图片里所有码，汇总成 Excel 并标注来源图片。

他不用 U 盘，也不该为这件事装 App、登录账号或配置共享目录。

目标（v1）：

1. 电脑端一个桌面工具，启动即成为"收图 + 识别"服务。
2. 手机不装任何东西：扫界面上的二维码打开网页，即可调相机现拍或从相册多选 20 张照片，一次全部上传。
3. 电脑收到一张就立刻开始识别，多张图片并行处理，界面实时出现结果。
4. 一键导出 Excel：每行 = 码内容 + 来源图片 + 图内序号（默认列），并标出未识别图片。
5. 全程离线可用，不依赖外网、不依赖云端 OCR/解码服务。

## 2. 真实操作流程

1. 电脑打开工具 → 顶部出现二维码和地址。
2. 手机扫码打开上传页（局域网内，无需 App）。
3. 点"拍照"或"从相册选择" → 多选约 20 张 → 页面显示每张上传进度。
4. 照片逐张到达电脑，立即进入识别队列；界面表格边识别边追加行。
5. 手机点"完成"（或 1 分钟无新上传）→ 电脑自动整理并生成 Excel，界面提示文件路径。
6. 用户点"打开输出目录"查看 Excel 与归档照片。

## 3. 非目标 / 反目标

非目标（v1 不做）：

- 不做手机 App、不做账号体系、不做云同步。
- 不做条码识别之外的内容识别（不 OCR 文字、不识别表格）。
- 不做跨公网访问（只服务同一局域网/热点）。
- 不做多电脑协同、不做历史批次管理界面（输出目录按批次分文件夹即可）。
- 不做人工手工补录码内容（只提供删除错误行与重新识别）。

反目标（技术上"能跑"但视为失败）：

- 需要用户改防火墙、改路由器、装驱动或手工输入一长串参数才能用。
- 识别结果需要人工再誊抄一遍才能进 Excel。
- 手机端因 HEIC/超大图上传失败，或上传后识别率明显下降。
- 20 张照片处理时界面卡死、进度不动、结果乱序。

## 4. 约束与已定选择

| 项 | 决定 | 来源 |
| --- | --- | --- |
| 运行环境 | Windows 10/11，离线，管理员运行（沿用本项目 GUI 约定） | 项目规则 |
| 技术栈 | .NET 8 WPF + HandyControl 3.5.1，三层工程（Gui / Core / Tests） | 项目规则 |
| 识图引擎 | ZXing.Net（用户已确认引入），支持 QR/DataMatrix/Code128/Code39/EAN 等混合 | 用户确认 |
| Excel 生成 | 自写最小 xlsx（System.IO.Compression + SpreadsheetML），不引入 Excel 库 | 我的决定（零依赖优先） |
| 手机传图 | 浏览器上传页，电脑自建局域网 HTTP 服务，无需 App/U 盘 | 用户需求 |
| 网络形态 | 同一 Wi‑Fi 或手机热点都支持；自动枚举候选 IPv4 供选择，可手动刷新 | 用户确认"现场常变" |
| Excel 列 | 默认 码内容 + 来源图片 + 图内序号（另含码类型、状态列以支撑去重与未识别标记） | 用户确认 |
| 重复码 | 两种模式可切换：去重合并（一码一行、来源合并）/ 逐条保留 | 用户确认 |
| 原图归档 | 默认保存到批次目录 images\，界面可关闭 | 用户确认 |
| 未识别图片 | 结果表与 Excel 中明确标出 | 用户确认 |
| 并发 | 手机端并发上传 3 张；电脑端并行识别（默认并发 4，可配） | 用户要求并行 |
| 防火墙 | 程序以管理员启动时静默为本工具当前端口添加入站规则（不弹提示、不询问）；界面保留"移除规则"入口 | 用户确认 |
| 真机样本 | 用户提供 1~3 张真实样本，放在 `barcode-scan\samples\`，仅用于开发期标定与回归，不进交付包 | 用户确认 |
| 手机兼容 | iPhone（HEIC）与 Android 都要覆盖 | 用户确认 |

## 5. 总体架构

```
手机浏览器（自包含上传页）
   │  ① GET /  (取页面，token 校验)
   │  ② POST /upload?t=<token>&name=<原文件名>.jpg  (二进制 JPEG)
   │  ③ POST /done?t=<token>  (批次完成)
   ▼
[GUI 层] UploadServer(TcpListener) ──► 批次目录 images\
   │  上传事件（路径 + 文件名 + 字节数）
   ▼
[Core 层] ScanPipeline（Channel 队列 + N 个并行 worker）
   │  每张：解码像素 → 多码扫描 → ScanResult
   ▼
[GUI 层] 结果表（Dispatcher 增量追加）+ 统计卡片
   │  完成/导出
   ▼
[Core 层] ResultAggregator（去重/合并/未识别行） → XlsxWriter → 批次目录\扫码结果-<时间戳>.xlsx
```

分层职责：

- `BarcodeScanGui`：WPF 界面、二维码渲染、HTTP 服务宿主、图片文件解码（WPF BitmapDecoder）、UI 线程调度。
- `BarcodeScanGui.Core`：纯逻辑、不引用 WPF —— 上传协议解析、token、IP 候选、HTTP 请求/响应模型、扫码管线、结果聚合、xlsx 写入、文件名规范化。引用 ZXing.Net。
- `BarcodeScanGui.Tests`：xUnit，覆盖 Core 全部分支。

Core 不接触 `System.Windows.*`：图片由 GUI 解码为 BGRA32 像素缓冲后传入 Core，Core 转 `RGBLuminanceSource` 交给 ZXing。这样 Core 可在无 WPF 的测试进程里跑。

## 6. 手机端上传页

内嵌在程序里的单个 HTML 字符串（无 CDN、无外部字体/脚本），响应式，适配手机竖屏。

页面元素：

- 标题 + 连接状态（`/ping` 轮询，显示"已连接电脑"）。
- 两个入口：
  - `拍照`：`<input type="file" accept="image/*" capture="environment">`
  - `从相册选择（可多选）`：`<input type="file" accept="image/*" multiple>`
- 已选列表：每张显示缩略图、原名、状态（等待/上传中/已上传/失败）、单张重试。
- 总进度条 + "已完成 N / M"。
- `完成` 按钮：POST `/done`，触发电脑端立即导出。

上传处理（关键，解决 iPhone HEIC 与大图）：

1. 对每个选中文件 `createImageBitmap`（iOS Safari 原生支持 HEIC 解码）。
2. 画到 canvas：默认保持原始分辨率（仅当最长边超过 4000px 时才等比缩小），界面可改 4000 / 3000。
3. `canvas.toBlob('image/jpeg', 0.95)` 得到 JPEG——宁可文件大一点，也不因压缩过狠丢码。
4. 以原始文件名改为 `.jpg` 作为 name 参数，POST `/upload`。
5. 并发 3；失败自动重试 1 次，仍失败则标红并允许手动重试。

若浏览器无法解码该文件（极少数机型），提示"请在相机设置里改用 JPEG 格式"，并允许原文件直传（电脑端解码失败时标记为"格式不支持"）。

## 7. 电脑端 HTTP 服务

- 传输：`TcpListener` 绑定 `0.0.0.0:<port>`，自实现极简 HTTP/1.1（仅 GET/POST，Connection: close，不引入 HttpListener 的 URL ACL 依赖）。
- 端口：默认 8765；被占用时依次尝试 8766~8775；界面显示实际端口。
- 路由：
  - `GET /?t=<token>` → 上传页 HTML（token 错 → 403 纯文本）
  - `GET /ping?t=<token>` → `{"ok":true}`（手机页面心跳）
  - `POST /upload?t=<token>&name=<urlencoded 文件名>` → 读 raw body（上限 20MB），落盘 `images\`，返回 `{"ok":true,"name":"..."}`
  - `POST /done?t=<token>` → 触发批次完成，返回 `{"ok":true}`
- token：每次启动随机 12 位（大小写字母+数字），只校验查询参数，不写日志明文以外的地方。
- 接收后：先落盘（默认开启归档），再投递到识别队列；归档关闭时用临时文件，识别完成后删除。
- 文件名规范化：去路径分隔符与控制字符、限制长度、重名加 `(2)`；保留原扩展名（统一 `.jpg`）。
- 并发：接受连接用独立 accept 循环，每个请求在线程池处理；写入队列线程安全。

## 8. 识别引擎（Core）

- 输入：`byte[] bgra32, int width, int height`。
- 单一入口 `BarcodeDecoder.DecodeImage(...)`，内部：
  1. `RGBLuminanceSource` → `BinaryBitmap(HybridBinarizer)`。
  2. `MultiFormatReader` 设 hints：`TryHarder=true`、`PossibleFormats` 全类型（QR/DataMatrix/Aztec/PDF417/Code128/Code39/Code93/ITF/EAN8/EAN13/UPC-A/Codabar）。
  3. 首选 `ZXing.Multi.GenericMultipleBarcodeReader` 一次找多码。
  4. 若找到数量为 0 或明显偏少（相对画面），回退：按 2×2、3×3 网格分块 + 15% 重叠再扫，合并结果。
  5. 结果去重键：`Text + 中心点(±容差)`，避免同一码被多块重复计入；保留位置信息用于图内序号排序（先上后下、先左后右）。
- 输出 `BarcodeHit { Text, Format, IndexInImage, X, Y, Width, Height }`。
- 单张耗时 > 15 秒时返回已得结果并标记 `Slow=true`（不阻塞批次）。
- 失败分类：`Ok` / `NoBarcode`（未识别）/ `UnsupportedFormat` / `DecodeError`。

## 9. 扫描管线（并行）

- `ScanPipeline`：`Channel<UploadJob>`（无界）+ `workerCount`（默认 `Math.Clamp(Environment.ProcessorCount / 2, 2, 6)`）。
- 每个 worker 在 `Task` 中循环取任务 → GUI 提供的解码委托（把文件解成 BGRA32）→ Core 解码 → 回调 `OnResult(ScanResult)`。
- 结果按"图片上传序号"排序显示，避免乱跳。上传序号由手机端在 `/upload` 时带 `seq` 参数（按用户选择照片的顺序，从 1 开始），服务端以此为准而非到达顺序；缺省时回退为服务端自增。
- 批次可"清空"：停止当前队列、取消在途任务、重置计数。
- 重新识别：对批次内已有图片重新入队。

## 10. 结果模型与去重

`ScanResult`：`ImageName`、`Hits`、`Status`、`ErrorMessage`、`ElapsedMs`、`UploadOrder`。

聚合两种模式（界面开关，默认"去重合并"）：

- 去重合并：同一 `Text` 只出一行；`来源图片` = `a.jpg；b.jpg`（按首次出现顺序）；`图内序号` 取首次出现的序号；`出现次数` 增加列。
- 逐条保留：每个码一行，重复文本各占一行。

未识别图片：

- 结果表追加行：`状态=未识别`，`码内容=—`，`来源图片=<图片名>`，`图内序号=0`。
- Excel 同样写入该行（用户选择"标出未识别"）。

## 11. Excel 导出（零依赖）

- `XlsxWriter` 直接构造最小 xlsx：
  `[Content_Types].xml`、`_rels/.rels`、`xl/workbook.xml`、`xl/_rels/workbook.xml.rels`、`xl/worksheets/sheet1.xml`、`xl/styles.xml`。
- 单元格用 `inlineStr`（避免 sharedStrings），XML 转义；首行表头加粗、冻结首行、列宽预设。
- 列（默认）：
  `序号 | 码内容 | 码类型 | 来源图片 | 图内序号 | 状态`（去重模式额外加 `出现次数`）。
- 文件名：`扫码结果-<yyyyMMdd-HHmmss>.xlsx`。
- 生成时机（任何触发都必须先等在途上传与识别全部结束，避免漏图漏码）：
  - 手机点"完成" → 等在途任务清零后生成；
  - 或手机超过 60 秒无新上传 → 自动生成（界面开关，默认开）；
  - 用户随时点"导出 Excel" → 立即生成（覆盖同名时间戳文件）。
- 生成在后台线程，完成后 UI 提示路径，不自动弹 Excel。

## 12. 界面（单窗口）

- 顶部卡片：
  - 左侧二维码（ZXing 生成 BitMatrix → WPF WriteableBitmap，240×240）。
  - 右侧：地址文本（可选中复制）、`复制链接`、`重新检测网络`、IP 下拉（枚举候选 IPv4，标注网卡名与类型）。
  - 状态灯：`等待手机连接` / `手机已打开页面` / `正在接收` / `识别中` / `已完成`。
- 统计条：`已收图片 N / 已识别 M / 未识别 U / 码数 K / 用时 S`。
- 结果 `DataGrid`：序号、码内容（可选中复制）、码类型、来源图片、图内序号、状态。
  - 右键：删除该行、重新识别该图片、复制码内容。
- 底部操作栏：去重开关、保存原图开关、自动导出开关、上传画质下拉（原图 / 4000 / 3000）、`新批次`、`重新识别`、`导出 Excel`、`打开输出目录`、主题切换。
- 空状态：无结果时表格区显示"用手机扫描上方二维码开始"。
- 所有颜色/字号/间距用 DesignSystem token，不硬编码。

## 13. 输出目录与归档

- 根目录：`<程序目录>\output`；不可写时回退 `%USERPROFILE%\Documents\BarcodeScan`（界面显示实际路径）。
- 每批次：`output\<yyyyMMdd-HHmmss>\`，内含 `images\`（归档原图）与 Excel 文件。
- 不自动清理历史批次；`打开输出目录` 直接打开当前批次目录。

## 14. 异常与边界

| 场景 | 处理 |
| --- | --- |
| 端口 8765~8775 全被占用 | 提示"端口被占用，请关闭占用程序或重启工具"，不静默失败 |
| 未检测到可用 IPv4 | 提示"未检测到局域网地址，请连接 Wi‑Fi/手机热点后点重新检测" |
| 手机打不开页面 | 程序已自动放行本端口；仍连不上时给出三条自查：同一网络、公司 Wi‑Fi 可能隔离（建议手机热点）、端口是否被占用 |
| 公司 Wi‑Fi 客户端隔离 | 页面无法访问时提示改用手机热点，工具自动识别热点网卡地址 |
| 上传文件 0 字节或超 20MB | 返回 413/400，页面标红并可重试 |
| 图片损坏/格式不支持 | 该行标记"格式不支持"，继续其他图片 |
| 同名文件 | 自动加 `(2)`，结果仍可区分 |
| 程序退出时仍有识别中任务 | 先停止监听，取消队列，最多等 3 秒，界面给出提示 |
| Excel 生成失败 | 保留结果表，提示错误原因，提供"重试导出" |

## 15. 工程结构与项目接入

```
barcode-scan\
  VERSION                        1.0.0
  gui\
    BarcodeScanGui.sln
    src\BarcodeScanGui\          WPF（App/Core 引用，Themes/DesignSystem.xaml，app.manifest）
    src\BarcodeScanGui.Core\     net8.0，引用 ZXing.Net
    tests\BarcodeScanGui.Tests\  xUnit
    pack-gui.ps1
  dist\barcode-scan-gui.zip
  README.md
  docs\使用手册.md
```

接入改动：

- `tools\dev\build.ps1`：新增 target `barcode`，并入 `all` 名单。
- `tools\dev\deploy.ps1`：新增 target `barcode`（运行目录 `C:\barcode-scan-gui`，进程 `Barcode-Scan-Gui`，zip 路径 `barcode-scan\dist\barcode-scan-gui.zip`）。
- `AGENTS.md`：工程表新增一行（模块 barcode-scan、路径、打包脚本、产物、运行目录、进程名）。
- 不修改 `shared\gui`，不触碰三个既有 GUI。

依赖（仅两个第三方包）：

- `HandyControl 3.5.1`（GUI，沿用模板）
- `ZXing.Net`（Core，用户已确认；构建期 NuGet 还原，运行期不需要联网）

## 16. 测试分层与验收

UT（Core，xUnit）：

- 上传请求解析：GET/POST 路径、token 缺失/错误、name 解码、超大 body、畸形请求。
- 文件名规范化：非法字符、超长、重名、扩展名统一。
- IP 候选枚举：虚拟/回环/APIPA 过滤，私有地址优先排序（注入网卡数据，纯函数）。
- 扫码结果排序与去重键：位置容差、同码不同位置、同码不同图片。
- 聚合：去重合并/逐条保留、未识别行、出现次数、来源合并顺序。
- XlsxWriter：最小文件结构齐全、XML 转义（`<&"` 与中文）、行数/列数、空结果不崩。
- 端口选择：占用后递增、全占用返回失败。
- 解码：用 ZXing 生成的 QR/Code128 位图作为像素输入，验证单码、多码（2 码拼图）、无码。

PS1：`pack-gui.ps1` 契约测试——VERSION 格式、exe 占用提示、zip 条目与包内 VERSION 一致。

UI（人工/静态核对，按项目规则不做 UIA 自动化）：

- 空状态、无网络提示、按钮禁用态、深/浅主题文字对比度。

E2E：

- 本机 `curl` 模拟手机上传 3 张样本图 → 自动识别 → Excel 校验（脚本化，可回归）。
- 真机手机扫码上传 20 张照片（用户目视验收），iPhone 与 Android 各验一次。
- 开发期样本：用户提供的真实样本放 `barcode-scan\samples\`（不打包），用于识别参数标定与回归；缺失时先用 ZXing 生成的多码拼图替代。

验收门槛：

- `dotnet build` 0 警告 0 错误；`dotnet test` 全绿。
- `pack-gui.ps1` 成功产出 zip 且条目校验通过。
- 自动导出 Excel 内容与界面一致。

## 17. 我的决定（请评审时一并核对）

1. Excel 自己写 xlsx，不引入第三方 Excel 库。
2. HTTP 服务用 TcpListener 自实现，不用 HttpListener，避免 URL ACL 依赖。
3. 手机端上传前只做格式转码（HEIC→JPEG）与轻度压缩：默认保持原分辨率、JPEG 质量 0.95，仅最长边超 4000px 才等比缩小；宁传大也不牺牲识别率。
4. 程序需管理员运行（沿用本项目 GUI 约定），首次监听时 Windows 防火墙弹窗需允许。
5. 工具命名 `barcode-scan`，进程 `Barcode-Scan-Gui`，运行目录 `C:\barcode-scan-gui`。
6. 批次以"一次会话"为单位，不设历史批次管理界面。
7. 不做手工补录，只支持删除行与重新识别。
8. 未识别行以"状态=未识别、码内容为空"的方式并入主表，不单开 sheet。
9. 结果表额外保留"码类型/状态"列，虽未在最初需求中列出，但去重与排查需要；如不需要可去掉。
10. 上传页不做 HTTPS：仅局域网一次性 token，风险与部署成本取舍。
11. 手机端同时兼容 iPhone 与 Android（上传页用标准浏览器 API）；无法解码的 HEIC 原文件标"格式不支持"并提示改相机格式，不为 HEIC 引入额外解码依赖。
12. 导出/自动导出一律先等在途上传与识别全部结束。
13. 上传顺序以手机端 `seq` 参数为准，保证 20 张并发上传后结果不乱序。
14. 防火墙在程序启动时静默添加本端口入站规则（管理员权限已具备），不弹提示；规则名固定为 `BarcodeScan-<端口>`，界面提供移除入口。
15. 真机样本只放开发期 `barcode-scan\samples\`，不进入交付包。
16. 自动导出静默期 60 秒（用户确认）。

## 18. 已确认结论

- 允许程序启动时静默添加本端口防火墙入站规则（不提示、不询问，界面可移除）。
- 用户提供 1~3 张真实样本照片，放 `barcode-scan\samples\`。
- 手机覆盖 iPhone 与 Android 两端。

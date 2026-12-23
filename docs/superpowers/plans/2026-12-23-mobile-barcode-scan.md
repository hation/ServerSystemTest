# 手机拍码批量汇总工具 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development。步骤用 `- [ ]` 复选框跟踪。

**Goal:** 电脑端一个 WPF 工具自建局域网上传服务，手机浏览器一次多选 20 张照片上传，电脑并行识别图中全部条码/二维码并汇总成 Excel（标注来源图片）。

**Architecture:** 三层：`BarcodeScanGui`（WPF 壳：HTTP 服务宿主、二维码、图片解码、UI 调度）/ `BarcodeScanGui.Core`（纯逻辑 net8.0：协议解析、IP 候选、端口、文件名规范化、解码封装、并行管线、聚合去重、xlsx 生成）/ `BarcodeScanGui.Tests`（xUnit）。手机端零安装：内嵌 HTML 上传页 + 标准浏览器 API（canvas 转 JPEG）。

**Tech Stack:** .NET 8（`net8.0-windows` WPF / `net8.0` Core）、HandyControl 3.5.1、ZXing.Net 0.16.9、xUnit 2.9.2、System.IO.Compression（自写 xlsx）。

**Spec:** `docs\superpowers\specs\2026-12-23-mobile-barcode-scan-design.md`（执行前必读，本计划只补充 spec 未锁定的名称/签名/测试）

## Global Constraints

- GUI 工程 `net8.0-windows` + `UseWPF`；Core/Tests 为 `net8.0`；Core 禁止引用 `System.Windows.*`。
- 第三方依赖只有两个：`HandyControl 3.5.1`（GUI）、`ZXing.Net 0.16.9`（Core）。不得引入其它包。
- 程序名 `Barcode-Scan-Gui`，运行目录 `C:\barcode-scan-gui`，产物 `barcode-scan\dist\barcode-scan-gui.zip`，`barcode-scan\VERSION` = `1.0.0`（开发期不递增）。
- `app.manifest` 仅 Release 生效（`requireAdministrator` + `PerMonitorV2`）；Debug 免提权。
- 端口默认 8765，占用时试 8766~8775；token 每次启动随机 12 位（大小写字母+数字）。
- 上传 body 上限 20MB；手机端并发 3；电脑端 worker 数 `Math.Clamp(cpu/2, 2, 6)`。
- 手机端只做 HEIC→JPEG 转码 + 轻度压缩：默认原分辨率，仅最长边 > 4000px 才等比缩小，JPEG 质量 0.95。
- 60 秒无新上传自动导出（界面可关）；任何导出必须先等上传与识别全部结束。
- 输出根 `<程序目录>\output`，不可写回退 `%USERPROFILE%\Documents\BarcodeScan`；批次目录 `output\<yyyyMMdd-HHmmss>\images\` + `扫码结果-<yyyyMMdd-HHmmss>.xlsx`。
- 不修改 `shared\gui`、不动三个既有 GUI、不碰 `.worktrees\`。
- 中文 `.ps1` 存 UTF-8 BOM；本工具新增 ps1（`pack-gui.ps1`、smoke 脚本）沿用 aoto 风格纯 ASCII。
- 开发期验证只用 `tools\dev\build.ps1 -Target barcode`；不打包、不部署、不递增 VERSION。
- 提交信息：`feat:` / `fix:` / `test:` / `refactor:` / `docs:` + 中文描述。

## Review Focus

（spec 未明写、但真人用起来最可能踩的 5 类，均已分配测试）

1. **HEIC / 超大图**：iPhone 原图上传后必须能识别，且压缩不能狠到丢码 → Task 9 上传页逻辑 + Task 2 文件名规范化，UI 侧人工核对，Core 侧用 4000px 边界用例。
2. **同名照片互相覆盖**：20 张并发上传中 `IMG_0001.jpg` 重复 → 落盘必须唯一（`(2)` 递增），且不能两个线程抢同一路径 → Task 2 `MakeUnique` + Task 8 串行落盘。
3. **网格回退重复计数**：同一码被 2×2 相邻块各扫到一次 → 去重键 `Text + 中心点容差` → Task 5。
4. **Excel 文本转义**：码内容/文件名含 `<`、`&`、`"`、中文 → xlsx 仍可被 Excel 正常打开 → Task 4。
5. **导出时仍有在途任务**：点"完成"瞬间还有上传或识别没结束 → 导出不得漏图漏码 → Task 7 `WaitIdleAsync` + Task 11 导出序列。

---

### Task 1: 工程骨架 + 增量构建入口（阻塞全部后续任务）

**Files:**
- Create: `barcode-scan\VERSION`（内容 `1.0.0`）
- Create: `barcode-scan\.gitignore`（`bin/`、`obj/`、`output/`、`samples/`、`dist/`）
- Create: `barcode-scan\gui\BarcodeScanGui.sln`（三工程：`src\BarcodeScanGui`、`src\BarcodeScanGui.Core`、`tests\BarcodeScanGui.Tests`）
- Create: `barcode-scan\gui\src\BarcodeScanGui\BarcodeScanGui.csproj`、`app.manifest`、`Program.cs`、`App.xaml`、`App.xaml.cs`、`Themes\DesignSystem.xaml`、`MainWindow.xaml`、`MainWindow.xaml.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\BarcodeScanGui.Core.csproj`
- Create: `barcode-scan\gui\tests\BarcodeScanGui.Tests\BarcodeScanGui.Tests.csproj`
- Create: `barcode-scan\gui\tests\BarcodeScanGui.Tests\SmokeTests.cs`（1 个占位用例，证明测试链路通）
- Modify: `tools\dev\build.ps1`（新增 target `barcode`，并入 `all`）
- Modify: `barcode-scan\gui\src\BarcodeScanGui\MainWindow.xaml.cs`（模板壳保留 `OnLoaded` 空实现即可）

**Interfaces:**
- Produces: 三个工程可 `dotnet build`；`tools\dev\build.ps1 -Target barcode -Test` 可跑；后续任务的命名空间根为 `BarcodeScanGui` / `BarcodeScanGui.Core`。

**做法:** 从 `gui-template\` 复制三层骨架并全局改名（`GuiTemplate`→`BarcodeScanGui`、`GuiTemplate.Core`→`BarcodeScanGui.Core`、`GuiTemplate.Tests`→`BarcodeScanGui.Tests`），保留模板的 `Program.cs`（DPI + 软件渲染）、`App.xaml`（皮肤容器→HC Theme→DesignSystem 三段合并）、`App.xaml.cs`（主题切换三步 + 全局异常日志，`LogDir` 改 `%AppData%\BarcodeScanGui`）、`DesignSystem.xaml` 原样。`MainWindow` 先给最小占位（标题 `手机拍码批量汇总`、空 `hc:Card` + 状态栏），Task 10 再重写。

Core csproj 追加：

```xml
<ItemGroup>
  <PackageReference Include="ZXing.Net" Version="0.16.9" />
</ItemGroup>
```

`build.ps1` 追加（`$buildMap`/`$testMap` 各一项，`Resolve-Targets` 的 `$valid` 加 `barcode`，`all` 展开数组加 `barcode`）：

```powershell
barcode = @('barcode-scan\gui\src\BarcodeScanGui\BarcodeScanGui.csproj')
# testMap:
barcode = @('barcode-scan\gui\tests\BarcodeScanGui.Tests\BarcodeScanGui.Tests.csproj')
```

- [ ] **Step 1: 建目录与三个 csproj + sln，复制模板骨架文件并改名**
- [ ] **Step 2: 加 ZXing.Net 包引用，跑一次还原（本机 NuGet 缓存无 ZXing.Net，需联网一次）**

Run: `dotnet restore barcode-scan\gui\BarcodeScanGui.sln`
Expected: 成功生成 `obj\project.assets.json`；若报 NU1301 网络问题，暂停并回报（不得改成本地 DLL 绕过）。

- [ ] **Step 3: 改 build.ps1，跑骨架构建**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test`
Expected: 3 个工程成功、`SmokeTests` 通过 1、0 警告 0 错误。

- [ ] **Step 4: 确认既有三工具未受影响（只读核对，不构建）**

Run: `git status --short`
Expected: 只有 `barcode-scan\**` 与 `tools\dev\build.ps1` 变更。

- [ ] **Step 5: Commit**

```powershell
git add barcode-scan tools\dev\build.ps1
git commit -m "feat: 新增手机拍码批量汇总工具的三层工程骨架"
```

---

### Task 2: Core 上传协议 + token + 文件名规范化（可与 Task 3/4/5/6 并行）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Http\HttpRequestLine.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Http\QueryString.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Http\UploadToken.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Http\FileNameNormalizer.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Http\HttpRequestLineTests.cs`、`QueryStringTests.cs`、`UploadTokenTests.cs`、`FileNameNormalizerTests.cs`

**Interfaces:**
- Produces:
  - `record HttpRequestLine(string Method, string Path, string RawQuery, bool IsMalformed)`
  - `static HttpRequestLine Parse(string line)`
  - `static IReadOnlyDictionary<string,string> QueryString.Parse(string rawQuery)`（URL 解码、`+`→空格、重复键取首个、无 `=` 视为空值）
  - `static string UploadToken.Create(int length = 12)`；`static bool UploadToken.FixedTimeEquals(string expected, string? actual)`
  - `static string FileNameNormalizer.Normalize(string rawName)` → 去路径段与控制字符、空白折叠为 `_`、去掉非法字符、主体限 60 字符、扩展名强制 `.jpg`、空名回退 `image.jpg`
  - `static string FileNameNormalizer.MakeUnique(string normalized, IEnumerable<string> existingNames)`
- Consumes: 无。

**测试要点:** 请求行畸形（无空格/未知方法）→ `IsMalformed=true`；`/upload?t=abc&name=IMG%200001.JPG&seq=3` 解析出 4 个已知值；`name` 含中文与 `%20`；token 长度/字符集/`FixedTimeEquals` 不等即 false；规范化 `..\..\etc\pa ss\a<b>c.jpg` → `etc_pa_ss_a_b_c.jpg`；重名 `a.jpg` + 已存在 → `a (2).jpg` → `a (3).jpg`；`MakeUnique` 大小写不敏感（Windows 文件名）。

- [ ] **Step 1: 写 4 个测试文件（先失败）**
- [ ] **Step 2: 跑失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Http"`
Expected: 编译失败或断言失败（类型不存在）。

- [ ] **Step 3: 实现 4 个 Core 文件（纯静态、无 IO、无锁）**
- [ ] **Step 4: 跑通过**

Run: 同 Step 2。Expected: 全绿。

- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Http barcode-scan\gui\tests\BarcodeScanGui.Tests\Http
git commit -m "feat: 实现上传协议解析、token 与文件名规范化"
```

---

### Task 3: Core 网络候选与端口选择（可与 Task 2/4/5/6 并行）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Network\NetworkSnapshot.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Network\NetworkAddresses.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Network\PortSelector.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Network\NetworkAddressesTests.cs`、`PortSelectorTests.cs`

**Interfaces:**
- Produces:
  - `record NetworkSnapshot(string Name, string Description, InterfaceKind Kind, IReadOnlyList<string> Addresses)`
  - `enum InterfaceKind { Wireless, Wired, Virtual, Loopback, Other }`
  - `record NetworkCandidate(string Address, string InterfaceName, string Description, InterfaceKind Kind)`
  - `static IReadOnlyList<NetworkCandidate> NetworkAddresses.Rank(IEnumerable<NetworkSnapshot> snapshots)`
  - `static int PortSelector.Pick(int start, int attempts, Func<int, bool> isFree)` → 返回首个可用端口；全占用返回 `0`
- Consumes: 无（WPF 侧在 Task 10 用 `NetworkInterface.GetAllNetworkInterfaces()` 组装快照，本任务不碰 `System.Net.NetworkInformation`，纯函数便于测试）。

**排序规则:** 私有地址优先（`10.x`、`172.16~31.x`、`192.168.x`），`Wireless` 优先于 `Wired`，`Virtual`/`Loopback`/APIPA（`169.254.x`）/IPv6 一律排除。

**测试要点:** 混入 APIPA、回环、虚拟网卡、IPv6 → 结果不含它们；无线 `192.168.43.1` 排有线 `10.0.0.5` 前；同网卡多地址都保留；空输入返回空列表；`Pick(8765, 11, p => p < 8767)` → 8767；`Pick(8765, 3, _ => false)` → 0。

- [ ] **Step 1: 写 2 个测试文件（先失败）**
- [ ] **Step 2: 跑到失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Network"`
Expected: 失败。

- [ ] **Step 3: 实现 3 个 Core 文件**
- [ ] **Step 4: 跑到通过**

Run: 同 Step 2。Expected: 全绿。

- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Network barcode-scan\gui\tests\BarcodeScanGui.Tests\Network
git commit -m "feat: 实现局域网地址候选排序与端口递增选择"
```

---

### Task 4: Core xlsx 写入 + 导出列（可与 Task 2/3/5/6 并行）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Excel\XlsxWriter.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Excel\SheetColumn.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Excel\XlsxWriterTests.cs`

**Interfaces:**
- Produces:
  - `record SheetColumn(string Header, double Width)`
  - `static void XlsxWriter.Write(string path, string sheetName, IReadOnlyList<SheetColumn> columns, IReadOnlyList<IReadOnlyList<string>> rows)`
  - `static string XlsxWriter.EscapeXml(string value)`（`&`→`&amp;`、`<`→`&lt;`、`>`→`&gt;`、`"`→`&quot;`；控制字符剔除）
- Consumes: 无（聚合结果→行的映射在 Task 6 完成后由 Task 11 组装，本任务只保证"任意列 + 任意行"写法正确）。

**实现要点:** 完全用 `System.IO.Compression`（`ZipArchive`）写 6 个部件；`inlineStr` 单元格；首行加粗+冻结首行（`<sheetView><pane ySplit="1" topLeftCell="A2" state="frozen"/>`）；`styles.xml` 只定义 2 个 cellXfs（0 普通、1 加粗）；列宽写进 `<cols>`；`sheetName` 非法字符（`[]:*?/\\`）替换为 `_`；空 `rows` 也要产出合法文件（仅表头）。

**测试要点:** 生成到临时文件后用 `ZipFile` 打开，断言 6 个条目齐全；`EscapeXml("<a&b\"c\">")` 输出 `&lt;a&amp;b&quot;c&quot;&gt;`；含中文与 `<&` 的行写完后重新读 `sheet1.xml` 字符串可匹配转义结果；0 行时 `sheet1.xml` 仍含表头；列数 3 行数 2 时 `A1..C1` 与 `A2..C2` 都存在。

- [ ] **Step 1: 写测试（先失败）**
- [ ] **Step 2: 跑到失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Excel"`
Expected: 失败。

- [ ] **Step 3: 实现 `XlsxWriter`（XML 用 `XmlWriter` 拼接，禁止字符串手拼属性值）**
- [ ] **Step 4: 跑到通过**（同 Step 2）
- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Excel barcode-scan\gui\tests\BarcodeScanGui.Tests\Excel
git commit -m "feat: 零依赖生成最小 xlsx 并做 XML 转义"
```

---

### Task 5: Core 解码器（ZXing 多码 + 网格回退）（可与 Task 2/3/4/6 并行）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Scanning\BarcodeHit.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Scanning\ScanStatus.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Scanning\DecodeOutcome.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Scanning\BarcodeDecoder.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Scanning\BarcodeDecoderTests.cs`

**Interfaces:**
- Produces:
  - `record BarcodeHit(string Text, string Format, int IndexInImage, int X, int Y, int Width, int Height)`
  - `enum ScanStatus { Ok, NoBarcode, UnsupportedFormat, DecodeError }`
  - `record DecodeOutcome(ScanStatus Status, IReadOnlyList<BarcodeHit> Hits, long ElapsedMs, bool Slow)`
  - `static DecodeOutcome BarcodeDecoder.Decode(byte[] bgra32, int width, int height, int stride)`
- Consumes: 无（调用方 Task 7 传入 GUI 解出的 BGRA32 缓冲）。

**实现要点:** `RGBLuminanceSource` 需要 `byte[]` + `width/height`；`BinaryBitmap(new HybridBinarizer(...))`；`MultiFormatReader` hints：`TryHarder=true`、`PossibleFormats` 全量（QR/DataMatrix/Aztec/PDF417/CODE_128/CODE_39/CODE_93/ITF/EAN_8/EAN_13/UPC_A/CODABAR）；首选 `GenericMultipleBarcodeReader`；结果为 0 或 1 时按 2×2 再扫（回退 3×3 仅当 2×2 后仍 ≤1）；去重键 `Text|round(centerX/8)|round(centerY/8)`；排序按 `Y` 再 `X` 后写 `IndexInImage`（从 1 开始）；异常（`ArgumentException`/ZXing 抛出的解码异常）→ `DecodeError` 且 `Hits` 为空；`elapsed > 15000ms` → `Slow=true` 仍返回已得结果；0 命中 → `NoBarcode`。`Decode` 内为纯 CPU，禁止读文件。

**测试要点（用 ZXing 编码器造像素，不依赖外部图片）:** 单张 QR（`BarcodeWriterPixelData` + `Format=QR_CODE`，`Width=300`）→ `Ok` 且 `Hits.Count==1`、`Text` 与原文一致；两码横向拼接（各 300×300 拼成 600×300）→ `Hits.Count==2` 且 `IndexInImage` 按左→右 1,2；纯白 600×600 → `NoBarcode`；`bgra32` 长度与 `width*height*4` 不匹配 → `DecodeError`（不抛）。

- [ ] **Step 1: 写测试文件（先失败）**
- [ ] **Step 2: 跑到失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Scanning"`
Expected: 失败。

- [ ] **Step 3: 实现解码器**
- [ ] **Step 4: 跑到通过**（同 Step 2）
- [ ] **Step 5: 用真实样本核对（若 `barcode-scan\samples\` 已有用户照片，加 1 个 `Skip` 之外的临时手工核对，不提交照片）**
- [ ] **Step 6: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Scanning barcode-scan\gui\tests\BarcodeScanGui.Tests\Scanning
git commit -m "feat: 实现多码识别与网格回退去重"
```

---

### Task 6: Core 结果模型与聚合（依赖 Task 5 的 `ScanStatus`/`BarcodeHit`；可与 Task 2/3/4 并行）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Models\ScanResult.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Models\AggregatedRow.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Aggregation\ResultAggregator.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Aggregation\ResultAggregatorTests.cs`

**Interfaces:**
- Produces:
  - `record ScanResult(string ImageName, int UploadOrder, ScanStatus Status, IReadOnlyList<BarcodeHit> Hits, string? ErrorMessage, long ElapsedMs)`
  - `enum DedupMode { Deduplicate, KeepAll }`
  - `record AggregatedRow(int Seq, string Text, string Format, string SourceImages, int IndexInImage, string Status, int Occurrences)`
  - `static IReadOnlyList<AggregatedRow> ResultAggregator.Aggregate(IReadOnlyList<ScanResult> results, DedupMode mode)`
- Consumes: Task 5 的 `BarcodeHit`、`ScanStatus`。

**聚合规则:** 输入先按 `UploadOrder` 升序（同序按 `Hits.IndexInImage`）；`Deduplicate` 模式同一 `Text`（`Ordinal` 精确匹配）只出一行，`SourceImages` 用 `；` 连接并去重、`Occurrences` 计数；`KeepAll` 每码一行、`Occurrences=1`；`Status` 列值 `已识别` / `未识别` / `格式不支持` / `解码错误`；`NoBarcode`/`UnsupportedFormat`/`DecodeError` 的图片各追加一行 `Text="—"`、`IndexInImage=0`、`SourceImages=图片名`；`Seq` 从 1 连续编号。

**测试要点:** 两图同一码 → 去重模式 1 行、`Occurrences=2`、`SourceImages="a.jpg；b.jpg"`；逐条模式 2 行；图序倒置输入仍按 `UploadOrder` 输出；未识别图追加行且不影响其它行 `Seq` 连续；空输入 → 空列表；`DecodeError` 的 `ErrorMessage` 不进表（只在 UI 提示）。

- [ ] **Step 1: 写测试（先失败）**
- [ ] **Step 2: 跑到失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Aggregation"`
Expected: 失败。

- [ ] **Step 3: 实现模型与聚合器**
- [ ] **Step 4: 跑到通过**（同 Step 2）
- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Models barcode-scan\gui\src\BarcodeScanGui.Core\Aggregation barcode-scan\gui\tests\BarcodeScanGui.Tests\Aggregation
git commit -m "feat: 实现扫码结果的排序、去重合并与未识别标记"
```

---

### Task 7: Core 并行扫描管线（依赖 Task 5、Task 6）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Pipeline\UploadJob.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Pipeline\ScanPipeline.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Pipeline\ScanPipelineTests.cs`

**Interfaces:**
- Produces:
  - `record UploadJob(string FilePath, string ImageName, int UploadOrder)`
  - `sealed class ScanPipeline : IAsyncDisposable`
    - `ScanPipeline(int workerCount, Func<UploadJob, CancellationToken, Task<DecodeOutcome>> decode, Action<ScanResult> onResult)`
    - `static int DefaultWorkerCount(int processorCount)` → `Math.Clamp(processorCount / 2, 2, 6)`
    - `void Enqueue(UploadJob job)`（无界队列，立即返回）
    - `int PendingCount { get; }`（已入队未完成数）
    - `Task WaitIdleAsync(CancellationToken ct)`（`PendingCount == 0` 时完成）
    - `void CancelPending()`（清空未开始的任务，已在跑的 worker 跑完当前一张）
    - `ValueTask DisposeAsync()`
- Consumes: Task 5 `DecodeOutcome`/`ScanStatus`，Task 6 `ScanResult`/`BarcodeHit`。

**实现要点:** `Channel.CreateUnbounded<UploadJob>(SingleReader=false)`；启动 `workerCount` 个 `Task.Run` 循环；解码异常见 `Task 9` 之外的异常时产出 `ScanResult`（`DecodeError`、`ErrorMessage=异常消息`），**绝不向上抛**导致 worker 退出；`onResult` 在 worker 线程调用（GUI 侧自行 `Dispatcher.Invoke`）；`WaitIdleAsync` 用 `SemaphoreSlim` 或"每完成一个就 pulse + 循环检查"实现，禁 `Thread.Sleep` 轮询。

**测试要点:** 入队 4 个、假解码 50ms → `WaitIdleAsync` 完成后 `onResult` 恰好 4 次、`PendingCount==0`；解码抛异常 → 该条为 `DecodeError` 且其余 3 条 `Ok`；`CancellationToken` 取消 `WaitIdleAsync` 抛 `OperationCanceledException`；`CancelPending` 后未开始的 job 不产出结果；`DefaultWorkerCount(2)==2`、`(4)==2`、`(64)==6`。

- [ ] **Step 1: 写测试（先失败，async 用 `await pipeline.WaitIdleAsync(cts.Token)`）**
- [ ] **Step 2: 跑到失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Pipeline"`
Expected: 失败。

- [ ] **Step 3: 实现 `ScanPipeline`**
- [ ] **Step 4: 跑到通过**（同 Step 2）
- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Pipeline barcode-scan\gui\tests\BarcodeScanGui.Tests\Pipeline
git commit -m "feat: 实现基于 Channel 的并行扫描管线"
```

---

### Task 8: Core 极简 HTTP 上传服务（依赖 Task 2/3/8 自身无 WPF，放 Core 以便测试）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Server\UploadServerOptions.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui.Core\Server\UploadServer.cs`
- Test: `barcode-scan\gui\tests\BarcodeScanGui.Tests\Server\UploadServerTests.cs`

**Interfaces:**
- Produces:
  - `record UploadServerOptions(string Token, int StartPort, int PortAttempts, string ImagesDirectory, string UploadPageHtml, long MaxBodyBytes)`
  - `sealed class UploadServer : IAsyncDisposable`
    - `UploadServer(UploadServerOptions options, Action<UploadJob> onUploaded, Action onDone)`
    - `int Port { get; }`（`StartAsync` 成功后才有值）
    - `Task StartAsync()`（端口全占用时抛 `InvalidOperationException("端口被占用")`）
    - `Task StopAsync()`；`ValueTask DisposeAsync()`
    - `long ReceivedBytes { get; }`（用于界面统计，可省）
- Consumes: Task 2 `HttpRequestLine`/`QueryString`/`UploadToken`/`FileNameNormalizer`；Task 3 `PortSelector`；Task 7 `UploadJob`。

**路由与行为:** `GET /?t=` → 页面（校验失败 403 纯文本）；`GET /ping?t=` → `{"ok":true}`；`POST /upload?t=&name=&seq=` → 读 `Content-Length`、超 `MaxBodyBytes` 立即 413 且不落盘、落盘用**单一 `lock`** 内 `MakeUnique` + `File.WriteAllBytesAsync`、`UploadOrder = seq>0 ? seq : 服务端自增`、返回 `{"ok":true,"name":"..."}`；`POST /done?t=` → 调 `onDone`、返回 `{"ok":true}`；其它 → 404；`Connection: close`，每请求独立 `TcpClient`；accept 循环在 `Task.Run`，请求体读取用 `ReadExactlyAsync`。

**测试要点（用 `HttpClient` 打 `127.0.0.1`，临时目录）：** 错误 token `GET /` → 403 且不含 `<html`；正确 token → 200  Content-Type `text/html; charset=utf-8`；`/ping` → 精确 `{"ok":true}`；`POST /upload`（100 字节、`name=IMG_0001.JPG&seq=3`）→ 文件存在且名 `IMG_0001.jpg`、`onUploaded` 的 `UploadOrder==3`；同名再传一次 → 落盘 `IMG_0001 (2).jpg` 且原文件字节不变；`MaxBodyBytes` 设 1024 后传 2048 字节 → 413 且目录内无文件；`POST /done` → `onDone` 恰好 1 次；`GET /nope` → 404。

- [ ] **Step 1: 写测试（先失败）**
- [ ] **Step 2: 跑到失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Server"`
Expected: 失败。

- [ ] **Step 3: 实现 HTTP 服务（自写请求行/头解析，不引入 `HttpListener`）**
- [ ] **Step 4: 跑到通过**（同 Step 2）
- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui.Core\Server barcode-scan\gui\tests\BarcodeScanGui.Tests\Server
git commit -m "feat: 实现局域网极简 HTTP 上传服务"
```

---

### Task 9: GUI 图片解码 + 内嵌手机上传页（可与 Task 8 并行）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui\Imaging\ImagePixelLoader.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui\Assets\upload.html`
- Create: `barcode-scan\gui\src\BarcodeScanGui\Assets\UploadPage.cs`
- Modify: `barcode-scan\gui\src\BarcodeScanGui\BarcodeScanGui.csproj`（加 `EmbeddedResource` 与 `LogicalName`）
- Modify: `barcode-scan\gui\src\BarcodeScanGui\Program.cs`（无需改；`App.xaml.cs` 全局异常保留）

**Interfaces:**
- Produces:
  - `record PixelBuffer(byte[] Bgra32, int Width, int Height, int Stride)`
  - `static PixelBuffer? ImagePixelLoader.Load(string path)`（用 `BitmapDecoder` → `FormatConvertedBitmap(Bgra32)` → `CopyPixels`；文件损坏/不支持返回 `null`，不抛）
  - `static string UploadPage.Html { get; }`（首次读取嵌入资源 `BarcodeScanGui.Assets.upload.html`，缓存）
- Consumes: Task 7 的解码委托签名（`PixelBuffer` → `DecodeOutcome` 由 Task 10 接线）。

**csproj 追加:**

```xml
<ItemGroup>
  <EmbeddedResource Include="Assets\upload.html" LogicalName="BarcodeScanGui.Assets.upload.html" />
</ItemGroup>
```

**upload.html 契约（自包含单文件，无外链、无 CDN）:**
- 从 `location.search` 取 `t`；所有请求带 `?t=`。
- 两个 `input`：`capture="environment"` 单选拍照 + `multiple` 相册多选，`accept="image/*"`。
- 每张：`createImageBitmap` → canvas（最长边 > `maxEdge` 才缩，默认 4000）→ `toBlob('image/jpeg', 0.95)` → `POST /upload?t=&name=<原名改 .jpg>&seq=<选择序号>`。
- 并发 3；单张失败自动重试 1 次；失败标红可点重试。
- 总进度「已完成 N / M」+ 「完成」按钮 → `POST /done?t=`；`/ping` 每 5 秒轮询显示「已连接电脑」。
- 画质下拉：`原图（不缩放）` / `4000` / `3000`；页面启动时从 query 读 `maxEdge`（空/非法 = 原图，`4000`/`3000` = 对应上限）并设为下拉默认值（电脑端底部「上传画质」下拉通过 URL 参数下发）；无法解码的文件提示「请在相机设置改用 JPEG」并允许原文件直传。
- 页面文案中文；`<meta name="viewport" content="width=device-width, initial-scale=1">`。

- [ ] **Step 1: 写 `ImagePixelLoader` 与 `upload.html`、`UploadPage`**
- [ ] **Step 2: 构建**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode`
Expected: 0 警告 0 错误。

- [ ] **Step 3: 核对嵌入资源真的进了程序集**

Run: `powershell -NoProfile -Command "$a=[Reflection.Assembly]::LoadFrom((Resolve-Path 'barcode-scan\gui\src\BarcodeScanGui\bin\Debug\net8.0-windows\BarcodeScanGui.dll')); $a.GetManifestResourceNames()"`
Expected: 列表包含 `BarcodeScanGui.Assets.upload.html`。

- [ ] **Step 4: 静态核对 `upload.html`（无 `http://`/`https://` 外链、无 `import`、含 `createImageBitmap`、`toBlob`、`seq`）**

Run: `Select-String -Path barcode-scan\gui\src\BarcodeScanGui\Assets\upload.html -Pattern 'https?://|createImageBitmap|toBlob|seq=' -AllMatches`
Expected: 只命中 `createImageBitmap`、`toBlob`、`seq=`，无外链行。

- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui\Imaging barcode-scan\gui\src\BarcodeScanGui\Assets barcode-scan\gui\src\BarcodeScanGui\BarcodeScanGui.csproj
git commit -m "feat: 增加图片像素解码与内嵌手机上传页"
```

---

### Task 10: 界面 + 会话接线（依赖 Task 8、Task 9）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui\Services\QrCodeRenderer.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui\Services\ScanSession.cs`
- Modify: `barcode-scan\gui\src\BarcodeScanGui\MainWindow.xaml`（重写为单窗口布局）
- Modify: `barcode-scan\gui\src\BarcodeScanGui\MainWindow.xaml.cs`（启动即开会话、增量追加结果）

**Interfaces:**
- Produces（Task 11 直接消费）:
  - `static class QrCodeRenderer { static BitmapSource Render(string content, int pixelSize); }`（`BarcodeWriterPixelData` + `Format=QR_CODE`，白底黑码，`WriteableBitmap` 直出，供 `Image.Source`）
  - `sealed class ScanSession : IAsyncDisposable`
    - `static Task<ScanSession> StartAsync(string outputRoot, Action<ScanResult> onResult, Action<string> onStatus)`（内部：选端口 → `UploadServer` → `ScanPipeline`；`onResult` 在 worker 线程触发，调用方负责 `Dispatcher`）
    - `int Port { get; }`、`string Url { get; }`（`http://<ip>:<port>/?t=<token>&maxEdge=<edge>`）
    - `string Token { get; }`、`string BatchDirectory { get; }`、`string ImagesDirectory { get; }`
    - `int UploadedCount { get; }`、`int InFlightCount { get; }`
    - `IReadOnlyList<ScanResult> SnapshotResults()`
    - `Task WaitIdleAsync(CancellationToken ct)`（转发 `ScanPipeline.WaitIdleAsync`）
    - `Task ReidentifyAsync(IReadOnlyList<string> imageNames)`（重新入队同批次图片）
    - `void ResetBatch()`（清队列 + 清结果 + 新批次目录）
    - `UploadServerOptions Options { get; }`（Task 11 读端口做防火墙规则）
- Consumes: Task 8 `UploadServer`/`UploadServerOptions`，Task 9 `ImagePixelLoader`/`UploadPage`，Task 3 `NetworkAddresses`/`PortSelector`（真实网卡快照），Task 5 `BarcodeDecoder`，Task 6 `ScanResult`，Task 7 `ScanPipeline`。

**UI 布局（严格按 spec §12，颜色/间距/字号全用 DesignSystem token）:**
- 顶部 `hc:Card`：左 240×240 二维码；右侧地址 `TextBox`（只读可选中）+「复制链接」「重新检测网络」+ IP 下拉（`ComboBox` 项 = `地址（网卡名）`）+ 状态灯 `TextBlock`。
- 统计条：`已收图片 N / 已识别 M / 未识别 U / 码数 K / 用时 S`（5 个 `TextBlock`，等宽）。
- `DataGrid`（`AutoGenerateColumns=False`，列：序号/码内容/码类型/来源图片/图内序号/状态）+ 表格区空状态覆盖层「用手机扫描上方二维码开始」。
- 底部操作栏：去重模式 `ComboBox`（去重合并/逐条保留）、保存原图 `CheckBox`、自动导出 `CheckBox`、上传画质 `ComboBox`（原图/4000/3000）、`新批次`、`重新识别`、`导出 Excel`、`打开输出目录`、主题切换（Task 11 接具体命令，本任务先放控件并留 `Click` 空实现会报错——因此本任务必须给每个按钮写一个空壳方法或 `IsEnabled=False`，禁止未处理异常）。

**并发与 UI 线程:** worker 回调用 `Dispatcher.BeginInvoke(DispatcherPriority.Background, ...)` 单条追加；`ObservableCollection` 只在 UI 线程改；禁止在 worker 里碰控件。

- [ ] **Step 1: 实现 `QrCodeRenderer`（`BarcodeWriterPixelData` 输出 BGRA，透明度写 255）**
- [ ] **Step 2: 实现 `ScanSession`（启动流程：枚举 `NetworkInterface` → `NetworkAddresses.Rank` → 端口探测 `new TcpListener(port).Start()` 试绑 → `UploadServer.StartAsync` → `ScanPipeline`）**
- [ ] **Step 3: 重写 `MainWindow.xaml`（上面布局），`MainWindow.xaml.cs` 里 `OnLoaded` 调 `ScanSession.StartAsync` 并绑定**
- [ ] **Step 4: 构建**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test`
Expected: 0 警告 0 错误、既有 Core 用例仍全绿。

- [ ] **Step 5: 静态核对 XAML（无硬编码颜色十六进制、无魔法字号）**

Run: `Select-String -Path barcode-scan\gui\src\BarcodeScanGui\MainWindow.xaml -Pattern '#[0-9A-Fa-f]{6,8}|FontSize="\d+"'`
Expected: 无输出。

- [ ] **Step 6: Commit**

```powershell
git add barcode-scan\gui\src\BarcodeScanGui
git commit -m "feat: 实现主窗口界面与扫码会话接线"
```

---

### Task 11: 导出、自动导出、防火墙与批次运维（依赖 Task 10）

**Files:**
- Create: `barcode-scan\gui\src\BarcodeScanGui\Services\BatchPaths.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui\Services\ExcelExporter.cs`
- Create: `barcode-scan\gui\src\BarcodeScanGui\Services\FirewallRules.cs`
- Modify: `barcode-scan\gui\src\BarcodeScanGui\MainWindow.xaml`（按钮接 `Click`、右键菜单）
- Modify: `barcode-scan\gui\src\BarcodeScanGui\MainWindow.xaml.cs`

**Interfaces:**
- Produces:
  - `static class BatchPaths { static string ResolveOutputRoot(); static string CreateBatchDirectory(string root, DateTime now); }`（`AppContext.BaseDirectory\output` 可写则用它，否则 `%USERPROFILE%\Documents\BarcodeScan`；目录名 `yyyyMMdd-HHmmss`，重名追加 `-2`）
  - `static class ExcelExporter { static string? Export(string batchDir, IReadOnlyList<ScanResult> results, DedupMode mode, out string? error); }`（`ResultAggregator` → `SheetColumn` 列表（去重模式加 `出现次数`）→ `XlsxWriter.Write`；文件名 `扫码结果-<yyyyMMdd-HHmmss>.xlsx`；失败返回 `null` 并给出 `error`）
  - `static class FirewallRules { static bool EnsureInboundRule(int port); static bool RemoveRule(int port); static bool Exists(int port); }`（`netsh advfirewall firewall ...` + 规则名 `BarcodeScan-<port>`，全静默无弹窗；`Ensure` 已存在直接 true）
- Consumes: Task 10 `ScanSession`，Task 6 `ResultAggregator`/`DedupMode`，Task 4 `XlsxWriter`/`SheetColumn`。

**行为:** `完成`（手机 `/done` 事件）→ `await session.WaitIdleAsync(...)` → 导出 → 状态「已完成」+ 显示路径；自动导出开启时，每来一次上传重置 `DispatcherTimer`（60s），超时同样先 `WaitIdleAsync` 再导出（同一批次只导一次，手动导出覆盖同名文件）；`保存原图` 关闭时 `ScanSession` 落盘到 `%TEMP%` 并在识别完删除；`打开输出目录` 用 `Process.Start("explorer.exe", batchDir)`；`新批次` 先 `StopAsync` 旧会话再 `StartAsync` 新会话（端口与 token 重新生成）；`移除防火墙规则` 调 `RemoveRule`；右键菜单三项：删除该行 / 重新识别该图片 / 复制码内容（`Clipboard.SetText`）。

**测试要点（无 UIA，靠 Core 用例 + 静态核对）:** `ExcelExporter` 的组合逻辑可通过给 `ResultAggregator` 加一条按 `DedupMode` 选择列集的用例来锁（在 Task 6 测试文件补 `ExcelColumnsTests`，断言去重模式 7 列、逐条模式 6 列、列名与 spec §11 一致）。

- [ ] **Step 1: 给 `ResultAggregator` 补列集用例（先失败）**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test -Filter "FullyQualifiedName~BarcodeScanGui.Tests.Aggregation"`
Expected: 失败（列集类型不存在）。

- [ ] **Step 2: 实现 `BatchPaths`、`ExcelExporter`、`FirewallRules`（并在 Core 补 `ExcelColumns` 纯函数供 Step 1 用例通过）**
- [ ] **Step 3: 接线按钮/右键菜单/定时器**
- [ ] **Step 4: 构建 + 全量 barcode 用例**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test`
Expected: 0 警告 0 错误、全绿。

- [ ] **Step 5: Commit**

```powershell
git add barcode-scan
git commit -m "feat: 实现 Excel 导出、自动导出与防火墙规则管理"
```

---

### Task 12: 打包脚本、部署入口与工程登记（依赖 Task 1，可与 Task 10/11 并行）

**Files:**
- Create: `barcode-scan\gui\pack-gui.ps1`（纯 ASCII，沿用 aoto pack-gui 风格）
- Create: `barcode-scan\gui\tests\Test-PackContract.ps1`（开发期契约校验，ASCII）
- Modify: `tools\dev\deploy.ps1`（加 `barcode`）
- Modify: `AGENTS.md`（工程表新增一行、验证入口表新增一行）

**Interfaces:**
- Produces: `barcode-scan\dist\barcode-scan-gui.zip`（根级 `Barcode-Scan-Gui.exe`、`VERSION`、`README.md`、`docs/使用手册.md`）；`deploy.ps1 -Target barcode` 部署到 `C:\barcode-scan-gui`。

**pack 规则:** 读 `barcode-scan\VERSION` 校验 `^\d+\.\d+\.\d+$`；先删 `dist\barcode-scan-gui*.zip` 再建；`dotnet publish -c Release -r win-x64 --self-contained true -o <tmp>`；必含条目校验（exe / VERSION / README.md / docs/使用手册.md）；禁含 `samples/`、`output/`、`docs/superpowers/`、`*.bak`、`bin/`、`obj/`；`Test-PackContract.ps1` 打开 zip 断言必备条目 + 包内 VERSION 与仓库一致。

`deploy.ps1` 追加（**不并入 `all`**，与 `restore` 同理，避免缺包挡住既有三件套）：

```powershell
barcode = [pscustomobject]@{
    Key = 'barcode'; Process = 'Barcode-Scan-Gui'; Exe = 'Barcode-Scan-Gui.exe'
    Dest = 'C:\barcode-scan-gui'
    Zip = 'barcode-scan\dist\barcode-scan-gui.zip'
    Version = 'barcode-scan\VERSION'
}
# $valid 与 Resolve-Targets 的错误提示文本同步加 barcode
```

`AGENTS.md`：第 1 节表格加 FRU/Config/批量装机之后的第 4 行（barcode-scan / 三层路径 / `barcode-scan\gui\pack-gui.ps1` / `barcode-scan\dist\barcode-scan-gui.zip`），并补运行目录/进程名；第 5 节验证入口表加「仅手机拍码汇总 → `build.ps1 -Target barcode -Test`」。

- [ ] **Step 1: 写 `pack-gui.ps1` 与 `Test-PackContract.ps1`（ASCII，中文注释改为英文）**
- [ ] **Step 2: 改 `deploy.ps1` 与 `AGENTS.md`**
- [ ] **Step 3: 打包一次验证（开发期首次打包，不改 VERSION）**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\pack-gui.ps1`
Expected: 输出 `Created: ...\barcode-scan-gui.zip (...)`；随后 `powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\tests\Test-PackContract.ps1` 退出码 0。

- [ ] **Step 4: 部署干跑**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target barcode -DryRun`
Expected: 退出码 0，打印将部署的 zip 与目标目录。

- [ ] **Step 5: Commit**

```powershell
git add barcode-scan\gui\pack-gui.ps1 barcode-scan\gui\tests\Test-PackContract.ps1 tools\dev\deploy.ps1 AGENTS.md
git commit -m "feat: 增加手机拍码工具的打包、部署与工程登记"
```

---

### Task 13: E2E 冒烟脚本、交付文档与验收清单（最后做）

**Files:**
- Create: `barcode-scan\gui\tests\e2e\upload-smoke.ps1`（开发期脚本，ASCII，不打包）
- Create: `barcode-scan\README.md`
- Create: `barcode-scan\docs\使用手册.md`
- Create: `docs\superpowers\notes\2026-12-23-mobile-barcode-scan.md`

**Interfaces:**
- Consumes: 运行中的 GUI（Task 12 已部署或直接跑 `Debug` 构建）、`UploadServer` 契约。

**smoke 脚本（`Invoke-UploadSmoke.ps1` 形态）:** 参数 `-BaseUrl`（如 `http://192.168.43.1:8765`）、`-Token`、`-Images`（1~3 张 jpg，默认取 `barcode-scan\samples\*.jpg`）、`-BatchDir`。行为：逐张 `Invoke-WebRequest -Method Post -InFile -Uri "$base/upload?t=$t&name=$n&seq=$i"`（PS 5.1 中文文件名需 `[Uri]::EscapeDataString`）；最后 `POST /done`；轮询 `BatchDir` 下 `扫码结果-*.xlsx` 出现（最长 60s）；用 `[IO.Compression.ZipFile]` 读 `sheet1.xml` 统计 `<row` 数量 ≥ 图片数 + 1；输出 PASS/FAIL 与所耗秒数。

**文档要点（使用手册）:** 电脑端启动（UAC 允许）→ 选 IP（热点/同一 Wi‑Fi）→ 手机扫码 → 多选 20 张 → 点完成 → Excel 位置；三条连不上自查（同一网络 / 公司 Wi‑Fi 隔离改用热点 / 端口被占用）；iPhone HEIC 说明；未识别行含义；去重模式差异；输出目录与归档开关。

**验收清单（写进 notes，不宣称已验证）:**
- 已自动化：`build.ps1 -Target barcode -Test` 全绿、`pack-gui.ps1` + 契约脚本、`upload-smoke.ps1`（本机）。
- 未自动化（需用户目视）：iPhone 实拍 20 张、Android 实拍 20 张、UAC 提权、防火墙规则生效、深/浅主题对比度、20 张并发时界面不卡。

- [ ] **Step 1: 写 `upload-smoke.ps1`**
- [ ] **Step 2: 写 `README.md` 与 `docs\使用手册.md`**
- [ ] **Step 3: 全量验证**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test`
Expected: 0 警告 0 错误、全绿。

- [ ] **Step 4: 跑冒烟（需先手工启动 GUI 并从界面读出地址与 token）**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\tests\e2e\upload-smoke.ps1 -BaseUrl http://127.0.0.1:8765 -Token <token>`
Expected: 打印 PASS、Excel 行数 ≥ 4；若未跑 GUI 则记为「待用户真机验收」。

- [ ] **Step 5: 写交付记录 `docs\superpowers\notes\2026-12-23-mobile-barcode-scan.md`（含上面验收清单与未验证项）**
- [ ] **Step 6: Commit**

```powershell
git add barcode-scan\README.md barcode-scan\docs barcode-scan\gui\tests\e2e docs\superpowers\notes
git commit -m "docs: 补充手机拍码工具的使用手册与交付记录"
```

---

## 并行批次（subagent-driven 执行顺序）

| 批次 | 任务 | 说明 |
| --- | --- | --- |
| 1 | Task 1 | 阻塞项，先做；含 ZXing 联网还原 |
| 2 | Task 2、3、4、5、6（并行，5 个 implementer） | 互不依赖同一文件；Task 6 只依赖 Task 5 的类型定义（可先按本计划签名建 `BarcodeHit`/`ScanStatus`） |
| 3 | Task 7、Task 8（并行） | Task 7 依赖 5/6；Task 8 依赖 2/3/7 的 `UploadJob` |
| 4 | Task 9、Task 12（并行） | Task 9 只碰 Gui/Assets；Task 12 只碰 ps1/AGENTS |
| 5 | Task 10 | 串行，UI 接线 |
| 6 | Task 11 | 串行，依赖 Task 10 的 `ScanSession` |
| 7 | Task 13 + 整支复查 | 收尾 |

每个任务：新 implementer 实现 → 新 reviewer 复查 → 最多 5 轮 fix loop → 进入下一个。

## Self-Review 记录

- **Spec 覆盖**：§6 上传页 → Task 9；§7 HTTP → Task 8；§8 解码 → Task 5；§9 管线 → Task 7；§10 聚合 → Task 6；§11 Excel → Task 4/11；§12 界面 → Task 10/11；§13 输出目录 → Task 11；§14 异常 → Task 8（413/403/404/端口全占用）+ Task 11（导出失败提示）+ Task 10（无 IP 提示）；§15 工程与接入 → Task 1/12；§16 测试分层 → 各任务测试步 + Task 13。无遗漏。
- **类型一致性**：`BarcodeHit`/`ScanStatus`/`DecodeOutcome`（Task 5）、`ScanResult`/`DedupMode`/`AggregatedRow`（Task 6）、`UploadJob`（Task 7）、`UploadServerOptions`（Task 8）在各后续任务中名称与字段一致；`SheetColumn` 仅 Task 4 定义、Task 11 使用。
- **Review Focus 落点**：1 → Task 9 html 契约 + Task 2 规范化；2 → Task 2 `MakeUnique` + Task 8 落盘锁；3 → Task 5 去重键；4 → Task 4 转义用例；5 → Task 7/11 `WaitIdleAsync` 序列。
- **不做的**：不做 App、不做 HTTPS、不做历史批次界面、不做手工补录、不引入其它 NuGet、不改 `shared\gui`。




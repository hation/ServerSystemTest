# barcode-scan：手机拍码汇总（Barcode-Scan-Gui）

现场同事用手机对准服务器标签拍照，手机浏览器把照片传到运行本工具的电脑上，程序自动识别照片里的一维码/二维码，并把结果整理成一份 Excel 台账。**不需要 U 盘拷图、不需要在手机上装任何 App**：手机上只要打开一个局域网网页。

工具是单文件自包含 exe（自带 .NET 8 运行时），解压即用、全程离线：只在本机局域网内收发照片，不访问外网、不上传云端、不需要账号或授权码。

## 快速开始

1. 解压 `barcode-scan-gui.zip` 到本机任意可写目录，得到 `Barcode-Scan-Gui.exe`、`VERSION`、`README.md` 与 `docs\使用手册.md`。
2. 双击 `Barcode-Scan-Gui.exe`；弹出「用户账户控制」时点「是」（发布版需要管理员权限来添加防火墙放行规则）。
3. 让手机和电脑连到同一个网络：连同一个 Wi-Fi，或电脑开热点给手机连。
4. 电脑界面「手机访问」卡片会显示二维码和链接：手机相机扫码后点弹出的链接（也可把链接粘贴到手机浏览器打开），在手机上点「拍照上传」或「从相册选择（可多选）」，传完点「完成」。
5. 电脑端自动导出 Excel；点「打开输出目录」即可看到本次批次的 `扫码结果-<时间>.xlsx` 与归档照片。

完整操作与故障排查见 [docs/使用手册.md](docs/使用手册.md)。

## 输出位置

- 默认：`<程序目录>\output\<yyyyMMdd-HHmmss>\`，每次点「新批次」或重启程序都换一个新批次目录。
- 程序目录不可写时自动回退到「我的文档\BarcodeScan\...」。
- 批次目录内容：`images\`（原始照片，仅在勾选「保存原图」时归档）与 `扫码结果-<yyyyMMdd-HHmmss>.xlsx`。
- 除批次目录外，程序只在 `%AppData%\BarcodeScanGui\` 写三个小文件：`theme.txt`（深色/浅色偏好）、`batch.log`（换肤前记录的旧批次目录）、`error.log`（未处理异常堆栈）。不写注册表、不依赖外网。

## 能识别什么

- 二维码、Data Matrix、Aztec、PDF417
- Code 128、Code 39、Code 93、ITF、Codabar
- EAN-8、EAN-13、UPC-A

一张照片里有多个码会一起识别；同一码重复上传时，默认的「去重合并」模式会把它们合并成一行并累计「出现次数」。

## 目录结构（仓库内）

```
barcode-scan/
  VERSION                            # 版本号（当前 1.0.0）
  README.md                          # 本文件（随包发布）
  docs/使用手册.md                    # 使用手册（随包发布）
  gui/
    src/BarcodeScanGui/              # WPF 界面与服务宿主（net8.0-windows）
    src/BarcodeScanGui.Core/         # 上传服务/解码/聚合/Excel（net8.0，无 WPF 依赖）
    tests/BarcodeScanGui.Tests/      # xUnit 单元测试
    tests/e2e/upload-smoke.ps1       # 开发期端到端冒烟脚本（不打包）
    tests/Test-PackContract.ps1      # 发布包内容契约校验
    pack-gui.ps1                     # 打包 dist/barcode-scan-gui.zip
```

## 依赖与离线交付

| 依赖 | 版本 | 用在哪 | 说明 |
|---|---|---|---|
| ZXing.Net | 0.16.9 | `BarcodeScanGui.Core` | 解码库（Apache-2.0），编译进 exe，运行时不联网 |
| HandyControl | 3.5.1 | `BarcodeScanGui` | WPF 控件与主题（MIT），编译进 exe，运行时不联网 |
| .NET 8 | 8.0 | 全部 | 自包含单文件发布，目标机不需要安装运行时 |

- 打包：`powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\pack-gui.ps1` → `barcode-scan\dist\barcode-scan-gui.zip`，zip 根目录直接放 `Barcode-Scan-Gui.exe`、`VERSION`、`README.md` 与 `docs/使用手册.md`，没有外层目录。
- 部署（开发机）：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target barcode`。
- 包内不带照片、Excel、日志、配置或凭据；开发期脚本与示例数据都不进包，`barcode-scan\gui\tests\Test-PackContract.ps1` 会校验这一点。

## 开发期验证

```powershell
# 构建 + 单元测试（增量，只动本工具）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test

# 端到端冒烟：先手工启动 GUI（Debug 构建或已部署的 exe），
# 从界面「手机访问」链接里取出 t=<token> 与端口
powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\tests\e2e\upload-smoke.ps1 `
  -BaseUrl http://127.0.0.1:<端口> -Token <token> [-Count 3] [-Images a.jpg,b.jpg] [-BatchDir <批次目录>]
```

冒烟脚本默认自己合成带二维码的 JPEG（不需要外部图片和额外工具），逐张模拟手机上传并 `POST /done`，然后断言批次目录里出现 `images\`、`扫码结果-*.xlsx`，并检查 Excel 中确实包含这些二维码文本；成功打印 `PASS` 并以 0 退出，失败打印原因并以 1 退出。

## 常见问题

| 现象 | 处理 |
|---|---|
| 手机打不开页面 | 确认手机与电脑在同一网络（公司 Wi-Fi 常隔离设备，改用电脑热点）；确认界面「Windows 防火墙放行」已勾选成功 |
| 页面显示「与电脑断开」 | 电脑端程序是否被关掉或换了端口；手机刷新页面重试 |
| 某张显示「格式不支持」 | iPhone 常见 HEIC 直传问题：手机相机设置改为「兼容性最佳（JPEG）」后重拍 |
| 上传失败 HTTP 413 | 单张超过 80 MB（手机页会直接提示「文件超过 80MB」）：改选 3000 像素画质重传 |
| Excel 某行码内容是「—」 | 该图片未识别到码，见使用手册「未识别处理」 |
| 界面提示服务不可用 | 端口被占满（8765~8775 全被占用）或切换开关时端口未绑定：点「新批次」重建上传服务 |

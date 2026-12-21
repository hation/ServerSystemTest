# 05 构建与发布流程 SOP（FirPE Disk Cleaner Native 版）

> **模板来源**：《05_生产技术要求模板.md》（服务器硬件生产装配作业规范）软件化适配——硬件"产线装配工序（安装主板/内存/CPU/背板/线缆/风扇/电源/硬盘/贴标/包装）"对应软件"构建与发布工序（环境准备/编译/打包/校验/归档/版本登记）"
> **适用产品**：FirPE Disk Cleaner（FirpeCleaner）Native 版（软件产品，非硬件整机）
> **文档性质**：面向生产侧（构建发布执行者：开发者/打包人）的分步构建与发布作业规范
> **参数唯一事实源**：《00_要素字典.md》（本文档全部构建发布参数值取自该字典，与 build.ps1、dist/ 实测产物、dist/README.txt 核对一致）

---

## A 封面

| 项目 | 内容 |
|---|---|
| 文档编号 | QBD-CB-SW-SOP-20261201-001 |
| 文档名称 | FirPE Disk Cleaner Native 版构建与发布流程 SOP |
| 文档版本 | V1.0 |
| 受控状态 | 受控 |
| 发布日期 | 2026-12-01 |

## B 相关说明

| 项目 | 内容 |
|---|---|
| 下发范围 | 构建发布执行者（开发者 / 打包人） |
| 拟制 | （拟制人签名栏） |
| 审核 | （审核人签名栏） |
| 批准 | （批准人签名栏） |

**特别说明（通用条款）**：

1. 本文档为构建与发布的**唯一作业依据**，所有参数值以《00_要素字典.md》为准；字典与源码/构建脚本冲突时，以源码与构建脚本为准，并挂起发布待核实。
2. 构建发布执行者须按工序 1~7 **顺序执行**，每道工序完成对应"检查点"勾检后方可进入下一工序；任一检查点不通过，不得继续。
3. 发布包为**内部发行**，非公开渠道发布；正式升级以 dist\ 或 archive\old-dist\ 留档 zip 为准，禁止覆盖历史发布包。
4. 版本号采用语义化递增（vNN，每发布一版 +1）；升版时"产品名称 / 当前版本 / 发布包名称"三者必须同步更新（要素字典一致性强制项）。
5. 版本唯一来源 = `firpe-cleaner-native/VERSION`；本文档与 dist\README.txt 中的版本号均以该文件为准。

## C 修改记录

| 序号 | 修改内容 | 涉及工序 | 文件版次 | 修改日期 | 修改人 |
|---|---|---|---|---|---|
| 1 | 初始发布：软件化适配硬件生产技术要求模板，建立构建发布 7 工序 SOP | 全工序 | V1.0 | 2026-12-01 | （拟制人） |

> 本表是唯一升版入口；升版需"拟制/审核/批准"三签。

## D 工序目录

```
1-构建环境准备
2-源码编译
3-驱动文件准备
4-README.txt 更新
5-打包
6-归档与留档
7-版本登记
8-关键过程和特殊过程识别
附录A-发布包结构清单
附录B-md5 核对命令示例
一致性检查清单（发布前必查）
```

---

## 1 构建环境准备

| 字段 | 内容 |
|---|---|
| 工序名称 | 构建环境准备 |
| 工序编号 | 01 |
| 工序目的 | 确认 TCC 工具链、源码、驱动打包源三要素就绪，保证后续编译/打包可执行 |
| 输入件及辅助材料 | src\ 源码（main.c / disks.c / diskpart.c / driver.c + patches.h + app.h / disks.h / diskpart.h / driver.h + comctl32.def / advapi32.def）；tools\Win2022\ 驱动打包源（ps3stor.inf / ps3stor.sys / ps3stor.cat / ps3stor.pdb + *.md5）；build.ps1 |
| 设备及工具 | TCC 工具链（路径 C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\native-tcc\tcc，含 tcc.exe 32 位编译器与 x86_64-win32-tcc.exe 64 位编译器及 lib\gdi32.def）；PowerShell |
| 工序规则 | TCC 路径固定不变；src\ 源码必须完整；tools\Win2022\ 驱动源必须与发布包 drivers\ 同源（驱动自愈 L1 探测的第二路径） |
| 工艺过程步骤 | 1. 确认 TCC 工具链存在：检查 tcc.exe、x86_64-win32-tcc.exe、lib\gdi32.def 三个文件在位。<br>2. 确认 src\ 源码完整：4 个业务模块（main.c / disks.c / diskpart.c / driver.c）+ 头文件（app.h / disks.h / diskpart.h / driver.h / patches.h）+ 链接输入 def（comctl32.def / advapi32.def）全部存在。<br>3. 确认 tools\Win2022\ 驱动源就绪：ps3stor.inf / ps3stor.sys / ps3stor.cat / ps3stor.pdb 四文件齐全，且 *.md5 校验文件存在。<br>4. 确认 dist\ 输出目录存在（不存在则创建）。 |
| 检查点 | ☐ TCC 工具链三文件在位（tcc.exe / x86_64-win32-tcc.exe / lib\gdi32.def）<br>☐ src\ 源码与链接输入文件齐全<br>☐ tools\Win2022\ 驱动源四文件 + *.md5 齐全 |

> **注意**：TCC 路径与源码清单不得擅自变更；如工具链路径变化，需同步修改 build.ps1 头部 `$tcc` 变量并登记修改记录。

## 2 源码编译

| 字段 | 内容 |
|---|---|
| 工序名称 | 源码编译 |
| 工序编号 | 02 |
| 工序目的 | 一键编译产出 x86 / x64 双版本产物，验证编译无错误 |
| 输入件及辅助材料 | src\ 源码（main.c / disks.c / diskpart.c / driver.c）；链接输入 comctl32.def / advapi32.def / gdi32.def；build.ps1 |
| 设备及工具 | TCC 工具链（tcc.exe 32 位 + x86_64-win32-tcc.exe 64 位）；PowerShell |
| 工序规则 | 在项目根目录（C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\firpe-cleaner-native）运行 build.ps1 一键构建；x86 用 tcc.exe、x64 用 x86_64-win32-tcc.exe，均加 -mwindows GUI 子系统参数；sources 列表固定为 main.c / disks.c / diskpart.c / driver.c；defs 固定为 comctl32.def / advapi32.def / gdi32.def；**不嵌入 comctl32 v6 manifest**（v15 起，嵌入会导致中文精简 WinPE 缺主题字体乱码）；脚本 $ErrorActionPreference = "Stop"，任一编译失败立即抛错中止 |
| 工艺过程步骤 | 1. 在项目根目录运行 build.ps1（PowerShell 执行）。<br>2. 等待 x86 编译完成：`tcc.exe -mwindows -o dist\FirpeCleaner32.exe`，编译失败脚本抛 "x86 build failed"。<br>3. 等待 x64 编译完成：`x86_64-win32-tcc.exe -mwindows -o dist\FirpeCleaner64.exe`，编译失败脚本抛 "x64 build failed"。<br>4. 确认脚本末尾输出 "== Build OK ==" 及两产物体积列表。<br>5. 记录两产物体积，与历史值比对（体积突变提示代码异常）。 |
| 检查点 | ☐ 编译无错误（脚本输出 == Build OK ==）<br>☐ FirpeCleaner32.exe 体积 ≈ 52KB（53248 字节）<br>☐ FirpeCleaner64.exe 体积 ≈ 62KB（63488 字节）<br>☐ 双产物均落在 dist\ 目录 |

> **注意**：
> - 本工序不执行任何 manifest 嵌入步骤。src\embedman.c（RT_MANIFEST 资源 ID 1，UpdateResource + LoadLibraryEx 自校验）为早期版本嵌入工具，v15 起不再使用，工具保留在 src\ 供追溯，不得重新接入构建流程。
> - 编译报错/警告必须解决后才能进入下一工序；不得带警告发布。

## 3 驱动文件准备

| 字段 | 内容 |
|---|---|
| 工序名称 | 驱动文件准备 |
| 工序编号 | 03 |
| 工序目的 | 将驱动打包源复制到发布包 drivers\ 目录并生成/核对 md5，保证驱动自愈注入的 inf 源完整可信 |
| 输入件及辅助材料 | tools\Win2022\ 驱动打包源（ps3stor.inf / ps3stor.sys / ps3stor.cat / ps3stor.pdb + ps3stor.cat.md5 / ps3stor.inf.md5 / ps3stor.sys.md5） |
| 设备及工具 | 文件管理器 / 复制命令；PowerShell（Get-FileHash -Algorithm MD5 校验） |
| 工序规则 | drivers\ 是驱动自愈流程 L1 找 inf 的第一路径（其次 tools\Win2022\），**目录与四文件不可删除、不可缺项**；md5 文件与源文件一一对应（cat / inf / sys 三个 .md5，ps3stor.pdb 不带 md5，与发布包实测一致） |
| 工艺过程步骤 | 1. 将 tools\Win2022\ 的 ps3stor.inf / ps3stor.sys / ps3stor.cat / ps3stor.pdb 复制到 dist\drivers\（目录不存在则创建）。<br>2. 将 tools\Win2022\ 的 ps3stor.cat.md5 / ps3stor.inf.md5 / ps3stor.sys.md5 一并复制到 dist\drivers\。<br>3. 用 Get-FileHash -Algorithm MD5 对 dist\drivers\ 各文件重新计算哈希，与对应 .md5 内容逐项比对。<br>4. 确认 drivers\ 下四驱动文件 + 三个 .md5 共 7 个文件齐全。 |
| 检查点 | ☐ dist\drivers\ 四文件齐全（ps3stor.inf / ps3stor.sys / ps3stor.cat / ps3stor.pdb）<br>☐ *.md5 与文件实际哈希一致（cat / inf / sys 三项逐一匹配）<br>☐ drivers\ 目录结构完整（含三个 .md5 校验文件） |

> **注意**：驱动为 Linkdata PS3Stor 专用（ps3stor 2.5.0.30，WHQL 签名但证书已过期），仅随包发布，不得更换其他版本驱动文件；md5 不匹配说明文件损坏或来源错误，禁止继续打包。

## 4 README.txt 更新

| 字段 | 内容 |
|---|---|
| 工序名称 | README.txt 更新 |
| 工序编号 | 04 |
| 工序目的 | 同步发布说明：头部版本号更新为新版本号，并在变更记录区追加本次变更记录 |
| 输入件及辅助材料 | dist\README.txt（头部版本号 + v15~v22 逐版变更记录） |
| 设备及工具 | 文本编辑器（保持纯文本格式，无 BOM 要求） |
| 工序规则 | 头部第一行版本号必须与发布包名一致（FirpeCleaner-Native-vNN.zip）；变更记录按版本倒序追加在既有记录上方；变更内容必须真实反映本次源码变更（数据来源优先级：源码 > README 历史） |
| 工艺过程步骤 | 1. 修改头部第一行：`FirPE Disk Cleaner (Native x86/x64) vNN`，NN 改为新版本号。<br>2. 在变更记录区顶部追加 "vNN changes:" 段，逐条列出本次变更（如界面文案 / 功能修复 / 构建调整）。<br>3. 核对既有变更记录完整性：v15~v22 各版本段落不得丢失或覆盖。<br>4. 核对头部版本号与本次发布包名一致。 |
| 检查点 | ☐ README.txt 头部版本号 = 新版本号，与发布包名 FirpeCleaner-Native-vNN.zip 一致<br>☐ 本次变更记录已追加至 vNN 段<br>☐ 历史变更记录（v15~v22）完整保留、逐版登记 |

> **注意**：README.txt 是发布说明唯一事实源（要素字典数据来源优先级第 2 位），变更记录失实将导致要素字典、速查手册同步失真；不得虚构变更内容。

## 5 打包

| 字段 | 内容 |
|---|---|
| 工序名称 | 打包 |
| 工序编号 | 05 |
| 工序目的 | 将双 exe、README.txt、drivers\ 完整目录打成发布包 zip，形成可分发交付物 |
| 输入件及辅助材料 | dist\FirpeCleaner32.exe、dist\FirpeCleaner64.exe、dist\README.txt、dist\drivers\（inf / sys / cat / pdb + 三个 .md5） |
| 设备及工具 | 压缩工具（PowerShell Compress-Archive 或等价工具） |
| 工序规则 | 发布包命名 FirpeCleaner-Native-vNN.zip（NN 与 README 头部版本号一致）；包内必须包含两 exe + README.txt + drivers\ 完整目录；**无 fonts\ 目录**（v15 起零字体打包）；drivers\ 必须整体进包且位于包根目录下 |
| 工艺过程步骤 | 1. 在临时目录组织发布内容：FirpeCleaner32.exe、FirpeCleaner64.exe、README.txt、drivers\ 完整目录。<br>2. 压缩为 FirpeCleaner-Native-vNN.zip（zip 直接含上述 4 项，不加外层文件夹层级）。<br>3. 解压核对 zip 内容清单（或列出 zip 条目），确认与发布包结构清单一致。<br>4. 记录 zip 体积，与历史值比对（v17~v22 实测约 0.97~0.98MB）。 |
| 检查点 | ☐ zip 内包含 FirpeCleaner32.exe + FirpeCleaner64.exe + README.txt + drivers\ 完整目录（共 10 个条目：2 exe + 1 README + drivers\ 7 文件）<br>☐ zip 体积约 0.97MB（与 v17~v22 实测区间一致）<br>☐ zip 无 fonts\ 目录、无多余文件 |

> **注意**：drivers\ 目录遗漏会导致现场"0 盘可清"场景无法自愈；zip 条目数与实测结构不符时，禁止分发。

## 6 归档与留档

| 字段 | 内容 |
|---|---|
| 工序名称 | 归档与留档 |
| 工序编号 | 06 |
| 工序目的 | 将新发布包放入 dist\ 留档窗口，更早版本移入 archive\old-dist\，保证版本可追溯 |
| 输入件及辅助材料 | 新发布包 FirpeCleaner-Native-vNN.zip；dist\ 现有发布包（v17~v22）；archive\old-dist\（v14~v16） |
| 设备及工具 | 文件管理器 |
| 工序规则 | 归档窗口：dist\ 保留当前版本窗口（现为 v17~v22 共 6 个发布包），更早版本（v16 及更早）移入 archive\old-dist\；**历次发布包全部留档，禁止删除/覆盖** |
| 工艺过程步骤 | 1. 将新发布包 FirpeCleaner-Native-vNN.zip 放入 dist\。<br>2. 评估留档窗口：若新版本使 dist\ 超过 6 个发布包，将最旧的 1 个（如 v16）移入 archive\old-dist\。<br>3. 核对 archive\old-dist\ 既有留档（v14~v16）完整性。<br>4. 更新 dist\ 目录清单，记录当前窗口版本号列表。 |
| 检查点 | ☐ 新 zip 已放 dist\，dist\ 为连续版本窗口（当前 v17~v22 六个包）<br>☐ 移入 archive\old-dist\ 的旧版本 zip 完整（v14~v16）<br>☐ 无发布包被覆盖或删除 |

> **注意**：归档窗口不是固定 6 个的硬约束，而是"dist 保留当前版本窗口、更早版本留档"的管理惯例；无论窗口如何调整，**旧版本 zip 一律留档不删**。

## 7 版本登记

| 字段 | 内容 |
|---|---|
| 工序名称 | 版本登记 |
| 工序编号 | 07 |
| 工序目的 | 将新版本登记到要素字典与版本速查手册，保证文档体系与发布包三处版本信息一致 |
| 输入件及辅助材料 | 《00_要素字典.md》（当前版本 / 发布包名称 / 版本演进组）；《08_版本驱动速查手册.md》（版本清单 / 发布包名 / 归档说明）；dist\README.txt |
| 设备及工具 | Markdown 编辑器 / 文本编辑器 |
| 工序规则 | 一致性强制项：产品名称 / 当前版本 / 发布包名称三者必须同步更新（要素字典填写指南第 5 条）；版本演进组必须新增本次 vNN 变更条目；**不残留未填充的占位符** |
| 工艺过程步骤 | 1. 更新要素字典「当前版本」为 vNN、「发布包名称」为 FirpeCleaner-Native-vNN.zip（含体积）。<br>2. 在要素字典版本演进组新增「vNN 变更」条目，内容与 README.txt vNN 段一致。<br>3. 更新版本速查手册：版本清单表登记 vNN 关键变更与对应发布包名；归档说明同步 dist 窗口变化。<br>4. 三处交叉核对：要素字典 / 速查手册 / README.txt 的版本号一致。<br>5. 全文检索确认无未填充的占位符残留。 |
| 检查点 | ☐ 要素字典「当前版本 / 发布包名称 / 版本演进组」已同步更新<br>☐ 版本速查手册版本清单已登记 vNN 与对应发布包<br>☐ 要素字典 / 速查手册 / README.txt 三处版本号一致<br>☐ 全文无未填充的占位符残留 |

> **注意**：版本登记是文档体系一致性的收口工序，遗漏会导致彩页/白皮书/用户手册引用错误；要素字典是唯一事实源，登记以字典为纲。

---

## 8 关键过程和特殊过程识别

### 8.1 关键过程

| 工序 | 关键特性 | 控制方法 |
|---|---|---|
| 02 源码编译 | x86 / x64 双版本产物一致；编译无警告无错误 | build.ps1 失败即抛错：脚本头 $ErrorActionPreference = "Stop"；每次编译后检查 $LASTEXITCODE，非 0 立即 throw 中止；产物体积比对（32 位 ≈ 52KB / 64 位 ≈ 62KB）作为异常哨兵 |
| 05 打包 | 发布包结构完整性（两 exe + README + drivers\ 完整目录） | zip 条目清单核对（实测 10 条目）；drivers\ 目录与 md5 校验文件齐全方可进包 |

### 8.2 特殊过程

| 工序 | 特殊特性 | 参数范围 / 控制方法 |
|---|---|---|
| 03 驱动文件准备 | 驱动签名状态确认：ps3stor 为 WHQL 签名（CatalogFile ps3stor.cat）但**证书已过期**——pnputil 常规安装（自愈 L2/L3）预期失败 | 控制方法：六级自愈注入兜底——L4 注入 U盘\FirPE\Drivers（核心方案，重启 FirPE 生效，不走 pnputil 签名校验，可加载过期签名驱动）→ L5 bcdedit /store 改 U 盘 BCD 测试签名 → L6 裸 bcdedit testsigning（兜底）；单步子进程 60 秒超时 |
| 04 README.txt 更新 | 版本号一致性：头部版本号 / 发布包名 / 变更记录三者必须对齐 | 检查点强制比对；变更记录必须与源码行为一致（源码为最高数据来源优先级） |

> **说明**：驱动证书过期导致的 pnputil 安装失败属**预期行为**（/force 不绕过签名校验），不是发布缺陷；现场依赖 L4 注入重启生效，勿据此误判工具故障。

---

## 附录A 发布包结构清单

发布包 FirpeCleaner-Native-vNN.zip（以 v22 实测为例，共 10 个条目，体积约 0.97MB）：

```
FirpeCleaner-Native-v22.zip
├── FirpeCleaner32.exe          （53248 字节，x86 版）
├── FirpeCleaner64.exe          （63488 字节，x64 版）
├── README.txt                  （发布说明，头部版本号 v22，含 v15~v22 变更记录）
└── drivers\
    ├── ps3stor.inf             （驱动安装描述，Class=SCSIAdapter）
    ├── ps3stor.sys             （驱动二进制）
    ├── ps3stor.cat             （WHQL 签名目录文件，证书已过期）
    ├── ps3stor.pdb             （调试符号）
    ├── ps3stor.inf.md5         （inf 校验文件）
    ├── ps3stor.sys.md5         （sys 校验文件）
    └── ps3stor.cat.md5         （cat 校验文件）
```

要点：
- 无 fonts\ 目录（v15 起零字体打包）；drivers\ 目录不可删除（驱动自愈 L1 找 inf 的第一路径）。
- tools\Win2022\ 为驱动打包源目录（自愈流程 L1 探测的第二路径，与发布包 drivers\ 并列）。
- dist\ 留档窗口：v17~v22（6 个发布包）；archive\old-dist\ 留档：v14~v16。

## 附录B md5 核对命令示例

PowerShell 生成/核对 md5（Windows 下与 dist 实测格式一致，33 字节 = 32 位哈希 + 换行）：

```powershell
# 在 dist\drivers 目录下生成 md5 校验文件（内容为 32 位小写哈希）
Get-FileHash .\ps3stor.inf  -Algorithm MD5 | Select-Object -ExpandProperty Hash | Set-Content .\ps3stor.inf.md5
Get-FileHash .\ps3stor.sys  -Algorithm MD5 | Select-Object -ExpandProperty Hash | Set-Content .\ps3stor.sys.md5
Get-FileHash .\ps3stor.cat  -Algorithm MD5 | Select-Object -ExpandProperty Hash | Set-Content .\ps3stor.cat.md5

# 核对：比对当前文件哈希与 .md5 内容是否一致
(Get-FileHash .\ps3stor.inf -Algorithm MD5).Hash -eq (Get-Content .\ps3stor.inf.md5)
(Get-FileHash .\ps3stor.sys -Algorithm MD5).Hash -eq (Get-Content .\ps3stor.sys.md5)
(Get-FileHash .\ps3stor.cat -Algorithm MD5).Hash -eq (Get-Content .\ps3stor.cat.md5)
```

输出 True 表示一致；任一 False 表示文件损坏或来源错误，禁止进入打包工序。注：ps3stor.pdb 不带 md5，与发布包实测一致。

---

## 一致性检查清单（发布前必查）

- [ ] 工序与 build.ps1 实际行为一致：sources 列表（main.c/disks.c/diskpart.c/driver.c）、defs（comctl32.def/advapi32.def/gdi32.def）、-mwindows 参数、x86/x64 双产物输出 dist\、$ErrorActionPreference="Stop" 失败即抛错、不嵌入 comctl32 v6 manifest（embedman.c 保留但 v15 起不使用）——以上与 build.ps1 源码逐项核对
- [ ] 发布包结构与 dist 实测一致：v22 zip 实测 10 条目（FirpeCleaner32.exe / FirpeCleaner64.exe / README.txt / drivers\ 7 文件），exe 体积 52KB / 62KB，zip 约 0.97MB；drivers\ 四驱动文件 + 三个 .md5 与 tools\Win2022\ 同源
- [ ] 版本登记与 README / 速查手册同步：要素字典（当前版本 / 发布包名称 / 版本演进组）、08_版本驱动速查手册（版本清单 / 归档说明）、dist\README.txt（头部版本号 / vNN 变更记录）三处版本号一致
- [ ] 修改记录表与历次升版一致（本表为唯一升版入口，升版需三签）
- [ ] 全部构建发布参数值取自《00_要素字典.md》，无未填充的占位符残留

## 版本与编号规则

- 文件名：`05_构建发布流程SOP.md`（按产品线维护）
- 编号：`QBD-CB-SW-SOP-YYYYMMDD-序号`（如 QBD-CB-SW-SOP-20261201-001）
- 版本管理：C 部修改记录表是唯一升版入口；升版需"拟制/审核/批准"三签
- 更新频率：随发布包升级更新；每次升版执行工序 7 版本登记并刷新一致性检查清单

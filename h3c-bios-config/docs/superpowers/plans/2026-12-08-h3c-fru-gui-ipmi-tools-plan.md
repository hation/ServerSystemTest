# H3C-FRU-Gui v1.1.1 实现计划（ipmitool 打包 + 自动选择 + IPMI 凭据回退）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development（已由用户固定）。步骤用 `- [ ]` 跟踪。

**Goal:** 把 ipmitool（Sugon 定制版 + 4 DLL）打包进部署包 tools/；GUI IPMI 配置区隐藏用户名/密码框（脚本回退 Redfish 凭据）；ipmitool 路径留空自动选本工具目录。

**Architecture:** 纯增量。脚本侧（H3C-IpmiFru.ps1 / H3C-FRU.ps1 / lib）**不动**（已支持包内 tools 与凭据回退）；只改打包脚本、GUI XAML/code-behind、VERSION、手册。

**Tech Stack:** PowerShell 5.1（pack-gui.ps1）+ .NET 8 WPF（GUI）。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-08-h3c-fru-gui-ipmi-tools-design.md`

## Global Constraints

- 脚本业务逻辑零改动：H3C-IpmiFru.ps1 / H3C-FRU.ps1 / H3C-Redfish-Lib.ps1 / FruArgsBuilder.cs / IpmiOptionsStore.cs 不动。
- 二进制不入 git：tools 只打包不提交。
- IpmiToolsSource 默认 `C:\Users\ganxin01\Documents\trae-work\debug_tool\Fru_tools`，参数可覆盖；ipmitool.exe 缺失则**中止打包**并提示。
- 部署包 = exe + scripts/(5 ps1) + tools/(ipmitool.exe + cygwin1.dll + cygcrypto-1.0.0.dll + cyggcc_s-1.dll + cygz.dll)。
- GUI 隐藏 IpmiUserBox/IpmiPassBox；IpmiOptions.User/Pass 恒 null；ipmitool 路径框保留（留空自动）。
- VERSION 1.1.0 → 1.1.1。
- 双 zip 内容一致；zip 校验清单加 `tools\ipmitool.exe`。
- XAML 无硬编码颜色；提示文案与规格一致。
- 提交纪律：只 add 本任务文件，不卷入其他会话未提交改动（scripts/tests 下并发内容）。

## Review Focus

- ipmitool.exe 缺失时 pack-gui.ps1 中止并给出明确提示，不静默产出缺工具的包（Task 1）。
- 隐藏 IPMI 凭据框后，GUI 不把空 User/Pass 传给脚本（脚本回退 HDM 凭据；FruArgsBuilder.IpmiArgs 已处理 null 省略）（Task 2）。
- 打包后 `tools\ipmitool.exe` 存在于部署目录，脚本 Resolve-IpmiToolPath 包内 tools 分支能命中（Task 1 验收）。
- 删除 IpmiUserBox/IpmiPassBox 后无残留引用导致编译错误（Task 2 build 0 错误）。

---
### Task 1: pack-gui.ps1 加 tools 段 + VERSION 1.1.1

**Files:**
- Modify: `h3c-bios-config/gui/pack-gui.ps1`
- Modify: `h3c-bios-config/gui/VERSION`

**Interfaces:**
- Consumes: 打包源 `C:\Users\ganxin01\Documents\trae-work\debug_tool\Fru_tools\ipmitool.exe` + 4 DLL
- Produces: 包内 `tools/ipmitool.exe` + 4 DLL；zip 校验清单含 `tools\ipmitool.exe`；VERSION=1.1.1

- [ ] **Step 1: 改 pack-gui.ps1**
  param 加 `[string]$IpmiToolsSource`（默认 `C:\Users\ganxin01\Documents\trae-work\debug_tool\Fru_tools`）；组包段新增 tools 拷贝（校验 `$IpmiToolsSource\ipmitool.exe` 存在，缺失 throw 中止）；`$scriptFiles` 与 zip 必备文件校验清单加 `tools\ipmitool.exe`；组包统计文案 "5 个 ps1" → "5 个 ps1 + tools"。
- [ ] **Step 2: 改 VERSION** 1.1.0 → 1.1.1
- [ ] **Step 3: 运行打包验证**
  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File pack-gui.ps1`（cwd=h3c-bios-config/gui）
  Expected: 双 zip 生成、内容一致、含 tools\ipmitool.exe + 4 DLL、exe + scripts 5 ps1
- [ ] **Step 4: Commit**
  ```bash
  git add h3c-bios-config/gui/pack-gui.ps1 h3c-bios-config/gui/VERSION
  git commit -m "feat(fru-gui-v1.1.1): bundle ipmitool + cygwin dlls into deploy tools/"
  ```

---
### Task 2: GUI 隐藏 IPMI 凭据框 + 提示文案

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml`
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`

**Interfaces:**
- Consumes: v1.1 既有 IPMI 配置区（IpmiToolBox/IpmiUserBox/IpmiPassBox/IpmiPortBox/EnableIpmiCheck）
- Produces: 配置区仅剩 启用开关/ipmitool 路径(留空自动+提示)/端口；TryCollectConnection 中 IpmiOptions.User/Pass 恒 null

- [ ] **Step 1: 改 XAML** 删除 IpmiUserBox/IpmiPassBox 及"IPMI 用户名/IPMI 密码"标签；ipmitool 路径标签改 "ipmitool（留空自动选择本工具目录 tools\ipmitool.exe）"
- [ ] **Step 2: 改 code-behind** TryCollectConnection 中 IpmiOptions 构造去掉 User/Pass 取值（恒 null）；删除对 IpmiUserBox/IpmiPassBox 的引用
- [ ] **Step 3: 验证**
  Run: `dotnet build gui/H3CFruGui.sln -c Release` → 0 错误；`dotnet test ... -c Release` → 全绿（IpmiArgs 单测不破坏）
- [ ] **Step 4: Commit**
  ```bash
  git add h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs
  git commit -m "feat(fru-gui-v1.1.1): hide ipmi credential inputs, fall back to hdm credentials"
  ```

---
### Task 3: 手册同步 + 重打部署 + 整体验证

**Files:**
- Modify: `h3c-bios-config/docs/使用手册-命令版.md`（IPMI 小节）
- Create: `h3c-bios-config/dist/h3c-fru-gui.zip`、`h3c-fru-gui-v1.1.1.zip`

**Interfaces:**
- Consumes: Task 1-2 产物
- Produces: 手册更新；部署包重打并部署到 C:\h3c-fru-gui

- [ ] **Step 1: 手册更新** IPMI 小节：tools 打包、留空自动选择本工具目录、IPMI 凭据与 Redfish 一致
- [ ] **Step 2: 重打 + 部署**
  Run: pack-gui.ps1 → 解压到 C:\h3c-fru-gui（替换 exe+scripts+tools，保留 out/backups）
  Expected: C:\h3c-fru-gui\tools\ipmitool.exe 存在
- [ ] **Step 3: 整体验证** build 0 错误 + test 全绿 + zip 校验 + 脚本级 Show 连 HDM（tools 内 ipmitool 被自动选中）
- [ ] **Step 4: Commit**
  ```bash
  git add h3c-bios-config/docs/使用手册-命令版.md
  git commit -m "docs(fru-gui-v1.1.1): ipmi tools bundling, auto-select, credential fallback"
  ```

---
## 执行说明

- 逐任务：新 implementer 实现 → 新 reviewer 复查，fix loop ≤5 轮。
- 结尾整支复查（重点：pack 中止逻辑、IpmiOptions null、无残留引用、手册一致性）。
- 实机项（IPMI 通道自动启用、非 asset_tag 写入）脚本/人工验证，如实标注。

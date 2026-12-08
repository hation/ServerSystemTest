# H3C-FRU-Gui 设计文档（v1.1.1：ipmitool 打包 + 自动选择 + IPMI 凭据回退）

> 日期：2026-12-08
> 主题：把 ipmitool 工具打包进部署包；GUI 自动选用本工具目录下 ipmitool；IPMI 账号密码与 Redfish 一致（隐藏 GUI 凭据框）
> 前置：v1.1 已交付（登录状态记忆 + BMC 自动嗅探）
> 流程：tool-gui-builder + superpowers 工作流

---

## 1. 意图与背景（Why）

现场运维反馈三个问题：
1. **ipmitool 没进部署包**：真实 ipmitool 在开发机 `debug_tool\Fru_tools\ipmitool.exe`（Sugon 定制版 1.8.18.1，Cygwin 版，依赖 4 个 DLL），部署包 `C:\h3c-fru-gui` 里没有，目标机没有工具就改不了非 asset_tag 字段。
2. **GUI 应自动选择本工具目录的 ipmitool**：脚本侧 `Resolve-IpmiToolPath` 已支持"包内 `tools\ipmitool.exe`"（查找顺序：显式参数 → `H3C_IPMITOOL` → 包内 tools → PATH → HOME），只要放进包内 tools 即自动选中，无需手动填路径。
3. **IPMI 账号密码应与 Redfish 一致**：脚本侧 [H3C-FRU.ps1:223-226] 已回退（`IpmiUser`/`IpmiPass` 缺省时用 HDM 账号密码），GUI 无需也无需让用户额外输入。

## 2. 目标 / 非目标 / 反目标

**目标**
- pack-gui.ps1 新增 tools 段：从源目录（默认本机 `debug_tool\Fru_tools`，可参数覆盖）拷贝 `ipmitool.exe` + 4 个 DLL（cygwin1.dll/cygcrypto-1.0.0.dll/cyggcc_s-1.dll/cygz.dll）到包内 `h3c-fru-gui/tools/`；zip 校验清单加 `tools\ipmitool.exe`。
- GUI IPMI 配置区：**隐藏 IPMI 用户名/密码输入框**（IpmiUserBox/IpmiPassBox）；ipmitool 路径框保留（留空 = 自动选本工具目录，加提示文案）；端口保留。
- GUI 传给脚本的 IpmiOptions 中 User/Pass 恒为 null（脚本回退 HDM 凭据）。
- 文档同步（手册 IPMI 小节）。

**非目标**
- 不重写脚本业务逻辑（H3C-IpmiFru.ps1 / H3C-FRU.ps1 / lib 不动）。
- 二进制不入 git（只打包，不提交）。
- 不做 ipmitool 路径记忆/历史（保持留空自动）。

**反目标**
- 不把 IPMI 密码写进明文/日志/cmdlog（脚本已打码，GUI 不再取该框）。
- 不破坏 v1.1 已有功能（扫描/清除/留空免密）。

## 3. 约束

- 部署包 = exe + scripts/ + tools/（新增）；tools 只含 ipmitool 及依赖 DLL。
- pack-gui.ps1 源目录参数：`-IpmiToolsSource <path>`（默认 `C:\Users\ganxin01\Documents\trae-work\debug_tool\Fru_tools`）；拷贝前校验 `ipmitool.exe` 存在，缺失则警告不阻断（或中止——决定：**缺失中止并提示**，因为 IPMI 写入通道依赖它）。
- GUI XAML 删除 IpmiUserBox/IpmiPassBox；MainWindow.xaml.cs 的 TryCollectConnection 中 IpmiOptions 构造去掉 User/Pass 赋值（恒 null）。
- IpmiOptions record 保留 User/Pass 字段（FruArgsBuilder.IpmiArgs 已处理 null 省略；单测兼容）。
- 版本：VERSION 1.1.0 → 1.1.1（打补丁号，功能小改）。
- 重新打包 + 部署到 C:\h3c-fru-gui + 脚本级验证。

## 4. 目录结构（增量）

```
h3c-fru-gui/                      # 部署包（pack-gui.ps1 产出）
├── H3C-FRU-Gui.exe
├── scripts/                      # 5 个 ps1（既有）
├── tools/                        # 新增
│   ├── ipmitool.exe              # Sugon 定制版
│   ├── cygwin1.dll
│   ├── cygcrypto-1.0.0.dll
│   ├── cyggcc_s-1.dll
│   └── cygz.dll
├── backups/  out/                # 运行时建
```

## 5. 改动清单

| 文件 | 改动 |
|---|---|
| `gui/pack-gui.ps1` | 新增 tools 段（拷贝 ipmitool+DLL，源目录参数化）；zip 校验清单加 `tools\ipmitool.exe`；组包统计 "5 ps1" → "5 ps1 + tools" |
| `gui/VERSION` | 1.1.0 → 1.1.1 |
| `gui/src/H3CFruGui/MainWindow.xaml` | IPMI 卡删除 IpmiUserBox/IpmiPassBox 及对应标签；ipmitool 路径标签加提示（"留空自动选择本工具目录 tools\ipmitool.exe"） |
| `gui/src/H3CFruGui/MainWindow.xaml.cs` | TryCollectConnection 中 IpmiOptions 构造 User/Pass 恒 null（删除从 IpmiUserBox/IpmiPassBox 读取） |
| `docs/使用手册-命令版.md` | IPMI 小节更新（tools 打包、留空自动、凭据一致） |

**不改**：H3C-IpmiFru.ps1 / H3C-FRU.ps1 / H3C-Redfish-Lib.ps1 / FruArgsBuilder.cs / IpmiOptionsStore.cs（脚本与 Core 已支持，GUI 只去掉多余输入）。

## 6. 验收

**自动化**：
- `dotnet build` 0 错误；`dotnet test` 全绿（FruArgsBuilder.IpmiArgs 单测不破坏）。
- pack-gui.ps1 重打：双 zip 内容一致、含 `tools\ipmitool.exe` + 4 DLL。
- 脚本级验证：`H3C-Discover`/`H3C-FRU` 契约测试全过（若端口空闲）。

**实机（待人工/脚本）**：
- 部署后 GUI 连接 10.0.0.12 → IPMI 通道自动启用（tools 内 ipmitool 被选中，日志显示"已启用 IPMI FRU 写入通道"）。
- IPMI 账号密码与 Redfish 一致（无需额外输入）。
- 修改非 asset_tag 字段（中科可控设备）成功。

## 7. 依赖与参考

- `C:\Users\ganxin01\Documents\trae-work\debug_tool\Fru_tools\ipmitool.exe`（+4 DLL）——打包源，不入 git。
- `scripts/H3C-IpmiFru.ps1:66-92`（Resolve-IpmiToolPath 已支持包内 tools）。
- `scripts/H3C-FRU.ps1:223-226`（IPMI 凭据回退 Redfish）。

# H3C-FRU-Gui 设计文档（IPMI 通道扩展为通用兜底）

> 日期：2026-12-08
> 主题：IPMI FRU 写入通道从「仅中科可控 Xorcore」扩展为「所有现有 FRU 修改通道不可用的机器」的通用兜底
> 前置：v1.1.2 已交付（备份命名改 SN）
> 流程：tool-gui-builder + superpowers 工作流

---

## 1. 意图与背景（Why）

现场反馈与核实：ipmitool 的 `fru edit` 是 IPMI 标准能力（IPMI 规范定义 FRU 存储命令），Dell / HPE Cray / Supermicro / openUBMC 等均有官方文档使用 `fru edit 0 field <section> <index> <string>` 改 FRU，**几乎所有制式服务器 BMC 都支持**。但本工具当前把 IPMI 写入通道限定在 `BmcVendor -eq 'Xorcore'`（中科可控）。

由此两类机器的场景未被覆盖：
- **网页登录失败 + `/api/fru` 404 + FruInfo 结构不可用**的机器（如某些 H3C 旧固件 / 未知品牌设备）——现在直接报错退出，但这些机器通常支持 IPMI FRU 写入；
- **RedfishBmc 模式（仅 asset_tag 可写）**的机器——Xorcore 已走 IPMI，但同形态的非中科可控设备（vendor=Unknown 且走 FruInfo 回退）无法启用。

目标：**「现有 FRU 修改通道改不了」→ 走 IPMI 兜底**；纯 IPMI 数据源可独立读（12 字段）与写，替代失败的 Web/Redfish 通道。

## 2. 目标 / 非目标 / 反目标

**目标**
- IPMI 启用条件从 `BmcVendor -eq 'Xorcore'` 改为按能力判定：`FruAuthMode -eq 'RedfishBmc'`（仅 asset_tag 可写）**或** `Connect-FruSession` 失败（无可用 FRU 会话通道）时，尝试初始化 IPMI。
- `Connect-FruSession` 失败不再直接 exit 1：捕获错误 → 尝试 IPMI 兜底，成功则用纯 IPMI 数据源继续（Show 读 12 字段、Set 走 `Set-FruInfoIpmi`）；兜底失败则抛回原错误，行为与现状一致。
- H3C Legacy（Web/Redfish 模式，能改全部 13 字段）**保持现路径**，不启用 IPMI。
- `Get-FruInfo` 增加纯 IPMI 分支：`FruWriteMode='Ipmi'` 且 `FruAuthMode` 非 `RedfishBmc` 时，由 `Merge-IpmiFruValues -Fru $null` 构造 12 字段数据源（device id=0/name='System'，configuration_model 置空）。
- 文案泛化：「仅中科可控设备…」→ 通用表述。
- 文档同步（命令版 / 详细讲解版）；版本 1.1.2 → **1.2.0**（新增功能，次版本号+1）；重打双 zip；部署 C:\h3c-fru-gui。

**非目标**
- 不改 H3C Legacy 的 Web/Redfish 修改路径（能改 13 字段就不启用 IPMI）。
- 不重写 `Set-FruInfoIpmi` / 备份 / 镜像恢复业务核心（这些已与 Redfish 无关，直接复用）。
- 不为 IPMI 增加新字段能力（configuration_model 在 IPMI 模式下仍只读，12 字段）。

**反目标**
- 不把「凭据/网络问题」（`Connect-HDM` 失败）误兜底成 IPMI——IPMI 用同一凭据，同样会失败，兜底无收益且拖慢无密码/离线契约测试。兜底范围仅限 `Connect-FruSession` 失败（设备可达但 FRU 通道不可用）。
- 不破坏契约：不带 `-NoIpmi` 时 H3C Web 机器行为与 v1.1.2 完全一致。

## 3. 约束

- 脚本侧：`H3C-FRU.ps1`（主流程 IPMI 启用点与失败兜底）、`H3C-Redfish-Lib.ps1`（`Get-FruInfo` 纯 IPMI 分支、`Connect-FruSession` 失败语义不变——仍 throw，由主流程捕获）。
- 兜底判定：`-not $NoIpmi` 时，`FruAuthMode -eq 'RedfishBmc'` 或 `Connect-FruSession` 抛错 → 尝试 `Initialize-IpmiFruSession`；成功置 `FruWriteMode='Ipmi'`；失败且原会话错误存在 → `throw` 原错误。
- `Get-FruInfo` 纯 IPMI 分支：`if ($script:FruWriteMode -eq 'Ipmi' -and $script:FruAuthMode -ne 'RedfishBmc')` → `Merge-IpmiFruValues -Fru $null`（该函数对 $Fru=$null 已能构造 device id=0/name='System'/cfg=''，无需新函数）。
- GUI 侧**零改动**：修改页可编辑字段集由 `result.writable` 驱动，而 writable 由 `FruWriteMode` 决定（`Get-FruWritableKeys` 已支持 Ipmi→12 键）；GUI 恢复页 `ipmi.Enabled` 检查语义不变。
- 版本：VERSION 1.1.2 → 1.2.0；重打双 zip；部署到 C:\h3c-fru-gui。
- 提交纪律：只 add 本任务文件，不卷入并发会话改动。

## 4. 目录结构（增量，无新文件）

```
h3c-bios-config/
├── scripts/H3C-FRU.ps1              # 主流程：IPMI 启用条件改能力判定 + 会话失败兜底
├── scripts/H3C-Redfish-Lib.ps1      # Get-FruInfo 纯 IPMI 分支（约 L2370-2394）
├── gui/VERSION                      # 1.2.0
├── docs/使用手册-命令版.md           # 「仅中科可控」表述泛化
├── docs/使用手册-详细讲解版.md       # 同上
└── tests/test-fru-ipmi.ps1          # 新增 BmcMalformed 兜底用例 + 无 ipmitool 保持报错用例
```

## 5. 脚本侧改动

### 5.1 H3C-FRU.ps1 主流程（约 L209-249）

- `Connect-FruSession`（L212）包 try/catch：
  - 成功 → `$mode` 照常，品牌提示照常；
  - 失败 → 记录 `$sessionError = $_.Exception.Message`，不立即退出。
- IPMI 启用条件（L230）从 `$script:BmcVendor -eq 'Xorcore' -and -not $NoIpmi` 改为：
  ```
  $needIpmi = (-not $NoIpmi) -and (
      $script:FruAuthMode -eq 'RedfishBmc'       # 仅资产标签可写 → 扩 IPMI
      -or $null -ne $sessionError                 # FRU 会话失败 → IPMI 兜底
  )
  if ($needIpmi) { …现有初始化逻辑（Resolve-IpmiToolPath → Initialize-IpmiFruSession）… }
  ```
- 初始化成功后 `FruWriteMode='Ipmi'`（`Initialize-IpmiFruSession` 内部已置）；初始化失败且 `$sessionError` 非空 → `throw $sessionError`（保持原报错）；失败但 `RedfishBmc` 无会话错误 → 保持现状（只读降级展示 asset_tag）。
- `-RestoreImage` 报错文案（L255）：`'未启用 IPMI 写入通道，无法执行 -RestoreImage（仅中科可控设备且找到 ipmitool 时可用）'` → `'未启用 IPMI 写入通道，无法执行 -RestoreImage（需要找到 ipmitool 且设备支持 IPMI）'`。
- 只读限制提示（约 L381-390）：`FruAuthMode -eq 'RedfishBmc' -and FruWriteMode -ne 'Ipmi'` 分支的 Xorcore 提示改为通用：「该设备仅支持修改资产标签（asset_tag）；如需修改其它字段，请用 -IpmiTool 指定 ipmitool.exe（设备需支持 IPMI）」。
- result.json 的 mode：`New-FruResultBody` 中，纯 IPMI 兜底时 `FruAuthMode` 为 null，可显示 `'Ipmi'`（`if ($script:FruWriteMode -eq 'Ipmi' -and -not $script:FruAuthMode) { $mode = 'Ipmi' }`）——GUI 不依赖，仅展示更清晰。

### 5.2 H3C-Redfish-Lib.ps1 `Get-FruInfo`（约 L2370-2394）

在函数开头增加纯 IPMI 分支：
```powershell
if ($script:FruWriteMode -eq 'Ipmi' -and $script:FruAuthMode -ne 'RedfishBmc') {
    $one = Merge-IpmiFruValues -Fru $null   # 纯 IPMI：EEPROM 12 字段 + device id=0/name='System'/cfg=''
    if ($DeviceId -ge 0 -and $DeviceId -ne 0) { throw "未找到设备 ID 为 $DeviceId 的 FRU" }
    return $one
}
```
（`Merge-IpmiFruValues` 对 `$Fru=$null` 已兜底默认值，见 H3C-IpmiFru.ps1 L392-397，无需新函数。）

### 5.3 不动
- `H3C-IpmiFru.ps1`：`Set-FruInfoIpmi` / `Backup-IpmiFruImage` / `Restore-IpmiFruImage` / `Get-FruWritableKeys` 均与 Redfish 无关，直接复用。
- `Connect-FruSession` / `Connect-FruSessionLegacy` 失败语义不变（仍 throw），由主流程捕获兜底。

## 6. GUI 侧

**零改动**。`FruArgsBuilder` / `MainWindow` / `ResultParser` 均不依赖 vendor；可编辑字段集由 `result.writable` 驱动（`MainWindow.xaml.cs` RenderFields 用 `result.Writable` 构建）。恢复页镜像恢复的 `ipmi.Enabled` 勾选检查语义不变。

## 7. 测试

**自动化**：
- `dotnet build` 0 错误；`dotnet test` 全绿（GUI 零改动，应无新增单测；跑一遍确认无回归）。
- `tests/test-fru-ipmi.ps1` 新增用例：
  1. **BmcMalformed（无可用 FRU 会话）+ mock ipmitool → IPMI 兜底成功**：`Start-Mock -FruGen BmcMalformed` + `MOCK_IPMI_STATE`，`-Action Show` 输出 12 字段、`result.writable` 12 键、mode 显示 Ipmi；`-Action Set -Set product_name=...` 走 IPMI 写成功。
  2. **BmcMalformed + 无 ipmitool（-NoIpmi 或 Resolve 失败）→ 保持原报错 exit 1**，输出含原 FRU 会话错误。
  3. 回归：现有 Bmc（Xorcore）用例、Legacy（Web）用例保持通过——确认 H3C Web 不启用 IPMI、Xorcore 行为不变。
- `tests/test-fru-contract.ps1` 回归通过（契约行为不变）。
- `tests/test-session-cache-script.ps1` 回归（端口空闲则全绿）。
- pack-gui.ps1 重打：双 zip 内容一致、VERSION 1.2.0。

**实机（如实标注）**：H3C 旧固件（网页登录失败）/未知品牌机器的 IPMI 兜底读写；Xorcore 行为不变；H3C Legacy Web 修改不变。

## 8. 依赖与参考

- `scripts/H3C-FRU.ps1`（主流程 L201-249 区域；只读限制提示 L381-390；RestoreImage 文案 L255）
- `scripts/H3C-Redfish-Lib.ps1`（`Get-FruInfo` L2370-2394；`Get-FruWritableKeys` L2273-2279；`Connect-FruSession` L2200-2228）
- `scripts/H3C-IpmiFru.ps1`（`Initialize-IpmiFruSession` L358-385；`Merge-IpmiFruValues` L389-420；`Set-FruInfoIpmi` L446+）
- `tests/Mock-Redfish-Server.ps1`（`FruGen` 枚举：`BmcMalformed`=FruInfo 200 但结构不可用 → 会话失败，适配兜底测试）
- `tests/mock-ipmitool.ps1`（`fru print/read/write/edit` 有状态模拟）
- 核实依据：Dell/HPE/Supermicro/openUBMC 官方文档 `fru edit` 用法（见对话内 Sources）

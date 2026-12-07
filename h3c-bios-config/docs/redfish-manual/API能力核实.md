# API 能力核实报告（哪些操作 API 不能做 + 正确调用方法）

> **证据口径**：以本项目真机实测契约（`scripts/H3C-Redfish-Lib.ps1`、`H3C-Apply-All.ps1`、`H3C-CheckAll.ps1`、`H3C-SetBmcDhcp.ps1`、`bios-targets.json`）+ 6W104 Redfish 参考手册文字版 + 6W116 BIOS 用户指南文字版为准，不连真机重新验证。
>
> **标注规则**：
> - 【实测】＝本项目真机验证过的契约（脚本逻辑 / 现场 400 记录）。
> - 【待核实（需机房验证）】＝有 6W104/6W116 文档依据或可推断，但本项目未直接实测。
> - **API 做不了**＝6W104 无对应资源/字段，明确给出替代路径（HDM Web / BIOS 设置界面）。
>
> **适用对象**：H3C UniServer R4930 G5（HDM G5，Redfish v1）；示例 IP `192.168.18.18` 与密码 `PASS` 为占位符。
> **curl 统一形态**：`curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X <METHOD> -d '<body>' https://192.168.18.18/redfish/v1/...`（Session 方式把 `-u` 换成 `-H "X-Auth-Token: <token>"`）。

---

## 一、总体结论

**能用 API 完成**（正确调法见下表）：HDM 账号改密与创建/删除、密码复杂度开关（探测式，字段名按固件版本变体）、IPMI / iKVM 服务开关、BIOS 属性修改（重启生效）、BootOrder1~4 启动项、BMC 网口 DHCP 切换、服务器电源操作、BIOS 密码修改（文档依据）。

**API 做不了、只能走替代路径**：
1. **iKVM License 激活状态查询**——6W104 无 License 资源（仅 `KVMIP.ProtocolEnabled` 服务使能），只能 **HDM Web 许可管理** 查看。
2. **单独把某个 USB 设备指定为启动项**——BootOrder1~4 允许值无独立 "USB" 项（USB 归入 Hard Disk 类），Hard Disk 类内的子项排序只能 **BIOS 设置界面**（6W116 2.10 设置服务器启动顺序）调整。
3. **factory_default_configuration_accounts 的"完整性"确认**——6W104 无该资源，API 只能组合读取（账号启用 + IPMI 开 + SOL 开），最终确认需 **HDM Web**。

**修改密码的正确 / 错误做法**（用户原始诉求第 3 点）：
- **HDM 账号密码**：`PATCH /redfish/v1/AccountService/Accounts/{id}`，body **必须同时带 `Password` + `RoleId`**；只带 `Password` → 400 PropertyMissing（【实测】）。
- **HDM 账号创建**：`POST /redfish/v1/AccountService/Accounts`，body 必须带 `Locked=false` + `Enabled=true`；缺 `Locked` → 400 PropertyValueTypeError（【实测】）。
- **BIOS 密码 ≠ HDM 账号密码**：BIOS 密码走独立接口 `Bios.ChangePassword`（见下表第 10 项），不要拿它当 HDM 账号密码用。

---

## 二、结论表

| # | 配置项 | API 能做？ | 正确调法（curl / 脚本片段） | 仅 GUI 说明 / 备注 |
|---| --- | --- | --- | --- |
| 1 | **HDM 账号改密（重置密码）** | ✅ 是（【实测】） | `PATCH /redfish/v1/AccountService/Accounts/{id}`，body **必带 `Password` + `RoleId`**：<br>`curl ... -X PATCH -d '{"Password":"NewPass@_","RoleId":"Administrator"}' https://192.168.18.18/redfish/v1/AccountService/Accounts/2`<br>**错误做法**：只带 `Password` → HTTP 400 PropertyMissing（缺 RoleId，【实测】）。`RoleId` 保持原角色即可（脚本 `Ensure-Account` 的 reset 分支先读原 RoleId 再 PATCH）。 | 密码最长 20 位；改密前按策略最小长度预校验（`MinPasswordLength`，缺省回退 8）。Basic 模式下 admin 改密成功后需立即用新密码重连，否则后续请求 401（脚本第 7a 步）。 |
| 2 | **HDM 账号创建** | ✅ 是（【实测】） | `POST /redfish/v1/AccountService/Accounts`，body **必带 `Locked=false` + `Enabled=true`**：<br>`curl ... -X POST -d '{"UserName":"taobao","Password":"Passw0rd@_","RoleId":"Administrator","Locked":false,"Enabled":true}' https://192.168.18.18/redfish/v1/AccountService/Accounts`<br>**错误做法**：缺 `Locked` → 400 PropertyValueTypeError（【实测】）；Locked 目前仅支持 false。 | 成功返回 201。角色取值：Administrator / Operator / User / None / CustomRole1~5。非 admin 用户只能查/改自身。删除账号用 `DELETE .../Accounts/{id}`（200，AccountRemoved）。 |
| 3 | **密码复杂度策略开关** | ⚠️ 部分（探测式，【实测】探测逻辑 + 6W104 标准路径） | 标准路径（6W104 4.5.1/4.5.2 官方样例）：<br>`PATCH /redfish/v1/AccountService`，body `{"Oem":{"Public":{"PassWordRule":{"PasswordComplexityCheckEnabled":false}}}}`<br>实测脚本（`Disable-PasswordComplexity`）按候选顺序探测可写字段并 PATCH：字段名变体 `Enabled / RequireComplexity / PasswordComplexityCheck / ComplexityEnabled / EnableComplexity / PasswordComplexityEnabled / PasswordStrengthCheck / PasswordPolicyEnabled`，位置可能是 AccountService 响应内的 Oem.Public/Oem.H3C、顶层布尔、内嵌 PasswordPolicy 对象、或独立 `/AccountService/PasswordPolicy` 资源。 | **全部候选不可用（GET 404 或 PATCH 400/403/405）→ 仅 HDM Web 手动关闭**：HDM Web → 设置/安全 → 密码策略 → 复杂度校验（脚本提示路径）。**哪一版固件对应哪个字段名，待核实（需机房验证）**；同一套脚本按现场固件探测即可。 |
| 4 | **IPMI 协议开关（IPMI LAN 访问）** | ✅ 是（【实测】） | `PATCH /redfish/v1/Managers/1/NetworkProtocol`，body 单服务：`{"IPMI":{"ProtocolEnabled":true}}`（脚本 7c 步，先 GET 现状、非 Enabled 才 PATCH）。 | 6W104 约定：每次 PATCH 只修改一个服务。IPMI 端口指非安全端口（623）。HDM Web 对应"访问设置 → IPMI/DCMI"。 |
| 5a | **iKVM 服务开关** | ✅ 是（【实测】） | `PATCH /redfish/v1/Managers/1/NetworkProtocol`，body：`{"KVMIP":{"ProtocolEnabled":true}}`。 | HDM Web 对应"远程服务 → 服务设置"。 |
| 5b | **iKVM License 激活状态** | ❌ 否（API 查不了） | —— 无可用端点：6W104 全手册无 License 资源，`NetworkProtocol` 只有 `KVMIP.ProtocolEnabled`（服务使能），**不代表 License 已激活**。 | **仅 HDM Web 许可管理**查看。核对脚本将 License 激活列为"需确认/另查（HDM Web 许可管理）"。 |
| 6 | **factory_default_configuration_accounts（出厂默认账号配置）** | ⚠️ 部分（组合判定，无单一资源） | 6W104 **无该资源/字段**（全文检索零命中）。API 只能组合读取三项：① 账号启用＝`GET /redfish/v1/AccountService/Accounts` 成员的 `Enabled=true`；② IPMI LAN 开＝`NetworkProtocol.IPMI.ProtocolEnabled=true`；③ SOL 开＝`Bios.Attributes.ConsoleRedirection=Enabled`。核对脚本按此三项组合判定。 | **完整性（是否真是"出厂默认账号配置"状态）需 HDM Web 确认，待核实（需机房验证）**——API 无单一"恢复出厂账号"或"查询出厂配置状态"端点。 |
| 7 | **BIOS 属性修改** | ✅ 是（【实测】） | `PATCH /redfish/v1/Systems/1/Bios/Settings`，body：`{"Attributes":{"<字段名>":"<值>"}}`（可一次多字段；字段名取 `GET /redfish/v1/Systems/1/Bios` 的 `Attributes` 键）。例：<br>`curl ... -X PATCH -d '{"Attributes":{"IOMMU":"Enabled","TerminalType":"VT100"}}' https://192.168.18.18/redfish/v1/Systems/1/Bios/Settings` | **待生效（Pending），重启才生效**；用 `GET /Systems/1/Bios/Settings` 核对待生效值、重启后 `GET /Systems/1/Bios` 核对生效值（脚本 `New-BiosPlan`/`Get-Verdict` 语义）。允许值查注册表 `GET /Registries/BiosAttributeRegistryH65.5.97.json`（`AttributeName` + `Value[].ValueName`，如 Memoryinterleavingsize 允许值含带空格的 "2 KB"）。**不在 Attributes 内的项不能 PATCH**（见第 8 项）。 |
| 8 | **BootOrder 启动项（含 USB）** | ⚠️ 部分：BootOrder1~4 可 PATCH；**单独指定 USB 启动项 = API 做不了** | `PATCH /Systems/1/Bios/Settings`，body `{"Attributes":{"BootOrder1":"Hard Disk","BootOrder2":"Network","BootOrder3":"CD/DVD","BootOrder4":"Other Device"}}`——**4 项需同时下发、取值唯一**（6W104 明示）；允许值 Hard Disk / Network / CD/DVD / Other Device / Disabled，**无独立 "USB" 值，USB 归 Hard Disk 类**（【实测】核对脚本：BootOrder3 不能填 USB；6W116 表 2-3 同样定义"硬盘＝硬盘和 USB 的启动项"）。 | **Hard Disk 类内的子项排序（如把某 USB 设备提到某硬盘前）仅 GUI**：BIOS 设置界面 → 启动 → 设置服务器启动顺序（6W116 2.10，"+" 上移 "-" 下移、回车进子项）。清单目标"Hard Disk > Network > CD/DVD"可由 API 达成。 |
| 9 | **BMC 网口改 DHCP** | ✅ 是（【实测】） | `PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1`，body **最小化**：`{"IPv4Addresses":[{"AddressOrigin":"DHCP"}]}`。<br>**错误做法**：同时带 `Address/Gateway/SubnetMask` → 400 `IPMI.1.0.DHCPEnabled`（"Disable DHCP to perform this operation"，【实测】）；6W104 亦注明"地址获取模式设为 DHCP/DHCPv6 时不可同时设置其他参数"。 | 切 DHCP 会**立即断连**：先做地址保留/eth0 静态/控制台兜底（脚本三方案）。静态 IP 则带 `Address/SubnetMask/Gateway`。共享口关闭走 `Oem.Public.{IPv4Enabled=false, IPv6Enabled=false}`（专用口不支持该方式）。 |
| 10 | **BIOS 密码修改** | ✅ 是（6W104 4.3.21，**无实测 → 待核实（需机房验证）**） | `PATCH /redfish/v1/Systems/1/Bios/Actions/Bios.ChangePassword`，body：`{"UserName":"Admin","Password":"..."}`（UserName 支持 Admin / User），响应 **204**。密码要求：8～20 位、字母数字空格特殊字符、至少含大小写字母和数字中两种、至少一个空格或特殊字符。 | **与 HDM 账号密码是两套体系**，别混淆。修改后 BIOS 需**重启 1~2 次生效**，期间勿做服务器操作。权限模块：远程控制。 |
| 11 | **服务器电源操作（重启/关机/上电）** | ✅ 是（【实测】 ForceRestart；6W104 4.3.4） | `POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset`，body：`{"ResetType":"ForceRestart"}`。ResetType 取值：On / ForceOff / GracefulShutdown / ForceRestart / Nmi / ForcePowerCycle。 | 一键脚本第 9 步实测发 ForceRestart 成功。 |

---

## 三、快速判定方法（遇到"能不能用 API 做"先这样判断）

1. **BIOS 类配置**：`GET /redfish/v1/Systems/1/Bios` 的 `Attributes` 里**有该字段 → 可以 PATCH**（Bios/Settings，重启生效）；**没有 → API 做不了**，去 BIOS 设置界面（6W116）改，或按"待核实（需机房验证）"处理。
2. **BMC 服务开关类**：`GET /redfish/v1/Managers/1/NetworkProtocol` 有对应服务对象（IPMI/KVMIP/SSH/SNMP/VNC/虚拟媒体…）→ 可以 PATCH；没有（如 **License 状态**）→ 仅 HDM Web。
3. **账号类**：AccountService 资源 → 可建/改/删/查；**密码本身无法经 API 回读验证**（核对只能确认账号存在与角色，密码需人工确认）。
4. **6W104 全文搜不到的字段（如 factory_default_configuration_accounts）**：不要臆造端点，按"组合判定 + Web 确认"处理。

## 四、证据来源

| 结论项 | 证据来源 |
| --- | --- |
| 账号改密必带 RoleId（400 PropertyMissing） | `scripts/H3C-Redfish-Lib.ps1` `Ensure-Account` 注释（现场实测）+ `docs/redfish-manual/HDM-Redfish-API文档.md` 2.8 |
| 创建账号必带 Locked/Enabled（400 PropertyValueTypeError） | 同上（`Ensure-Account` created 分支 + 注释）+ API 文档 2.8 |
| 密码复杂度字段变体与探测顺序、关不掉提示 Web | `H3C-Redfish-Lib.ps1` `Disable-PasswordComplexity`（8 个字段变体 + 4 类位置）+ `H3C-Apply-All.ps1` 第 7 步 Web 提示 + 6W104 4.5.1/4.5.2（Oem.Public.PassWordRule） |
| IPMI / iKVM 开关 PATCH | `H3C-Apply-All.ps1` 7c 步（NetworkProtocol）+ 6W104 4.4.18/4.4.19 |
| iKVM License API 查不了（仅 Web） | 6W104 全文无 License 资源（仅 KVMIP.ProtocolEnabled）+ `H3C-CheckAll.ps1` ikvm 行"License 激活状态另查（HDM Web 许可管理）" |
| factory_default 组合判定 + 完整性需 Web | `H3C-CheckAll.ps1` 组合判定（账号+IPMI+SOL）+ 6W104 全文检索零命中 |
| BIOS 属性 PATCH 待生效、注册表允许值 | `H3C-Apply-All.ps1`（逐项 PATCH + 待生效汇总）+ `H3C-CheckAll.ps1` + `H3C-Redfish-Lib.ps1` `Get-BiosRegistry` + 6W104 4.3.19/4.3.20 |
| BootOrder1~4 同时下发、无独立 USB 值 | 6W104 4.3.20（4 项同时下发、取值唯一；BootOrder 允许值）+ 6W116 2.10（硬盘＝硬盘和 USB）+ `H3C-CheckAll.ps1`（BootOrder 判定、BootOrder3 不能填 USB）+ `bios-targets.json` boot_order 行 |
| DHCP 切换最小 body、带地址字段 400 | `H3C-SetBmcDhcp.ps1`（注释含现场 400 `IPMI.1.0.DHCPEnabled`）+ 6W104 4.4.22~4.4.25 |
| BIOS 密码 ChangePassword（无实测） | 6W104 4.3.21（请求体 UserName/Password、204、密码规则、重启 1~2 次生效） |
| 电源操作 ForceRestart | `H3C-Apply-All.ps1` 第 9 步（实测）+ 6W104 4.3.4 |

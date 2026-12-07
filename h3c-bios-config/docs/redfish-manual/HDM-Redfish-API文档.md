# HDM Redfish API 文档（结构化）

<!-- 生成信息: 依据 6W104 文字版（docs/redfish-manual/6W104-Redfish参考手册-文字版.md）+ 真机实测契约（scripts/H3C-Redfish-Lib.ps1 / bios-targets.json / H3C-Step.ps1）| 编码 UTF-8 | 用途：curl 调试手册 + Task 4 mock 端点范围依据 -->

## 0 文档说明与通用约定

- **适用范围**：H3C G3&G5 服务器 HDM（Redfish v1）；本文档覆盖『常用 + 现场涉及』端点（≥10 个），全量接口以文字版 6W104 为准。
- **URI 形式**：`https://device_ip/redfish/v1/path`；示例 IP `192.168.18.18` 与密码 `PASS` 均为占位符，使用时替换。
- **curl 统一形态**（本文档所有示例）：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS [OPTIONS] https://192.168.18.18/redfish/v1/...
```

  其中 `-sk` 忽略 HTTPS 证书校验，`--http1.1` 固定协议版本，`--noproxy "*"` 绕过代理，`-u admin:PASS` 走 Basic 认证；若使用 Session 方式，将 `-u` 替换为请求头 `-H "X-Auth-Token: <token>"`。
- **状态码**（6W104 2.3）：200 成功 / 201 创建成功 / 202 任务执行成功 / 204 成功无内容 / 400 请求非法（客户端错误，含错误消息）/ 401 无效的用户请求 / 403 服务端拒绝 / 404 资源不存在 / 405 不支持的操作 / 409 状态冲突 / 500 服务端内部错误。
- **实测标注**：正文标【实测】的契约来自本项目真机验证（改密必带 RoleId、建号必带 Locked/Enabled、DHCP 切换最小 body、Registries 本体、Memoryinterleavingsize 允许值等），是 mock 对齐真机行为（400 校验）的直接依据。
- **认证方式**（两种，对齐真机）：
  - Basic：`-u admin:PASS` 直接访问受保护资源（如 /Systems/1），200 即有效；根资源 /redfish/v1/ 不做鉴权。
  - Session：POST /redfish/v1/SessionService/Sessions 登录，响应头 X-Auth-Token 为后续请求令牌；DELETE 会话登出。
- **权限模块**（6W104 2.5）：用户配置 / 常规配置 / 远程控制 / 安全配置 / 电源控制 / 维护诊断 / 查询；GET 一般具有查询权限。

## 1 端点清单总表

| # | 资源路径 | 方法 | 用途 | 来源 |
| --- | --- | --- | --- | --- |
| 1 | `/redfish/v1/Systems/1` | GET | 直接以账号密码做 HTTP Basic 认证访问受保护资源；HDM 根资源 /redfish/v1/ 不做鉴权（错误密码也返回 200），必须用受保护资源验证凭据。 | 实测（本项目 H3C-Redfish-Lib.ps1 认证探测逻辑） |
| 2 | `/redfish/v1/SessionService/Sessions` | DELETE、POST | POST 创建会话（登录），响应头 X-Auth-Token 即后续请求的鉴权令牌；DELETE 删除会话（登出）。HDM 最大同时 10 个会话。 | 6W104 4.6.1 / 4.6.4 |
| 3 | `/redfish/v1/SessionService/Sessions` | GET | 查询当前所有会话信息（集合与单个）。 | 6W104 4.6.2 / 4.6.3 |
| 4 | `/redfish/v1/Systems/1` | GET | 服务器系统资源总览：电源操作入口、BIOS 链接、启动项、内存/健康状态汇总等。system_id 当前所有机型取值为 1。 | 6W104 4.3.2 |
| 5 | `/redfish/v1/Systems/1/Bios` | GET | 查询当前生效的 BIOS 选项（Attributes）。属性名即 PATCH Bios/Settings 的字段名；AttributeRegistry 字段给出属性注册表 ID。 | 6W104 4.3.18 |
| 6 | `/redfish/v1/Systems/1/Bios/Settings` | GET、PATCH | 查询/设置待生效（Pending）的 BIOS 选项。PATCH 后重启才生效。 | **实测** 6W104 4.3.19 / 4.3.20 |
| 7 | `/redfish/v1/Registries` | GET | 查询消息/属性归档（Registry）。BIOS 属性注册表本体在 {id}.json，Attributes 为数组格式（AttributeName+Value），是 BIOS 字段允许值（AllowableValues）的唯一权威来源。 | **实测** 6W104 4.1.5 / 4.1.6 |
| 8 | `/redfish/v1/AccountService/Accounts` | DELETE、GET、PATCH、POST | HDM 用户账号的增删改查。非 admin 用户只能查询/修改自身。 | **实测** 6W104 4.5.3 ~ 4.5.7 |
| 9 | `/redfish/v1/AccountService/PasswordPolicy` | GET（PATCH 见详情） | 查询/关闭密码复杂度策略。不同 HDM 版本字段命名存在变体：部分版本有独立 /AccountService/PasswordPolicy 资源，部分版本策略字段在 /AccountService 响应内（Oem.Public.PassWordRule 或顶层布尔字段）。 | 实测（H3C-Redfish-Lib.ps1 探测逻辑）+ 6W104 4.5.1 / 4.5.2 |
| 10 | `/redfish/v1/Managers/1` | GET | HDM 管理资源总览：固件版本、网口/服务/日志等子资源入口、HDM 重启/主备切换操作。manager_id 当前所有机型取值为 1。 | 6W104 4.4.2 |
| 11 | `/redfish/v1/Managers/1/NetworkProtocol` | GET、PATCH | 查询/设置 HTTPS、IPMI、KVM(iKVM)、SNMP、SSH、虚拟媒体、VNC 等服务端口与使能状态。每次 PATCH 只修改一个服务。 | 6W104 4.4.18 / 4.4.19 |
| 12 | `/redfish/v1/Managers/1/EthernetInterfaces/{id}` | GET、PATCH | 查询/设置 BMC 网口（eth0 共享口、eth1 专用口）的 IP 地址、来源、VLAN、主机名、DNS 等。 | **实测** 6W104 4.4.22 ~ 4.4.25 |
| 13 | `/redfish/v1/Systems/1/Actions/ComputerSystem.Reset` | POST | 服务器上电、强制下电、正常关机、强制重启、NMI、强制下电再上电。 | 6W104 4.3.4 |
| 14 | `/redfish/v1/Systems/1/Storages` | GET | 查询 RAID 卡列表、逻辑盘列表（Volumes）。 | 6W104 4.3.10 / 4.3.13 |
| 15 | `/redfish/v1/Chassis/1` | GET | 机箱资源信息：型号、序列号、资产标签、电源/风扇/温度/物理盘等子资源入口。chassis_id 当前所有机型取值为 1。 | 6W104 4.2.2 / 4.2.4 |

## 2 端点详情

### 2.1 认证：Basic 方式 【实测】

**资源路径**：`/redfish/v1/Systems/1`

**用途**：直接以账号密码做 HTTP Basic 认证访问受保护资源；HDM 根资源 /redfish/v1/ 不做鉴权（错误密码也返回 200），必须用受保护资源验证凭据。

**来源**：实测（本项目 H3C-Redfish-Lib.ps1 认证探测逻辑）

**备注**：探测逻辑：GET /redfish/v1/（根，不鉴权）→ GET /redfish/v1/Systems/1（受保护）：200 = Basic 认证成立；401 = 凭据被拒（密码错误/账号锁定/需 Session）。

#### GET `/redfish/v1/Systems/1`

Basic 探测受保护资源，验证账号密码（也可直接用于日常查询）

**请求体字段**：

无

**响应要点**：200 = 凭据有效；401 = 凭据被拒。响应体为 ComputerSystem 资源（详见 Systems/1 端点）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Systems/1
```

### 2.2 认证：Session 会话（登录 / 登出）

**资源路径**：`/redfish/v1/SessionService/Sessions`

**用途**：POST 创建会话（登录），响应头 X-Auth-Token 即后续请求的鉴权令牌；DELETE 删除会话（登出）。HDM 最大同时 10 个会话。

**来源**：6W104 4.6.1 / 4.6.4

**备注**：使用指南：登录后所有请求在 Header 携带 X-Auth-Token 值用于鉴权（本库脚本以 -u admin:PASS 的 Basic 方式为主，Session 为 401 时的兜底）。

#### POST `/redfish/v1/SessionService/Sessions`

创建新会话（登录）

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `UserName` | 必填 | HDM 系统用户 |
| `Password` | 必填 | 对应密码，最长 20 位 |

**响应要点**：201；响应头 X-Auth-Token: <token>、Location: /redfish/v1/SessionService/Sessions/<id>；响应体含 Id/UserName/@odata.id。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X POST -d '{"UserName":"admin","Password":"PASS"}' https://192.168.18.18/redfish/v1/SessionService/Sessions
```

#### DELETE `/redfish/v1/SessionService/Sessions/{session_id}`

删除指定会话（登出）

**请求体字段**：

无

**响应要点**：200；响应体为 Base.1.0.Success 消息。只可删除 Redfish 侧会话。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -X DELETE https://192.168.18.18/redfish/v1/SessionService/Sessions/<session_id>
```

### 2.3 SessionService：会话集合

**资源路径**：`/redfish/v1/SessionService/Sessions`

**用途**：查询当前所有会话信息（集合与单个）。

**来源**：6W104 4.6.2 / 4.6.3

#### GET `/redfish/v1/SessionService/Sessions`

查询会话集合

**请求体字段**：

无

**响应要点**：200；Members[]（@odata.id 会话路径）、Members@odata.count。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/SessionService/Sessions
```

#### GET `/redfish/v1/SessionService/Sessions/{session_id}`

查询指定会话

**请求体字段**：

无

**响应要点**：200；Id、UserName、@odata.id。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/SessionService/Sessions/<session_id>
```

### 2.4 Systems：指定系统资源

**资源路径**：`/redfish/v1/Systems/1`

**用途**：服务器系统资源总览：电源操作入口、BIOS 链接、启动项、内存/健康状态汇总等。system_id 当前所有机型取值为 1。

**来源**：6W104 4.3.2

#### GET `/redfish/v1/Systems/1`

查询指定系统资源信息

**请求体字段**：

无

**响应要点**：200。要点：Actions.#ComputerSystem.Reset（ResetType 允许值 On/ForceOff/ForceRestart/GracefulShutdown/Nmi/ForcePowerCycle）；Bios → /Systems/1/Bios；Boot.BootSourceOverride*；MemorySummary.TotalSystemMemoryGiB；Healthstate；Links.Chassis/ManagedBy；Oem.Public（BiosVendor、PowerOnStrategy）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Systems/1
```

### 2.5 Systems/1/Bios：BIOS 当前属性

**资源路径**：`/redfish/v1/Systems/1/Bios`

**用途**：查询当前生效的 BIOS 选项（Attributes）。属性名即 PATCH Bios/Settings 的字段名；AttributeRegistry 字段给出属性注册表 ID。

**来源**：6W104 4.3.18

**备注**：响应含 @Redfish.Settings.SettingsObject → /redfish/v1/Systems/1/Bios/Settings（待生效配置入口）；Actions：#Bios.ChangePassword（改 BIOS 密码）、#Bios.ResetBios（恢复默认，ResetType=Reset）。

#### GET `/redfish/v1/Systems/1/Bios`

查询当前生效的 BIOS 选项列表

**请求体字段**：

无

**响应要点**：200。Attributes 对象（当前生效值，字段名见第五章/注册表）；AttributeRegistry 字符串（注册表 ID，如 BiosAttributeRegistryH65.5.97）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Systems/1/Bios
```

### 2.6 Systems/1/Bios/Settings：BIOS 待生效设置 【实测】

**资源路径**：`/redfish/v1/Systems/1/Bios/Settings`

**用途**：查询/设置待生效（Pending）的 BIOS 选项。PATCH 后重启才生效。

**来源**：6W104 4.3.19 / 4.3.20

**备注**：实测：PATCH /Systems/1/Bios/Settings 为『待生效』，重启后生效。请求头可带 If-Match（ETag，可选）。永久启动项 BootOrder1~4 需同时下发且取值唯一。

#### GET `/redfish/v1/Systems/1/Bios/Settings`

查询待生效的 BIOS 选项

**请求体字段**：

无

**响应要点**：200。Attributes 为待生效值；Name=BIOS Configuration Pending Settings。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Systems/1/Bios/Settings
```

#### PATCH `/redfish/v1/Systems/1/Bios/Settings`

设置指定的 BIOS 选项（重启后生效）

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `Attributes` | 必填 | 对象：{属性名: 值}，属性名取 GET /Bios 的 Attributes 字段名；允许值可查 Registries 注册表 |

**响应要点**：200，返回待生效 Settings 资源。示例实测字段名（bios-targets.json）：IOMMU、Memoryinterleaving、Channelinterleavinghash、Memoryinterleavingsize（允许值含带空格写法 "2 KB"）、TerminalType、DeterminismSlider、CorePerformanceBoost、RDSEEDandRDRANDControl、AESMode、XHCIController1enable(Die1)、BootOrder1~4。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH -d '{"Attributes":{"IOMMU":"Enabled","TerminalType":"VT100"}}' https://192.168.18.18/redfish/v1/Systems/1/Bios/Settings
```

### 2.7 Registries：BIOS 属性注册表 【实测】

**资源路径**：`/redfish/v1/Registries`

**用途**：查询消息/属性归档（Registry）。BIOS 属性注册表本体在 {id}.json，Attributes 为数组格式（AttributeName+Value），是 BIOS 字段允许值（AllowableValues）的唯一权威来源。

**来源**：6W104 4.1.5 / 4.1.6

**备注**：实测要点：GET /Registries/{id} 返回 MessageRegistryFile『壳』（含 Location[].Uri），注册表本体在 GET /Registries/{id}.json；Attributes 为数组格式（元素含 AttributeName + Value[].ValueName）。已知可用 id：BiosAttributeRegistryH65.5.97（R4930 G5 实测可达）；也可从 GET /Systems/1/Bios 的 AttributeRegistry 字段取权威 id。

#### GET `/redfish/v1/Registries`

查询所有归档资源集合

**请求体字段**：

无

**响应要点**：200。Members[]（如 Oem.1.0.0、BiosAttributeRegistry0ACLC.0.46.0、Base.1.0.0、IPMI.1.0.0 等）、Members@odata.count。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Registries
```

#### GET `/redfish/v1/Registries/{id}`

查询单个归档资源（MessageRegistryFile 壳）

**请求体字段**：

无

**响应要点**：200。Location[].Uri 指向注册表本体（如 /redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Registries/BiosAttributeRegistryH65.5.97
```

#### GET `/redfish/v1/Registries/{id}.json`

注册表本体（属性描述与允许值，实测）

**请求体字段**：

无

**响应要点**：200。RegistryEntries.Attributes 为数组格式：每项 {AttributeName, Value:[{ValueName, ...}]}，ValueName 即该属性的允许值。示例：Memoryinterleavingsize 允许值含 "2 KB"（带空格）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json
```

### 2.8 AccountService/Accounts：账号管理（CRUD） 【实测】

**资源路径**：`/redfish/v1/AccountService/Accounts`

**用途**：HDM 用户账号的增删改查。非 admin 用户只能查询/修改自身。

**来源**：6W104 4.5.3 ~ 4.5.7

**备注**：实测契约：① PATCH 改密码必须带 RoleId，否则 400 PropertyMissing；② POST 创建必须带 Locked=false + Enabled=true，否则被拒（缺 Locked → 400 PropertyValueTypeError）。RoleId 取值：Administrator、Operator、User、None、CustomRole1~5。密码最长 20 位。

#### GET `/redfish/v1/AccountService/Accounts`

查询用户列表

**请求体字段**：

无

**响应要点**：200。Members[]（@odata.id 用户路径）、Members@odata.count。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/AccountService/Accounts
```

#### GET `/redfish/v1/AccountService/Accounts/{user_id}`

查询指定用户信息

**请求体字段**：

无

**响应要点**：200。Id、UserName、RoleId、Enabled、Locked、Password(null)、Oem.Public（IPMIEnable、WebEnable、SnmpV3Enable 等）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/AccountService/Accounts/2
```

#### POST `/redfish/v1/AccountService/Accounts`

添加用户

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `UserName` | 必填 | 用户名 |
| `Password` | 必填 | 密码，最长 20 位 |
| `RoleId` | 必填 | 角色：Administrator / Operator / User / None / CustomRole1~5 |
| `Locked` | 必填（实测） | 账户是否锁定；实测创建必须带 Locked=false，否则被拒 |
| `Enabled` | 必填（实测） | 账户是否启用；实测创建必须带 Enabled=true |
| `Oem.Public` | 可选 | IPMIEnable / WebEnable / SnmpV3Enable 等扩展权限 |

**响应要点**：创建成功返回 201（含新账号资源）；参数非法返回 400。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X POST -d '{"UserName":"newuser","Password":"Passw0rd@_","RoleId":"Administrator","Locked":false,"Enabled":true}' https://192.168.18.18/redfish/v1/AccountService/Accounts
```

#### PATCH `/redfish/v1/AccountService/Accounts/{user_id}`

修改用户信息（含改密码）

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `Password` | 改密时必填 | 新密码，最长 20 位 |
| `RoleId` | 必填（实测） | 改密码时必须带（保持原角色或新角色），否则 400 PropertyMissing |
| `Enabled` | 可选 | 账户是否启用 |
| `UserName` | 可选 | 用户名 |
| `Locked` | 可选 | 账户是否锁定，目前仅支持 false |
| `Oem.Public` | 可选 | 扩展权限字段 |

**响应要点**：200，返回更新后的 ManagerAccount 资源。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH -d '{"Password":"NewPass@_","RoleId":"Administrator"}' https://192.168.18.18/redfish/v1/AccountService/Accounts/2
```

#### DELETE `/redfish/v1/AccountService/Accounts/{user_id}`

删除用户

**请求体字段**：

无

**响应要点**：200；响应体 MessageId=Base.1.0.AccountRemoved（账号已删除）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -X DELETE https://192.168.18.18/redfish/v1/AccountService/Accounts/3
```

### 2.9 AccountService：密码策略（PasswordPolicy） 【实测】

**资源路径**：`/redfish/v1/AccountService/PasswordPolicy`

**用途**：查询/关闭密码复杂度策略。不同 HDM 版本字段命名存在变体：部分版本有独立 /AccountService/PasswordPolicy 资源，部分版本策略字段在 /AccountService 响应内（Oem.Public.PassWordRule 或顶层布尔字段）。

**来源**：实测（H3C-Redfish-Lib.ps1 探测逻辑）+ 6W104 4.5.1 / 4.5.2

**备注**：实测要点：密码复杂度开关字段变体多（Enabled / RequireComplexity / PasswordComplexityCheck / ComplexityEnabled / EnableComplexity / PasswordComplexityEnabled / PasswordStrengthCheck / PasswordPolicyEnabled，及 Oem.Public.PassWordRule.PasswordComplexityCheckEnabled）；探测到哪个可写字段就 PATCH 哪个。最小密码长度：GET /AccountService/PasswordPolicy 的 MinPasswordLength，缺失时回退 8。

#### GET `/redfish/v1/AccountService/PasswordPolicy`

查询密码策略（最小长度等）

**请求体字段**：

无

**响应要点**：200。MinPasswordLength 等字段；该资源在某些 HDM 版本不存在（404），可改查 GET /AccountService 响应内字段。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/AccountService/PasswordPolicy
```

#### PATCH `/redfish/v1/AccountService`

关闭密码复杂度校验（6W104 标准路径：Oem.Public.PassWordRule）

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `Oem.Public.PassWordRule.PasswordComplexityCheckEnabled` | 必填 | 布尔型，false=关闭复杂度校验 |

**响应要点**：200，返回更新后的 AccountService 资源。字段变体探测被拒（400/403/405）时换下一候选字段（见备注）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH -d '{"Oem":{"Public":{"PassWordRule":{"PasswordComplexityCheckEnabled":false}}}}' https://192.168.18.18/redfish/v1/AccountService
```

### 2.10 Managers：管理资源（HDM 本体）

**资源路径**：`/redfish/v1/Managers/1`

**用途**：HDM 管理资源总览：固件版本、网口/服务/日志等子资源入口、HDM 重启/主备切换操作。manager_id 当前所有机型取值为 1。

**来源**：6W104 4.4.2

#### GET `/redfish/v1/Managers/1`

查询指定管理资源信息

**请求体字段**：

无

**响应要点**：200。FirmwareVersion（HDM 固件版本）、ManagerType=BMC、Model=HDM、Actions（#Manager.Reset=ForceRestart、#Manager.RollBack）、EthernetInterfaces/NetworkProtocol/LogServices/VirtualMedia 等子资源 @odata.id 入口、Links.ManagerForServers → /Systems/1、ManagerForChassis → /Chassis/1。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Managers/1
```

### 2.11 Managers/1/NetworkProtocol：服务开关

**资源路径**：`/redfish/v1/Managers/1/NetworkProtocol`

**用途**：查询/设置 HTTPS、IPMI、KVM(iKVM)、SNMP、SSH、虚拟媒体、VNC 等服务端口与使能状态。每次 PATCH 只修改一个服务。

**来源**：6W104 4.4.18 / 4.4.19

**备注**：可修改的服务类型（ServerType）：IPMI、KVMIP、SNMP、SSH、CD-Media、VNC、Remote-Xdp|iHDT。IPMI 端口指非安全端口。

#### GET `/redfish/v1/Managers/1/NetworkProtocol`

查询服务端口与使能状态

**请求体字段**：

无

**响应要点**：200。各服务对象 {Port, ProtocolEnabled}：HTTPS(443)/HTTP(80)/IPMI(623)/KVMIP(7578)/SNMP(161)/SSH(22)/CD-Media/FD-Media/HD-Media/Remote-Xdp|iHDT(6868)/VNC(5900)/Telnet(23)；HostName、FQDN。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Managers/1/NetworkProtocol
```

#### PATCH `/redfish/v1/Managers/1/NetworkProtocol`

设置单个服务使能/端口（每次只改一个）

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `服务类型名（如 IPMI，作顶层键）` | 必填 | 待设置的服务类型：IPMI / KVMIP / SNMP / SSH / CD-Media / VNC / Remote-Xdp|iHDT |
| `服务类型名.Port` | 可选 | 服务端口号（IPMI 为时指非安全端口） |
| `服务类型名.ProtocolEnabled` | 必填 | 服务的使能状态：true / false |

**响应要点**：200，返回更新后的 ManagerNetworkProtocol 资源。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH -d '{"IPMI":{"ProtocolEnabled":true}}' https://192.168.18.18/redfish/v1/Managers/1/NetworkProtocol
```

### 2.12 EthernetInterfaces：BMC 网口（eth0/eth1） 【实测】

**资源路径**：`/redfish/v1/Managers/1/EthernetInterfaces/{id}`

**用途**：查询/设置 BMC 网口（eth0 共享口、eth1 专用口）的 IP 地址、来源、VLAN、主机名、DNS 等。

**来源**：6W104 4.4.22 ~ 4.4.25

**备注**：实测契约（DHCP 切换）：PATCH 切换 DHCP 只能带 IPv4Addresses[0].AddressOrigin 一个字段（携带地址字段 → 400 IPMI.1.0.DHCPEnabled）；6W104 亦注明：地址获取模式设为 DHCP/DHCPv6 时不可同时设置其他参数。共享口关闭：Oem.Public.{IPv4Enabled=false, IPv6Enabled=false}（专用口不支持该方式）。

#### GET `/redfish/v1/Managers/1/EthernetInterfaces`

查询网口列表

**请求体字段**：

无

**响应要点**：200。Members[]：eth0、eth1；Oem.Public.PortMode（Normal/Bonding/Activestandby）、NcsiEnabled。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces
```

#### GET `/redfish/v1/Managers/1/EthernetInterfaces/{id}`

查询指定网口信息

**请求体字段**：

无

**响应要点**：200。IPv4Addresses[]（Address/AddressOrigin/Gateway/SubnetMask）、IPv6Addresses[]、IPv6DefaultGateway、MACAddress/PermanentMACAddress、HostName/FQDN、VLAN{VLANEnable,VLANId}、NameServers、Oem.Public（IPv4Enabled/IPv6Enabled/AdaptiveFlag）、SpeedMbps、MTUSize。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces/eth1
```

#### PATCH `/redfish/v1/Managers/1/EthernetInterfaces/{id}`

设置网口信息（静态 IP / DHCP 切换 / 主机名 / VLAN / DNS）

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `IPv4Addresses[0].AddressOrigin` | 必填 | 地址获取模式：Static / DHCP；实测切 DHCP 时只能带此字段 |
| `IPv4Addresses[0].Address` | Static 时必填 | IPv4 地址 |
| `IPv4Addresses[0].SubnetMask` | Static 时必填 | IPv4 子网掩码 |
| `IPv4Addresses[0].Gateway` | Static 时必填 | IPv4 网关 |
| `IPv6Addresses / IPv6StaticAddresses` | 可选 | IPv6 地址（Address + PrefixLength + AddressOrigin=Static/DHCPv6） |
| `IPv6DefaultGateway` | 可选 | IPv6 默认网关 |
| `HostName` | 可选 | 主机名 |
| `VLAN` | 可选 | VLAN{VLANEnable, VLANId} |
| `NameServers` | 可选 | DNS 服务器数组（BMC 为动态模式时所需） |
| `Oem.Public.IPv4Enabled / IPv6Enabled` | 可选 | IPv4/IPv6 使能；共享口双双 false 可关闭共享口 |

**响应要点**：200，返回更新后的 EthernetInterface 资源。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH -d '{"IPv4Addresses":[{"AddressOrigin":"DHCP"}]}' https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces/eth1
```

### 2.13 Systems/1：服务器电源操作（Actions/Reset）

**资源路径**：`/redfish/v1/Systems/1/Actions/ComputerSystem.Reset`

**用途**：服务器上电、强制下电、正常关机、强制重启、NMI、强制下电再上电。

**来源**：6W104 4.3.4

#### POST `/redfish/v1/Systems/1/Actions/ComputerSystem.Reset`

服务器电源操作

**请求体字段**：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `ResetType` | 必填 | On 上电 / ForceOff 强制下电 / GracefulShutdown 正常关机 / ForceRestart 强制重启 / Nmi 触发不可屏蔽中断 / ForcePowerCycle 强制下电再上电 |

**响应要点**：200；响应含 Base.1.0.Success（Successfully Completed Request）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X POST -d '{"ResetType":"GracefulShutdown"}' https://192.168.18.18/redfish/v1/Systems/1/Actions/ComputerSystem.Reset
```

### 2.14 Storages：RAID 卡与逻辑盘

**资源路径**：`/redfish/v1/Systems/1/Storages`

**用途**：查询 RAID 卡列表、逻辑盘列表（Volumes）。

**来源**：6W104 4.3.10 / 4.3.13

**备注**：逻辑盘创建/删除/修改：POST / DELETE / PATCH /Systems/1/Storages/{raid_id}/Volumes[/{logical_id}]（6W104 4.3.14 ~ 4.3.17）。旧版本路径为 /Systems/1/Storage（HDM-1.11.27 及以前）。

#### GET `/redfish/v1/Systems/1/Storages`

查询 RAID 卡列表

**请求体字段**：

无

**响应要点**：200。Members[]（@odata.id 如 /Systems/1/Storages/RAIDStorage0）、Members@odata.count。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Systems/1/Storages
```

#### GET `/redfish/v1/Systems/1/Storages/{raid_id}/Volumes`

查询逻辑盘列表

**请求体字段**：

无

**响应要点**：200。Members[]（如 .../Volumes/LogicalDrive0）、Members@odata.count。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
```

### 2.15 Chassis：机箱资源

**资源路径**：`/redfish/v1/Chassis/1`

**用途**：机箱资源信息：型号、序列号、资产标签、电源/风扇/温度/物理盘等子资源入口。chassis_id 当前所有机型取值为 1。

**来源**：6W104 4.2.2 / 4.2.4

**备注**：物理盘（NVMe/HDD）集合：GET /redfish/v1/Chassis/1/Drives（6W104 4.2.4），成员如 DiskSlotx（NVMe，x=PCIe 槽位号）/DiskFrontx；电源：GET /Chassis/1/Power；散热：GET /Chassis/1/Thermal。

#### GET `/redfish/v1/Chassis/1`

查询机箱资源信息

**请求体字段**：

无

**响应要点**：200。ChassisType、Manufacturer、Model、SerialNumber、AssetTag、Oem.Public（DeviceMaxNum{CPUNum/FanNum/MemoryNum/PowerSupplyNum/PCIeNum/DiskNum/StorageCardNum}、Mainboard{BoardName,SerialNumber}）、Links（Drives/Power/Thermal 等）。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Chassis/1
```

#### GET `/redfish/v1/Chassis/1/Drives`

获取所有物理盘（NVMe 和 HDD）集合信息

**请求体字段**：

无

**响应要点**：200。Members[]（@odata.id 物理盘路径）、Members@odata.count。

**curl 示例**：

```bash
curl -sk --http1.1 --noproxy "*" -u admin:PASS https://192.168.18.18/redfish/v1/Chassis/1/Drives
```

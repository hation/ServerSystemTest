# 独立 HDM Redfish Mock 服务器（本机 curl 调试）

本目录提供可独立启动的 H3C HDM Redfish Mock 服务器（PowerShell 5.1 + HttpListener，仅绑定
`127.0.0.1`），行为对齐真机（重点：400 语义——允许值校验、账号改密缺 RoleId、建号缺 Locked、
eth1 切 DHCP 带地址字段等），供本机 curl 调试用。**不连接任何真实服务器**。

## 目录结构

```
tools/mock/
├── HDM-Mock-Server.ps1     Mock 服务器本体（HttpListener 路由，端口/StateFile/AuthMode 可配）
├── start-mock.ps1          一键启动（后台进程）+ 自检 curl 断言 + -Stop 停止
├── mock-sample-data/       样本 JSON（无 -StateFile 时每次启动重置为干净状态）
│   ├── bios.json / settings.json / registry.json       BIOS 当前值 / 待生效值 / 属性注册表
│   ├── accounts.json / accountservice.json / password_policy.json  账号与密码策略
│   ├── eth0.json / eth1.json / networkprotocol.json    BMC 网口与网络协议服务
│   ├── storages.json / storage1.json / volumes.json    存储（HBA 直通样本）
│   ├── computer_system.json / managers.json            Systems/1、Managers/1
│   └── chassis.json / drives.json                      Chassis/1、Drives
└── README.md
```

## 启动

```powershell
cd h3c-bios-config
powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1            # 默认 127.0.0.1:19080
powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19081 # 自定义端口
```

启动后脚本按 `-AuthMode` 执行相应自检，全部通过输出"自检通过"，**Mock 保持后台运行**，
退出码 0。自检失败则自动停止并退出码 1。

- **Basic 模式**自检（9 项）：GET 根 200 / GET Bios 200（Basic 凭据）/ PATCH 合法值 200 /
  PATCH 非法值 400 / 建号缺 Locked 400 / 改密缺 RoleId 400 / eth1 切 DHCP 带地址 400 /
  错误密码 401 / StateFile 持久化。
- **Session401 模式**自检（10 项）：GET 根 401（Basic 探测被拒）/ Session 登录 201 + 取
  X-Auth-Token / 带 token GET Bios 200 / 无 token 401 / 其余 400 校验断言与 StateFile 同 Basic。
  就绪判定为"服务可达"（根返回 401 或 200 任一即就绪），与 Basic 模式一致不卡死。

### 认证模式（-AuthMode，对齐真机两种认证方式）

- **`Basic`（默认）**：根 `/redfish/v1/` 不鉴权（对齐真机：错误密码也返回 200）；
  受保护资源（/Systems/1、/Bios、账号等）校验 Basic 凭据，默认 `admin:PASS`
  （可用 `-BasicUser/-BasicPass` 覆盖，自检与 Session 登录均使用该凭据），错误凭据 → 401。
  Task 3 文档的 `curl -u admin:PASS ...` 示例在默认模式下直接可用。
- **`Session401`**：Basic 探测（含根）→ 401，客户端转 Session 登录
  （POST /redfish/v1/SessionService/Sessions，校验 Basic 凭据）→ 201 +
  `X-Auth-Token: testtoken`；后续请求带该 token 访问，无 token → 401。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19080 -AuthMode Session401
```

Session401 模式启动后自检已覆盖登录 → 取 token → 带 token 访问全链路，照文档执行即可成功。

### StateFile 持久化（-StateFile）

写操作（PATCH/POST/DELETE）落盘到 state 文件（默认 `%TEMP%\h3c-hdm-mock-<port>-state.json`，
每次启动前删除=干净样本）；显式指定 `-StateFile` 则复用该文件，重启后保留上次改动
（对齐真机持久化行为）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19080 -StateFile D:\mock-state.json
```

## 停止

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19080 -Stop
```

## curl 调试示例

> **PowerShell 5.1 注意**：`curl` 是 `Invoke-WebRequest` 的别名，请用 `curl.exe`；且 PS 5.1 原生参数传递
> 会剥掉 JSON 里的双引号（`'{"a":"b"}'` 实际发送 `{a:b}`），带 JSON body 的请求请改用 **cmd** 执行，
> 或在 PowerShell 里把 JSON 写入临时文件后 `--data-binary @file` 传入（见下方对照）。

默认 Basic 模式下，受保护资源带 `-u admin:PASS`（对齐 Task 3 文档 curl 形态）；根资源不鉴权。

```bash
# 根服务（不鉴权，对齐真机）
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/

# 查询当前生效 BIOS 属性（应含 Memoryinterleaving 等）
curl -s --noproxy "*" -u admin:PASS http://127.0.0.1:19080/redfish/v1/Systems/1/Bios

# 查询待生效设置
curl -s --noproxy "*" -u admin:PASS http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings

# 设置 BIOS 属性（待生效，重启生效）——合法值 200（cmd 下 -d 直接可用）
curl -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH \
  -d '{"Attributes":{"IOMMU":"Enabled","TerminalType":"VT100"}}' \
  http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings

# 非法值 → 400 PropertyValueNotInList（与真机一致）
curl -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH \
  -d '{"Attributes":{"IOMMU":"Bogus"}}' \
  http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings

# 属性注册表：壳 + 本体（Attributes 为数组格式，含允许值）
curl -s --noproxy "*" -u admin:PASS http://127.0.0.1:19080/redfish/v1/Registries/BiosAttributeRegistryH65.5.97
curl -s --noproxy "*" -u admin:PASS http://127.0.0.1:19080/redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json

# 账号：创建（必须带 Locked=false + Enabled=true，否则 400）
curl -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X POST \
  -d '{"UserName":"taobao","Password":"Passw0rd@_","RoleId":"Administrator","Locked":false,"Enabled":true}' \
  http://127.0.0.1:19080/redfish/v1/AccountService/Accounts

# 账号：改密（必须带 RoleId，否则 400 PropertyMissing）
curl -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH \
  -d '{"Password":"NewPass@_1","RoleId":"Administrator"}' \
  http://127.0.0.1:19080/redfish/v1/AccountService/Accounts/2

# 网口：查询 eth1 / 切 DHCP（最小 body，只带 AddressOrigin）
curl -s --noproxy "*" -u admin:PASS http://127.0.0.1:19080/redfish/v1/Managers/1/EthernetInterfaces/eth1
curl -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH \
  -d '{"IPv4Addresses":[{"AddressOrigin":"DHCP"}]}' \
  http://127.0.0.1:19080/redfish/v1/Managers/1/EthernetInterfaces/eth1
# 切 DHCP 若同时带地址字段 → 400 IPMI.1.0.DHCPEnabled（与真机一致）

# 电源操作（Reset → 204）
curl -s -o NUL -w "%{http_code}" --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X POST \
  -d '{"ResetType":"GracefulShutdown"}' \
  http://127.0.0.1:19080/redfish/v1/Systems/1/Actions/ComputerSystem.Reset

# Session 登录（201 + X-Auth-Token），登出
curl -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X POST \
  -d '{"UserName":"admin","Password":"PASS"}' \
  http://127.0.0.1:19080/redfish/v1/SessionService/Sessions
curl -s --noproxy "*" -u admin:PASS -X DELETE http://127.0.0.1:19080/redfish/v1/SessionService/Sessions/1
```

### PowerShell 5.1 里带 JSON body 的完整 @file 对照（可直接复制）

PS 5.1 会剥掉 `'{"a":"b"}'` 的双引号，正确做法是把 JSON 写入临时文件再 `--data-binary @file`：

```powershell
# 把 JSON 写入临时文件（UTF-8 无 BOM）
$bodyFile = Join-Path $env:TEMP 'mock-patch.json'
[IO.File]::WriteAllText($bodyFile, '{"Attributes":{"IOMMU":"Enabled","TerminalType":"VT100"}}', (New-Object System.Text.UTF8Encoding($false)))
# PATCH 合法值 → 200
curl.exe -s --noproxy "*" -u admin:PASS -H "Content-Type: application/json" -X PATCH `
  --data-binary "@$bodyFile" `
  http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings
Remove-Item $bodyFile -Force
```

其他带 body 的 PATCH/POST（账号、eth1、Reset）同理，替换 body 内容即可。

## 与真机的差异（已知，均为刻意简化）

- **HTTP 而非 HTTPS**：真机 HDM 是 HTTPS，mock 为 `http://127.0.0.1`（本机调试无需 `-k`）。
- **鉴权为两档模式而非逐账号校验**：Basic 模式只校验单一凭据（默认 admin:PASS）；
  Session401 模式固定 token `testtoken`。真机按账号角色逐用户校验。
- **StateFile 持久化保留**：写操作落盘（对齐真机持久化）；不指定 StateFile 时每次启动为干净样本。
- **允许值表**：来自 `mock-sample-data/registry.json`（真机注册表格式，含 `Memoryinterleavingsize`
  的 `"2 KB"` 带空格写法）+ 内置参考表（`scripts/H3C-Redfish-Lib.ps1` 已核实值）。
  注册表未覆盖的字段（如部分 builtIns 核对项）不校验允许值，任意值接受。
- **存储样本**：`Storages/1` 为 HBA 直通卡（`SupportedRAIDLevels=[]`，Volumes 空），
  与 R4930 G5 实际配置一致。

## 编码说明

所有含中文的 `.ps1` 与 `README.md` 均以 **UTF-8（带 BOM）** 保存——PowerShell 5.1 对无 BOM
文件按系统 ANSI（GBK）解析，会导致中文注释/输出乱码。样本 JSON 为纯 ASCII，无需 BOM。
日志文件用 `AppendAllText` 无 BOM 追加（避免重复 BOM 头）。

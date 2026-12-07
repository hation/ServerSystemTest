# 独立 HDM Redfish Mock 服务器（本机 curl 调试）

本目录提供可独立启动的 H3C HDM Redfish Mock 服务器（PowerShell 5.1 + HttpListener，仅绑定
`127.0.0.1`），行为对齐真机（重点：400 语义——允许值校验、账号改密缺 RoleId、建号缺 Locked、
eth1 切 DHCP 带地址字段等），供本机 curl 调试用。**不连接任何真实服务器**。

## 目录结构

```
tools/mock/
├── HDM-Mock-Server.ps1     Mock 服务器本体（HttpListener 路由，端口可配）
├── start-mock.ps1          一键启动（后台进程）+ 自检 curl 断言 + -Stop 停止
├── mock-sample-data/       样本 JSON（每次启动重置为干净状态，写操作不持久化）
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

启动后脚本执行自检（GET 根 200 / GET Bios 200 / PATCH 合法值 200 / PATCH 非法值 400 /
建号缺 Locked 400 / 改密缺 RoleId 400 / eth1 切 DHCP 带地址 400），全部通过输出"自检通过"，
**Mock 保持后台运行**，退出码 0。自检失败则自动停止并退出码 1。

## 停止

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/mock/start-mock.ps1 -Port 19080 -Stop
```

## curl 调试示例

> **PowerShell 5.1 注意**：`curl` 是 `Invoke-WebRequest` 的别名，请用 `curl.exe`；且 PS 5.1 原生参数传递
> 会剥掉 JSON 里的双引号（`'{"a":"b"}'` 实际发送 `{a:b}`），带 JSON body 的请求请改用 **cmd** 执行，
> 或在 PowerShell 里把 JSON 写入临时文件后 `--data-binary @file` 传入。

统一形态（mock 为 HTTP，无需 `-k`；`--noproxy "*"` 绕过代理）：

```bash
# 根服务（不鉴权，对齐真机）
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/

# 查询当前生效 BIOS 属性（应含 Memoryinterleaving 等）
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/Systems/1/Bios

# 查询待生效设置
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings

# 设置 BIOS 属性（待生效，重启生效）——合法值 200
curl -s --noproxy "*" -H "Content-Type: application/json" -X PATCH \
  -d '{"Attributes":{"IOMMU":"Enabled","TerminalType":"VT100"}}' \
  http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings

# 非法值 → 400 PropertyValueNotInList（与真机一致）
curl -s --noproxy "*" -H "Content-Type: application/json" -X PATCH \
  -d '{"Attributes":{"IOMMU":"Bogus"}}' \
  http://127.0.0.1:19080/redfish/v1/Systems/1/Bios/Settings

# 属性注册表：壳 + 本体（Attributes 为数组格式，含允许值）
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/Registries/BiosAttributeRegistryH65.5.97
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json

# 账号：创建（必须带 Locked=false + Enabled=true，否则 400）
curl -s --noproxy "*" -H "Content-Type: application/json" -X POST \
  -d '{"UserName":"taobao","Password":"Passw0rd@_","RoleId":"Administrator","Locked":false,"Enabled":true}' \
  http://127.0.0.1:19080/redfish/v1/AccountService/Accounts

# 账号：改密（必须带 RoleId，否则 400 PropertyMissing）
curl -s --noproxy "*" -H "Content-Type: application/json" -X PATCH \
  -d '{"Password":"NewPass@_1","RoleId":"Administrator"}' \
  http://127.0.0.1:19080/redfish/v1/AccountService/Accounts/2

# 网口：查询 eth1 / 切 DHCP（最小 body，只带 AddressOrigin）
curl -s --noproxy "*" http://127.0.0.1:19080/redfish/v1/Managers/1/EthernetInterfaces/eth1
curl -s --noproxy "*" -H "Content-Type: application/json" -X PATCH \
  -d '{"IPv4Addresses":[{"AddressOrigin":"DHCP"}]}' \
  http://127.0.0.1:19080/redfish/v1/Managers/1/EthernetInterfaces/eth1
# 切 DHCP 若同时带地址字段 → 400 IPMI.1.0.DHCPEnabled（与真机一致）

# 电源操作（Reset → 204）
curl -s -o NUL -w "%{http_code}" --noproxy "*" -H "Content-Type: application/json" -X POST \
  -d '{"ResetType":"GracefulShutdown"}' \
  http://127.0.0.1:19080/redfish/v1/Systems/1/Actions/ComputerSystem.Reset

# Session 登录（201 + X-Auth-Token），登出
curl -s --noproxy "*" -H "Content-Type: application/json" -X POST \
  -d '{"UserName":"admin","Password":"admin"}' \
  http://127.0.0.1:19080/redfish/v1/SessionService/Sessions
curl -s --noproxy "*" -X DELETE http://127.0.0.1:19080/redfish/v1/SessionService/Sessions/1
```

## 与真机的差异（已知，均为刻意简化）

- **HTTP 而非 HTTPS**：真机 HDM 是 HTTPS，mock 为 `http://127.0.0.1`（本机调试无需 `-k`）。
- **不强制鉴权**：根 /redfish/v1/ 与受保护资源均直接 200（对齐真机"根不做鉴权"），
  未校验 Basic 凭据；Session 登录固定返回 `testtoken`。若需演练 401 场景，
  请用 `tests/Mock-Redfish-Server.ps1` 的 `-AuthMode Session401 / -ProtectedAuthRequired` 变体。
- **内存态**：PATCH/POST 改动只保存在进程内存，重启 mock 即恢复样本；不做 StateFile 持久化。
- **允许值表**：来自 `mock-sample-data/registry.json`（真机注册表格式，含 `Memoryinterleavingsize`
  的 `"2 KB"` 带空格写法）+ 内置参考表（`scripts/H3C-Redfish-Lib.ps1` 已核实值）。
  注册表未覆盖的字段（如部分 builtIns 核对项）不校验允许值，任意值接受。
- **存储样本**：`Storages/1` 为 HBA 直通卡（`SupportedRAIDLevels=[]`，Volumes 空），
  与 R4930 G5 实际配置一致。

## 编码说明

所有含中文的 `.ps1` 与 `README.md` 均以 **UTF-8（带 BOM）** 保存——PowerShell 5.1 对无 BOM
文件按系统 ANSI（GBK）解析，会导致中文注释/输出乱码。样本 JSON 为纯 ASCII，无需 BOM。

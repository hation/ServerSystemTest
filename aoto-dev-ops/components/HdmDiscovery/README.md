# HdmDiscovery 组件

通用 HDM/BMC 发现组件：加载 `vendor/` 的 Redfish/Brand 库，扫描指定网段的 BMC 端口并输出稳定 JSON 契约。契约细节见 `HdmDiscovery.contract.md`。

> 注：本目录的 `Invoke-HdmDiscovery.ps1` 与 `HdmDiscovery.contract.md` 是由仓库根 `shared/powershell/discovery/` 经 `build/Sync-Shared.ps1` 物化的**生成物**，请勿手工修改；本 README 为手维护说明。

- 参数：`-Ranges` / `-Ports` / `-TimeoutSec` / `-User` / `-PassEnv` / `-Brands` / `-SessionCachePath` / `-Json` / `-ProbeScript` / `-LibDir`。
- 口令：只从环境变量读取（默认 `AOTO_GUI_SECRET`），命令行不接受明文口令。
- 默认不做品牌过滤；会话缓存默认禁用。

## 调用示例 1：本仓库内直接调用

```powershell
$env:AOTO_GUI_SECRET = '<口令>'
powershell -NoProfile -ExecutionPolicy Bypass -File .\components\HdmDiscovery\Invoke-HdmDiscovery.ps1 `
    -Ranges '10.20.30.0/24','192.168.1.2' -Ports 443,80 -TimeoutSec 90 -User admin -Json
```

退出码：`0`=有候选，`1`=0 候选（JSON 仍完整），`2`=参数/范围/库缺失。

## 调用示例 2：拷贝到其他工具后用 `-LibDir` 覆盖

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File D:\tools\HdmDiscovery\Invoke-HdmDiscovery.ps1 `
    -Ranges '10.20.30.0/24' -User admin -Json -LibDir D:\tools\vendor
```

## 嫁接说明

把本组件整体拷贝到目标工具，并同时拷贝库目录，保持相对位置或显式指定：

1. 拷贝 `vendor/` 中的 `H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1` 与 `brands/`（`*.brand.json`，以及需要的 `*.brand.ps1` 钩子），`_template.*` 可不带。
2. 拷贝 `components/HdmDiscovery/`（入口 + 契约 + README）。
3. 保持 `components/HdmDiscovery` 与 `vendor` 的相对位置 `<root>/components/HdmDiscovery` ↔ `<root>/vendor`（组件默认取 `../../vendor`）；若目录结构不同，用 `-LibDir` 指向实际的库目录。

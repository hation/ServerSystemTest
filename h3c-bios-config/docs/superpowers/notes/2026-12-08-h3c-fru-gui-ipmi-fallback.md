# 2026-12-08 H3C FRU GUI — IPMI 兜底交付记录

交付一句话：v1.2.0 把 IPMI FRU 写入通道从「仅中科可控」扩展为通用兜底。

## 兜底触发条件

RedfishBmc（仅 asset_tag 可写）或 FRU 会话失败（网页登录失败 + /api/fru 404 + FruInfo 结构不可用）→ 尝试 ipmitool；成功则读写 12 字段（configuration_model 只读），失败抛回原错误。

## 不兜底范围

`Connect-HDM` 失败（凭据/网络问题，IPMI 同凭据同样失败）。

## 未变路径

H3C Legacy（Web/Redfish 13 字段可写）路径不变。

## result.json

纯 IPMI 时 mode='Ipmi'、fields/writable 12 项。

## 验证结果表

| 验证项 | 结果 |
| --- | --- |
| dotnet build | 0 错误 |
| dotnet test | 113 通过 |
| test-fru-ipmi.ps1 | ALL TESTS PASSED（含 7b BmcMalformed 兜底读写、7c -NoIpmi 保持报错） |
| test-fru-contract.ps1 | PASS |
| test-session-cache-script.ps1 | PASS（mock 端口 19191-19193） |
| 双 zip 条目一致 | 通过 |
| 已部署 | C:\h3c-fru-gui |

## 待实机验证

- H3C 旧固件网页登录失败机器的 IPMI 兜底读写
- 未知品牌设备兜底
- Xorcore 行为不变
- H3C Legacy Web 修改不变

## 已知未闭环项

`tests/mock-ipmitool.cmd|.ps1` 与 `test-helpers.ps1` 的 `Get-TestMockBase` 仍未入库（并发会话在改），干净 clone 上部分测试无法独立运行。

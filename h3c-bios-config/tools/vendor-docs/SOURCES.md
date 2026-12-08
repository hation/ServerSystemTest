# 联网补抓源文件记录（SOURCES）

抓取日期：2026-12-08（本地时区 Asia/Shanghai）。
本目录保存联网补抓的原始源文件，供 `tools/extract_vendor_pdfs.py` 生成
`docs/redfish-manual/vendors/` 下的文字版；打包脚本 `pack.ps1` 会把本目录
排除在 zip 之外（源文件体积大，不属于交付物）。

| doc | URL | 日期 | HTTP | 结果 | 替代方案 |
| --- | --- | --- | --- | --- | --- |
| hpe | https://hewlettpackard.github.io/ilo-rest-api-docs/ilo5/ | 2026-12-08 | 200 | 成功：官方站点为静态文档站，正文由同仓库 Markdown 构建，经 jsDelivr 镜像抓取 iLO5_Redfish_Reference.md（1176270 字节 / 36521 行） | 无（源文件 tools/vendor-docs/hpe/iLO5_Redfish_Reference.md，镜像自 github.com/HewlettPackard/ilo-rest-api-docs master） |
| dell_idrac9 | https://dl.dell.com/topicspdf/idrac9-lifecycle-controller-v33-series_api-guide_en-us.pdf | 2026-12-08 | 200 | 成功：官方 PDF，iDRAC9 with Lifecycle Controller Version 3.31.31.31 Redfish API Guide，352 页；需浏览器 UA 才能绕过 403 | 无（源文件 tools/vendor-docs/dell/idrac9-redfish-api-guide.pdf）；更新版本（4.xx/5.xx/6.xx/7.xx）仅提供 developer.dell.com/apis/2978/versions/7.xx 在线 SPA，未能离线化 |
| inspur_redfish | https://www.inspur.com/eportal/fileDir/active_download/platformBookZh/6703/%E6%B5%AA%E6%BD%AE%E8%8B%B1%E4%BF%A1%E6%9C%8D%E5%8A%A1%E5%99%A8%20Redfish%E7%94%A8%E6%88%B7%E6%89%8B%E5%86%8C%20V1.2.pdf | 2026-12-08 | 200 | 成功：浪潮英信服务器 Redfish 用户手册 V1.2，发布日期 2023-02-08，454 页 | 无（源文件 tools/vendor-docs/inspur/inspur-redfish-用户手册-V1.2.pdf） |

## 尝试记录（含失败与降级）

- HPE：
  - `https://hewlettpackard.github.io/ilo-rest-api-docs/ilo5/` → HTTP 200，但页面 3.5 MB 且下载极慢（30 s 仅约 500 KB），放弃整页 HTML 抓取；
  - `https://raw.githubusercontent.com/HewlettPackard/ilo-rest-api-docs/master/...` → 连接超时（raw.githubusercontent.com 不可达）；
  - `https://cdn.jsdelivr.net/gh/HewlettPackard/ilo-rest-api-docs@master/iLO5_Redfish_Reference.md` → HTTP 200，1176270 字节，采用。
- Dell：
  - `https://dl.dell.com/topicspdf/idrac9-lifecycle-controller-v3.15.15.15_API-Guide_en-us.pdf` → 无浏览器 UA 时 HTTP 403；带 UA/Referer 后 200（728 KB），版本过旧（3.15），未采用；
  - `https://www.dell.com/support/manuals/...` → HTTP 403（WAF 拦截），未采用；
  - `https://dl.dell.com/topicspdf/idrac9-lifecycle-controller-{v4.40.40.40,v5.10.50.00,v6.10.30.00,v7.10.30.00,...}_API-Guide_en-us.pdf` 及 `v40/v44/v50/v60/v70/v71/v72-series_api-guide_en-us.pdf` → 均 404；
  - `https://developer.dell.com/apis/2978/versions/7.xx` → HTTP 200，但是 JS SPA（文档内容按需异步加载，未找到可直接下载的 Markdown/OpenAPI 端点），未能离线化；
  - `https://web.archive.org/...` → 连接失败；
  - 最终采用 `v33-series`（3.31.31.31，352 页）官方 PDF。
- 浪潮：
  - `https://www.inspur.com/eportal/fileDir/active_download/platformBookZh/6762/...Redfish用户手册 V1.1.pdf` → 存在（2022-05-24），版本较旧，未采用；
  - `https://www.inspur.com/eportal/fileDir/active_download/platformBookZh/6703/...Redfish用户手册 V1.2.pdf` → HTTP 200，3540792 字节，采用。

## 结论

三份联网文档全部获取成功，无需降级到“本地白皮书 + 示例脚本”。
Dell 的在线最新版（iDRAC9 7.xx）受 SPA 限制未离线化，以官方 PDF 3.31.31.31 作为最新可得版本；
若后续需要 4.xx+ 差异，可再补抓 developer.dell.com 的分页 Markdown（需浏览器渲染）。

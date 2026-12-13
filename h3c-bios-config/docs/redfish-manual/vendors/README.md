# 多品牌 Redfish 文档索引

本目录收录多品牌服务器的 Redfish / BMC 官方手册可搜索文字版，供品牌识别、资源解析与能力矩阵追溯使用。

## 使用约定

- **页码口径**：能力矩阵中的 `p.N` 指对应 Markdown 中 `<!-- PDF 第 N 页 -->` 标记的 PDF 物理页，便于回查原 PDF。
- **章节口径**：HPE `iLO5-REST-API-文字版.md` 为联网补抓的 Markdown 源、无 PDF 页，矩阵中用 `§章节标题` 定位。
- **状态**：`可用`＝已人工抽查、可作为实现依据；`可用（辅助）`＝仅作补充证据；`留档`＝旧版本，仅用于差异比对。文档未覆盖的能力在矩阵中记 `文档不足` / `待真机`，不臆造支持结论。
- 源 PDF 位于仓库外部或 `input/`，本目录只保存文字版；文字版由 `tools/extract_vendor_pdfs.py` 生成。
- `restful白名单.pdf` 为扫描件、非品牌手册，无文字层，**未纳入**本索引与能力矩阵。

## 文档清单

| 品牌 | 文档名 | 版本/日期 | 源 | 页数 | 输出路径 | 状态 |
|---|---|---|---|---|---|---|
| H3C | H3C G3&G5 系列服务器 HDM Redfish 参考手册（6W104） | 6W104（V3.53 文字版） | `H3C G3&G5系列服务器 HDM Redfish参考手册-6W104-整本手册.pdf` | 549 | `docs/redfish-manual/6W104-Redfish参考手册-文字版.md` | 可用 |
| H3C | H3C G5 系列服务器 Hygon C86-3G BIOS 用户指南（6W116） | 5.51 及以上 / 6W116 | `H3C G5系列服务器 Hygon C86-3G处理器 BIOS用户指南（5.51及以上版本）-6W116-整本手册.pdf` | 109 | `docs/redfish-manual/6W116-BIOS用户指南-文字版.md` | 可用（辅助） |
| Huawei | 华为 iRM Redfish 接口说明 | 文档版本 02 / 2021-01-08 | `华为 iRM Redfish 接口说明 02.pdf` | 892 | `docs/redfish-manual/vendors/huawei/华为iRM-Redfish接口说明02-文字版.md` | 可用 |
| Lenovo | Lenovo XClarity Controller REST API Guide（SR650，7th） | 7th / Sep 2021 | `Lenovo__SR650__xcc_restapi_book.pdf` | 330 | `docs/redfish-manual/vendors/lenovo/Lenovo-SR650-XCC-REST-API-Guide-7th-文字版.md` | 可用 |
| Lenovo | Lenovo XClarity Controller REST API Guide（5th） | 5th / Oct 2020 | `REST_API_user_manual.pdf` | 290 | `docs/redfish-manual/vendors/lenovo/Lenovo-XCC-REST-API-Guide-5th-留档.md` | 留档 |
| Inspur | 浪潮英信服务器 Redfish 用户手册 | V1.2 / 2023-02-08 | `inspur-redfish-用户手册-V1.2.pdf` | 454 | `docs/redfish-manual/vendors/inspur/浪潮-Redfish接口-补充-文字版.md` | 可用 |
| Inspur | Inspur BMC Product Specification and User Guide（2017） | 2017 | `inspur.pdf` | 73 | `docs/redfish-manual/vendors/inspur/浪潮-BMC规格书2017-文字版.md` | 可用（辅助） |
| Dell | Dell EMC PowerEdge DMTF Redfish API 实施白皮书 | June 2018 | `dell-management-solution-resources_white-papers11_en-us.pdf` | 43 | `docs/redfish-manual/vendors/dell/Dell-Redfish-白皮书-2018-文字版.md` | 可用（辅助） |
| Dell | iDRAC9 with Lifecycle Controller Redfish API Guide | 3.31.31.31 / 352 页版 | `idrac9-redfish-api-guide.pdf` | 352 | `docs/redfish-manual/vendors/dell/Dell-iDRAC9-Redfish-API-Guide-文字版.md` | 可用 |
| HPE | HPE iLO 5 Redfish API Reference | 无版本号（联网补抓于 2026-12-08） | `iLO5_Redfish_Reference.md` | 无页码 | `docs/redfish-manual/vendors/hpe/iLO5-REST-API-文字版.md` | 可用（无页码；抓取日期 2026-12-08） |
| 中科可控 | 中科可控（XorcoreBMC）BIOS 属性全量说明（注册表导出整理） | 2026-12-12 实机复核 | `input/BIOSConfig/biosRegistry.json` + `biosCurSettings.json` | 无页码 | `docs/redfish-manual/vendors/xorcore/中科可控-BIOS属性全量说明.md` | 可用（HDM 注册表导出；143 项去重） |

## 能力矩阵

- [`多品牌能力矩阵.md`](./多品牌能力矩阵.md)：8 个品牌 × 16 项能力，逐格标注 `支持 / 部分 / 不支持 / 文档不足 / 待真机` 与证据出处。

## 生成与维护

- 重新生成：`python tools/extract_vendor_pdfs.py <pdf> --out <md>`（具体参数见 `tools/extract_vendor_pdfs.py --help`）。
- 新增品牌：在 `vendors/<brand>/` 放入文字版，补本索引一行与矩阵一行；无文档的能力格必须写 `文档不足` / `待真机`。

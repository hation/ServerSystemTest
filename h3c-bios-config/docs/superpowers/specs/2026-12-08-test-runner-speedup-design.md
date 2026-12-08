# 测试运行提速设计（run-all 并行 + 端口隔离 + mock 复用 + 增量映射）

- 日期：2026-12-08
- 状态：待实现
- 关联：无（独立测试基础设施改进）

## 1. 背景与问题

`tests/run-all.ps1` 当前串行执行 19 个测试子进程，且各测试内部共调用 `Start-Mock` 92 次（每次约 1 秒以上的进程启动/轮询/回收），另有大量 `curl.exe` 与子脚本进程。随着功能增加，全量耗时线性增长（实测 test-accounts 单文件 20.4s）。

同时存在并行化障碍：15 个测试文件硬编码 `http://127.0.0.1:19080`（共 29 处），无法并发运行。

## 2. 目标

1. 全量回归墙钟时间显著下降（并行 4 预期约为串行的 1/3~1/4）。
2. 测试断言、测试覆盖范围、mock 行为不变——只改运行方式，不改判据。
3. 全量回归作为发布门禁，**由用户手动触发**；开发过程中只跑分组/增量/快速通道。
4. 后续新增测试只需遵守「端口从 env 读取」约定，即自动获得并行与增量能力。

## 3. 非目标

- 不引入 pytest/Pester 等外部测试框架。
- 不改任何产品脚本（`scripts/*.ps1`）的业务行为。
- 不做跨机器分布式执行。
- 不默认自动跑全量（用户手动触发）。

## 4. 设计

### 4.1 run-all 参数契约

| 参数 | 行为 |
|---|---|
| 无参数 | 全量 19 个测试，默认并行（`-Workers 4`） |
| `-Serial` | 串行执行（排查 flaky、对照用） |
| `-Workers N` | 并行度 1..16，默认 4；`1` 等价 `-Serial` |
| `-Fast` | 仅纯逻辑测试（test-session-cache / test-plan / test-verdict），秒级反馈 |
| `-Filter 'a*,b*'` | 按文件名通配筛选子集（逗号分隔） |
| `-Changed` | 按 git 变更动态映射受影响测试（保守回退全量，仅本地使用） |
| `-List` | 只列出将要运行的测试，不执行（dry run） |

失败语义：不再「首个失败即 break」；所有选中测试都跑完，逐块输出，最后汇总失败清单并以非零退出码结束。

### 4.2 端口隔离

- runner 为第 i 个测试分配端口 `19100 + i`（i 为选中测试序号），通过环境变量 `H3C_TEST_PORT` 传给子进程。
- 启动前检测端口可用性；被占用则顺延（最多尝试 20 个端口），仍失败则报错退出。
- `tests/test-helpers.ps1` 新增 `Get-TestMockBase`：`$env:H3C_TEST_PORT` 非空则返回 `http://127.0.0.1:<port>`，否则 19080（兼容直接单跑测试）。
- `Mock-Redfish-Server.ps1` 的 `Start-Mock`：`-Port` 未显式传入时取 `$env:H3C_TEST_PORT`，再回退 19080。
- 15 个测试文件中 29 处硬编码 `127.0.0.1:19080` 统一替换为 `Get-TestMockBase`（纯字符串断言如 session cache key 不含 mock 地址的保持不变）。
- mock 就绪轮询间隔 300ms → 50ms（行为不变，仅缩短空等）。

### 4.3 并行执行模型

- 父进程用 `Start-Process powershell.exe -File <test> -RedirectStandardOutput/-RedirectStandardError <临时文件> -PassThru` 启动测试，每个测试独立进程、独立端口、独立 mock 状态/日志。
- 父进程设置 `[Console]::OutputEncoding = UTF8` 后再启动子进程，读取输出文件用 UTF-8；若出现解码异常则回退 `-Encoding Default`。实现时须用含中文输出的测试（test-apply）实测确认不乱码。
- 工作池：维持不超过 N 个在跑进程；任一进程退出即补位。用 `WaitForExit(200)` 轮询，等待期间 `Start-Sleep -Milliseconds 100`。
- 输出按 `testFiles` 固定顺序分块打印：`=== [k/N] name (exit=0, 12.3s) ===`，随后是捕获的 stdout/stderr。
- 每个测试的临时输出文件在打印后删除；异常中断时在 `finally` 中尽量清理。

### 4.4 mock 复用（Layer 2）

`Start-Mock` 目前每次 `Stop-Mock` 后重启进程。改为：

1. 计算签名 `AuthMode|User|Pass|NoRegistry|...|FruGen|Port`。
2. 若已有存活 mock、签名一致、且本次调用**未显式传** `-StateFile`/`-LogFile`：
   - 调用 `POST http://127.0.0.1:<Port>/redfish/v1/_mock/reset` 复位，不重启进程；
   - 复用原 StateFile/LogFile 路径（日志已被重置端点清空）。
3. 否则维持现有「Stop → 启动新进程」路径（自定义 StateFile 场景，例如 test-apply 的定制状态）。

reset 端点在 mock 服务进程内实现：
- 仅响应 `POST /redfish/v1/_mock/reset`，要求与方法匹配，成功返回 204；
- 重新执行 `Set-MockDb -Path $StateFile` 重建初始状态，重新读取为内存 `$db`；
- 清空 LogFile；重置内存会话表、authcode 列表、`MockFru412Fired`；
- 该请求本身**不写入** LogFile（避免污染测试对日志的计数断言）。

### 4.5 增量映射（Layer 3）

`-Changed` 基于 `git status --porcelain`（含未跟踪）+ `git diff --name-only HEAD` 收集变更文件（路径相对仓库根），映射规则：

1. 变更 `h3c-bios-config/tests/test-x.ps1` → 选中 `test-x.ps1`。
2. 变更 `h3c-bios-config/tests/Mock-Redfish-Server.ps1`、`test-helpers.ps1`、`sample-data/*`、`run-all.ps1` → 回退全量。
3. 变更 `h3c-bios-config/scripts/<file>.ps1` → 在所有测试文件中检索 `<file>` 字符串，命中的测试入选；一个都不命中则回退全量。
4. 其他未知路径 → 回退全量。
5. `-Changed` 与 `-Filter` 可叠加（先映射后过滤）；映射结果为空时直接成功退出并提示。

`-Changed` 仅供本地开发反馈；提交/打包门禁使用无参数全量（用户手动执行）。

### 4.6 准确性与隔离保障

- 每个测试仍是独立子进程；端口、mock StateFile/LogFile、会话缓存（test-helpers 每进程生成唯一临时文件）均隔离。
- 并行只改变调度，不改变测试执行顺序依赖（现有测试彼此无顺序依赖）。
- 失败不早停，避免掩盖后续失败。
- 保留 `-Serial` 作为对照通道；全量手动触发。

## 5. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 并行下输出中文乱码 | 统一 UTF-8 + test-apply 实测；异常回退 `-Encoding Default` |
| 端口冲突 | 启动前检测 + 顺延；测试失败时打印实际端口 |
| mock 复用导致状态残留 | reset 重建 StateFile + 重置会话/标志；自定义 StateFile 场景不复用 |
| `-Changed` 漏测 | 共享文件/未知变更一律回退全量；提交门禁用全量 |
| 并行掩盖偶发问题 | 保留 `-Serial`；全量由用户手动执行 |

## 6. 验收标准

1. `grep 127.0.0.1:19080 tests/` 除 mock 默认参数与纯字符串断言外无残留。
2. 单独串行运行 test-http-layer / test-discover / test-apply / test-accounts 通过（端口来自 env）。
3. `-List` 输出正确；`-Fast` 只含 3 个纯逻辑测试且 ≤10s。
4. `-Filter` 选中 2 个测试并行执行通过；`-Serial` 对照通过。
5. 选 6 个含 mock 的测试以 `-Workers 4` 并行执行全部通过，且端口互不冲突。
6. mock 复用后 test-apply / test-accounts 断言全绿（状态复位正确）。
7. `-Changed` 对「改测试文件」「改共享 lib」「改单一脚本」三类输入映射符合规则。
8. 全量回归由用户手动执行通过（本阶段不自动触发）。

# 测试运行提速实施计划

- 日期：2026-12-08
- 设计：`docs/superpowers/specs/2026-12-08-test-runner-speedup-design.md`
- 执行方式：subagent-driven（每任务独立实现 + 新 reviewer 复查，结尾整支复查）
- 约束：PS5.1 无 `&&`；含中文的新/改 `.ps1` 保持 UTF-8 BOM；curl 统一 `-sk --http1.1 --noproxy "*"`；git add 用精确路径；不提交 spec/plan/.superpowers/outputs。
- 全量回归由用户手动触发，实现过程中禁止自动跑全量（验证用单测/分组/串行对照）。

## T1 端口隔离改造

**改动**
1. `tests/test-helpers.ps1`：新增 `Get-TestMockBase`（`$env:H3C_TEST_PORT` 非空 → `http://127.0.0.1:<port>`，否则 19080）。
2. `tests/Mock-Redfish-Server.ps1`：
   - `Start-Mock` 的 `-Port` 默认值改为 `$env:H3C_TEST_PORT` 优先、否则 19080；
   - 就绪轮询 300ms → 50ms。
3. 15 个测试文件共 29 处 `127.0.0.1:19080` 改为 `Get-TestMockBase` 派生（`$MockBase` 变量/`-Base` 参数/mock 地址断言）。纯字符串断言（session cache key 等）保持不变。

**验证**
- `grep 127.0.0.1:19080 tests/` 仅剩 mock 默认参数（如需要）。
- `$env:H3C_TEST_PORT=19123` 下分别单跑 `test-http-layer.ps1`、`test-discover.ps1`、`test-apply.ps1`、`test-accounts.ps1`，全部 exit 0。
- 用 `Get-NetTCPConnection -LocalPort 19123` 确认测试期间监听、结束后释放。

## T2 run-all 并行重构

**改动**（`tests/run-all.ps1` 重写执行部分，保留现有 19 项清单含 test-bios-snapshot.ps1）
1. 参数：`-Workers`（默认 4）、`-Serial`、`-Fast`、`-Filter`、`-Changed`、`-List`。
2. 端口分配：选中序 i → 19100+i，启动前检测占用并顺延（≤20 次），经 `H3C_TEST_PORT` 传给子进程。
3. 工作池：`Start-Process` + stdout/stderr 重定向临时文件；完成即补位；`WaitForExit(200)` + `Sleep 100ms` 轮询。
4. 编码：父进程 `[Console]::OutputEncoding = UTF8`；读文件 UTF-8，失败回退 `-Encoding Default`；用 test-apply 实测中文不乱码。
5. 输出：按清单顺序分块 `=== [k/N] name (exit=.., ..s) ===`；失败也继续；汇总 FAILED 清单 + 非零退出码；结束清理临时文件。
6. `-Fast` 固定 3 个：test-session-cache、test-plan、test-verdict。
7. `-Changed` 按设计 4.5 节实现（git 变更 → 测试映射；共享/未知回退全量）。

**验证**
- `-List` 输出 19 项且顺序与清单一致。
- `-Fast` 仅 3 项且总耗时 ≤10s。
- `-Filter 'test-http-layer.ps1,test-discover.ps1'` 并行通过；同组 `-Serial` 通过。
- 选 6 个含 mock 测试（http-layer、connect-cache、discover、accounts、apply、step）`-Workers 4` 全绿，输出无乱码。
- `-Changed` 三类输入（改 test 文件 / 改 H3C-Redfish-Lib.ps1 / 改 H3C-Apply-All.ps1）映射符合规则。

## T3 mock reset + 复用

**改动**
1. `tests/Mock-Redfish-Server.ps1`：服务进程新增 `POST /redfish/v1/_mock/reset` → 重建 StateFile（`Set-MockDb`）、重载 `$db`、清空 LogFile、重置会话表/authcode/`MockFru412Fired`、返回 204，该请求不写日志。
2. `Start-Mock`：签名（含 Port/AuthMode/User/Pass/各 switch/FruGen）；存活进程签名一致且未显式传 `-StateFile`/`-LogFile` 时走 reset 复用，否则走原重启路径。复用路径同样更新 `$script:Mock*` 变量。

**验证**
- test-apply（18 次 Start-Mock）、test-accounts、test-http-layer 单跑全绿。
- 复用场景日志从空开始、StateFile 为初始值（用断言或临时调试输出确认）。
- 显式 `-StateFile` 的场景（test-apply 1b/1e 等）仍走重启，行为不变。

## T4 文档与注释

**改动**
- `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md` 各新增「测试运行（开发/发布门禁）」小节：手动全量命令、常用参数、`-Fast/-Filter/-Changed` 定位、全量门禁建议。
- `tests/run-all.ps1` 头部注释更新为新参数语义。
- 不改 `VERSION`（1.6.0 由 BIOS 快照功能 T3 负责）。

**验证**：命令可直接复制执行；两本手册描述一致。

## T5 最终复查与交付

- 整支 diff 复查（重点：并行池边界、端口顺延、编码、reset 状态复位、Changed 回退）。
- 性能对照：4 个重型测试（apply/step/accounts/fru）串行 vs `-Workers 4` 墙钟时间，记录数据。
- 交付给用户：手动全量命令（默认并行 4）+ `-Serial` 排查方式；全量由用户执行确认。

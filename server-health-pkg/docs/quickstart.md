# 一键使用（server-health 巡检包）

一页纸：照抄一条命令，拿结论。需要背景和分支细节时看 [README.md](README.md)、[usage-manual.md](usage-manual.md)。

三条前提：Linux 侧用 `sudo`（否则大量判定退成 SKIP）；输出目录必须在可写介质（U 盘、本机盘都行，**不会**写到 `/tmp`）；路径含空格一律加引号。

---

## 一、Linux 带内：一条命令

```bash
cd /path/to/server-health-pkg      # 解压后的包目录（U 盘挂载点也行）
sudo bash health.sh                # 不带参数 = 交互菜单
```

菜单里选 **`1` 一键巡检**：先快检出结论，再自动接着跑全量取证，共用同一个 run 目录。

不想进菜单，直接一条：

```bash
sudo bash health.sh full --out /path/to/sh-out       # 全量取证（慢一些，证据最全）
sudo bash health.sh snapshot --out /path/to/sh-out   # 只要 ≤90 秒的快检结论
sudo bash health.sh full --out /path/to/sh-out --profile h620-g50-ubuntu2404   # 指定机型
```

产物、退出码、结论怎么读，都在下一节。

---

## 二、U 盘（Linux Live 引导现场）

```bash
cd "/media/user/USB/server-health-pkg"
sudo bash health.sh verify-pre --out "/media/user/USB/sh-out"   # 可选：7 项自检，先把环境问题挡住
sudo bash health.sh full --out "/media/user/USB/sh-out"         # 证据直接落在 U 盘，重启不丢
```

写保护没放开时工具会直接中止并报中文原因——放开写保护开关，或把 `--out` 指到可写目录，重跑即可。

---

## 三、Windows 接 BMC（只跑带外）

口令只从环境变量或交互输入进，不写命令行、不落盘：

```powershell
$env:SH_BMC_USER = 'svc-oob'
$env:SH_BMC_PASS = '******'        # 不设会交互输入（不回显）

powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 `
    -Address 192.168.1.20 -Out D:\oob -SkipCertCheck
```

BMC 是自签证书时必须带 `-SkipCertCheck`；默认 `-Protocol Redfish`，失败自动回退只读 ipmitool。

---

## 四、WinPE / FirPE：一条命令

有 PowerShell（最常见）：参数写在命令后面，`.cmd` 会原样转给 `Collect-Bmc.ps1`。

```cmd
windows\Invoke-WinPE.cmd -Address 192.168.1.20 -Out D:\oob -SkipCertCheck
```

没有 PowerShell、只有 `ipmitool.exe`：这时才用环境变量（分支② 只读 IPMI，只产 `D:\oob\raw\`，**不产 `findings.tsv`**）。

```cmd
set SH_BMC_ADDR=192.168.1.20
set SH_BMC_USER=svc-oob
set SH_BMC_PASS=******
set SH_WINPE_OUT=D:\oob
windows\Invoke-WinPE.cmd
```

- 有 PowerShell：退出码同 `Collect-Bmc.ps1`（`0` 无 FAIL / `1` 有 FAIL / `2` 参数或运行错误；缺 `windows\Collect-Bmc.ps1` 也是 `2`）。
- 只有 ipmitool：跑只读 IPMI 命令并落盘 `raw\`，恒退 `0`。
- 两者都没有：打印中文只读命令清单，恒退 `0`。

两个分支恒退 `0` 是有意设计——环境不全不中断现场流程。

口令放 `SH_BMC_USER` / `SH_BMC_PASS`（两个分支都读），不设则交互输入，不落盘、不打印。

---

## 五、带内 + 带外合并成一份正式报告

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 `
    -RunDir 'D:\sh-out\server-health-<机器>-<时间>' -OobDir D:\oob -Out D:\report
```

只拼接、重计数、渲染、打包，不重判。两端机器身份不一致默认拒绝（退出码 `2`），确认是同一台才加 `-AllowMachineMismatch`。

---

## 六、跑完看什么（三步）

1. **退出码**：`0` 无 FAIL（可有 WARN）；`1` 有 FAIL；`2` 参数/运行错误（**不要**当通过）。
2. **一页结论**：`<run>/phase-pre/summary.txt`，三段——总判定 → 关键 FAIL/WARN → 统计与资产；直接贴工单。
3. **给人看的报告**：`<run>/phase-pre/report.html`，自包含，双击即开。

发人：先发 `server-health-summary-<id>-<ts>.zip`（对外精简，证据已逐行脱敏）；对方要完整现场时才发 `server-health-<id>-<ts>.tar.gz`（内部全量）。附上 `manifest.sha256`。

---

## 七、结论不对味，先查这三条

| 现象 | 原因 |
| --- | --- |
| SKIP 一大片 / 没有 FAIL 也别高兴 | 没用 root，用 `sudo` 重跑 |
| `$'\r': command not found` | `.sh` 被 Windows 编辑器存成了 CRLF，转回 LF |
| 退出码 `2` | 输出目录不可写、自检未通过、规则/报告失败；按终端中文原因修完再跑 |

总判定口径：有 `FAIL` 即 FAIL；否则有 `WARN` 即 WARN；否则 PASS。**`SKIP` 不算通过**，`SKIP>0` 时不会写"无异常"。

例外一态：判定结果缺失、0 行判定、或全部判定都 `SKIP` 时，总判定写 **"不可用"**——这不是通过。退出码上：判定缺失 / 常规 0 行判定退 `2`；全部 `SKIP`（以及 WinPE 只带外）退 `0`，但报告已写明未判定项，回去补 root / 补工具 / 重跑。

---

## 八、还想更细

| 想要 | 看哪个 |
| --- | --- |
| 包结构、退出码、五态、常见坑 | [README.md](README.md) |
| 按场景选做法（快检 / 全量 / 修前修后对比 / U 盘 / WinPE）、交付包怎么发、8 类排障 | [usage-manual.md](usage-manual.md) |
| 逐参数速查（`health.sh`、`baseline`、`verify-pre`、Windows 三个脚本、`pack.ps1`、环境变量） | [cli-reference.md](cli-reference.md) |
| 完整现场流程（U 盘 Live / WinPE 两条路径） | [operation-manual.md](operation-manual.md) |
| 分层、契约、防假绿机制 | [architecture.md](architecture.md) |
| 每条判定的处置手册 | [runbook/](runbook/)（文件名就是判定 id） |

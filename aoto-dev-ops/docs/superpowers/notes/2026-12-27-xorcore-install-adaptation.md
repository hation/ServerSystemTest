# 交付记录：中科可控（XorcoreBMC）安装适配（v1.5.0，非破坏性部分）

- 日期：2026-12-27
- 规格：`aoto-dev-ops/docs/superpowers/specs/2026-12-27-xorcore-install-adaptation-design.md`
- 计划：`aoto-dev-ops/docs/superpowers/plans/2026-12-27-xorcore-install-adaptation.md`（Task 6 非破坏性部分）
- 范围：失败提示映射、文档、VERSION 1.5.0、回归、打包部署、真机 10.0.0.10 可逆验证；**未执行**完整安装/重启/改 BIOS/清盘/git 提交。

## 1. 改动内容

- `scripts/Bat-Report.ps1`：`Get-BatFailureAction` 补充 `MEDIA_MOUNT_FAILED` 的 NFS/Xorcore 排查提示（TCP/UDP 111/2049/20048 与防火墙、导出名/绑定 IP、`share.unc` 用控制机 IP、文件名仅 `[A-Za-z0-9._-]`）；新增 `FAILED(NFS_HOST_MISSING)`、`FAILED(NFS_HOST_START_FAILED)` 提示。
- `scripts/Bat-Deploy-Lib.ps1`：`Invoke-BatHostPipeline` 中 `Start-BatNfsHost` 失败分支返回 `FAILED(NFS_HOST_START_FAILED)`（保留脱敏原因）。
- `tests/test-xorcore-adapt.ps1`：新增 8i（NFS 宿主启动失败返回 `NFS_HOST_START_FAILED`、不挂载/卸载）与第 11 节失败提示映射及 `summary.md` 建议断言。
- `tests/test-monitor.ps1`：桩 `Invoke-CurlRaw` / `Get-Rf` 增加 `-NoMemo` 参数，修复既有 `test-monitor.ps1` 因 `Bat-Monitor.ps1` 使用 `-NoMemo` 导致的参数绑定失败（仅测试桩，不改生产脚本）。
- 文档：`docs/operation-manual.md`（新增 §15 中科可控安装说明，更新预检/安装/收尾/失败表/§14.2）、`docs/gui-manual.md`（版本 v1.5.0、安装流程、5.7 Xorcore 说明、报错表、收尾）、`README.md`（版本 1.5.0、前置条件、能力列表、失败码表）；同步设计文档与计划的小不一致（槽位补 `Inserted`、NFS 宿主命名互斥、`cleanup -AllowPartial`、共享层 `Invoke-Rf` GET 重试、3.1 失败信息措辞、验收挂载判据）。
- `VERSION`：`1.4.1` → `1.5.0`（仅 `aoto-dev-ops/VERSION`）。

## 2. 回归与打包部署

- `tools\dev\build.ps1 -Target aoto -Test`：成功，450 用例通过 / 0 失败。
- `build\Test-SharedSync.ps1`：78 项全部与 canonical 一致。
- `aoto-dev-ops\tests\test-*.ps1` 全部 16 个脚本测试逐个运行均 exit 0（含 `test-xorcore-adapt.ps1`、`test-http-retry.ps1`、`test-monitor.ps1`）。
- 打包：`aoto-dev-ops\gui\pack-gui.ps1` → `Version: 1.5.0`，`aoto-dev-ops-gui.zip` / `aoto-dev-ops-gui-v1.5.0.zip`（66,978,135 字节、40 entries）。
- CLI 包同步更新：`aoto-dev-ops\dist\h3c-batch-osdeploy.zip` / `h3c-batch-osdeploy-v1.5.0.zip`（264,586 字节，2026-12-27 16:23:59）。
- 部署：`tools\dev\deploy.ps1 -Target aoto` 成功；`C:\aoto-dev-ops-gui\VERSION=1.5.0`，脚本与仓库哈希一致，`Aoto-DevOps-Gui.exe` 72,300,937 字节（2026-12-27 16:18:12），部署前无运行中的 GUI 进程。

## 3. 真机 10.0.0.10 可逆验证

凭据仅从 `C:\aoto-dev-ops-gui\config\credentials.json` 在内存解密，未打印/落盘；未调用 `Start-BatInstall`，未重启/改 BIOS/清盘。

- 预检：`Ok=True`、`Brand=XorcoreBMC`、`MediaBackend=nfs`、`SlotMatch=mediaTypes`、`Firmware=3.30`；日志 `品牌 XorcoreBMC 跳过固件门槛校验（实际固件 3.30）`，无 `FIRMWARE_TOO_OLD`。
- 槽位：`CD1`（`MediaTypes=CD`，Insert/Eject 动作路径来自资源 Actions）、`HD1`（`MediaTypes=USBStick`）。
- 存储/RAID：`RAIDStorage1` 有 1 卷（`LogicalDrive0`，`Enabled/OK`）；`Resolve-BatRaidAction` 与 `Invoke-BatRaidPrepare`（`createIfAbsent=false`）均返回 `Action=UseExisting`、`Controller=RAIDStorage1`。
- NFS 宿主：`Start-BatNfsHost` 使用部署后的 `C:\aoto-dev-ops-gui\Aoto-DevOps-Gui.exe`，ready JSON `{"status":"ready","port":2049,"mountPort":20048,"rpcbindPort":111,"export":"OSDEPLOY",...}`；111/2049/20048 TCP+UDP 均在监听。
- 挂载：CD1 挂 ISO、HD1 挂 1MB 临时镜像；两次均以 `Inserted=true+Image匹配` 判据成功并记 INFO（`Connected` 字段 BMC 未返回，按 falsy 处理）。
- 卸载：HD1、CD1 依次 `Dismount-BatVirtualMedia -Backend nfs` 真实 Eject；最终读槽 `Inserted=False`、`Image=''`、`Connected` 字段缺失（falsy）。
- 清理：`Stop-BatNfsHost` 后无残留 `Aoto-DevOps-Gui` 进程；111/2049/20048 TCP/UDP 无监听；临时镜像、ready/log 与临时脚本均已删除；share 根仅保留原 ISO。
- NFS 日志末尾可见 BMC 10.0.0.10 的 portmapper GETPORT、MOUNT、NFSv3 GETATTR/READ/FSINFO 等调用均为 `ok`。

## 4. 遗留与未覆盖

- 未执行完整无人值守安装（`Start-BatInstall`/重启/清盘/BIOS），需用户确认后另行验收。
- 真机 `Connected` 字段缺失（非明确 `false`），代码按 `[bool]$null = false` 判定；文档已按“可能持续为 false/未返回”描述。
- `test-monitor.ps1` 桩修复属既有测试与 `Bat-Monitor.ps1 -NoMemo` 的漂移，未改动 `Bat-Monitor.ps1` 生产逻辑。

## 5. 后续修复：Kylin 目标盘动态选择（%pre）

- 真机事实：应答盘为 64MB FAT32、卷标 `OEMDRV` 的虚拟 USB（HD1），在安装器中占 `/dev/sda`；目标盘为 RAID 逻辑盘 `/dev/sdb`（1.1T）。原 ks 写死 `@@DISK@@`（`diskIndex=0`→`sda`）导致安装器停在“安装目的地未选中”。
- `templates/kylin-ks.template`：第 9–14 行替换为 `%pre --interpreter=/bin/bash --log=/tmp/bat-disk-detect.log --erroronfail` 动态选盘脚本 + `%include /tmp/bat-disk.ks`。脚本识别应答盘（`/dev/disk/by-label/OEMDRV` → `readlink -f` + `lsblk -no PKNAME`），遍历 `lsblk -dn -o NAME,TYPE,RM,RO` 的整盘，排除应答盘/可移动盘（`RM=1`）/只读盘（`RO=1`）/光驱/`FSTYPE=iso9660`/小于 1GiB 设备（`OEMDRV` 卷标大小写不敏感 `grep -qxi`）；优先 `PREFERRED`（`diskIndex` 渲染，默认 `0`→`sda`），仅 `PREFERRED="sda"` 且不在候选时回退最大候选盘，非 `sda` 且不在候选时失败（不静默改选其他盘）；最多重试 5 次（间隔 2s，第 5 次失败后不再 sleep）；把 `ignoredisk`/`clearpart`/`part`/`bootloader`（均用 `$target`）写入 `/tmp/bat-disk.ks`；找不到目标盘输出中文错误并 `exit 1`（`--erroronfail` 中止安装，不生成 `/tmp/bat-disk.ks`）。
- `scripts/Bat-AnswerMedia.ps1`：仅更新 `Get-BatAnswerDiskName` / `New-BatKylinKs` 注释，函数签名与 `@@DISK@@` 渲染逻辑不变。
- `tests/test-answer.ps1`：断言渲染 ks 含 `%pre --interpreter=/bin/bash`、`--erroronfail`、`PREFERRED="sda"`/`PREFERRED="sdb"`、`%include /tmp/bat-disk.ks`，不再出现静态 `ignoredisk --only-use=sda` / `bootloader --boot-drive=sda` / `--drives=sda` / `--ondisk=sda`；`%pre` 与 `%end` 配对且 `%include /tmp/bat-disk.ks` 位于 `%end` 之后顶层（不在 `%pre` 内容中）；模板含 `OEMDRV` 排除、`RO` 列与 `iso9660` 过滤、`grep -qxi "OEMDRV"`、非 `sda` 优先盘不可用不静默回退与 `sleep` 守卫断言；其余断言保留。`test-answer.ps1` 运行通过（exit 0）。
- 自检（开发期 WSL）：模板与渲染 ks 的 `%pre` 脚本 `bash -n` 均通过；模拟 `lsblk`/`readlink` 验证：应答盘 sda 被排除时选最大候选盘 sdb、`PREFERRED=sdb` 优先于更大 sdc、`PREFERRED=sdb` 不在候选（应答盘/只读）时 exit 1 且不生成 `/tmp/bat-disk.ks`、`RO=1`/`iso9660`/小写 `oemdrv` 设备被排除、无候选盘时 exit 1 且不生成 `/tmp/bat-disk.ks`、失败场景共重试 5 次且仅 sleep 4 次。
- 文档同步：`docs/operation-manual.md`（§15.1 与 P0 清单第 12 项）、`docs/gui-manual.md`（磁盘序号说明与 5.7）、设计文档 §1/§3.3、计划 Task 8。
- 本轮复审修复（2026-12-27）：[Major] 显式 `diskIndex` 指向非候选盘不再静默回退到最大盘（仅 `PREFERRED="sda"` 回退，非 `sda` 让重试循环继续等盘并最终 `exit 1`、不生成 `/tmp/bat-disk.ks`，错误信息区分两种情况并提示“指定的优先盘 $PREFERRED 不可用（可能为应答盘/可移动盘/光驱/只读盘/iso9660/小于 1GiB 或不存在），为避免误装到其他盘已中止”）；[Minor] `lsblk` 增加 `RO` 列排除只读设备、增加 `FSTYPE=iso9660` 排除；[Minor] `OEMDRV` 卷标匹配 `grep -qx` → `grep -qxi`；[Nit] 第 5 次失败后不再多 `sleep 2`。文档措辞同步：`diskIndex` 是优先盘提示且只映射 `sd*`，显式非 `sda` 不可用会报错中止，多盘环境需核对盘符/容量后再执行，模板排除规则补充只读/`iso9660` 与 OEMDRV 大小写不敏感；旧设计文档 §5.4 增加交叉说明。

## 6. Task 7：XorcoreBMC 无 BootProgress 的完成判定回退

- 背景：真机 `XorcoreBMC` 3.30 的 `Systems/1` 不返回 `BootProgress`（`PowerState=On`，一次性引导消费后 `BootSourceOverrideEnabled=Disabled`），原判据永远等不到 `OSRunning`/`OSBootComplete` → `TIMEOUT`；每次主机启动周期产生 1 条 `BIOS POST complete`，完整无人值守安装（CD 引导 + 硬盘 OS）共 2 条新事件。
- `scripts/Bat-Monitor.ps1`：`Get-BatInstallEvidence` 增加 `HasBootProgress`；新增 `Get-BatAuditLogSnapshot`（只读最新 20 条，集合 `Members` 逐条 GET，只采集稳定的 `EventTimestamp`/`Message`/`Severity`，严禁 `Created`）、`New-BatAuditLogBaseline`、`Get-BatAuditLogNewPostComplete`、`New-BatInstallEvidenceView`；`Wait-BatInstallComplete` 增加 `-Brand` 与 `-AuditBaseline`：`BootProgress` 非空走原判据（`PowerState=Off` 对所有帧无条件累计），缺失/空时走 AuditLog 回退（`Message` Trim 后精确等于 `'BIOS POST complete'` 且不在基线集合/晚于基线最大值，按 `EventTimestamp` 去重，新增 >= 2 且 `PowerState=On` 且 `BootSourceOverrideEnabled=Disabled` 或缺失 → 成功），超时证据/日志含新增次数与最新 `EventTimestamp`。
- `scripts/Bat-Deploy-Lib.ps1`：`Invoke-BatHostPipeline` 把 `$precheck.Brand` 传给 `Wait-BatInstallComplete`；`XorcoreBMC` 在 `Start-BatInstall` 启动主机**之前**预读 AuditLog 建立基线并记录日志（失败记 WARN 不阻断，等待阶段重试），通过 `-AuditBaseline` 传入；非 Xorcore 品牌不预读。
- 测试：`tests/test-xorcore-adapt.ps1` 新增 7.7a~o（Xorcore 成功/仅 1 条超时/去重/GET 容错/H3C 回归/非 Xorcore 回退/Override 缺失/Off 或 Enabled 超时/早于基线最大时间旧事件不计入/`BIOS POST begin` 不计数/单次快照 2 条直接成功/传入 `-AuditBaseline` 不内部预读/H3C Off 帧缺 BootProgress 仍累计 sawOff）与 8j（流水线在 `Start-BatInstall` 前预读 AuditLog 并把基线传给等待函数）；`tests/test-monitor.ps1` 补 `HasBootProgress` 断言。
- 文档同步：`docs/operation-manual.md` §15.4 与 `DONE_UNVERIFIED` 处置、`docs/gui-manual.md` 5.7、设计文档 §3.3、计划 Task 7（Step 1~4 已勾选）。
- 本轮复审修复：`PowerState=Off` 累计移出 `BootProgress` 分支；基线时机前移到 `Start-BatInstall` 之前并通过 `-AuditBaseline` 传入（修复第 1 次启动 `BIOS POST complete` 被并入基线的竞态）；`Message` Trim 后精确比较；不可解析时间戳不覆盖已解析最大值；补充注释与已知限制文档。
- 已知风险（启动前基线预读失败的降级路径）：启动前预读 AuditLog 失败时仅记 WARN（不阻断，WARN 文案已提示风险），等待阶段会重试建立基线；若第 1 次启动的 `BIOS POST complete` 在基线建立前产生，可能被并入基线导致漏计而超时；不增加重试循环或改变现有行为。
- 测试结果（本轮）：`test-monitor.ps1` PASS、`test-xorcore-adapt.ps1` PASS、`test-orchestrator.ps1` PASS；补充回归 `test-precheck.ps1`、`test-media.ps1`、`test-entry.ps1`、`test-e2e-mock.ps1` 均 exit 0。

## 7. Task 9：Kylin 补丁 ISO（OEMDRV 自动检测未触发，2026-12-27）

- 16:44 首次真机安装（10.0.0.10，`XorcoreBMC` 3.30，Kylin V10 SP3）停在语言选择页：应答镜像内容正确（WSL `blkid` 验证 `LABEL=OEMDRV`、根目录有 `ks.cfg`），真机 `lsblk` 也能看到 64MB `OEMDRV` 设备，但安装器中 `/run/install/ks.cfg` 不存在（initrd 的 OEMDRV 自动检测规则未触发）。
- 诊断后由用户确认采用补丁 ISO 副本方案：原 ISO 不改；等长覆写 ISO 内 3 处引导配置（`/EFI/BOOT/grub.cfg` 在 ISO 中 2 处：根目录与 `/images/efiboot.img` 内副本；`/isolinux/isolinux.cfg` 1 处），在 3 个安装引导项（默认安装、`Test this media & install`、`basic graphics mode`）的 `linuxefi`/`linux` 行追加 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`，`Rescue` 项不注入。
- 补丁副本：`C:\ProgramData\AotoDevOps\share\Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260-ks.iso`（同目录原 ISO 文件名无 `-ks`）；文件字节数不变（4,685,445,120）；原 ISO SHA256 `576A6C64A288840B0794E861518D79433E2D8B4B5D426BDF05D553BB27BCCBBE` 不变，补丁 ISO SHA256 `C111445AAAA94CF3A60494251CC074179E9DF4D97B987B43E548D9B9AB1CB481`。
- 17:44 真机验证：补丁 ISO 启动后跳过语言选择页、进入“安装信息摘要”，安装器中 `/run/install/ks.cfg` 存在（`prepare -Iso` 指向补丁 ISO）。
- 随后暴露磁盘选择问题（应答盘 `OEMDRV` 占 `/dev/sda`，目标盘为 RAID 逻辑盘 `/dev/sdb`），已由 Task 8 的 `%pre` 动态选盘修复，可继续无人值守安装。
- 待办：补丁 ISO 生成目前为一次性操作，尚未产品化为仓库脚本（仓库内暂无生成脚本/命令）。

## 8. 真机验收后修复：Kylin sysUser 不能为 root

- 真机验收后发现配置问题：`credentials.json` 的 `system.sysUser` 被配成了 `root`，导致生成的 ks 同时出现 `rootpw --iscrypted ...` 与 `user --name=root --iscrypted --groups=wheel --password=...`（重复/不规范配置）。设计上 `sysUser` 应为普通用户（默认 `kylin`），root 口令只由 `rootPassword`（`rootpw`）设置。
- 本次防护：`scripts/Bat-AnswerMedia.ps1` 的 `New-BatKylinKs` 开头增加校验（在 `Get-BatCryptHash` 与读取模板之前），`$SysUser` 去除首尾空白后大小写不敏感等于 `root` 时抛出中文错误 `系统用户名 sysUser 不能为 root（root 口令由 rootPassword 设置），请配置普通用户（如 kylin）`；`tests/test-answer.ps1` 新增 `root`/`ROOT`/` root `（大小写与首尾空白）变体与 `New-BatAnswerImage -Os kylin` 传 `sysUser='root'` 在生成镜像前抛错的用例；`docs/operation-manual.md`、`docs/gui-manual.md` 补充 `system.sysUser` 不能为 `root` 的说明。

## 9. 真机修复：Kylin 控制台 root 登录失败（crypt 哈希含回车符）

- 现象：真机 Kylin 安装完成后，控制台输入正确 root 口令仍登录失败。
- 排查：`scripts/Bat-AnswerMedia.ps1` 的 `Get-BatCryptHash` 原先经 PowerShell 5.1 管道把口令传给原生进程（`$Password | & wsl -e openssl passwd -6 -stdin`）。PS5.1 管道向原生进程 stdin 写入的是 `口令 + CRLF`，而 `openssl passwd -6 -stdin` 只去掉 `\n`、保留 `\r`，导致生成的 `$6$...` 哈希实际对应“口令 + `\r`”。实测：工具生成的哈希用 `crypt("口令\r", hash)` 才 MATCH、`crypt("口令", hash)` 不 MATCH；而 `printf "%s" "口令" | openssl passwd -6 -stdin` 的输出与明文 MATCH。
- 修复：`Get-BatCryptHash` 改用 `System.Diagnostics.ProcessStartInfo`（`UseShellExecute=$false`，重定向 stdin/stdout/stderr）执行候选命令（先 `openssl passwd -6 -stdin`，再 `wsl -e openssl passwd -6 -stdin`）；口令按 UTF-8 无 BOM 的精确字节写入子进程 stdin（`StandardInput.BaseStream.Write` + `Flush` + `Close`，不附加换行/回车）；读取 stdout/stderr 并 `WaitForExit()`，退出码非 0 或输出不以 `$6$` 开头则尝试下一候选，全部失败仍抛 `缺少 crypt 口令生成工具（需要 WSL 或 openssl）`；预哈希直通（`^\$[156y]\$`）与“明文不进 argv/日志/异常”的约定保持不变。
- 回归：`tests/test-answer.ps1` 新增用例——`wsl` 可用时 `Get-BatCryptHash -Password 'Admin@123.'` 须匹配 `^\$6\$`，并用 `wsl -e perl -e 'my ($pw,$hh)=@ARGV; print((crypt($pw,$hh) eq $hh) ? "MATCH" : "NO")' 'Admin@123.' $h` 断言 `MATCH`；仅 `openssl` 可用时以同 salt + 精确字节 stdin 重算并断言等于 `$h`；两者都不可用输出 SKIP 不失败。
- 处理：重新打包部署后重新生成应答盘、重装真机验证控制台 root 登录成功。
- 说明：第 8 节 `sysUser=root` 重复配置**不是**本次登录失败的主因（已单独加校验防止配置错误），主因即上述 `\r` 回车符问题。

## 10. 真机验收反馈：Kylin 需要图形界面（UKUI 桌面）

- 反馈：真机验收要求安装图形化界面，原 `%packages` 仅 `@^minimal-environment`（最小化命令行）。
- 修改：`templates/kylin-ks.template` 的 `%packages` 由 `@^minimal-environment` 改为 `@^kylin-desktop-environment`（Server with UKUI GUI，ISO comps.xml 环境组 id），保留 `openssh-server`；文件末尾新增 `%post --log=/root/ks-post.log` 执行 `systemctl set-default graphical.target`（chroot 内离线、幂等，日志 `/root/ks-post.log`）；`%pre` 动态选盘、分区、rootpw、user、selinux、firewall、services、reboot 均不变。
- 测试：`tests/test-answer.ps1` 新增断言——渲染 ks 与模板含 `@^kylin-desktop-environment`、不含 `@^minimal-environment`、含 `openssh-server`、含 `%post` 段内 `systemctl set-default graphical.target` 且 `%post`/`%end` 配对。
- 文档同步：`docs/operation-manual.md`（§15.1 与 `DONE_UNVERIFIED` 处置）、`docs/gui-manual.md`（5.7 与 `DONE_UNVERIFIED` 复核步骤）、设计文档 §3.3。

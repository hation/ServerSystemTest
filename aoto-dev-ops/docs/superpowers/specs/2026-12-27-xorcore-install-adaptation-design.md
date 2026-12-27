# 中科可控（XorcoreBMC）安装适配设计文档

- 日期：2026-12-27
- 状态：待评审
- 范围：`aoto-dev-ops`（Core 新增 NFS 服务端、安装脚本、GUI 调用参数、测试、文档）、`shared/powershell/H3C-Redfish-Lib.ps1`（仅 `Invoke-CurlRaw` 参数）

## 1. 背景与现场证据

目标机：10.0.0.10，GreatWall RH5260 V61，品牌识别 `XorcoreBMC`，Redfish 1.9，BMC Firmware 3.30。

已确认的兼容问题（真机探测）：

1. **固件门槛**：`Bat-Precheck.ps1` 默认 `firmware.minHdm=3.31`，本机 3.30 → `FIRMWARE_TOO_OLD`。
2. **虚拟介质**：
   - 槽位为 `CD1`（`MediaTypes=["CD"]`）与 `HD1`（`MediaTypes=["USBStick"]`），动作路径是资源内的
     `/redfish/v1/Managers/1/VirtualMedia/CD1/Actions/VirtualMedia.InsertMedia` 与 `.../EjectMedia`；
     现有脚本写死 `CD`/`HD` 与 `VmmControlType` 请求体。
   - `InsertMedia` 只接受 `Image` 字段（传 `TransferProtocolType`/`WriteProtected` 报 PropertyUnknown）。
   - `Image` 仅接受 `nfs://{server_ip}/{server_path}/{ImageName}`：`http://` 被格式校验拒绝；
     `cifs://` 返回 400 `ResourceCreationConflict: 'error already mounted and inserted status 3'`，
     且抓包确认 BMC 从未连接控制机 445；本机为 Windows 11 家庭版，无 NFS 服务端。
   - 当前 CD1 可能残留 `status 3` 状态，需先 `EjectMedia` 复位（POST `{}` 返回 200）。
3. **RAID/存储**（2026-12-27 用户已在 BIOS 预配 RAID 后复核）：
   - `/redfish/v1/Systems/1/Storages` 有 `RAIDStorage0`、`RAIDStorage1`（控制器 `IOC2250`）。
     预配后 `RAIDStorage1`：`Drives=1`（`/Chassis/1/Drives/HDDPlaneDisk1`，Seagate ST1200MM0009 1.2TB SAS）、
     `Volumes=1`（`LogicalDrive0`）；`RAIDStorage0` 仍为空。
   - `LogicalDrive0`：`Status.State=Enabled`、`Status.Health=OK`、`Oem.Public.VolumeState=Optimal`、
     `Oem.Public.VolumeRaidLevel=RAID0`、`CapacityBytes=1171259392`（疑为 KiB 单位，×1024≈1.17TB）。
   - 用现有脚本函数实测 `Get-BatStorageInventory` + `Resolve-BatRaidAction`：
     `Ready=True` → `Action=UseExisting`、`ControllerId=RAIDStorage1`。**RAID 阶段无需改代码。**
   - 物理盘 `Status.State` 显示 `Absent`（BMC 字段异常），但卷状态 Enabled/OK；现有流程只用卷，不影响。
   - 存储资源无 `Actions`、无 `Oem` 建卷入口 → 工具不能远程建卷，需用户预配（已完成）。
4. **安装期 HTTP**：attempt1 出现 HDM 连接 30s 超时（偶发），需 `--ssl-no-revoke` 与幂等读重试。
5. **完成判定**（真机实测确认）：XorcoreBMC 3.30 的 `/redfish/v1/Systems/1` **不返回 `BootProgress` 字段**
   （`PowerState=On`；一次性引导被消费后 `Boot.BootSourceOverrideEnabled=Disabled`），
   `Wait-BatInstallComplete` 原判据永远等不到 `OSRunning`/`OSBootComplete` → `TIMEOUT`。需按品牌/字段缺失回退到 AuditLog 判据（见 3.3）。
6. **目标盘选择**（真机确认）：应答盘为 64MB FAT32、卷标 `OEMDRV` 的虚拟 USB（HD1），在安装器中占 `/dev/sda`；
   真正目标盘是 RAID 逻辑盘 `/dev/sdb`（1.1T）。原 ks 写死 `ignoredisk --only-use=@@DISK@@`（默认 `0`→`sda`）
   会把应答盘当目标盘，安装器停在“安装信息摘要 / 安装目的地未选中”。改为 ks `%pre` 动态选盘（见 3.3）。
7. **OEMDRV 自动检测未触发**（真机确认）：`XorcoreBMC` 3.30 安装 Kylin V10 SP3 时，应答镜像内容正确
   （WSL `blkid` 验证 `LABEL=OEMDRV`、根目录有 `ks.cfg`），真机 `lsblk` 也能看到 64MB `OEMDRV` 设备，但安装器中
   `/run/install/ks.cfg` 不存在（initrd 的 OEMDRV 自动检测规则未触发），安装停在语言选择页。由用户确认采用
   补丁 ISO 副本注入 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`（见 3.7）。

其他事实：控制机以太网 `10.0.0.110/24`（与 BMC 同网段）；麒麟 ISO 4.36GB（4,685,445,120 字节），
已在 `C:\ProgramData\AotoDevOps\share` 有硬链接；现有 Kylin 无人值守通过 FAT 镜像（卷标 `OEMDRV`，
根目录 `ks.cfg`）挂 HD 虚拟介质实现。

## 2. 目标 / 非目标

### 目标
- `XorcoreBMC` 可完成**无人值守**安装：固件门槛不误拦、虚拟介质动态槽位、内置只读 NFSv3 服务端
  提供 `nfs://` 介质源、CD 槽挂 ISO、HD 槽挂 answer 镜像、重启引导、等待完成与收尾。
- RAID：用户已预配 RAID0，实测现有 `UseExisting` 逻辑可直接识别（已用真实 BMC 验证），不新增 RAID 代码与配置开关。
- 安装期 Redfish 请求稳健性：规避 schannel 吊销检查超时，幂等 GET 有限重试。
- H3C 原有 SMB/CIFS 流程、Windows/Kylin 应答盘逻辑不回归。

### 非目标
- 不做 Redfish 远程建 RAID（硬件/固件未暴露盘与动作，无可用入口）。
- 原 ISO 不重打包/不修改；生成补丁副本注入 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`（真机证实 OEMDRV 自动检测未触发后由用户确认采用，见 3.7）。历史说明：最初非目标为“不做 ISO 重打包/注入 `inst.ks`（若 T0 验证 HD 槽无法通过 NFS 挂 answer，另立方案）”。
- 不改变 GUI 精简模式字段与凭据存储格式；不改发现页。
- 不引入任何第三方依赖或外部可执行程序（NFS 服务端用 .NET BCL Socket 实现）。

## 3. 设计

### 3.1 运行形态：复用 GUI exe 子进程（用户已选）

- 新增 `AotoDevOpsGui.Core/Nfs/`：纯 .NET 8 只读 NFSv3 服务端（无第三方依赖）。
- 宿主入口：`Aoto-DevOps-Gui.exe --nfs-server --root <共享根> --export <导出名> --allow <BMC IP> --ready-file <文件> [--port 2049] [--rpcbind-port 111]`（实际主名 `Aoto-DevOps-Gui.exe`，脚本同时兼容旧名 `AotoDevOpsGui.exe`）。
  WPF `App` 启动时若检测到 `--nfs-server` 参数，不启动窗口，直接跑控制台式服务端，写 ready 文件后阻塞直到进程被终止。
- 脚本侧：`Batch-OSDeploy.ps1` / `Bat-Deploy-Lib.ps1` 新增参数 `-NfsHostExe`（GUI 调用时传自身 exe 路径；
  独立命令行未传时按脚本同目录/运行目录查找 `Aoto-DevOps-Gui.exe`（兼容旧名 `AotoDevOpsGui.exe`），找不到则报 `NFS_HOST_MISSING`）。
- 生命周期：挂载前启动子进程 → 轮询 ready 文件（超时 15s；WinExe 无 stderr，失败信息取 ready JSON 的 `message` 并附日志文件末尾若干行）→ 安装结束/异常在 `finally` 终止子进程。
- 安全：只读导出（写类 NFS 过程返回 `ROFS`）；绑定地址由现场配置的 `--bind`/控制机 IP 指定（同网段由现场保证）；`--allow` 限制来源 IP 为 BMC；
  不导出共享根以外的路径；不记录凭据。

### 3.2 只读 NFS 服务端协议子集（以 T0 探测结果裁剪）

| 层 | 实现内容 | 说明 |
| --- | --- | --- |
| 传输 | TCP record marking（4 字节长度头 + 末片标志）；UDP 可选 | 默认仅 TCP，探测到 UDP 再补 |
| portmapper 100000 v2（111） | NULL / GETPORT / DUMP | T0 若发现 BMC 先查 rpcbind 则必须；否则可只监听 2049 |
| MOUNT 100005 v3 | NULL / MNT / UMOUNT / EXPORT | `MNT` 同时接受导出根目录与导出根下的文件路径 |
| NFS 100003 v3（2049） | NULL / GETATTR / LOOKUP / ACCESS / READ / READDIR / READDIRPLUS / FSINFO / FSSTAT / PATHCONF | 客户端 mount 时依次调用 GETATTR/FSINFO/FSSTAT/PATHCONF/ACCESS，缺一不可 |
| 写类过程 | SETATTR/WRITE/CREATE/MKDIR/REMOVE/RMDIR/RENAME/SYMLINK 等 | 统一返回 `ROFS` |
| 认证 | 接受 AUTH_NULL / AUTH_UNIX，回复 AUTH_NONE | 只读，忽略 uid/gid |
| 文件句柄 | 32 字节：魔数 + 表索引 + 路径哈希，内存表映射路径 | 进程重启后失效（挂载前启动，无影响） |
| 性能 | READ 支持 64KB–1MB；按句柄缓存只读 FileStream；顺序读 | 4.36GB ISO 顺序读吞吐需压测，目标不低于本地读的 70% |

若 T0 发现 BMC 使用 NFSv2 或 UDP，则补 v2 子集（NULL/GETATTR/LOOKUP/READ/READDIR）与 MOUNT v1，不改变上层接口。

### 3.3 脚本适配

- **品牌能力**（`Bat-Precheck.ps1` 新增 `Get-BatBrandCapabilities`）：
  - 通过现有 `Get-RfCurrentBrandName`（vendor 库）识别当前品牌；`XorcoreBMC` → `MediaBackend='nfs'`、
    `SkipFirmwareGate=$true`（或 `MinHdm=''`）、`SlotMatch='mediaTypes'`；其他品牌保持 `MediaBackend='smb'`、`MinHdm='3.31'`、`SlotMatch='id'`。
  - 固件门槛：`MinHdm` 为空时跳过比较并记 INFO；仍记录实际固件版本。
  - 槽位发现：`Get-BatVirtualMediaSlots` 按 `MediaTypes` 匹配（含 `CD` → CD 角色；含 `USBStick` → HD 角色），
    返回 `{ Role, Id, Path, Connected, Inserted, MediaTypes, InsertAction, EjectAction }`；不再要求 `Id` 字面为 `CD`/`HD`。
    现有 H3C 的 `CD`/`HD` 通过同一逻辑命中。
- **`Bat-Media.ps1`**：
  - 新增 `New-BatNfsUri(Server, Export, FileName)` → `nfs://<ip>/<export>/<fileName>`（校验无空格、无特殊字符；`Export`/`FileName` 拒绝 `.`、以点开头或任何包含 `..` 的值，与 `NfsPathResolver` 一致）。
  - `Mount-BatVirtualMedia` 增加 `-ActionPath`、`-Backend`：NFS 时 body 只含 `Image`；SMB 保持现有 `VmmControlType` 行为。
  - NFS 挂载成功判据（真机 XorcoreBMC 3.30 实测：InsertMedia 返回 200 且槽位 `Inserted=true`、`Image` 正确，但 `Connected` 可能持续为 false，而 NFS 服务端日志证明 BMC 已实际完成挂载并读取数据）：
    InsertMedia 返回 2xx 后轮询槽位（`Get-Rf -Path <SlotPath> -NoMemo`，30×1s），满足任一即视为成功：
    `Connected=true`；或 `Inserted=true` 且（槽位 `Image` 为空或与请求 URI 忽略大小写相等）。
    成功时记 INFO 说明命中的判据；超时抛错并附带最后槽位状态（`Connected`/`Inserted`/`Image`）便于定位。
    Eject 复位与 Insert 请求顺序/body 保持不变。
  - `Dismount-BatVirtualMedia` 支持 `-ActionPath`（EjectMedia）与现有逻辑并存。
    NFS 卸载以 `Connected` 或 `Inserted` 为已挂载判据：只有两者均为 false 才视为已断开直接返回；否则向 `ActionPath` POST `{}`。
    400/404/409 时重读槽位，仅 `Connected` 与 `Inserted` 均为 false 才判幂等成功，否则抛错并附带最后 `Connected`/`Inserted` 状态。
    SMB 分支保持原逻辑（仍按 `Connected` 判定）。
  - NFS 模式挂载前先对目标槽位 Eject（忽略已断开/400/404），消除 `status 3` 残留。
  - `Initialize-BatShare` 仅在 `MediaBackend='smb'` 时调用；NFS 模式跳过 SMB 共享创建（不要求 `share` 凭据）。
  - NFS 宿主命名互斥串行化：`Start-BatNfsHost` 启动子进程前获取 `Global\AotoDevOpsNfsHost`（无权限时回退 `Local\AotoDevOpsNfsHost`）命名互斥体，`Stop-BatNfsHost` 或启动失败回滚时释放。多台 Xorcore 并发安装共用固定端口 111/2049/20048，后一台会等待前一台完成后再启动 NFS 宿主。
  - 清理 `-AllowPartial` 语义：`Get-BatVirtualMediaSlots -AllowPartial` 在清理场景只返回实际存在的 CD/HD 槽位（缺一个角色不返回空数组），逐槽 Eject；单槽失败不阻断其他槽位与引导回落，全部尝试后再汇总失败。
- **`Bat-Deploy-Lib.ps1`**：
  - 根据品牌能力选择介质后端；NFS 模式启动 NFS 子进程（`share.path` 作导出根，导出名取 `share.unc` 末段或默认 `OSDEPLOY`，
    文件名为 ISO/answer 的文件名）；`share.unc` 的 IP 仍用于确定控制机地址，但 URI 用 `nfs://`。
  - CD 槽挂 ISO，HD 槽挂 `answer-<planId>-<ip>.img`（复用 `New-BatAnswerImage -Os kylin`，卷标 `OEMDRV` + `ks.cfg`）。
  - 挂载失败回滚、收尾卸载与停止 NFS 子进程均在 `finally` 中保证。
- **Kylin 目标盘动态选择（`templates/kylin-ks.template`）**：
  - `%pre --interpreter=/bin/bash --log=/tmp/bat-disk-detect.log --erroronfail`（anaconda `preScriptPass` 在解析主 ks 前执行 `%pre`）：
    等待块设备就绪后按 `/dev/disk/by-label/OEMDRV`（`readlink -f` + `lsblk -no PKNAME`）识别应答盘；遍历 `lsblk -dn -o NAME,TYPE,RM,RO`
    的整盘（`TYPE=disk` 且 `RM=0` 且 `RO=0` 且 `sd*`/`hd*`/`vd*`/`xvd*`/`nvme*`），排除应答盘、卷标含 `OEMDRV` 的盘（大小写不敏感，`grep -qxi`）、
    光驱/可移动盘/只读盘（`RO=1`）、`FSTYPE` 为 `iso9660` 的设备与 `/sys/block/<name>/size` 小于 1GiB 的设备；优先 `diskIndex` 渲染出的 `PREFERRED`（默认 `0`→`sda`，不写死 `sdb`），
    仅当 `PREFERRED = "sda"` 且不在候选时回退到最大候选盘；`PREFERRED != "sda"` 且不在候选时视为失败（不静默改选其他盘）；最多重试 5 次（间隔 2s，第 5 次失败后不再 sleep）。
  - 结果写入 `/tmp/bat-disk.ks`（`ignoredisk --only-use=$target`、`clearpart --all --initlabel --drives=$target`、
    `part ... --ondisk=$target`、`bootloader --boot-drive=$target`），主 ks 顶层以 `%include /tmp/bat-disk.ks` 引入（位于 `%pre` 的 `%end` 之后）。
  - 找不到目标盘时输出中文错误到 stderr 并 `exit 1`，由 `--erroronfail` 中止安装（不生成 `/tmp/bat-disk.ks`）；错误信息区分两种情况：非 `sda` 优先盘不可用时明确提示“指定的优先盘 $PREFERRED 不可用（可能为应答盘/可移动盘/光驱/只读盘/iso9660/小于 1GiB 或不存在），为避免误装到其他盘已中止”，默认 `sda` 时提示未找到可用目标盘。
  - `diskIndex` 语义调整为“优先盘提示”（只映射 `sd*`，NVMe 等非 `sd*` 盘无法用 `diskIndex` 指定；默认优先 `sda`，仅当 `sda` 不在候选盘时才由回退逻辑选最大候选盘）：默认/`0` 时若 `sda` 不可用（例如就是 OEMDRV 应答盘）自动改用最大候选盘（真机 `/dev/sdb`）；显式指定非 `sda` 的盘（`diskIndex>0`）不可用时报错中止，不会改选其他盘；多盘环境需核对盘符/容量后再执行（破坏性操作）。
    `Bat-AnswerMedia.ps1` 的 `New-BatKylinKs` 渲染逻辑与签名不变（仅更新注释），`@@DISK@@` 仍渲染到 `PREFERRED`。
  - 独立复审修复（2026-12-27）：显式非 `sda` 优先盘不可用不再静默回退最大候选盘；`lsblk` 增加 `RO` 列并排除只读设备与 `iso9660` 设备；`OEMDRV` 卷标匹配改为大小写不敏感；第 5 次失败后不再多 sleep 2 秒。
  - 真机验收反馈需要图形界面（2026-12-27）：`%packages` 由 `@^minimal-environment` 改为 `@^kylin-desktop-environment`（Server with UKUI GUI，保留 `openssh-server`），文件末尾新增 `%post --log=/root/ks-post.log` 执行 `systemctl set-default graphical.target`，默认图形登录（`%pre` 动态选盘、分区、rootpw、user、selinux、firewall、services、reboot 不变）。
- **`Bat-Raid.ps1`**：**不改**。实测 `LogicalDrive0` 的 `Status.State=Enabled`/`Health=OK` 已被
  `Test-BatRaidVolumeReady` 命中，`Resolve-BatRaidAction` 返回 `UseExisting`；不新增 `skipWhenInventoryEmpty`
  开关，避免在无卷时静默放行。
- **`Bat-Monitor.ps1`**（真机新发现修复：XorcoreBMC 无 `BootProgress` 的完成判定回退）：
  - `Wait-BatInstallComplete` 新增可选 `-Brand`（默认空，兼容既有调用与测试桩）与 `-AuditBaseline`（可选，非 null 时直接作为基线并跳过内部预读），由 `Invoke-BatHostPipeline` 传入预检得到的 `$precheck.Brand`；`XorcoreBMC` 时流水线在 `Start-BatInstall` 启动主机之前预读 AuditLog 建立基线并通过 `-AuditBaseline` 传入。`Get-BatInstallEvidence` 新增 `HasBootProgress` 标记 `Systems/1` 是否返回非空 `BootProgress`。
  - 判定优先级：
    1. `Systems/1` 返回非空 `BootProgress`（H3C 等）：**保持现有判据完全不变**（曾观察到 `PowerState=Off` → 当前 `On`、`BootSourceOverrideEnabled=Disabled`、`BootProgressLastState` 为 `OSRunning`/`OSBootComplete`）。
    2. `BootProgress` 属性不存在/为 `null`/空（XorcoreBMC 3.30 真机不返回该字段）：启用 AuditLog 回退判据。
  - 回退判据（XorcoreBMC）：
    - 建立基线：`XorcoreBMC` 在 `Invoke-BatHostPipeline` 调用 `Start-BatInstall` 启动主机**之前**预读 `/redfish/v1/Managers/1/LogServices/AuditLog/Entries` 最新 20 条（集合 `Members` 只有 `@odata.id`，需逐条 GET 取字段）并通过 `-AuditBaseline` 传入等待函数，避免把第 1 次启动的 `BIOS POST complete` 并入基线；直接调用 `Wait-BatInstallComplete` 时在等待开始预读，其它品牌在首次发现 `BootProgress` 缺失时建立基线。基线记录全部 `EventTimestamp` 集合与最大 `EventTimestamp`（无条目则为空基线）。
    - 每轮轮询（沿用现有 30s 间隔与超时预算）读取最新 20 条，筛选 `Message` Trim 后精确等于 `'BIOS POST complete'` 且 `EventTimestamp` 不在基线集合/晚于基线最大时间的新事件，按 `EventTimestamp` 去重累计（`'BIOS POST begin'` 等不计数）；同时读取 `Systems/1` 的 `PowerState` 与 `Boot.BootSourceOverrideEnabled`。
    - 新增 `BIOS POST complete` 去重计数 >= 2，且 `PowerState=On`，且 `BootSourceOverrideEnabled=Disabled`（字段缺失/为空视为满足）→ 判定完成成功；证据/日志说明“XorcoreBMC 无 BootProgress，按 AuditLog BIOS POST complete 新增 2 次判定”。
    - **只使用 `EventTimestamp`（稳定，ISO8601 带时区/微秒）；严禁使用 `Created`（每次读取都会变，等于读取时刻）**。BMC 时钟与本地时钟有偏差（约 +28s），不拿本地时间与 `EventTimestamp` 直接比较，只做基线比较。
    - AuditLog 集合/条目 GET 失败或条目 404 容错跳过、继续轮询；集合首次读取失败时下一轮重试建立基线；单条 GET 失败不阻断其他条目。
    - 已知风险（启动前基线预读失败的降级路径）：`Invoke-BatHostPipeline` 在启动前预读失败时仅记 WARN（不阻断），等待阶段会重试建立基线；若第 1 次启动的 `BIOS POST complete` 在基线建立前产生，可能被并入基线导致漏计而超时。
    - SEL（`Systems/1/LogServices/SEL/Entries`）读取慢（集合约 1.3s/条、单条约 1.1s）且有 PSU 幻影事件，不作为主判据。
    - 已知限制：依赖 AuditLog `Members` 最新在前且只读前 20 条（20 条窗口需覆盖单次轮询间隔内新增事件）；若 BMC 时钟回拨导致新事件 `EventTimestamp` 不晚于基线最大值，可能漏计；该判据是 BMC 侧启发式证据，`DONE_UNVERIFIED` 仍需人工核对。
  - 超时失败最后证据/日志包含：`PowerState`、`BootOverrideEnabled`、`BootProgressLastState`（空）、新增 POST complete 次数、最新 `EventTimestamp`、`BootProgress` 字段是否返回；返回结构（`Ok`/`Reason`/`Evidence`）与 `TIMEOUT` 错误码保持不变。

### 3.4 安装期 HTTP 稳健性

- 共享层 `Invoke-CurlRaw`（`shared/powershell/H3C-Redfish-Lib.ps1`，经 `build\Sync-Shared.ps1` 同步到
  `aoto-dev-ops/vendor`、`h3c-bios-config/scripts`）的 curl 参数统一增加 `--ssl-no-revoke`。
- 幂等读重试：共享层 `Invoke-Rf`（`shared/powershell/H3C-Redfish-Lib.ps1`）对 `Method='GET'` 且 `Status=-1`（连接失败/超时）重试，共 3 次尝试（初始 + 2 次重试，每次前等 500ms）；非 GET 与其它状态码不重试，避免重复建卷/重启。最坏时延约 3 次请求超时 + 1s 间隔（按传输层 30s 超时约 91s）。
- 共享层改动需 `Sync-Shared.ps1` + `Test-SharedSync.ps1` + `build.ps1 -Target all -Test` 回归。

### 3.5 GUI

- 安装调用处把自身 exe 路径传给脚本（新增参数 `-NfsHostExe`）；精简模式推导、凭据、deploy.json 结构不变。
- 日志页展示 NFS 子进程就绪/停止与介质后端选择（脱敏，不打印口令）。

### 3.6 先决验证 T0（实现前必做）

1. 诱饵监听器监听 111/2049/20048（TCP+UDP），记录 BMC 实际连接端口与首个 RPC 程序号/版本/过程号。
2. 先对 CD1 发 Eject 复位 `status 3`，再分别对 CD1、HD1 发 `nfs://` InsertMedia，验证：
   - CD1 接受 NFS 并可 `Connected=true`；
   - HD1（`USBStick`）是否接受 NFS、引导期是否被识别为可移动盘（决定无人值守链路成立与否）。
3. 吞吐：NFS 服务端就绪后顺序读 ISO，记录 MB/s。
4. ~~RAID 探测~~ 已完成：`UseExisting` 实测通过，无需再改 RAID 逻辑。

### 3.7 Kylin 补丁 ISO 注入（真机新增，2026-12-27）

- 触发事实：见 §1 第 7 条（OEMDRV 自动检测未触发，`/run/install/ks.cfg` 不存在，安装停在语言选择页）。
- 方案：生成**补丁 ISO 副本**，原 ISO 不改；等长覆写 ISO 内 3 处引导配置：`/EFI/BOOT/grub.cfg`（ISO 中 2 处：根目录与 `/images/efiboot.img` 内副本）与 `/isolinux/isolinux.cfg`（1 处）。
- 注入内容：在 3 个安装引导项（默认安装、`Test this media & install`、`basic graphics mode`）的 `linuxefi`/`linux` 行追加 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`；`Rescue` 项不注入。
- 不变性：文件字节数不变（`4,685,445,120`）；原 ISO SHA256 `576A6C64A288840B0794E861518D79433E2D8B4B5D426BDF05D553BB27BCCBBE` 不变；补丁 ISO SHA256 `C111445AAAA94CF3A60494251CC074179E9DF4D97B987B43E548D9B9AB1CB481`。
- 当前路径：`C:\ProgramData\AotoDevOps\share\Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260-ks.iso`（同目录原 ISO 文件名无 `-ks`）；`prepare -Iso` 需传入补丁 ISO。
- 效果：启动后跳过语言选择页，进入“安装信息摘要”；配合 §3.3 的 `%pre` 动态选盘可继续无人值守安装。
- 待办：补丁 ISO 生成目前为一次性操作，尚未产品化为仓库脚本（生成工具产品化待办）。

## 4. 验收标准

- 单测：NFS XDR/RPC 编解码、portmapper/GETPORT、MOUNT MNT（根/文件路径）、NFSv3 读/列目录/FSINFO 等；
  本地 loopback 集成测试（自写最小客户端按 Linux mount 序列调用并校验读出的 ISO 字节一致）。
- 脚本测试：`aoto-dev-ops\tests\test-*.ps1` 新增/更新品牌能力、槽位匹配、NFS URI、Eject/Insert 请求体、RAID UseExisting/Skip 用例。
- 真机 10.0.0.10：预检通过（无固件拦截、槽位 CD1/HD1 命中）→ RAID `UseExisting`（已实测）→ NFS 子进程就绪 →
  CD1/HD1 挂载成功（`Connected=true` 或 `Inserted=true` 且 `Image` 匹配）→ ForceRestart 从 CD 引导 → 无人值守安装完成（H3C：BootProgress/Override 证据；XorcoreBMC：AuditLog `BIOS POST complete` 新增 2 次 + `PowerState=On` + `BootOverride=Disabled` 证据）→ 收尾卸载与进程停止。
- 回归：`tools\dev\build.ps1 -Target aoto -Test`、脚本测试全过；共享层改动跑 `-Target all -Test`。
- 打包部署：`VERSION` 1.4.1 → 1.5.0，`pack-gui.ps1` + `deploy.ps1 -Target aoto`。

## 5. 风险

- BMC NFS 客户端行为未知（最大风险，T0 第 1/2 步消解）；若 HD1 不支持 NFS，无人值守需另立 ISO 注入方案。
- 自实现协议兼容性：以 loopback 集成测试 + 真机验收双保险。
- 端口 111/2049 被安全软件/防火墙拦截：启动前探测占用与监听自检，错误信息给出放行指引。
- 若后续更换机器且 BMC 未暴露 `Volumes`，RAID 阶段会按原逻辑 `Blocked: 未发现可用磁盘` 明确失败，不静默跳过。
- 共享层 `--ssl-no-revoke` 影响其他 GUI：仅增加 curl 参数，不改签名与返回结构，全量回归覆盖。

## 6. 任务拆分（供后续计划）

1. T0 协议探测（诱饵监听 + CD1/HD1 探测记录 + 吞吐基线；RAID 部分已完成）。
2. NFS 服务端核心（XDR/RPC/portmapper/MOUNT/NFSv3 只读）+ 单测。
3. loopback 集成测试 + 吞吐验证。
4. 宿主入口（`--nfs-server`）与生命周期（ready/停止/端口自检）。
5. 脚本适配：品牌能力、固件门槛、动态槽位、NFS URI/Mount/Dismount。
6. 安装主流程接入 NFS 子进程 + GUI 传参。
7. 安装期 HTTP 稳健性（共享层参数 + 幂等 GET 重试）。
8. 真机 10.0.0.10 验证、回归、文档、VERSION 1.5.0、打包部署。

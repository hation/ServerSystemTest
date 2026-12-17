# ---------- list ----------

cmd_list() {
    collect_non_sys_disks
    local syslist="" s
    for s in "${SYS_DISKS[@]}"; do syslist="$syslist $s"; done
    [ -n "$syslist" ] || syslist=" $SYS_BASE"
    echo "==== 块设备一览（lsblk） ===="
    $LSBLK_BIN -o NAME,SIZE,TYPE,MOUNTPOINT 2>/dev/null | awk -v syslist="$syslist" '
        BEGIN { n=split(syslist, arr, " "); for (i=1;i<=n;i++) if (arr[i]!="") sys[arr[i]]=1 }
        NR==1 { print; next }
        {
            mark=""
            if ($1 in sys) mark="（系统盘，跳过）"
            else for (s in sys) { if (index($1,s)==1 && length($1)>length(s)) { mark="（系统盘分区/成员，跳过）"; break } }
            print $0, mark
        }'
    echo
    echo "==== 状态说明 ===="
    if [ "${#SYS_DISKS[@]}" -ge 2 ]; then
        echo "系统盘：$(sys_disk_label)（df / 底层设备跨多块盘（LVM 多 PV），这些盘全部永不测试）"
    elif [ -n "$SYS_BASE" ]; then
        echo "系统盘：$(sys_disk_label)（df / 底层设备，永不测试）"
    else
        echo "系统盘：未知（无法从 df / 识别）"
    fi
    if [ "${#DISK_NAMES[@]}" -eq 0 ]; then
        echo "未发现可测试的非系统整盘（lsblk 中 TYPE=disk 且非系统盘为 0）；请确认数据盘已在本机识别（lsblk -o NAME,SIZE,TYPE,FSTYPE），RAID 机型需先在 HDM/RAID 配置里建好虚拟盘或切换直通模式"
    else
        echo "非系统盘：${DISK_NAMES[*]}（共 ${#DISK_NAMES[@]} 块）"
        local i
        for i in "${!DISK_NAMES[@]}"; do
            echo "  ${DISK_NAMES[$i]}  ${DISK_SIZES[$i]}  $(disk_status "${DISK_NAMES[$i]}")$(disk_stress_hint "${DISK_NAMES[$i]}")"
        done
    fi
}

# ---------- 执行期辅助：挂载后容量复核 / LVM 物理卷挂载 ----------

# 挂载成功后复核可用空间（执行期安全网）：不足 STRESS_MIN_AVAIL_MIB 立即卸载并返回 1。
# 门槛与“选分区”门槛分开：12G 分区 mkfs 后只剩约 11.6G 可用，用 10G 复核才不会自己卸自己。
# 先执行 umount，再按卸载结果打印结论；汇总文案写入 CHECK_SPACE_MSG 供调用方使用
# （不出现“已卸载”却仍处于挂载状态的矛盾表述）。
# 只读 df，不重新探测文件系统类型（探测仍在计划阶段完成）；df 取不到数按“无法复核”放行。
CHECK_SPACE_MSG=""

check_mount_space() {  # 盘（$1，仅用于调用方语义对齐）挂载点
    local c="$1" mnt="$2" avail
    CHECK_SPACE_MSG=""
    if ! avail=$(avail_mib "$mnt"); then
        echo "[$(now)] 警告：无法读取 $mnt 可用空间（df 失败），跳过容量复核"
        return 0
    fi
    [ "$avail" -ge "$STRESS_MIN_AVAIL_MIB" ] && return 0
    if ! run_log "$UMOUNT_BIN" "$mnt"; then
        echo "挂载点 $mnt 仍处于挂载状态（卸载失败），可用空间 $(mib_label "$avail") 不足 $(mib_label "$STRESS_MIN_AVAIL_MIB")，请手工 umount"
        CHECK_SPACE_MSG="挂载点可用空间不足 $(mib_label "$STRESS_MIN_AVAIL_MIB")：$c → $mnt（卸载失败，仍处于挂载状态，请手工 umount）"
        return 1
    fi
    echo "挂载点 $mnt 剩余空间 $(mib_label "$avail") 不足 $(mib_label "$STRESS_MIN_AVAIL_MIB")，已卸载并跳过该盘"
    CHECK_SPACE_MSG="挂载点剩余空间不足 $(mib_label "$STRESS_MIN_AVAIL_MIB")：$c → $mnt（已卸载，跳过）"
    return 1
}

LVM_ERR=""

# 挂载 LVM 逻辑卷（执行期只按计划结论动手）：只激活计划里那个 VG → 挂载计划里的那个 LV。
# 计划阶段已完成“PV→VG→LV 解析 + VG 不含系统盘 PV 校验 + LV 未在使用”的判定，
# 执行期不再调用 pvs/lvs（计划与执行共用同一结论）。成功返回 0；失败返回 1，原因写入 LVM_ERR。
do_lvm_mount() {  # 盘 LV路径 挂载点
    local c="$1" lv="$2" mnt="$3" vg
    LVM_ERR=""
    if ! command -v "$VGCHANGE_BIN" >/dev/null 2>&1; then
        LVM_ERR="该盘为 LVM 逻辑卷（$lv），未找到 $(basename "$VGCHANGE_BIN") 命令，无法激活 VG；请安装 lvm2，或改用 --rebuild 清盘重建（会清空该盘数据）"
        return 1
    fi
    vg=$(lvm_vg_of_lv_path "$lv")
    if [ -z "$vg" ]; then
        LVM_ERR="LVM 逻辑卷路径无法解析出 VG：$lv（跳过该盘）；请重新执行计划或改用 --rebuild"
        return 1
    fi
    # 1) 只激活该 VG（不再全机 vgchange -ay，避免顺带激活含系统盘 PV 的其他 VG）
    if ! run_log "$VGCHANGE_BIN" -ay "$vg"; then
        LVM_ERR="LVM 逻辑卷（$lv，VG=$vg）：vgchange -ay $vg 激活失败；请确认已安装 lvm2 且 VG 完整，或改用 --rebuild 清盘重建（会清空该盘数据）"
        return 1
    fi
    # 2) 挂载计划阶段选定的 LV
    if ! run_log "$MOUNT_BIN" "$lv" "$mnt"; then
        LVM_ERR="挂载失败：$c（LVM LV: $lv → $mnt，结果非 0，见 mount.log）"
        return 1
    fi
    return 0
}

# ---------- mount ----------

cmd_mount() {
    local disks_opt="" assume_yes=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --disks) if [ $# -lt 2 ]; then echo "--disks 缺少参数"; usage; exit 1; fi; disks_opt="$2"; shift 2 ;;
            --yes) assume_yes=1; shift ;;
            --rebuild) REBUILD=1; shift ;;
            --dry-run) DRY_RUN=1; shift ;;
            *) echo "未知参数：$1"; usage; exit 1 ;;
        esac
    done

    root_check
    collect_non_sys_disks

    if [ "${#DISK_NAMES[@]}" -eq 0 ]; then
        echo "未发现可测试的非系统整盘（lsblk 中 TYPE=disk 且非系统盘为 0），无需挂载"
        echo "排查：lsblk -o NAME,SIZE,TYPE,FSTYPE 若确实只有系统盘，说明内核未识别到数据盘（RAID 虚拟盘未配置或控制器驱动未加载）"
        exit 1
    fi

    # ---------- 选择纳入盘 ----------
    local sel=""
    if [ -n "$disks_opt" ]; then
        sel="$disks_opt"
    elif [ -t 0 ]; then
        echo "==== 可用非系统盘 ===="
        local i
        for i in "${!DISK_NAMES[@]}"; do
            echo "  ${DISK_NAMES[$i]}  ${DISK_SIZES[$i]}  $(disk_status "${DISK_NAMES[$i]}")"
        done
        printf "输入要纳入测试的盘符（逗号分隔，all 全部）："
        IFS= read -r sel || true
    else
        echo "非交互模式（无终端）必须指定盘：bash disk-mount.sh mount --disks sdb,sdc"
        exit 1
    fi

    # ---------- 解析选择 ----------
    local chosen=() raws item
    if [ "$sel" = "all" ]; then
        chosen=("${DISK_NAMES[@]}")
    else
        IFS=',' read -ra raws <<< "$sel"
        for item in "${raws[@]}"; do
            item=$(trim "$item")
            [ -n "$item" ] || continue
            item="${item#/dev/}"
            chosen+=("$item")
        done
    fi
    [ "${#chosen[@]}" -gt 0 ] || { echo "未选择任何盘"; exit 1; }

    # ---------- 校验：含系统盘拒绝；无效盘报错 ----------
    local c
    for c in "${chosen[@]}"; do
        if is_sys_disk_or_part "$c"; then
            echo "拒绝：$c 是系统盘（$(sys_disk_label)），永不纳入测试"
            exit 1
        fi
        if ! disk_is_known "$c"; then
            echo "盘不存在或不是非系统块设备：$c"
            exit 1
        fi
    done

    # ---------- 前置：系统盘识别必须可靠（fail-closed）与 parted 可用性 ----------
    local dfdev
    dfdev=$($DF_BIN / 2>/dev/null | awk 'NR==2{print $1}')
    if [ "$SYS_ID_OK" != "1" ]; then
        if [ "$DRY_RUN" = "1" ]; then
            echo "警告：无法可靠识别系统盘（df / → ${dfdev:-未知}），DRY RUN 仅打印计划，不做任何校验性写操作"
        else
            echo "无法可靠识别系统盘（df / → ${dfdev:-未知}），已中止：不执行任何写操作"
            exit 1
        fi
    fi
    if [ "$REBUILD" = "1" ] && ! command -v "$PARTED_BIN" >/dev/null 2>&1; then
        if [ "$DRY_RUN" = "1" ]; then
            echo "警告：未找到 parted，DRY RUN 仅打印计划"
        else
            echo "未找到 parted，无法执行 --rebuild（离线包依赖系统自带 parted）"
            exit 1
        fi
    fi

    # ---------- 生成并打印完整执行计划（编号只在此处分配一次） ----------
    build_plan
    print_plan

    # ---------- DRY RUN：打印计划后按计划风险给出与真实执行一致的退出码 ----------
    if [ "$DRY_RUN" = "1" ]; then
        echo "（DRY RUN，未执行）"
        if [ "$(plan_fail_count)" -gt 0 ]; then
            echo
            print_skip_summary
            exit 1
        fi
        exit 0
    fi

    if [ "$(plan_action_count)" -eq 0 ]; then
        # 全部为跳过：仅“已挂载（跳过）”属良性，其余均计失败
        if [ "$(plan_fail_count)" -eq 0 ]; then
            echo "所选盘均已挂载，无需操作"
            exit 0
        fi
        echo
        print_skip_summary
        exit 1
    fi

    # ---------- 单个 y 确认（--yes 时跳过） ----------
    if [ "$assume_yes" -ne 1 ]; then
        local ans=""
        printf "请确认执行以上计划（y/N）："
        IFS= read -r ans || true
        case "$ans" in
            y|Y) ;;
            *) echo "已取消，未执行任何操作"; exit 0 ;;
        esac
    fi

    # ---------- 按计划执行 ----------
    mkdir -p "$(dirname "$MOUNT_LOG")" || { echo "无法创建日志目录：$(dirname "$MOUNT_LOG")"; exit 1; }
    local fails=() i c mntp act src
    for i in "${!PLAN_DISK[@]}"; do
        c="${PLAN_DISK[$i]}"; mntp="${PLAN_MNT[$i]}"; act="${PLAN_ACT[$i]}"; src="${PLAN_SRC[$i]}"
        case "$act" in
            skip)
                echo "跳过 /dev/$c：${PLAN_REASON[$i]}"
                [ "${PLAN_FAIL[$i]}" = "1" ] && fails+=("$(skip_reason_text "$c" "${PLAN_REASON[$i]}")")
                ;;
            mount)
                assign_log "$c" "$mntp" "$src"
                run_log mkdir -p "$mntp"
                if run_log "$MOUNT_BIN" "$src" "$mntp"; then
                    if [ "$src" = "/dev/$c" ]; then
                        echo "已挂载 $c → $mntp（已有文件系统，直接挂载）"
                    else
                        echo "已挂载 $c → $mntp"
                    fi
                    check_mount_space "$c" "$mntp" || fails+=("$CHECK_SPACE_MSG")
                else
                    echo "挂载失败：$c → $mntp（结果非 0，见 mount.log）"
                    fails+=("挂载失败：$c → $mntp（结果非 0，见 mount.log）")
                fi
                ;;
            mkfs_mount)
                assign_log "$c" "$mntp" "$src"
                run_log mkdir -p "$mntp"
                if run_log "$MKFS_BIN" -m 0 "$src"; then
                    if run_log "$MOUNT_BIN" "$src" "$mntp"; then
                        echo "已挂载 $c → $mntp"
                        check_mount_space "$c" "$mntp" || fails+=("$CHECK_SPACE_MSG")
                    else
                        echo "挂载失败：$c → $mntp（结果非 0，见 mount.log）"
                        fails+=("挂载失败：$c → $mntp（结果非 0，见 mount.log）")
                    fi
                else
                    echo "格式化失败：$c（结果非 0，跳过，见 mount.log）"
                    fails+=("格式化失败：$c（结果非 0，未挂载）")
                fi
                ;;
            lvm_mount)
                assign_log "$c" "$mntp" "$src"
                run_log mkdir -p "$mntp"
                if do_lvm_mount "$c" "$src" "$mntp"; then
                    echo "已挂载 $c → $mntp（LVM LV: $src）"
                    check_mount_space "$c" "$mntp" || fails+=("$CHECK_SPACE_MSG")
                else
                    echo "跳过 /dev/$c：$LVM_ERR"
                    fails+=("$LVM_ERR")
                fi
                ;;
            rebuild)
                assign_log "$c" "$mntp" "$(expect_part_name "$c")"
                run_log mkdir -p "$mntp"
                if ! do_rebuild "$c" "$mntp"; then
                    fails+=("重建失败跳过：$c（${REBUILD_ERR}）")
                elif ! check_mount_space "$c" "$mntp"; then
                    # 与 mount/mkfs_mount/lvm_mount 一致：重建后同样复核可用空间，
                    # 不足则 check_mount_space 内部已卸载并写入汇总文案
                    fails+=("$CHECK_SPACE_MSG")
                fi
                ;;
        esac
    done

    if [ "${#fails[@]}" -gt 0 ]; then
        echo
        echo "==== 跳过/失败汇总 ===="
        local f
        for f in "${fails[@]}"; do
            echo "  $f"
        done
        echo "全部完成（存在跳过/失败盘，未挂载的盘不参与压测）。挂载日志：$MOUNT_LOG"
        exit 1
    fi
    echo "全部完成。挂载日志：$MOUNT_LOG"
}

# ---------- clean ----------

# 清空（clean）子命令：卸载目标盘全部子树挂载点 → wipefs -a 整盘 → partprobe，
# 把数据盘恢复到空白状态（系统盘与 /stresstest-hdd 不涉及）。
# 范围：--disks 显式指定（分区经 disk_parent 归一为整盘；系统盘/U 盘/不存在盘一律拒绝）
#       或一键枚举全部非系统盘、非U盘（含业务挂载点盘，由用户显式决策，计划中醒目标注）。
# 安全：系统盘识别不可靠（SYS_ID_OK=0）且非 dry-run → 中止零写，dry-run 仅告警；
#       空白盘（wipefs -n 无输出）跳过；wipefs -n 不可用/失败 → fail-safe 照清；
#       执行期任一步失败只跳过该盘、其他盘继续，退出码 1。
cmd_clean() {
    local disks_opt="" assume_yes=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --disks) if [ $# -lt 2 ]; then echo "--disks 缺少参数"; usage; exit 1; fi; disks_opt="$2"; shift 2 ;;
            --yes) assume_yes=1; shift ;;
            --dry-run) DRY_RUN=1; shift ;;
            *) echo "未知参数：$1"; usage; exit 1 ;;
        esac
    done

    root_check

    # ---------- 前置：系统盘识别必须可靠（fail-closed） ----------
    local dfdev
    dfdev=$($DF_BIN / 2>/dev/null | awk 'NR==2{print $1}')
    if [ "$SYS_ID_OK" != "1" ]; then
        if [ "$DRY_RUN" = "1" ]; then
            echo "警告：无法可靠识别系统盘（df / → ${dfdev:-未知}），DRY RUN 仅打印计划，不做任何写操作"
        else
            echo "无法可靠识别系统盘（df / → ${dfdev:-未知}），已中止：不执行任何写操作"
            exit 1
        fi
    fi

    collect_non_sys_disks

    # ---------- 候选盘：--disks 归一后逐盘校验；否则枚举全部非系统盘并滤除 U 盘 ----------
    local chosen=() item raw c
    if [ -n "$disks_opt" ]; then
        local raws=()
        IFS=',' read -ra raws <<< "$disks_opt"
        for raw in "${raws[@]}"; do
            item=$(trim "$raw")
            [ -n "$item" ] || continue
            item="${item#/dev/}"
            item=$(disk_parent "$item")   # 分区自动归一为整盘
            if is_sys_disk_or_part "$item"; then
                echo "拒绝：$item 是系统盘（$(sys_disk_label)），不清理"
                exit 1
            fi
            if disk_is_usb "$item"; then
                echo "拒绝：$item 是 U 盘（USB），不清理"
                exit 1
            fi
            if ! disk_is_known "$item"; then
                echo "盘不存在或不是块设备：$item"
                exit 1
            fi
            # 分区与整盘同列时归一后去重（--disks sdb,sdb1 → 只清 sdb 一次，避免二次 umount 失败误报）
            case " ${chosen[*]} " in
                *" $item "*) ;;
                *) chosen+=("$item") ;;
            esac
        done
        [ "${#chosen[@]}" -gt 0 ] || { echo "--disks 未指定任何有效盘"; exit 1; }
    else
        for c in "${DISK_NAMES[@]}"; do
            disk_is_usb "$c" || chosen+=("$c")
        done
        if [ "${#chosen[@]}" -eq 0 ]; then
            echo "无非系统盘、非U盘可清理"
            exit 0
        fi
    fi

    # ---------- 每盘状态：挂载点列表 + wipefs -n 签名（空白判定；-n 失败 fail-safe 照清） ----------
    CLEAN_DISKS=() CLEAN_MPS=() CLEAN_BUS=()
    NOOP_DISKS=()
    local mps mp sigs rc busmps
    for c in "${chosen[@]}"; do
        mps=$(disk_mountpoints "$c")
        busmps=""
        if [ -n "$mps" ]; then
            while IFS= read -r mp; do
                [ -n "$mp" ] || continue
                case "$mp" in
                    /mnt/HDD[0-9]*) ;;
                    *) busmps="${busmps:+$busmps }$mp" ;;   # 仅用于计划展示（空格连接）
                esac
            done <<< "$mps"
        fi
        sigs=$($WIPEFS_BIN -n "/dev/$c" 2>/dev/null); rc=$?
        if [ -n "$mps" ] || [ -n "$sigs" ] || [ "$rc" -ne 0 ]; then
            CLEAN_DISKS+=("$c"); CLEAN_MPS+=("$mps"); CLEAN_BUS+=("$busmps")
        else
            NOOP_DISKS+=("$c")
        fi
    done

    # ---------- 打印执行计划（业务挂载点醒目标注） ----------
    local i n=0 busmps_str busnote
    echo "==== 清空执行计划 ===="
    for i in "${!CLEAN_DISKS[@]}"; do
        n=$((n + 1))
        c="${CLEAN_DISKS[$i]}"
        mps="${CLEAN_MPS[$i]}"
        busmps_str=$(printf '%s' "${CLEAN_BUS[$i]}" | tr '\n' ' ')
        busnote=""
        if [ -n "$busmps_str" ]; then
            busnote="  （含业务挂载点：$busmps_str，清空将删除业务数据！）"
        fi
        echo "  $(printf "%02d" "$n")  /dev/$c  $(disk_size "$c")  清理：umount 全部挂载点（$(printf '%s' "$mps" | tr '\n' ' ')）→ wipefs -a /dev/$c → partprobe /dev/$c$busnote"
    done
    for c in "${NOOP_DISKS[@]}"; do
        echo "  -    /dev/$c  $(disk_size "$c")  无需清理（无挂载点、无文件系统签名）"
    done

    # ---------- DRY RUN：只打印计划，零写操作、不写 mount.log ----------
    if [ "$DRY_RUN" = "1" ]; then
        echo "（DRY RUN，未执行）"
        exit 0
    fi

    if [ "${#CLEAN_DISKS[@]}" -eq 0 ]; then
        echo "所选盘均无需清理，无需操作"
        exit 0
    fi

    # ---------- 单个 y 确认（--yes 跳过） ----------
    if [ "$assume_yes" -ne 1 ]; then
        local ans=""
        printf "确认清空以上 %d 块盘（y/N）：" "${#CLEAN_DISKS[@]}"
        IFS= read -r ans || true
        case "$ans" in
            y|Y) ;;
            *) echo "已取消，未执行任何操作"; exit 0 ;;
        esac
    fi

    # ---------- 逐盘执行：umount 全部子树挂载点 → wipefs -a 整盘 → partprobe ----------
    mkdir -p "$(dirname "$MOUNT_LOG")" || { echo "无法创建日志目录：$(dirname "$MOUNT_LOG")"; exit 1; }
    local fails=() ok mp
    for i in "${!CLEAN_DISKS[@]}"; do
        c="${CLEAN_DISKS[$i]}"
        echo "清理 /dev/$c：卸载全部挂载点 → wipefs -a 整盘 → partprobe"
        ok=1
        while IFS= read -r mp; do
            [ -n "$mp" ] || continue
            if ! run_log "$UMOUNT_BIN" "$mp"; then
                echo "卸载失败：$mp（结果非 0，跳过 /dev/$c）"
                ok=0
                break
            fi
        done <<< "${CLEAN_MPS[$i]}"
        if [ "$ok" -ne 1 ]; then
            fails+=("清理失败：$c（umount 失败）")
            continue
        fi
        if ! run_log "$WIPEFS_BIN" -a "/dev/$c"; then
            echo "wipefs 失败：/dev/$c（结果非 0，跳过该盘）"
            fails+=("清理失败：$c（wipefs -a 失败）")
            continue
        fi
        if ! run_log "$PARTPROBE_BIN" "/dev/$c"; then
            echo "partprobe 失败：/dev/$c（结果非 0，跳过该盘）"
            fails+=("清理失败：$c（partprobe 失败）")
            continue
        fi
        echo "已清空 /dev/$c"
    done

    if [ "${#fails[@]}" -gt 0 ]; then
        echo
        echo "==== 失败汇总 ===="
        local f
        for f in "${fails[@]}"; do
            echo "  $f"
        done
        echo "全部完成（存在失败盘）。挂载日志：$MOUNT_LOG"
        exit 1
    fi
    echo "全部完成。挂载日志：$MOUNT_LOG"
}

# ---------- umount ----------

cmd_umount() {
    local all=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --all) all=1; shift ;;
            *) echo "未知参数：$1"; usage; exit 1 ;;
        esac
    done
    root_check

    # 收集已挂载测试点（/mnt/HDD*）
    local points=() p
    while IFS= read -r p; do
        [ -n "$p" ] && points+=("$p")
    done < <($DF_BIN -P 2>/dev/null | awk 'NR>1 && $6 ~ /^\/mnt\/HDD[0-9][0-9]*$/ {print $6}')

    if [ "${#points[@]}" -eq 0 ]; then
        echo "没有已挂载的测试盘（/mnt/HDD*）"
        exit 0
    fi

    echo "==== 已挂载测试盘 ===="
    local i dev
    for i in "${!points[@]}"; do
        dev=$($DF_BIN -P "${points[$i]}" 2>/dev/null | awk 'NR==2{print $1}')
        echo "  $((i + 1))  ${points[$i]}  （${dev:-未知设备}）"
    done

    if [ "$DRY_RUN" = "1" ]; then
        echo "（DRY RUN，未执行）"
        exit 0
    fi

    if [ "$all" -ne 1 ]; then
        local ans=""
        printf "确认卸载以上全部测试盘（y/N）："
        IFS= read -r ans || true
        case "$ans" in
            y|Y) ;;
            *) echo "已取消"; exit 0 ;;
        esac
    fi

    mkdir -p "$(dirname "$MOUNT_LOG")" || { echo "无法创建日志目录：$(dirname "$MOUNT_LOG")"; exit 1; }
    for p in "${points[@]}"; do
        if run_log "$UMOUNT_BIN" "$p"; then
            echo "已卸载：$p"
        else
            echo "卸载失败：$p（结果非 0，见 mount.log）"
        fi
    done
    echo "全部完成。挂载日志：$MOUNT_LOG"
}


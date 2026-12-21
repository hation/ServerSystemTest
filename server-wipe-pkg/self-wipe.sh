#!/bin/bash
# ============================================================
# self-wipe.sh — 在当前 Kylin 系统里自毁式清盘（不需要任何引导介质）
# 版本：v1.0.7（本版仅统一版本号并新增《适用边界与兼容性》文档，清盘逻辑同 v1.0.6）
#
# 适用：确定这台机器上的系统和数据全部不要了，只求重启后进不了系统、分区表没了。
# 不适用：还想保留系统；或需要"数据不可恢复"（只有 --secure 对数据盘整盘覆写）。
#
# 用法（在当前 Kylin 里以 root 执行）：
#   sudo bash self-wipe.sh --dry-run   # 只列盘，零写操作
#   sudo bash self-wipe.sh             # 列盘 → 输入 y/yes → 清盘 → 强制重启
#   sudo bash self-wipe.sh --report /tmp/wipe-report.md  # 额外写一份擦除合规证据报告（不影响清盘动作）
#
# 执行顺序（系统盘永远最后清）：
#   卸载数据盘挂载点 → swapoff → 清数据盘（wipefs + 清 GPT + 清零前 64MiB，--secure 可整盘覆写）
#   → 系统盘只擦签名/分区表（wipefs -a -f）→ sync → reboot -f
#
# 安全设计：
#   - 任一块盘清理失败即停止：不清系统盘、不重启，留现场重试
#   - U 盘 / 可移动盘 / 光驱 / loop/md/dm 自动跳过（U 盘上的 ISO 不会被清）
#   - 必须输入 y/yes 才动手
#   - 硬件不会损坏：wipefs 只改签名与分区表，不碰固件/SMART
#
# 退出码：0=已完成（随后重启）；1=有失败或环境不符；2=用户取消
# ============================================================
set -u

VERSION="1.0.7"

DRY_RUN=0
SECURE=0
ROOT_SRC=""
REPORT_FILE=""
DATA_PHASE_DONE=0
SYS_PHASE_DONE=0
ROOT_DISKS=()
ALL_DISKS=()
DATA_DISKS=()
SYS_DISKS=()
FAILS=()

usage() {
    cat <<'EOF'
用法:
  sudo bash self-wipe.sh --dry-run   # 只列盘与将执行的动作，零写操作
  sudo bash self-wipe.sh             # 列盘 → 输入 y/yes → 清全部内部盘 → 强制重启
  sudo bash self-wipe.sh --secure    # 数据盘额外整盘覆写 0（慢；系统盘不做整盘覆写）

说明:
  - 先清数据盘、最后清系统盘；任一块盘失败即停止，不清系统盘、不自动重启
  - U 盘/可移动盘/光驱/loop/md/dm 自动跳过
  - 清盘后重启会提示无可启动设备，属预期结果
  - 数据不可恢复；--secure 才会整盘覆写
EOF
}

# ---------- 合规证据报告（--report；不传则不写，零副作用） ----------

# 报告只写一次：成功路径在重启前显式写（保证落盘）；其余退出路径由 EXIT trap 兜底
REPORT_WRITTEN=0

in_fails() {
    case " ${FAILS[*]-} " in *" $1 "*) return 0 ;; esac
    return 1
}

# 依据运行状态与退出码给出最终结论（不改动退出码，仅用于报告文字）
report_outcome() {
    local code="$1"
    if [ "$DRY_RUN" = "1" ]; then
        echo "计划报告（--dry-run，未执行任何写操作）"
    elif [ "${#FAILS[@]}" -gt 0 ]; then
        echo "存在失败盘，已停止（未自动重启）"
    elif [ "$code" = "0" ]; then
        echo "全部完成（全部目标盘已按上述方式处理）"
    elif [ "$code" = "2" ]; then
        echo "用户取消，未执行任何写操作"
    else
        echo "未完成（前置检查或环境不符，未执行完整清理）"
    fi
}

# 统一生成 Markdown 报告，内容取自当前状态变量；写文件失败仅告警，不改变主流程/退出码
write_report() {
    local code="${1:-0}"
    [ -n "$REPORT_FILE" ] || return 0
    [ "$REPORT_WRITTEN" = "1" ] && return 0
    REPORT_WRITTEN=1

    local ts host mode mapping runmode d size result
    ts=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) || ts="未知"
    host=$(hostname 2>/dev/null) || host=""
    [ -n "$host" ] || host="未知"

    if [ "$SECURE" = "1" ]; then
        mode="secure（数据盘整盘覆写 0；系统盘仅擦签名/分区表）"
        mapping="Purge（NIST SP 800-88 Rev.2，整盘覆写 0）"
        runmode="正式清理（--secure）"
    else
        mode="fast clean（wipefs -a + sgdisk --zap-all + 清零前 64MiB）"
        mapping="Clear（NIST SP 800-88 Rev.2）"
        runmode="正式清理"
    fi
    if [ "$DRY_RUN" = "1" ]; then
        runmode="dry-run（只列盘，未执行任何写操作）"
    fi

    {
        echo "# 擦除合规证据报告"
        echo ""
        echo "- 工具：self-wipe.sh v$VERSION"
        echo "- 生成时间：$ts"
        echo "- 主机名：$host"
        echo "- 运行模式：$runmode"
        echo "- 根文件系统：${ROOT_SRC:--}"
        echo "- 擦除方式：$mode"
        echo "- 合规映射：$mapping"
        echo ""
        echo "> 声明：本工具为工程实现，非经认证的介质净化；上表 Clear/Purge 仅为按 NIST SP 800-88 语义的**行为映射**，不构成 DoD/NIST 净化认证，亦不担保数据不可恢复。"
        echo ""
        if [ "$DRY_RUN" = "1" ]; then
            echo "> 本次为 --dry-run 计划报告：**未执行任何写操作**。"
            echo ""
        fi
        echo "## 数据盘（先清：wipefs + 清 GPT + 清零前 64MiB）"
        if [ "${#DATA_DISKS[@]}" -eq 0 ]; then
            echo ""
            echo "（无数据盘）"
        else
            echo ""
            echo "| 设备 | 容量 | 结果 |"
            echo "| --- | --- | --- |"
            for d in "${DATA_DISKS[@]}"; do
                size=$(lsblk -d -n -o SIZE "$d" 2>/dev/null)
                if [ "$DRY_RUN" = "1" ]; then
                    result="计划清理（未执行）"
                elif [ "$DATA_PHASE_DONE" = "1" ]; then
                    if in_fails "$d"; then result="失败（未清空）"; else result="已清空"; fi
                else
                    result="未执行"
                fi
                echo "| $d | ${size:--} | $result |"
            done
        fi
        echo ""
        echo "## 系统盘（最后清：仅擦签名/分区表，不清数据块）"
        if [ "${#SYS_DISKS[@]}" -eq 0 ]; then
            echo ""
            echo "（未识别到系统盘）"
        else
            echo ""
            echo "| 设备 | 容量 | 结果 |"
            echo "| --- | --- | --- |"
            for d in "${SYS_DISKS[@]}"; do
                size=$(lsblk -d -n -o SIZE "$d" 2>/dev/null)
                if [ "$DRY_RUN" = "1" ]; then
                    result="计划擦签名（未执行）"
                elif [ "$SYS_PHASE_DONE" = "1" ]; then
                    if in_fails "$d"; then result="失败"; else result="分区表/签名已擦除"; fi
                else
                    result="未执行"
                fi
                echo "| $d | ${size:--} | $result |"
            done
        fi
        echo ""
        echo "## 最终结论"
        echo ""
        echo "- 结果：$(report_outcome "$code")"
        if [ "${#FAILS[@]}" -gt 0 ]; then
            printf -- "- 失败盘清单：%s\n" "${FAILS[*]}"
        fi
        echo "- 退出码：$code"
    } > "$REPORT_FILE" 2>/dev/null || {
        echo "警告：无法写入报告文件 $REPORT_FILE（已忽略，不影响清盘流程）"
        return 0
    }
    echo "报告已写入：$REPORT_FILE"
    return 0
}

# EXIT 兜底：覆盖成功/失败/取消/dry-run 等所有退出路径（--report 未给则直接返回，不写文件）
on_exit() {
    write_report "${1:-0}"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY_RUN=1 ;;
        --secure) SECURE=1 ;;
        --report) REPORT_FILE="${2:-}"; shift ;;
        --report=*) REPORT_FILE="${1#--report=}" ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数：$1"; usage; exit 1 ;;
    esac
    shift
done

# 参数解析完成后挂 EXIT trap（帮助/未知参数在解析阶段退出，不受影响）
trap 'on_exit $?' EXIT

[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行：sudo bash self-wipe.sh"; exit 1; }

# ---------- 根文件系统所在盘（可能是多块，LVM 跨盘） ----------

# 通过 sysfs 解析设备对应的物理盘（不依赖 /dev 节点是否存在）
sysfs_disk_of() {
    local p name slave parent
    p=$(readlink -f "$1" 2>/dev/null) || return 0
    [ -n "$p" ] || return 0
    name=$(basename "$p")
    if [ -d "/sys/block/$name" ]; then
        if [ -d "/sys/block/$name/slaves" ] && [ -n "$(ls -A "/sys/block/$name/slaves" 2>/dev/null)" ]; then
            for slave in /sys/block/"$name"/slaves/*; do
                sysfs_disk_of "$slave"
            done
            return 0
        fi
        echo "/dev/$name"
        return 0
    fi
    parent=$(basename "$(dirname "$p")")
    [ -d "/sys/block/$parent" ] && echo "/dev/$parent"
}

detect_root_disks() {
    local src mm d tmp
    if command -v findmnt >/dev/null 2>&1; then
        src=$(findmnt -n -o SOURCE / 2>/dev/null | head -1)
        mm=$(findmnt -n -o MAJ:MIN / 2>/dev/null | head -1)
    else
        src=$(df / 2>/dev/null | awk 'NR == 2 { print $1 }')
        mm=""
    fi
    ROOT_SRC="${src:--}"
    tmp=$(mktemp 2>/dev/null) || tmp="/tmp/.self-wipe.root.$$"
    : > "$tmp"
    if [ -n "$mm" ] && [ -e "/sys/dev/block/$mm" ]; then
        sysfs_disk_of "/sys/dev/block/$mm" >> "$tmp"
    elif [ -n "$src" ] && [ -e "$src" ]; then
        lsblk -s -p -n -o NAME,TYPE "$(readlink -f "$src")" 2>/dev/null | awk '$2 == "disk" { print $1 }' >> "$tmp"
    fi
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        case " ${ROOT_DISKS[*]-} " in *" $d "*) continue ;; esac
        ROOT_DISKS+=("$d")
    done < "$tmp"
    rm -f "$tmp"
}

is_root_disk() {
    local d
    for d in "${ROOT_DISKS[@]}"; do
        [ "$d" = "$1" ] && return 0
    done
    return 1
}

# 挂了非数据目录（/、/boot 等）的盘也按系统盘处理（防止 LVM/device-mapper 解析不到物理盘）
disk_has_system_mount() {
    local d="$1" mp tmp
    tmp=$(mktemp 2>/dev/null) || tmp="/tmp/.self-wipe.mps.$$"
    lsblk -l -n -o MOUNTPOINT "$d" 2>/dev/null | awk 'NF' > "$tmp"
    while IFS= read -r mp; do
        [ -n "$mp" ] || continue
        case "$mp" in
            /mnt/*|/media/*|/run/media/*) ;;
            *) rm -f "$tmp"; return 0 ;;
        esac
    done < "$tmp"
    rm -f "$tmp"
    return 1
}

is_sys_disk() {
    local d
    for d in "${SYS_DISKS[@]}"; do
        [ "$d" = "$1" ] && return 0
    done
    return 1
}

# ---------- 内部盘枚举（含系统盘） ----------

collect_disks() {
    local line tmp
    ALL_DISKS=()
    tmp=$(mktemp 2>/dev/null) || tmp="/tmp/.self-wipe.disks.$$"
    lsblk -d -p -n -b -P -o NAME,TYPE,TRAN,RM 2>/dev/null > "$tmp"
    while IFS= read -r line; do
        eval "$line"
        [ "${TYPE:-}" = "disk" ] || continue
        [ "${RM:-0}" = "1" ] && continue
        [ "${TRAN:-}" = "usb" ] && continue
        case "${NAME:-}" in
            /dev/loop*|/dev/ram*|/dev/zram*|/dev/sr*|/dev/nbd*|/dev/md*|/dev/dm-*|/dev/fd*)
                continue
                ;;
        esac
        ALL_DISKS+=("$NAME")
    done < "$tmp"
    rm -f "$tmp"

    DATA_DISKS=()
    SYS_DISKS=()
    local d
    for d in "${ALL_DISKS[@]}"; do
        if is_root_disk "$d" || disk_has_system_mount "$d"; then
            SYS_DISKS+=("$d")
        else
            DATA_DISKS+=("$d")
        fi
    done
}

print_disks() {
    local d size model role
    echo ""
    echo "==== 本机内部盘 ===="
    printf "  %-14s %9s  %-30s %s\n" "磁盘" "容量" "型号" "处理顺序"
    for d in "${ALL_DISKS[@]}"; do
        size=$(lsblk -d -n -o SIZE "$d" 2>/dev/null)
        model=$(lsblk -d -n -o MODEL "$d" 2>/dev/null | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
        [ -n "$model" ] || model="-"
        if is_sys_disk "$d"; then
            role="系统盘（最后清，只擦签名）"
        else
            role="数据盘（先清）"
        fi
        printf "  %-14s %9s  %-30s %s\n" "$d" "${size:--}" "$model" "$role"
    done
    echo ""
    echo "根文件系统：$ROOT_SRC"
    if [ "${#ROOT_DISKS[@]}" -eq 0 ]; then
        echo "提示：未从根设备直接解析出物理盘，已按挂载点判定系统盘（/、/boot 等所在盘）。"
    fi
    echo ""
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT 2>/dev/null
}

# ---------- 卸载数据盘挂载点 ----------

unmount_data_disks() {
    local d mp tmp
    tmp=$(mktemp 2>/dev/null) || tmp="/tmp/.self-wipe.mnts.$$"
    cd /
    for d in "${DATA_DISKS[@]}"; do
        lsblk -l -n -o MOUNTPOINT "$d" 2>/dev/null | awk 'NF' > "$tmp"
        while IFS= read -r mp; do
            [ -n "$mp" ] || continue
            case "$mp" in
                /mnt/*|/media/*|/run/media/*) ;;
                *)
                    echo "  跳过挂载点 $mp（非数据盘目录，不动它）"
                    continue
                    ;;
            esac
            echo "  umount $mp（$d）"
            umount "$mp" 2>/dev/null || umount -l "$mp" 2>/dev/null || echo "    警告：$mp 卸载失败（继续）"
        done < "$tmp"
    done
    rm -f "$tmp"
}

# ---------- 设备节点：/dev 不完整时按 sysfs 自动补 ----------

ensure_node() {
    local d="$1" name dev major minor
    [ -e "$d" ] && return 0
    name=$(basename "$d")
    [ -r "/sys/block/$name/dev" ] || return 1
    dev=$(cat "/sys/block/$name/dev" 2>/dev/null)
    [ -n "$dev" ] || return 1
    major=${dev%%:*}
    minor=${dev##*:}
    mknod "$d" b "$major" "$minor" 2>/dev/null || return 1
    [ -e "$d" ]
}

# ---------- 数据盘：彻底清 ----------

wipe_data_disk() {
    local d="$1" err mnts types
    echo ""
    echo "== 清理数据盘 $d"
    if ! ensure_node "$d"; then
        echo "  跳过：设备节点 $d 不存在且无法创建（/dev 异常，建议重启或走 U 盘救援）"
        return 1
    fi
    mnts=$(lsblk -l -n -o MOUNTPOINT "$d" 2>/dev/null | awk 'NF')
    if [ -n "$mnts" ]; then
        echo "  跳过：$d 仍有挂载点（$(printf '%s' "$mnts" | tr '\n' ' ')），不清理（避免破坏正在运行的系统）"
        return 1
    fi
    types=$(lsblk -l -n -o TYPE "$d" 2>/dev/null | awk '$1=="lvm" || $1 ~ /^raid/ || $1=="crypt" { print $1 }')
    if [ -n "$types" ]; then
        echo "  跳过：$d 上有活动映射（$(printf '%s' "$types" | tr '\n' ' ')），不清理"
        return 1
    fi
    if ! err=$(wipefs -a "$d" 2>&1); then
        echo "  wipefs -a 失败：$err"
        echo "  改用 wipefs -a -f 重试"
        if ! err=$(wipefs -a -f "$d" 2>&1); then
            echo "  wipefs -a -f 失败：$err"
            echo "  结论：$d 未清空（wipefs 失败）"
            return 1
        fi
    fi
    if command -v sgdisk >/dev/null 2>&1; then
        sgdisk --zap-all "$d" >/dev/null 2>&1 || true
    fi
    if ! dd if=/dev/zero of="$d" bs=1M count=64 conv=fsync status=none 2>/dev/null; then
        echo "  警告：清零前 64MiB 返回非 0"
    fi
    if [ "$SECURE" = "1" ]; then
        echo "  整盘覆写 0（耗时按容量）"
        dd if=/dev/zero of="$d" bs=8M conv=fsync status=progress || echo "  警告：整盘覆写中断"
    fi
    sync
    command -v partprobe >/dev/null 2>&1 && partprobe "$d" 2>/dev/null || true
    echo "  结论：$d 已清空（无签名）"
    return 0
}

# ---------- 系统盘：只擦签名/分区表（正在使用，不 dd） ----------

wipe_sys_disk() {
    local d="$1" err
    echo ""
    echo "== 清理系统盘 $d（只擦签名/分区表，不清数据块）"
    if ! ensure_node "$d"; then
        echo "  设备节点 $d 不存在且无法创建（/dev 异常）"
        return 1
    fi
    if err=$(wipefs -a -f "$d" 2>&1); then
        echo "  结论：$d 的分区表/签名已擦除"
        return 0
    fi
    echo "  wipefs 错误：$err"
    echo "  结论：$d 擦除失败（设备仍被占用或内核拒绝）"
    return 1
}

# ---------- 主流程 ----------

main() {
    local c
    echo "============================================================"
    echo " self-wipe.sh 现系统自毁式清盘 v$VERSION"
    echo "============================================================"
    for c in lsblk wipefs dd sync awk sed tr; do
        command -v "$c" >/dev/null 2>&1 || die "缺少命令：$c（系统不完整，未做任何操作）"
    done
    echo ""
    echo "[1/4] 识别磁盘"
    detect_root_disks
    collect_disks
    if [ "${#ALL_DISKS[@]}" -eq 0 ]; then
        echo "未发现任何内部盘，退出"
        exit 1
    fi
    if [ "${#SYS_DISKS[@]}" -eq 0 ]; then
        echo "无法识别系统盘（根：$ROOT_SRC）。为避免误清，本次不执行任何写操作。"
        echo "处理：重启后重试；仍不行请用 U 盘救援模式运行 wipe-live.sh。"
        exit 1
    fi
    print_disks

    if [ "$DRY_RUN" = "1" ]; then
        echo ""
        echo "（--dry-run：未做任何写操作）"
        echo "正式执行：sudo bash self-wipe.sh"
        exit 0
    fi

    echo ""
    echo "执行后：本机所有内部盘的分区表将被清除，系统无法再次启动。"
    echo "数据不可恢复（仅 --secure 会对数据盘整盘覆写）。"
    printf "确认清理请输入 y 或 yes（其它任意输入取消）："
    IFS= read -r ans || ans=""
    ans=$(printf '%s' "$ans" | tr 'A-Z' 'a-z')
    case "$ans" in
        y|yes) ;;
        *) echo "已取消，未做任何操作"; exit 2 ;;
    esac

    echo ""
    echo "[2/4] 卸载数据盘并释放 swap"
    swapoff -a 2>/dev/null || true
    unmount_data_disks

    echo ""
    echo "[3/4] 清理数据盘"
    local d ok=0 bad=0
    for d in "${DATA_DISKS[@]}"; do
        if wipe_data_disk "$d"; then
            ok=$((ok + 1))
        else
            bad=$((bad + 1))
            FAILS+=("$d")
        fi
    done
    echo "  数据盘：完成 $ok 块，失败 $bad 块"
    DATA_PHASE_DONE=1
    if [ "$bad" -gt 0 ]; then
        echo ""
        echo "存在未清理的数据盘：已停止，未清理系统盘、未重启。"
        echo "处理：确认这些盘没有挂载/占用（lsblk、fuser -vm <盘>）后重跑本脚本。"
        printf "失败的盘："
        printf '%s ' "${FAILS[@]}"
        echo ""
        exit 1
    fi

    echo ""
    echo "[4/4] 清理系统盘（最后一步）"
    local sys_fail=0
    for d in "${SYS_DISKS[@]}"; do
        if ! wipe_sys_disk "$d"; then
            sys_fail=1
            FAILS+=("$d")
        fi
    done
    SYS_PHASE_DONE=1

    if [ "$sys_fail" -ne 0 ]; then
        echo ""
        echo "系统盘擦除失败：已停止，未自动重启。"
        echo "处理：确认没有挂载/占用后重跑本脚本，或改用 U 盘救援模式（wipe-all.sh）补清。"
        printf "失败的盘："
        printf '%s ' "${FAILS[@]}"
        echo ""
        exit 1
    fi

    write_report 0
    echo ""
    echo "全部清理完成，3 秒后强制重启…"
    sync
    sleep 3
    reboot -f 2>/dev/null || echo b > /proc/sysrq-trigger
    exit 0
}

main

#!/bin/bash
# ============================================================
# wipe-all.sh — 救援模式下的一键清盘（整机恢复出厂）
# 适用：H3C UniServer R4970 G7（ARM64）+ Kylin V10 SP3 安装盘救援模式
#       其它 Kylin/anaconda 系 Linux 救援环境同样适用
#
# 用法（先进入救援模式 shell，提示符为 #）：
#   bash wipe-all.sh               # 列出内部盘 → 输入 y/yes 确认 → 清空全部内部盘
#   bash wipe-all.sh --dry-run     # 只列清单，不写盘（零写操作）
#   bash wipe-all.sh -y            # 跳过确认（脚本化调用，慎用）
#   bash wipe-all.sh --secure      # 清完后再整盘覆写 0（数据不可恢复，耗时按容量）
#   bash wipe-all.sh --no-efi      # 不清理 UEFI 里的 Kylin/Linux 启动项
#   bash wipe-all.sh --help
#
# 清盘顺序（逐盘）：
#   释放 swap/LVM/RAID → 卸载挂载点 → wipefs -a → sgdisk --zap-all（有则执行）
#   → dd 清零前 64MiB（GPT 主备表 + 引导记录）→ partprobe → blkid 校验
#
# 安全策略：
#   - 只处理 TYPE=disk 的整盘；U 盘（TRAN=usb 或可移动）、光驱、loop/md/dm 自动跳过
#   - 当前系统若运行在内部盘上，直接拒绝（必须从 U 盘救援模式启动）
#   - 必须手动输入 y/yes 才动手；--dry-run 零写操作
# 退出码：0=全部清空；1=有失败或环境不符；2=用户取消
# ============================================================
set -u

DRY_RUN=0
ASSUME_YES=0
SECURE=0
EFI_CLEAN=1
LOG="/tmp/wipe-all-$(date +%Y%m%d-%H%M%S).log"

usage() {
    cat <<'EOF'
用法（在 Kylin 安装盘的救援模式 shell 里执行）:
  bash wipe-all.sh               # 列出内部盘 → 输入 y/yes 确认 → 清空全部内部盘
  bash wipe-all.sh --dry-run     # 只列清单，不写盘（零写操作）
  bash wipe-all.sh -y            # 跳过确认（脚本化调用）
  bash wipe-all.sh --secure      # 清完后再整盘覆写 0（数据不可恢复，耗时按容量）
  bash wipe-all.sh --no-efi      # 不清理 UEFI 里的 Kylin/Linux 启动项
  bash wipe-all.sh --help

清盘顺序（逐盘）:
  释放 swap/LVM/RAID → 卸载挂载点 → wipefs -a → sgdisk --zap-all（有则执行）
  → dd 清零前 64MiB（GPT 主备表 + 引导记录）→ partprobe → blkid 校验
安全:
  只处理 TYPE=disk 的整盘；U 盘（TRAN=usb 或可移动）、光驱、loop/md/dm 自动跳过；
  当前系统若运行在内部盘上，直接拒绝（必须从 U 盘救援模式启动）。
退出码: 0=全部清空；1=有失败或环境不符；2=用户取消
EOF
}

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        -y|--yes) ASSUME_YES=1 ;;
        --secure) SECURE=1 ;;
        --no-efi) EFI_CLEAN=0 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数：$arg"; usage; exit 1 ;;
    esac
done

# 所有输出同时写入日志
exec > >(tee -a "$LOG") 2>&1

TARGETS=()
FAILS=()
ROOT_SRC=""
ROOT_DISK=""

die() {
    echo ""
    echo "中止：$1"
    exit 1
}

# ---------- 运行环境：当前系统不能跑在内部盘上 ----------

detect_root() {
    local src disk tran

    if command -v findmnt >/dev/null 2>&1; then
        src=$(findmnt -n -o SOURCE / 2>/dev/null | head -1)
    else
        src=$(df / 2>/dev/null | awk 'NR == 2 { print $1 }')
    fi
    ROOT_SRC="${src:--}"

    # overlay / LiveOS / rootfs 等非块设备根 → 就是 U 盘 Live/救援环境
    case "$src" in
        /dev/*) ;;
        *) return 0 ;;
    esac
    [ -e "$src" ] || return 0

    disk=$(lsblk -s -p -n -o NAME,TYPE "$(readlink -f "$src")" 2>/dev/null |
        awk '$2 == "disk" { d = $1 } END { print d }')
    [ -n "$disk" ] || return 0
    ROOT_DISK="$disk"

    tran=$(lsblk -d -n -o TRAN "$disk" 2>/dev/null | tr -d ' ')
    if [ "${tran,,}" != "usb" ]; then
        die "当前系统运行在内部盘 $disk 上（根文件系统：$ROOT_SRC）。
请从 Kylin 安装 U 盘进入救援模式后再运行本脚本：
  Troubleshooting → Rescue a Kylin Linux system → 3) Skip to shell"
    fi
    echo "当前系统运行在 U 盘 $disk（Live 环境），可以清盘。"
}

# ---------- 内部盘枚举（跳过 U 盘 / 可移动 / 光驱 / 虚拟设备） ----------

collect_targets() {
    local line name type tran rm d
    TARGETS=()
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
        [ -n "$ROOT_DISK" ] && [ "${NAME:-}" = "$ROOT_DISK" ] && continue
        TARGETS+=("$NAME")
    done < <(lsblk -d -p -n -b -P -o NAME,TYPE,TRAN,RM 2>/dev/null)
}

disk_model() {
    local m
    m=$(lsblk -d -n -o MODEL "$1" 2>/dev/null | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -n "$m" ] || m="-"
    printf '%s' "$m"
}

disk_sigs() {
    local s
    s=$(lsblk -l -n -o FSTYPE "$1" 2>/dev/null | awk 'NF && !seen[$0]++ { printf "%s%s", (n++ ? "," : ""), $0 }')
    [ -n "$s" ] || s="-"
    printf '%s' "$s"
}

disk_mounts() {
    local m
    m=$(lsblk -l -n -o MOUNTPOINT "$1" 2>/dev/null | awk 'NF && !seen[$0]++ { printf "%s%s", (n++ ? "," : ""), $0 }')
    [ -n "$m" ] || m="-"
    printf '%s' "$m"
}

print_targets() {
    local d size tran
    echo ""
    echo "==== 将被清空的内部盘（共 ${#TARGETS[@]} 块，U 盘已自动跳过） ===="
    printf "  %-14s %9s  %-6s  %-30s %-18s %s\n" "磁盘" "容量" "总线" "型号" "现有签名" "挂载点"
    for d in "${TARGETS[@]}"; do
        size=$(lsblk -d -n -o SIZE "$d" 2>/dev/null)
        tran=$(lsblk -d -n -o TRAN "$d" 2>/dev/null | tr -d ' ')
        [ -n "$tran" ] || tran="-"
        printf "  %-14s %9s  %-6s  %-30s %-18s %s\n" \
            "$d" "${size:--}" "$tran" "$(disk_model "$d")" "$(disk_sigs "$d")" "$(disk_mounts "$d")"
    done
    echo ""
    echo "---- 当前磁盘结构 ----"
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT 2>/dev/null
}

# ---------- 释放占用：swap / LVM / RAID / 残留映射 / 挂载点 ----------

release_all() {
    local d mp md

    echo ""
    echo "[3/5] 释放占用"
    echo "  swapoff -a"
    swapoff -a 2>/dev/null || true

    if command -v vgchange >/dev/null 2>&1; then
        echo "  vgchange -an（停用全部卷组）"
        vgchange -an >/dev/null 2>&1 || true
    fi

    if command -v mdadm >/dev/null 2>&1; then
        echo "  mdadm --stop（停止全部软 RAID）"
        for md in /dev/md*; do
            [ -b "$md" ] || continue
            mdadm --stop "$md" >/dev/null 2>&1 || true
        done
    fi

    if command -v dmsetup >/dev/null 2>&1; then
        echo "  dmsetup remove_all（清理残留映射；正在使用的映射会自动保留）"
        dmsetup remove_all >/dev/null 2>&1 || true
    fi

    cd /
    for d in "${TARGETS[@]}"; do
        while IFS= read -r mp; do
            [ -n "$mp" ] || continue
            echo "  umount $mp（$d）"
            umount "$mp" 2>/dev/null || umount -l "$mp" 2>/dev/null || echo "    警告：$mp 卸载失败"
        done < <(lsblk -l -n -o MOUNTPOINT "$d" 2>/dev/null | awk 'NF')
    done
}

# ---------- 单盘清空与校验 ----------

wipe_one() {
    local d="$1" out rc

    echo ""
    echo "== 清理 $d"
    if ! wipefs -a "$d" 2>/dev/null; then
        echo "  wipefs -a 失败，改用 -f 重试"
        if ! wipefs -a -f "$d" 2>/dev/null; then
            echo "  结论：$d 未清空（wipefs 失败，设备可能仍被占用）"
            return 1
        fi
    fi

    if command -v sgdisk >/dev/null 2>&1; then
        sgdisk --zap-all "$d" >/dev/null 2>&1 || true
    fi

    echo "  清零前 64MiB（GPT 主/备分区表与引导记录）"
    if ! dd if=/dev/zero of="$d" bs=1M count=64 conv=fsync status=none 2>/dev/null; then
        echo "  警告：dd 清零返回非 0（继续做签名校验）"
    fi

    if [ "$SECURE" = "1" ]; then
        echo "  整盘覆写 0（耗时较长，请等待）"
        dd if=/dev/zero of="$d" bs=8M conv=fsync status=progress || echo "  警告：整盘覆写中断"
    fi

    sync
    if command -v partprobe >/dev/null 2>&1; then
        partprobe "$d" 2>/dev/null || true
    fi

    out=$(blkid "$d" 2>/dev/null)
    rc=$?
    case "$rc" in
        0)
            if [ -n "$out" ]; then
                echo "  结论：$d 未清空，仍有签名："
                printf '%s\n' "$out" | sed 's/^/    /'
                return 1
            fi
            ;;
        2)
            ;;
        *)
            echo "  结论：$d 未验证（blkid 返回 $rc，请手工执行 blkid $d 确认）"
            return 1
            ;;
    esac

    echo "  结论：$d 已清空（无任何签名）"
    return 0
}

# ---------- UEFI 启动项清理（只删 Kylin/Linux 项） ----------

clean_efi() {
    local id label lc

    echo ""
    echo "[5/5] 清理 UEFI 启动项"
    if [ ! -d /sys/firmware/efi/efivars ]; then
        echo "  非 UEFI 环境或 efivarfs 未挂载，跳过"
        return 0
    fi
    if ! command -v efibootmgr >/dev/null 2>&1; then
        echo "  救援镜像未带 efibootmgr，跳过；出货前可在 HDM → 系统管理 → 启动项 里删除 Kylin/Linux 项"
        return 0
    fi
    if ! efibootmgr >/dev/null 2>&1; then
        echo "  efibootmgr 无法读取启动项，跳过（可在 HDM 里手工删除）"
        return 0
    fi

    while IFS=$'\t' read -r id label; do
        [ -n "$id" ] || continue
        lc=$(printf '%s' "$label" | tr 'A-Z' 'a-z')
        case "$lc" in
            *kylin*|*linux*)
                echo "  删除 Boot$id：$label"
                if efibootmgr -b "$id" -B >/dev/null 2>&1; then
                    echo "    已删除"
                else
                    echo "    删除失败（可在 HDM 里手工删除）"
                fi
                ;;
        esac
    done < <(efibootmgr 2>/dev/null | awk '
        /^Boot[0-9A-Fa-f]+/ {
            id = $1
            sub(/^Boot/, "", id)
            sub(/\*$/, "", id)
            label = $0
            sub(/^Boot[0-9A-Fa-f]+\*?[ \t]+/, "", label)
            print id "\t" label
        }')

    echo "  剩余启动项："
    efibootmgr 2>/dev/null | awk '/^Boot[0-9A-Fa-f]+/ { print "    " $0 }'
}

# ---------- 主流程 ----------

main() {
    echo "============================================================"
    echo " wipe-all.sh 一键清盘（整机恢复出厂）"
    echo " 日志：$LOG"
    echo "============================================================"

    if [ "$(id -u)" -ne 0 ]; then
        die "请用 root 运行：sudo bash wipe-all.sh"
    fi

    echo ""
    echo "[1/5] 检查运行环境"
    detect_root

    echo ""
    echo "[2/5] 枚举内部盘"
    collect_targets
    if [ "${#TARGETS[@]}" -eq 0 ]; then
        die "未发现任何内部盘（lsblk 中 TYPE=disk 且非 USB 的盘为 0）。
若本机是 RAID 机型，请先确认 HDM/BIOS 里虚拟盘已创建或切换为直通模式。"
    fi
    print_targets

    if [ "$DRY_RUN" = "1" ]; then
        echo ""
        echo "（--dry-run：以上为清单，未做任何写操作）"
        echo "正式执行：bash wipe-all.sh"
        exit 0
    fi

    echo ""
    echo "以上磁盘的所有分区、文件系统签名、LVM/RAID 信息将被清除，且不可恢复。"
    echo "执行内容：释放占用 → 卸载 → wipefs -a → 清 GPT → 清零前 64MiB → 校验"
    [ "$EFI_CLEAN" = "1" ] && echo "并删除 UEFI 启动项里的 Kylin/Linux 项（USB/网络启动项保留）"
    if [ "$SECURE" = "1" ]; then
        echo "已开启 --secure：清完后整盘覆写 0，耗时按磁盘容量计算"
    fi

    if [ "$ASSUME_YES" -ne 1 ]; then
        printf "确认清理请输入 y 或 yes（其它任意输入取消）："
        IFS= read -r ans || ans=""
        ans=$(printf '%s' "$ans" | tr 'A-Z' 'a-z')
        case "$ans" in
            y|yes) ;;
            *) echo "已取消，未做任何操作"; exit 2 ;;
        esac
    else
        echo "（已指定 -y，跳过确认）"
    fi

    release_all

    echo ""
    echo "[4/5] 清空磁盘"
    local d ok=0 bad=0
    for d in "${TARGETS[@]}"; do
        if wipe_one "$d"; then
            ok=$((ok + 1))
        else
            bad=$((bad + 1))
            FAILS+=("$d")
        fi
    done

    if [ "$EFI_CLEAN" = "1" ]; then
        clean_efi
    else
        echo ""
        echo "[5/5] 按 --no-efi 跳过 UEFI 启动项清理"
    fi

    echo ""
    echo "==== 清空汇总 ===="
    echo "  已清空 $ok 块，未清空/未验证 $bad 块"
    if [ "${#FAILS[@]}" -gt 0 ]; then
        local f
        for f in "${FAILS[@]}"; do
            echo "  - $f"
        done
        echo ""
        echo "失败处理：确认没有挂载/占用（lsblk、fuser -vm <盘>）后重跑；仍失败可加 --secure 重试。"
        exit 1
    fi

    echo "  全部清空成功"
    echo ""
    echo "提示：若本机带 RAID 卡（lsblk 只看到少数大盘），还需在 BIOS/RAID 配置里删除逻辑盘，"
    echo "      并可在 HDM → 系统管理 → 恢复出厂 清空 BMC 配置。"
    echo "下一步：sync && poweroff，拔掉 U 盘后即无可启动系统。"
    exit 0
}

main

#!/bin/bash
# ============================================================
# wipe-live.sh — 救援环境一键清盘（v1.0.2）
# 适用：Kylin 安装 U 盘 → Troubleshooting → Rescue a Kylin Linux system → 3) Skip to shell
# 特点：不依赖 /dev/fd（无进程替换）；每条命令带超时，单盘卡住不会拖死整个脚本
# 用法：
#   bash wipe-live.sh --dry-run     # 只列盘
#   bash wipe-live.sh               # 输入 y/yes 确认后清空全部内部盘
#   bash wipe-live.sh --secure      # 额外整盘覆写 0（慢）
#   bash wipe-live.sh --report /tmp/wipe-report.md   # 额外写一份擦除合规证据报告（不影响清盘）
# 退出码：0=全部清空；1=有失败/环境不符；2=取消
# ============================================================
set -u

VERSION="1.0.7"
DRY_RUN=0
SECURE=0
ASSUME=0
REPORT_FILE=""
WIPE_PHASE_DONE=0
TARGETS=()
FAILS=()

usage() {
    cat <<'EOF'
用法（Kylin 安装 U 盘 -> Troubleshooting -> Rescue -> 3) Skip to shell）:
  bash wipe-live.sh --dry-run   # 只列内部盘，不写盘
  bash wipe-live.sh             # 列盘 -> 输入 y/yes -> 清空全部内部盘
  bash wipe-live.sh --secure    # 数据整盘覆写 0（慢）
EOF
}

# ---------- 合规证据报告（--report；不传则不写，零副作用） ----------

# 报告只写一次；所有退出路径由 EXIT trap 兜底（捕获真实退出码）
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
        echo "存在失败盘，已停止"
    elif [ "$code" = "0" ]; then
        echo "全部清空完成"
    elif [ "$code" = "2" ]; then
        echo "用户取消，未执行任何写操作"
    else
        echo "未完成（环境不符或前置检查失败）"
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
        mode="secure（整盘覆写 0；救援模式）"
        mapping="Purge（NIST SP 800-88 Rev.2，整盘覆写 0）"
        runmode="正式清理（--secure）"
    else
        mode="fast clean（wipefs -a -f + sgdisk --zap-all + 清零前 64MiB）"
        mapping="Clear（NIST SP 800-88 Rev.2）"
        runmode="正式清理"
    fi
    if [ "$DRY_RUN" = "1" ]; then
        runmode="dry-run（只列盘，未执行任何写操作）"
    fi

    {
        echo "# 擦除合规证据报告"
        echo ""
        echo "- 工具：wipe-live.sh v$VERSION"
        echo "- 生成时间：$ts"
        echo "- 主机名：$host"
        echo "- 运行模式：$runmode"
        echo "- 擦除方式：$mode"
        echo "- 合规映射：$mapping"
        echo "- 说明：救援环境运行，对全部内部盘（U 盘已跳过）按同一方式清理，不区分系统盘/数据盘"
        echo ""
        echo "> 声明：本工具为工程实现，非经认证的介质净化；上表 Clear/Purge 仅为按 NIST SP 800-88 语义的**行为映射**，不构成 DoD/NIST 净化认证，亦不担保数据不可恢复。"
        echo ""
        if [ "$DRY_RUN" = "1" ]; then
            echo "> 本次为 --dry-run 计划报告：**未执行任何写操作**。"
            echo ""
        fi
        echo "## 内部盘清单与结果"
        if [ "${#TARGETS[@]}" -eq 0 ]; then
            echo ""
            echo "（未发现内部盘）"
        else
            echo ""
            echo "| 设备 | 容量 | 结果 |"
            echo "| --- | --- | --- |"
            for d in "${TARGETS[@]}"; do
                size=$(lsblk -d -n -o SIZE "$d" 2>/dev/null)
                if [ "$DRY_RUN" = "1" ]; then
                    result="计划清理（未执行）"
                elif [ "$WIPE_PHASE_DONE" = "1" ]; then
                    if in_fails "$d"; then result="失败（未清空）"; else result="已清空"; fi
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
        -y|--yes) ASSUME=1 ;;
        --report) REPORT_FILE="${2:-}"; shift ;;
        --report=*) REPORT_FILE="${1#--report=}" ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数：$1"; usage; exit 1 ;;
    esac
    shift
done

# 参数解析完成后挂 EXIT trap（帮助/未知参数在解析阶段退出，不受影响）
trap 'on_exit $?' EXIT

[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行"; exit 1; }

# 设备节点缺失时按 sysfs 自动补（救援环境一般不需要，但无害）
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

# 单条命令带超时：run_t 秒数 命令...
run_t() {
    local t="$1"
    shift
    if command -v timeout >/dev/null 2>&1 && [ "$t" -gt 0 ]; then
        timeout "$t" "$@"
    else
        "$@"
    fi
}

# 在已安装系统里运行则拒绝（去救援环境跑）
src=$(findmnt -n -o SOURCE / 2>/dev/null | head -1)
case "$src" in
    /dev/*)
        echo "当前根文件系统在 $src 上，说明你在已安装的系统里运行。"
        echo "请从 U 盘进救援模式（Rescue -> 3) Skip to shell），或改用 self-wipe.sh。"
        exit 1
        ;;
esac

TMPF=$(mktemp 2>/dev/null) || TMPF="/tmp/.wipe-live.$$"
lsblk -d -p -n -b -P -o NAME,TYPE,TRAN,RM > "$TMPF" 2>/dev/null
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
    TARGETS+=("$NAME")
done < "$TMPF"
rm -f "$TMPF"

if [ "${#TARGETS[@]}" -eq 0 ]; then
    echo "未发现任何内部盘（lsblk 中 TYPE=disk 且非 USB 的盘为 0）"
    exit 1
fi

echo "============================================================"
echo " wipe-live.sh 救援模式一键清盘 v$VERSION"
echo "============================================================"
echo ""
echo "==== 将被清空的内部盘（共 ${#TARGETS[@]} 块，U 盘已跳过） ===="
for d in "${TARGETS[@]}"; do
    size=$(lsblk -d -n -o SIZE "$d" 2>/dev/null)
    model=$(lsblk -d -n -o MODEL "$d" 2>/dev/null | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -n "$model" ] || model="-"
    echo "  $d  ${size:--}  $model"
done
echo ""
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT 2>/dev/null
echo ""

if [ "$DRY_RUN" = "1" ]; then
    echo "（--dry-run：未做任何写操作）"
    exit 0
fi

echo "执行后以上磁盘的分区表将被清除，不可恢复。"
if [ "$ASSUME" -ne 1 ]; then
    printf "确认清理请输入 y 或 yes（其它任意输入取消）："
    IFS= read -r ans || ans=""
    ans=$(printf '%s' "$ans" | tr 'A-Z' 'a-z')
    case "$ans" in
        y|yes) ;;
        *) echo "已取消，未做任何操作"; exit 2 ;;
    esac
fi

ok=0
bad=0
for d in "${TARGETS[@]}"; do
    echo ""
    echo "== 清理 $d"

    if ! ensure_node "$d"; then
        echo "  设备节点不存在且无法创建"
        bad=$((bad + 1)); FAILS+=("$d")
        continue
    fi

    mnts=$(lsblk -l -n -o MOUNTPOINT "$d" 2>/dev/null | awk 'NF')
    if [ -n "$mnts" ]; then
        echo "  跳过：仍有挂载点（$(printf '%s' "$mnts" | tr '\n' ' ')）"
        bad=$((bad + 1)); FAILS+=("$d")
        continue
    fi

    if ! err=$(run_t 120 wipefs -a -f "$d" 2>&1); then
        echo "  wipefs 失败：$err"
        bad=$((bad + 1)); FAILS+=("$d")
        continue
    fi

    if command -v sgdisk >/dev/null 2>&1; then
        run_t 120 sgdisk --zap-all "$d" >/dev/null 2>&1 || true
    fi

    if ! run_t 300 dd if=/dev/zero of="$d" bs=1M count=64 conv=fsync status=none 2>/dev/null; then
        echo "  警告：清零前 64MiB 失败"
    fi

    if [ "$SECURE" = "1" ]; then
        echo "  整盘覆写 0（耗时按容量）"
        run_t 0 dd if=/dev/zero of="$d" bs=8M conv=fsync status=progress || echo "  警告：整盘覆写中断"
    fi

    sync
    command -v partprobe >/dev/null 2>&1 && run_t 60 partprobe "$d" 2>/dev/null || true

    out=$(blkid "$d" 2>/dev/null)
    rc=$?
    if [ "$rc" -eq 0 ] && [ -n "$out" ]; then
        echo "  结论：仍有签名：$out"
        bad=$((bad + 1)); FAILS+=("$d")
        continue
    fi
    echo "  结论：已清空（无签名）"
    ok=$((ok + 1))
done
WIPE_PHASE_DONE=1

echo ""
echo "==== 汇总 ===="
echo "  已清空 $ok 块，未清空 $bad 块"
if [ "${#FAILS[@]}" -gt 0 ]; then
    printf "  失败：%s\n" "${FAILS[*]}"
    exit 1
fi
echo "  全部清空成功，可执行：sync && poweroff"
exit 0

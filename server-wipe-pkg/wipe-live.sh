#!/bin/bash
# ============================================================
# wipe-live.sh — 救援环境一键清盘（v1.0.2）
# 适用：Kylin 安装 U 盘 → Troubleshooting → Rescue a Kylin Linux system → 3) Skip to shell
# 特点：不依赖 /dev/fd（无进程替换）；每条命令带超时，单盘卡住不会拖死整个脚本
# 用法：
#   bash wipe-live.sh --dry-run     # 只列盘
#   bash wipe-live.sh               # 输入 y/yes 确认后清空全部内部盘
#   bash wipe-live.sh --secure      # 额外整盘覆写 0（慢）
# 退出码：0=全部清空；1=有失败/环境不符；2=取消
# ============================================================
set -u

VERSION="1.0.7"
DRY_RUN=0
SECURE=0
ASSUME=0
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

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --secure) SECURE=1 ;;
        -y|--yes) ASSUME=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数：$arg"; usage; exit 1 ;;
    esac
done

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

echo ""
echo "==== 汇总 ===="
echo "  已清空 $ok 块，未清空 $bad 块"
if [ "${#FAILS[@]}" -gt 0 ]; then
    printf "  失败：%s\n" "${FAILS[*]}"
    exit 1
fi
echo "  全部清空成功，可执行：sync && poweroff"
exit 0

#!/bin/bash
# ============================================================
# diag.sh — server-wipe-pkg 环境自检（只读，不写盘）
# 版本：v1.0.7
# 用法：
#   sudo bash diag.sh          # 在已安装的 Kylin 里跑
#   bash /mnt/tool/server-wipe-pkg/diag.sh   # 在 U 盘救援 shell 里跑
# 退出码：0=可在系统内清（self-wipe.sh）；1=不要在系统内清，走 U 盘救援；2=当前就是救援环境
# ============================================================
set -u

VERSION="1.0.7"

echo "============================================================"
echo " server-wipe-pkg 环境自检 diag.sh v$VERSION（只读，不会写盘）"
echo "============================================================"
echo ""

src=$(findmnt -n -o SOURCE / 2>/dev/null | head -1)
fstype=$(findmnt -n -o FSTYPE / 2>/dev/null | head -1)
[ -n "$src" ] || src="-"
[ -n "$fstype" ] || fstype="-"
echo "根文件系统：$src  （$fstype）"
echo "内核/架构：$(uname -r)  $(uname -m)"
echo ""

if [ -e /dev/fd ]; then
    echo "/dev/fd：存在"
else
    echo "/dev/fd：缺失（v1.0.2 之前的脚本会报 /dev/fd/xx 错误，新脚本已不依赖）"
fi

echo "==== /dev 设备节点 ===="
devsrc=$(findmnt -n -o SOURCE,FSTYPE /dev 2>/dev/null | head -1)
echo "  /dev 挂载：${devsrc:--}"
miss=""
for d in $(lsblk -dpno NAME 2>/dev/null); do
    [ -e "$d" ] || miss="$miss $d"
done
if [ -n "$miss" ]; then
    echo "  缺失节点：$miss"
    if command -v mknod >/dev/null 2>&1; then
        echo "  mknod：可用（脚本会尝试按 /sys 自动补齐）"
    else
        echo "  mknod：缺失（无法自动补，需重启或走 U 盘救援）"
    fi
    echo "  /dev 挂载选项：$(findmnt -n -o OPTIONS /dev 2>/dev/null | head -1)"
    echo "  提示：若 /dev 为 ro 或补齐失败，请重启后重试；仍不行走 U 盘救援"
else
    echo "  设备节点：齐全"
fi
echo ""

missing=""
for c in lsblk wipefs dd findmnt blkid awk sed tr; do
    command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
done
if [ -n "$missing" ]; then
    echo "缺少命令：$missing"
else
    echo "依赖命令：齐全"
fi
echo ""

echo "==== 磁盘清单 ===="
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,TRAN 2>/dev/null
echo ""

echo "==== 根/启动相关挂载 ===="
for mp in / /boot /boot/efi /media/root-ro /media/root-rw /run/overlay; do
    s=$(findmnt -n -o SOURCE "$mp" 2>/dev/null | head -1)
    [ -n "$s" ] && echo "  $mp  ->  $s"
done
echo ""

echo "==== 活动映射（LVM/软RAID/加密）===="
command -v dmsetup >/dev/null 2>&1 && dmsetup ls 2>/dev/null | head -20
cat /proc/mdstat 2>/dev/null | head -10
echo ""

echo "==== 结论 ===="
case "$src" in
    /dev/*)
        if [ ! -e "$src" ]; then
            echo "  根设备节点 $src 不存在：wipefs 会报'探测初始化失败: 没有那个文件或目录'。"
            echo "  处理：先重启；仍缺失请走 U 盘救援 wipe-live.sh。"
            rc=1
        else
            echo "  系统盘可识别（$src）。可以在系统内清理："
            echo "    sudo bash $(dirname "$0")/self-wipe.sh --dry-run"
            echo "    sudo bash $(dirname "$0")/self-wipe.sh"
            rc=0
        fi
        ;;
    *)
        if [ -d /run/install/repo ] || [ -d /run/install ] || [ -d /run/initramfs ]; then
            echo "  当前是安装/救援环境（根文件系统 $src）。直接清盘："
            echo "    bash $(dirname "$0")/wipe-live.sh"
            rc=2
        else
            echo "  根文件系统不是 /dev/*（$src），说明系统跑在镜像/overlay 层。"
            echo "  不要在本系统里清系统盘（会 I/O 卡死），请从 U 盘进救援模式运行："
            echo "    bash /mnt/tool/server-wipe-pkg/wipe-live.sh"
            rc=1
        fi
        ;;
esac
exit $rc

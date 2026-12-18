#!/bin/bash
# ============================================================
# disk-wipe.sh — 人工勾选清盘（零依赖最小向导）
# 适用：Kylin/KySec（麒麟）服务器，用 sudo 直接执行
# 用途：列出物理盘清单（标出系统盘 / U 盘）→ 人工输入序号勾选 → 回显清单
#       → 输入 YES 二次确认 → 释放占用（swap/LVM/RAID/挂载点） → wipefs -a 整盘 → partprobe → blkid 校验
# 用法：sudo bash disk-wipe.sh                    # 交互向导（勾选序号 → YES 确认 → 清空）
#       sudo bash disk-wipe.sh --force            # 不再逐盘询问 FORCE；本盘确有占用（挂载点未卸载/wipefs 报忙）时才强制释放
#       bash disk-wipe.sh --dry-run [--force]     # 只打印清单与释放链，不询问、零写操作
#       sudo bash disk-wipe.sh --disks sda,sde [--yes] [--force]
#                                                 # 非交互指定盘（--yes 跳过 YES 确认，仍打印清单）
#       bash disk-wipe.sh --help
# 退出码：0=全部成功；1=存在失败/被拒绝的盘或用法错误；2=用户取消（未做任何操作）
# 安全：系统盘（/ 所在盘）与 U 盘（TRAN=usb）在任何路径下都硬拒绝并说明原因
#       （含交互勾选、--disks 直接指定、--force、大小写与 /dev/ 前缀写法）；
#       LVM：VG 里只要有一个 PV 在系统盘（或根文件系统落在该 VG 的映射上）→ 整盘拒绝，
#            不 vgchange、不 dmsetup remove、不 wipefs（擦该 VG 的 PV 会毁掉根 LV 的 extents）；
#       RAID：md 成员只要有一个在系统盘（或根文件系统依赖该 md）→ 整盘拒绝，不 mdadm --stop、不 wipefs；
#       释放失败（vgchange -an / mdadm --stop 返回非 0）或擦除前仍存在 lvm/raid/crypt 映射 → 该盘不擦除、计失败；
#       --dry-run 绝不调用 swapoff/vgchange/mdadm/systemctl/fuser/umount/wipefs/partprobe；
#       未输入 YES 时零写操作；清盘顺序固定：
#         swapoff → vgchange -an → mdadm --stop → umount（先子后父，失败再 -l 懒卸载）
#         → 强制释放（仅确有占用时：--force 或交互输入 FORCE）→ wipefs -a（强制/报忙时用 -a -f）→ partprobe → blkid 校验；
#       仍有挂载点未卸载时默认跳过该盘的 wipefs/partprobe（fail-safe，判“未清空（仍有挂载点）”）；
#       强制释放的副作用：停 udisks2（全机桌面自动挂载暂停，含被保护的 U 盘；仅在确有占用时执行）、
#                         fuser -km（结束占用该盘的进程）、懒卸载重试；
#       本脚本不删除任何文件、不改 /etc/、不动 fstab；
#       不 source 任何 disk-mount-lib-*.sh（独立零依赖，只做人工清盘，不做挂载）。
# 测试接缝（本地测试用）：
#   LSBLK_BIN / FINDMNT_BIN / BLKID_BIN / UMOUNT_BIN / WIPEFS_BIN / PARTPROBE_BIN
#   SWAPON_BIN / SWAPOFF_BIN / PVS_BIN / VGCHANGE_BIN / DMESETUP_BIN / MDADM_BIN
#   FUSER_BIN / SYSTEMCTL_BIN
#                       外部命令接缝（默认同名系统命令，可指向伪造脚本；命令缺失时只提示不失败）
#   SKIP_ROOT_CHECK=1   跳过“必须以 root 运行”检查
# ============================================================
set -u

LSBLK_BIN="${LSBLK_BIN:-lsblk}"
FINDMNT_BIN="${FINDMNT_BIN:-findmnt}"
BLKID_BIN="${BLKID_BIN:-blkid}"
UMOUNT_BIN="${UMOUNT_BIN:-umount}"
WIPEFS_BIN="${WIPEFS_BIN:-wipefs}"
PARTPROBE_BIN="${PARTPROBE_BIN:-partprobe}"
SWAPON_BIN="${SWAPON_BIN:-swapon}"
SWAPOFF_BIN="${SWAPOFF_BIN:-swapoff}"
PVS_BIN="${PVS_BIN:-pvs}"
VGCHANGE_BIN="${VGCHANGE_BIN:-vgchange}"
DMESETUP_BIN="${DMESETUP_BIN:-dmsetup}"
MDADM_BIN="${MDADM_BIN:-mdadm}"
FUSER_BIN="${FUSER_BIN:-fuser}"
SYSTEMCTL_BIN="${SYSTEMCTL_BIN:-systemctl}"
SKIP_ROOT_CHECK="${SKIP_ROOT_CHECK:-0}"

DRY_RUN=0
ASSUME_YES=0
FORCE_ALL=0
DISKS_OPT=""

usage() {
    cat <<'EOF'
用法:
  sudo bash disk-wipe.sh                          # 交互向导：勾选序号 → 输入 YES 确认 → 清空
  sudo bash disk-wipe.sh --force                  # 不再逐盘询问 FORCE；本盘确有占用时才强制释放
  bash disk-wipe.sh --dry-run                     # 只打印盘清单与释放链，不询问、零写操作
  bash disk-wipe.sh --dry-run --force             # 只打印（含强制路径的）完整释放链，零写操作
  sudo bash disk-wipe.sh --disks sda,sde [--yes] [--force]
                                                  # 非交互指定盘（--yes 跳过 YES 确认，仍打印清单）
  bash disk-wipe.sh --help

说明:
  候选盘 = lsblk 中 TYPE=disk 的整盘，排除 loop/sr/zram/ram/nbd/md/dm- 与 eMMC boot 分区；
  系统盘（findmnt / 所在盘）与 U 盘（TRAN=usb）永不清理，在清单里标注“禁止”（--force 也不放行）。
  清盘动作（顺序固定，每步打印）：
    1) 释放 swap    # 该盘或其分区在 swap 中 → swapoff <设备>
    2) 释放 LVM     # 分区 blkid=LVM2_member → pvs 查所属 VG → 系统盘校验 → vgchange -an <VG>；
                    # 以该 VG 命名的 dmsetup 映射残留 → dmsetup remove 逐个尝试（VG 名含 - 按 -- 转义匹配）
                    # 系统盘校验：该 VG 任一 PV 上溯到系统盘、或根文件系统落在该 VG 的映射上
                    #   → 整盘拒绝：不 vgchange、不 dmsetup remove、不 wipefs（退出码 1）
                    # vgchange -an 返回非 0 → 该盘不擦除、计失败（退出码 1）
    3) 停 RAID      # 分区为 md/raid 成员 → 系统盘校验 → mdadm --stop /dev/mdX
                    # 系统盘校验：md 成员任一在系统盘、或根文件系统依赖该 md → 整盘拒绝（退出码 1）
                    # mdadm --stop 返回非 0 → 该盘不擦除、计失败（退出码 1）
    4) 卸载挂载点   # findmnt + lsblk 收集，先子后父；失败再 umount -l 懒卸载，仍失败则记录
    5) 强制释放     # 仅在本盘确有占用时执行（--force 或交互输入 FORCE）：
                    #   systemctl stop udisks2（停桌面自动挂载；全机副作用，所有盘/U 盘的自动挂载都暂停）
                    #   fuser -km /dev/<盘>（结束占用该盘的进程，先打印 fuser -vm 清单）
                    #   对失败挂载点再 umount -l 重试
                    # 仍被占用 → 打印 holders/findmnt/fuser 结果，该盘判“未清空（仍有挂载点）”
    6) wipefs -a /dev/<盘>        # 干净盘 --force 也只用 -a；确有强制释放或 wipefs 报忙时才用 -a -f；
                                  # 擦前若盘树上仍有 lvm/raid/crypt 映射 → 不擦除、计失败（退出码 1）；
                                  # 盘被占用则打印占用排查命令，该盘判“未清空（设备忙）”
    7) partprobe /dev/<盘>        # 缺命令则跳过并提示
    8) blkid /dev/<盘> 校验       # 0/2 且有输出 = 仍有签名（未清空）
                                 # 0 且无输出 = 已清空（无签名）
                                 # 2 且无输出 = 已清空（util-linux：未找到任何签名）
                                 # 其它退出码或 blkid 报错 = 校验失败（未验证，请手工执行 blkid /dev/<盘> 确认）
  交互模式（无 --force）第 4 步后仍有挂载点未卸载时，逐盘提示：
    /dev/sdb 仍被占用（挂载点：/run/media/root/xxx；进程见上）。
    输入 FORCE 强制处理该盘（会停止 udisks2、结束占用进程、懒卸载），其它输入跳过该盘：
  清空后盘为无分区空盘，压测会整盘 mkfs.ext4 后挂载。
退出码:
  0=全部成功；1=存在失败/被拒绝的盘或用法错误；2=用户取消（未做任何操作）
EOF
}

# ---------- 基础工具 ----------

trim() {
    local v="$1"
    v="${v#"${v%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    printf '%s' "$v"
}

# 字节数 → 展示串（>=1T 用 x.xxT，>=1G 用 xxx.xG，其余 M/K）
fmt_size() {
    awk -v b="${1:-}" 'BEGIN{
        if (b !~ /^[0-9]+$/) b = 0
        b = b + 0
        t = 1099511627776; g = 1073741824; m = 1048576
        if (b >= t) printf "%.2fT", b / t
        else if (b >= g) printf "%.1fG", b / g
        else if (b >= m) printf "%.0fM", b / m
        else printf "%.0fK", b / 1024
    }'
}

# ---------- 物理盘枚举（TYPE=disk，排除虚拟/光驱/eMMC boot 分区） ----------

DISK_NAMES=()
DISK_SIZES=()
DISK_TRANS=()
DISK_MODELS=()
DISK_SERIALS=()
DISK_PTYPES=()
DISK_NPARTS=()
DISK_SIGS=()
DISK_MNTS=()

collect_disks() {
    local name size tran model serial ptype
    while IFS=$'\t' read -r name size tran model serial ptype; do
        [ -n "$name" ] || continue
        DISK_NAMES+=("$name")
        DISK_SIZES+=("$size")
        DISK_TRANS+=("$tran")
        DISK_MODELS+=("$model")
        DISK_SERIALS+=("$serial")
        DISK_PTYPES+=("$ptype")
    done < <($LSBLK_BIN -P -b -dno NAME,SIZE,TYPE,TRAN,MODEL,SERIAL,PTTYPE 2>/dev/null | awk '
        function v(line, key,   re, s) {
            re = key "=\""
            if (match(line, re)) {
                s = substr(line, RSTART + length(re))
                return substr(s, 1, index(s, "\"") - 1)
            }
            return ""
        }
        v($0, "TYPE") == "disk" {
            n = v($0, "NAME")
            if (n == "") next
            if (n ~ /^(loop|ram|zram|sr|fd|nbd|md|dm-)/) next
            if (n ~ /^mmcblk.*boot[01]$/ || n ~ /^mmcblk.*rpmb$/) next
            printf "%s\t%s\t%s\t%s\t%s\t%s\n", n, v($0, "SIZE"), v($0, "TRAN"), v($0, "MODEL"), v($0, "SERIAL"), v($0, "PTTYPE")
        }')
}

disk_index_of() {
    local n="$1" i
    for i in "${!DISK_NAMES[@]}"; do
        if [ "${DISK_NAMES[$i]}" = "$n" ]; then
            printf '%s' "$i"
            return 0
        fi
    done
    return 1
}

# 该盘（含分区/LVM/RAID 后代）的全部挂载点，每行一个；findmnt 与 lsblk 取并集去重
# 输出按路径深度倒序（层数多的先卸，避免父挂载点被占用 EBUSY）；同深度保持原序；路径整串处理（含空格）
disk_mountpoints() {
    local name="$1"
    {
        $FINDMNT_BIN -rno TARGET -S "/dev/$name" 2>/dev/null
        $LSBLK_BIN -ln -o MOUNTPOINT "/dev/$name" 2>/dev/null
    } | awk 'NF && !seen[$0]++ { print }' | awk '
        {
            line[NR] = $0            # 整行作为挂载点原文（不按字段拆分，含空格也安全）
            n = split($0, seg, "/")
            d = 0
            for (i = 1; i <= n; i++) if (seg[i] != "") d++   # 非空路径段数 = 深度（/ → 0）
            dep[NR] = d
            if (d > maxd) maxd = d
            cnt = NR
        }
        END {
            for (dd = maxd; dd >= 0; dd--)
                for (i = 1; i <= cnt; i++)
                    if (dep[i] == dd) print line[i]
        }'
}

# 该盘子树信息：每行 "NAME TYPE FSTYPE"（含整盘自身）
disk_tree() {
    $LSBLK_BIN -ln -o NAME,TYPE,FSTYPE "/dev/$1" 2>/dev/null
}

# 每盘补充：分区数 / 当前签名（分区表类型 + 各分区文件系统签名去重）/ 挂载点
fill_disk_details() {
    local i name nparts sigs mnts
    for i in "${!DISK_NAMES[@]}"; do
        name="${DISK_NAMES[$i]}"
        nparts=$(disk_tree "$name" | awk '$2 == "part" { n++ } END { print n + 0 }')
        sigs=$(disk_tree "$name" | awk -v pt="${DISK_PTYPES[$i]}" '
            {
                if ($2 == "disk") {
                    if (pt != "" && !seen[pt]++) printf "%s%s", (n++ ? "," : ""), pt
                    next
                }
                if ($3 != "" && !seen[$3]++) printf "%s%s", (n++ ? "," : ""), $3
            }
            END { if (n == 0) printf "-" }')
        mnts=$(disk_mountpoints "$name" | awk 'NF && !seen[$0]++ { printf "%s%s", (n++ ? " " : ""), $0 }')
        DISK_NPARTS+=("${nparts:-0}")
        DISK_SIGS+=("${sigs:--}")
        DISK_MNTS+=("${mnts:--}")
    done
}

# ---------- 系统盘识别（findmnt / 沿 lsblk -s 上溯；回退 df / 去分区号） ----------

SYS_DISKS=()
SYS_SRC=""
SYS_ID_OK=0

detect_sys_disks() {
    SYS_DISKS=()
    SYS_SRC=""
    SYS_ID_OK=0
    local src chains d base

    src=$($FINDMNT_BIN -no SOURCE / 2>/dev/null | awk 'NF { print $1; exit }')
    if [ -n "$src" ]; then
        SYS_SRC="$src"
        chains=$($LSBLK_BIN -s -P -o NAME,TYPE "$src" 2>/dev/null | awk '
            function v(line, key,   re, s) {
                re = key "=\""
                if (match(line, re)) {
                    s = substr(line, RSTART + length(re))
                    return substr(s, 1, index(s, "\"") - 1)
                }
                return ""
            }
            v($0, "TYPE") == "disk" && v($0, "NAME") != "" { print v($0, "NAME") }')
        while IFS= read -r d; do
            [ -n "$d" ] || continue
            case " ${SYS_DISKS[*]-} " in
                *" $d "*) continue ;;
            esac
            SYS_DISKS+=("$d")
        done <<< "$chains"
        if [ "${#SYS_DISKS[@]}" -ge 1 ]; then
            SYS_ID_OK=1
            return 0
        fi
    fi

    # 回退：df / 去分区号（仅在结果能命中已枚举的整盘时才算识别成功）
    src=$(df / 2>/dev/null | awk 'NR == 2 { print $1 }')
    [ -n "$src" ] && SYS_SRC="$src"
    case "$src" in
        /dev/*) ;;
        *) return 0 ;;
    esac
    base=$(printf '%s' "$src" | sed -E 's#^/dev/(sd[a-z]+)[0-9]+$#\1#; s#^/dev/(vd[a-z]+)[0-9]+$#\1#; s#^/dev/(hd[a-z]+)[0-9]+$#\1#; s#^/dev/(xvd[a-z]+)[0-9]+$#\1#; s#^/dev/(nvme[0-9]+n[0-9]+)p[0-9]+$#\1#; s#^/dev/(mmcblk[0-9]+)p[0-9]+$#\1#; s#^/dev/##')
    if [ -n "$base" ] && disk_index_of "$base" >/dev/null 2>&1; then
        SYS_DISKS=("$base")
        SYS_ID_OK=1
    fi
    return 0
}

sys_label() {
    local s out=""
    if [ "${#SYS_DISKS[@]}" -ge 1 ]; then
        for s in "${SYS_DISKS[@]}"; do
            out="${out:+$out+}$s"
        done
        printf '/dev/%s' "$out"
    else
        printf '%s' "${SYS_SRC:-未知}"
    fi
}

disk_is_sys() {
    local n="$1" s
    for s in "${SYS_DISKS[@]}"; do
        [ "$s" = "$n" ] && return 0
    done
    return 1
}

# --disks 入参归一：去空白、去 /dev/ 前缀、转小写、分区名归一为整盘
normalize_name() {
    local n
    n=$(trim "$1")
    n="${n#/dev/}"
    n="${n,,}"
    if ! disk_index_of "$n" >/dev/null 2>&1; then
        local base
        base=$(printf '%s' "$n" | sed -E 's#^(sd[a-z]+|vd[a-z]+|hd[a-z]+|xvd[a-z]+)[0-9]+$#\1#; s#^(nvme[0-9]+n[0-9]+)p[0-9]+$#\1#; s#^(mmcblk[0-9]+)p[0-9]+$#\1#')
        [ -n "$base" ] && n="$base"
    fi
    printf '%s' "$n"
}

# 拒绝原因（空串 = 可清空）
reject_reason() {
    local n="$1" i tran
    if disk_is_sys "$n"; then
        echo "系统盘（/ 所在盘：$(sys_label)），禁止清空"
        return 0
    fi
    if ! i=$(disk_index_of "$n"); then
        echo "盘不存在或不是本机物理整盘（lsblk 未见 /dev/$n）"
        return 0
    fi
    tran="${DISK_TRANS[$i],,}"
    if [ "$tran" = "usb" ]; then
        echo "U 盘（USB 总线），禁止清空"
        return 0
    fi
    echo ""
}

# 表格里的备注列
disk_mark() {
    local n="$1" i
    if disk_is_sys "$n"; then
        echo "系统盘，禁止"
        return 0
    fi
    if ! i=$(disk_index_of "$n"); then
        echo "-"
        return 0
    fi
    if [ "${DISK_TRANS[$i],,}" = "usb" ]; then
        echo "U 盘，禁止"
        return 0
    fi
    echo "候选"
}

print_table() {
    local i name
    echo "==== 物理盘清单（含受保护盘；只有“候选”盘可清空） ===="
    # 表头按中文全角宽度手工补空格，与下方 printf 的列宽（字符数）对齐
    printf "%s %s %s %s %s %s %s %s %s %s\n" \
        "序号" "盘名        " "    容量" "总线  " "分区数" \
        "型号                  " "序列号            " "当前签名        " "挂载点            " "备注"
    for i in "${!DISK_NAMES[@]}"; do
        name="${DISK_NAMES[$i]}"
        printf "%-4s %-12s %8s %-6s %6s %-22s %-18s %-16s %-18s %s\n" \
            "$((i + 1))" "/dev/$name" "$(fmt_size "${DISK_SIZES[$i]}")" \
            "${DISK_TRANS[$i]:--}" "${DISK_NPARTS[$i]:-0}" \
            "${DISK_MODELS[$i]:--}" "${DISK_SERIALS[$i]:--}" \
            "${DISK_SIGS[$i]:--}" "${DISK_MNTS[$i]:--}" "$(disk_mark "$name")"
    done
    echo ""
    if [ "$SYS_ID_OK" = "1" ]; then
        echo "系统盘：$(sys_label)（findmnt / → ${SYS_SRC:-未知}，永不清理）"
    else
        echo "系统盘：未知（findmnt / → ${SYS_SRC:-未知}，无法从依赖链上溯到整盘）"
    fi
}

print_selection() {
    local name i
    echo ""
    echo "==== 将被清空的盘（共 $1 块） ===="
    for name in "${SELECTED[@]}"; do
        i=$(disk_index_of "$name")
        echo "  /dev/$name  $(fmt_size "${DISK_SIZES[$i]}")  总线 ${DISK_TRANS[$i]:--}  签名 ${DISK_SIGS[$i]:--}  挂载点 ${DISK_MNTS[$i]:--}"
    done
    echo "清盘动作：释放占用（swap → LVM → RAID → 卸载挂载点）→ 强制释放（仅确有占用时：--force / 输入 FORCE）→ wipefs -a 整盘 → partprobe → blkid 校验"
    echo "          强制释放会：停 udisks2（全机桌面自动挂载暂停，含 U 盘）、结束占用该盘的进程（fuser -km）、懒卸载重试"
    echo "          安全校验：VG 含系统盘 PV、md 成员含系统盘 → 整盘拒绝；释放失败或仍有映射 → 该盘不擦除"
}

# ============================================================
# 释放链：swap → LVM → RAID → umount → 强制释放 → wipefs
# ============================================================

# 该盘及其分区的设备名（含整盘，每行一个）
disk_and_parts() {
    local name="$1"
    printf '%s\n' "/dev/$name"
    $LSBLK_BIN -ln -o NAME,TYPE "/dev/$name" 2>/dev/null | awk '$2 == "part" { print "/dev/" $1 }'
}

# blkid 取设备 TYPE（无签名 / 报错时输出空串）
blkid_type() {
    local t
    t=$("$BLKID_BIN" -o value -s TYPE "$1" 2>/dev/null)
    trim "$t"
}

# 整机 swap 设备（每行一个）：优先 swapon --show=NAME，缺失/为空时回退 /proc/swaps
swap_devices_all() {
    local out
    out=$($SWAPON_BIN --show=NAME --noheadings 2>/dev/null)
    if [ -z "$(trim "$out")" ] && [ -r /proc/swaps ]; then
        out=$(awk 'NR > 1 { print $1 }' /proc/swaps 2>/dev/null)
    fi
    printf '%s\n' "$out" | awk 'NF && $1 ~ /^\/dev\// { print $1 }'
}

# 该盘（含分区）上的 swap 设备
disk_swap_devices() {
    local name="$1" sw
    while IFS= read -r sw; do
        [ -n "$sw" ] || continue
        case "$sw" in
            "/dev/$name"|"/dev/$name"[0-9]*|"/dev/${name}p"[0-9]*) printf '%s\n' "$sw" ;;
        esac
    done < <(swap_devices_all)
}

# 整机 md 设备（每行一个 /dev/mdX）
system_md_devices() {
    $LSBLK_BIN -ln -o NAME,TYPE 2>/dev/null | awk '$2 ~ /^raid/ { print "/dev/" $1 }'
}

# md 设备 $1 是否把盘 $2（或其分区）当成员
md_has_member() {
    local md="$1" disk="$2"
    $LSBLK_BIN -ln -o NAME "$md" 2>/dev/null | awk -v d="$disk" '
        { n = $1 }
        n == d { f = 1 }
        n ~ ("^" d "p?[0-9]+$") { f = 1 }
        END { exit !(f + 0) }'
}

# /proc/mdstat 里把盘 $1 当成员的 md 设备（每行一个 /dev/mdX）
mdstat_devices_of_disk() {
    local disk="$1"
    [ -r /proc/mdstat ] || return 0
    awk -v d="$disk" '
        function is_member(tok,   t) {
            t = tok
            sub(/\[.*$/, "", t)
            if (t == d) return 1
            if (t ~ ("^" d "p?[0-9]+$")) return 1
            return 0
        }
        /^[^ \t]+[ \t]*:/ { md = $1; sub(/:.*$/, "", md) }
        /^[ \t]*$/ { md = "" }
        {
            if (md == "" || md ~ /^unused/) next
            for (i = 1; i <= NF; i++) {
                if (is_member($i)) { print "/dev/" md; md = ""; break }
            }
        }' /proc/mdstat 2>/dev/null
}

# 该盘参与的 md 设备（每行一个 /dev/mdX）：lsblk 的 raid 类型 + /proc/mdstat 两路取并集
disk_md_devices() {
    local disk="$1" md names=""
    if disk_tree "$disk" | awk 'tolower($2 " " $3) ~ /raid/ { f = 1 } END { exit !(f + 0) }'; then
        while IFS= read -r md; do
            [ -n "$md" ] || continue
            md_has_member "$md" "$disk" || continue
            case " $names " in *" $md "*) continue ;; esac
            names="${names:+$names }$md"
        done < <(system_md_devices)
    fi
    while IFS= read -r md; do
        [ -n "$md" ] || continue
        case " $names " in *" $md "*) continue ;; esac
        names="${names:+$names }$md"
    done < <(mdstat_devices_of_disk "$disk")
    local n
    for n in $names; do printf '%s\n' "$n"; done
}

# [1/8] swap：该盘或其分区在 swap 中 → swapoff
release_swap() {
    local name="$1" sw hit=""
    while IFS= read -r sw; do
        [ -n "$sw" ] || continue
        hit="${hit:+$hit }$sw"
    done < <(disk_swap_devices "$name")
    if [ -z "$hit" ]; then
        echo "        该盘未用于 swap"
        return 0
    fi
    for sw in $hit; do
        echo "        swap 设备：$sw"
        if ! command -v "$SWAPOFF_BIN" >/dev/null 2>&1; then
            echo "        提示：未找到 swapoff 命令，跳过（请手工 swapoff $sw）"
            continue
        fi
        echo "        swapoff $sw"
        if "$SWAPOFF_BIN" "$sw" 2>/dev/null; then
            echo "        已 swapoff $sw"
        else
            echo "        提示：swapoff $sw 返回非 0（继续，后续仍会尝试卸载/擦除）"
        fi
    done
    return 0
}

# ---------- 系统盘依赖校验（VG / md 是否牵涉系统盘） ----------

# 该函数写入的拒绝原因（release_* 返回非 0 时由 wipe_disk 读取并登记失败）
REL_BLOCK_REASON=""

# 设备上溯到整盘名（不含 /dev/），每行一个；上溯不到返回 1
device_base_disks() {
    local dev="$1" out n
    out=$($LSBLK_BIN -s -P -o NAME,TYPE "$dev" 2>/dev/null | awk '
        function v(line, key,   re, s) {
            re = key "=\""
            if (match(line, re)) {
                s = substr(line, RSTART + length(re))
                return substr(s, 1, index(s, "\"") - 1)
            }
            return ""
        }
        v($0, "TYPE") == "disk" && v($0, "NAME") != "" { print v($0, "NAME") }')
    if [ -z "$(trim "$out")" ]; then
        n=$(printf '%s' "$dev" | sed -E 's#^/dev/##; s#^(sd[a-z]+|vd[a-z]+|hd[a-z]+|xvd[a-z]+)[0-9]+$#\1#; s#^(nvme[0-9]+n[0-9]+)p[0-9]+$#\1#; s#^(mmcblk[0-9]+)p[0-9]+$#\1#')
        [ -n "$n" ] && out="$n"
    fi
    [ -n "$(trim "$out")" ] || return 1
    printf '%s\n' "$out"
}

# VG 名 → dm 映射名前缀（VG 名里的 - 在 dm 名中被转义成 --）
dm_name_escaped() {
    printf '%s' "${1//-/--}"
}

# VG 是否牵涉系统盘：0 = 不安全（含系统盘 PV / 系统盘落在该 VG 的映射上 / 无法确认）
vg_touches_sys() {
    local vg="$1" esc src base pvs_out pv bases d
    esc=$(dm_name_escaped "$vg")

    # 1) 根文件系统来源：/dev/mapper/<vg>-* 或 /dev/<vg>/<lv>，或依赖链里出现该 VG 的映射
    src=$($FINDMNT_BIN -no SOURCE / 2>/dev/null | awk 'NF { print $1; exit }')
    if [ -n "$src" ]; then
        case "$src" in
            /dev/mapper/*)
                base="${src#/dev/mapper/}"
                case "$base" in
                    "$esc"|"$esc"-*) echo "        命中：根文件系统来源 $src 属于 VG $vg"; return 0 ;;
                esac
                ;;
            "/dev/$vg"/*) echo "        命中：根文件系统来源 $src 属于 VG $vg"; return 0 ;;
        esac
        if $LSBLK_BIN -s -P -o NAME,TYPE "$src" 2>/dev/null | awk -v e="$esc" '
            function v(line, key,   re, s) {
                re = key "=\""
                if (match(line, re)) {
                    s = substr(line, RSTART + length(re))
                    return substr(s, 1, index(s, "\"") - 1)
                }
                return ""
            }
            { n = v($0, "NAME"); if (n == e || index(n, e "-") == 1) f = 1 }
            END { exit !(f + 0) }'; then
            echo "        命中：系统盘依赖链包含 VG $vg 的映射"
            return 0
        fi
    fi

    # 2) pvs 列出该 VG 的全部 PV → 逐个上溯整盘 → 命中系统盘即不安全
    pvs_out=""
    if command -v "$PVS_BIN" >/dev/null 2>&1; then
        pvs_out=$($PVS_BIN --noheadings -o pv_name -S "vg_name=$vg" 2>/dev/null)
    fi
    if [ -z "$(trim "$pvs_out")" ]; then
        echo "        提示：pvs 未能列出 VG $vg 的 PV（按不安全处理，fail-closed）"
        return 0
    fi
    while IFS= read -r pv; do
        [ -n "$pv" ] || continue
        if ! bases=$(device_base_disks "$pv"); then
            echo "        提示：PV $pv 上溯不到整盘（按不安全处理）"
            return 0
        fi
        for d in $bases; do
            if disk_is_sys "$d"; then
                echo "        命中：PV $pv 属于系统盘 /dev/$d"
                return 0
            fi
        done
    done <<< "$(printf '%s\n' "$pvs_out" | awk 'NF { print $1 }')"
    return 1
}

# md 设备是否牵涉系统盘：0 = 不安全（成员在系统盘 / 系统盘依赖链含该 md / 无法确认）
md_touches_sys() {
    local md="$1" short src members n bases d
    short="${md##*/}"
    src=$($FINDMNT_BIN -no SOURCE / 2>/dev/null | awk 'NF { print $1; exit }')
    if [ -n "$src" ] && $LSBLK_BIN -s -P -o NAME,TYPE "$src" 2>/dev/null | awk -v m="$short" '
        function v(line, key,   re, s) {
            re = key "=\""
            if (match(line, re)) {
                s = substr(line, RSTART + length(re))
                return substr(s, 1, index(s, "\"") - 1)
            }
            return ""
        }
        v($0, "NAME") == m { f = 1 }
        END { exit !(f + 0) }'; then
        echo "        命中：系统盘依赖链包含 /dev/$short"
        return 0
    fi
    members=$($LSBLK_BIN -ln -o NAME "$md" 2>/dev/null | awk -v m="$short" 'NF && $1 != m { print $1 }')
    if [ -z "$(trim "$members")" ]; then
        echo "        提示：无法列出 $md 的成员（按不安全处理，fail-closed）"
        return 0
    fi
    for n in $members; do
        if ! bases=$(device_base_disks "/dev/$n"); then
            echo "        提示：成员 /dev/$n 上溯不到整盘（按不安全处理）"
            return 0
        fi
        for d in $bases; do
            if disk_is_sys "$d"; then
                echo "        命中：成员 /dev/$n 属于系统盘 /dev/$d"
                return 0
            fi
        done
    done
    return 1
}

# wipefs 前检查：该盘树上仍有 lvm/raid/crypt/mpath 类型 = 还有未停用的映射（每行一条）
disk_live_mappings() {
    $LSBLK_BIN -ln -o NAME,TYPE "/dev/$1" 2>/dev/null | awk '
        tolower($2) ~ /^(raid|lvm|crypt|mpath|dm)/ { print "          " $1 "（" $2 "）" }'
}

# [2/8] LVM：LVM2_member 分区 → pvs 查 VG → 系统盘校验 → vgchange -an → dmsetup remove 残留映射
# 返回 0 = 可继续 wipefs；返回 1 = 整盘拒绝/释放失败（原因在 REL_BLOCK_REASON）
release_lvm() {
    local name="$1" d t vg map out vgs="" members="" maps="" esc
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        [ "$d" = "/dev/$name" ] && continue
        t=$(blkid_type "$d")
        [ "$t" = "LVM2_member" ] && members="${members:+$members }$d"
    done < <(disk_and_parts "$name")

    if [ -z "$members" ]; then
        echo "        无 LVM2_member 分区"
        return 0
    fi
    echo "        LVM2_member 分区：$members"
    if ! command -v "$PVS_BIN" >/dev/null 2>&1; then
        echo "        提示：未找到 pvs 命令，无法确定所属 VG（请手工 vgchange -an <VG>）"
        return 0
    fi
    for d in $members; do
        out=$($PVS_BIN --noheadings -o pv_name,vg_name 2>/dev/null |
            awk -v d="$d" '$1 == d && $2 != "" && $2 != "[unknown]" { print $2 }')
        for vg in $out; do
            case " $vgs " in *" $vg "*) continue ;; esac
            vgs="${vgs:+$vgs }$vg"
        done
    done
    if [ -z "$vgs" ]; then
        echo "        提示：pvs 未列出这些 PV 的所属 VG（可能未加入任何 VG），跳过 vgchange"
        return 0
    fi

    # 系统盘校验：VG 里只要有一个 PV 在系统盘（或根文件系统落在该 VG 的映射上）→ 整盘拒绝，
    # 不 vgchange、不 dmsetup remove、不 wipefs（擦掉该 VG 的 PV 可能毁掉根 LV 的 extents）
    for vg in $vgs; do
        if vg_touches_sys "$vg"; then
            echo "        拒绝：VG $vg 涉及系统盘，已停止对 /dev/$name 的释放与擦除"
            echo "        排查：pvs -S vg_name=$vg -o pv_name,vg_name ; lsblk -s <PV>"
            REL_BLOCK_REASON="VG $vg 含系统盘 PV，请先 pvs -S vg_name=$vg 人工确认"
            return 1
        fi
    done

    if ! command -v "$VGCHANGE_BIN" >/dev/null 2>&1; then
        echo "        提示：未找到 vgchange 命令，跳过停用（请手工 vgchange -an $vgs；VG 仍 active 时下方的 holders 检查会拦住擦除）"
        return 0
    fi
    for vg in $vgs; do
        echo "        vgchange -an $vg"
        if "$VGCHANGE_BIN" -an "$vg" >/dev/null 2>&1; then
            echo "        已停用 VG $vg"
        else
            echo "        vgchange -an $vg 失败（VG 可能仍 active / 被占用），该盘不擦除"
            REL_BLOCK_REASON="vgchange -an $vg 失败（VG 可能仍 active），未擦除；排查：vgchange -an $vg / dmsetup ls"
            return 1
        fi
    done

    # dmsetup 残留映射（映射名以 VG 命名，VG 名中的 - 在 dm 名里转义为 --）
    if ! command -v "$DMESETUP_BIN" >/dev/null 2>&1; then
        echo "        提示：未找到 dmsetup 命令，跳过残留映射清理"
        return 0
    fi
    maps=$($DMESETUP_BIN ls 2>/dev/null | awk '{ print $1 }')
    [ -n "$maps" ] || return 0
    for vg in $vgs; do
        esc=$(dm_name_escaped "$vg")
        for map in $maps; do
            case "$map" in
                "$esc"|"$esc"-*) ;;
                *) continue ;;
            esac
            echo "        dmsetup remove $map"
            if "$DMESETUP_BIN" remove "$map" >/dev/null 2>&1; then
                echo "        已移除映射 $map"
            else
                echo "        提示：dmsetup remove $map 返回非 0（可能已被移除或仍被占用；wipefs 前会再查 holders）"
            fi
        done
    done
    return 0
}

# [3/8] RAID：该盘是 md 成员 → 系统盘校验 → mdadm --stop
# 返回 0 = 可继续 wipefs；返回 1 = 整盘拒绝/释放失败（原因在 REL_BLOCK_REASON）
release_raid() {
    local name="$1" md mds
    mds=$(disk_md_devices "$name")
    if [ -z "$mds" ]; then
        echo "        该盘不在任何 md/RAID 中"
        return 0
    fi
    echo "        RAID 成员（md 设备）：$(printf '%s' "$mds" | tr '\n' ' ')"

    # 系统盘校验：md 成员里只要有一个在系统盘（或根文件系统依赖该 md）→ 整盘拒绝，不 stop、不 wipefs
    for md in $mds; do
        if md_touches_sys "$md"; then
            echo "        拒绝：$md 涉及系统盘，已停止对 /dev/$name 的释放与擦除"
            echo "        排查：mdadm --detail $md ; lsblk -s <成员分区>"
            REL_BLOCK_REASON="md $md 成员含系统盘，请先 mdadm --detail $md 人工确认"
            return 1
        fi
    done

    if ! command -v "$MDADM_BIN" >/dev/null 2>&1; then
        echo "        提示：未找到 mdadm 命令，跳过（请手工 mdadm --stop <md>；md 仍 active 时下方的 holders 检查会拦住擦除）"
        return 0
    fi
    for md in $mds; do
        echo "        mdadm --stop $md"
        if "$MDADM_BIN" --stop "$md" >/dev/null 2>&1; then
            echo "        已停止 $md"
        else
            echo "        mdadm --stop $md 失败（成员可能仍被占用），该盘不擦除"
            REL_BLOCK_REASON="mdadm --stop $md 失败，未擦除；排查：mdadm --detail $md / cat /proc/mdstat"
            return 1
        fi
    done
    return 0
}

# ---------- 卸载挂载点（先子后父；失败再 -l 懒卸载） ----------

# 仍未卸载的挂载点（每行一个），umount 成功即从中移除
REL_MP_LEFT=""

mp_left_add() {
    local mp="$1" x out=""
    while IFS= read -r x; do
        [ -n "$x" ] || continue
        [ "$x" = "$mp" ] && return 0
        printf -v out '%s%s\n' "$out" "$x"
    done <<< "$REL_MP_LEFT"
    printf -v out '%s%s\n' "$out" "$mp"
    REL_MP_LEFT="$out"
}

mp_left_remove() {
    local mp="$1" x out=""
    while IFS= read -r x; do
        [ -n "$x" ] || continue
        [ "$x" = "$mp" ] && continue
        printf -v out '%s%s\n' "$out" "$x"
    done <<< "$REL_MP_LEFT"
    REL_MP_LEFT="$out"
}

# $1=盘名；$2=1 表示只对 REL_MP_LEFT 里的残留挂载点做 -l 懒卸载重试
# 返回 0 = 已无残留挂载点
umount_points() {
    local name="$1" lazy="$2" mps mp ok=1
    if [ "$lazy" = "1" ]; then
        mps="$REL_MP_LEFT"
        [ -n "$(trim "$mps")" ] || return 0
    else
        mps=$(disk_mountpoints "$name")
        REL_MP_LEFT=""
        if [ -z "$mps" ]; then
            echo "        无挂载点"
            return 0
        fi
        while IFS= read -r mp; do
            [ -n "$mp" ] || continue
            mp_left_add "$mp"
        done <<< "$mps"
    fi
    while IFS= read -r mp; do
        [ -n "$mp" ] || continue
        if [ "$lazy" = "1" ]; then
            echo "        懒卸载重试：umount -l $mp"
            if "$UMOUNT_BIN" -l "$mp"; then
                echo "        已懒卸载 $mp"
                mp_left_remove "$mp"
            else
                echo "        懒卸载仍失败：$mp"
                ok=0
            fi
        else
            echo "        卸载：$mp"
            if "$UMOUNT_BIN" "$mp"; then
                echo "        已卸载 $mp"
                mp_left_remove "$mp"
            else
                echo "        卸载失败：$mp（重试懒卸载）"
                if "$UMOUNT_BIN" -l "$mp"; then
                    echo "        已懒卸载 $mp"
                    mp_left_remove "$mp"
                else
                    echo "        懒卸载仍失败：$mp（仍占用）"
                    ok=0
                fi
            fi
        fi
    done <<< "$mps"
    [ -n "$(trim "$REL_MP_LEFT")" ] && ok=0
    [ "$ok" -eq 1 ]
}

# 占用排查信息（只读：fuser -vm / lsblk holders / findmnt）
occupancy_report() {
    local name="$1" dev="/dev/$1"
    echo "        占用进程（fuser -vm $dev）："
    if command -v "$FUSER_BIN" >/dev/null 2>&1; then
        "$FUSER_BIN" -vm "$dev" 2>&1 | awk 'NF { print "          " $0 }'
    else
        echo "          （未找到 fuser 命令，无法列出占用进程）"
    fi
    echo "        设备树与 holders（lsblk $dev）："
    $LSBLK_BIN -o NAME,TYPE,MOUNTPOINT "$dev" 2>/dev/null | awk 'NF { print "          " $0 }'
    echo "        当前挂载（findmnt -S $dev）："
    local m
    m=$($FINDMNT_BIN -rn -S "$dev" 2>/dev/null)
    if [ -z "$(trim "$m")" ]; then
        echo "          （无挂载记录）"
    else
        printf '%s\n' "$m" | awk 'NF { print "          " $0 }'
    fi
}

# [5/8] 强制释放：停 udisks2 → fuser -km → 对残留挂载点 umount -l 重试
# 返回 0 = 已无残留挂载点
force_release() {
    local name="$1" dev="/dev/$1"
    echo "        强制释放 $dev（副作用：停 udisks2、结束占用进程、懒卸载）"
    if command -v "$SYSTEMCTL_BIN" >/dev/null 2>&1; then
        echo "          systemctl stop udisks2"
        if "$SYSTEMCTL_BIN" stop udisks2 >/dev/null 2>&1; then
            echo "          udisks2 已停止（桌面自动挂载不会再抢挂该盘）"
        else
            echo "          提示：systemctl stop udisks2 返回非 0（服务可能不存在，继续）"
        fi
    else
        echo "          提示：未找到 systemctl 命令，跳过停止 udisks2"
    fi
    echo "          将结束占用 $dev 的进程，清单如下（fuser -km $dev）："
    occupancy_report "$name"
    if command -v "$FUSER_BIN" >/dev/null 2>&1; then
        echo "          fuser -km $dev"
        if "$FUSER_BIN" -km "$dev" >/dev/null 2>&1; then
            echo "          已结束占用进程"
        else
            echo "          提示：fuser -km 未结束任何进程或返回非 0（继续）"
        fi
    else
        echo "          提示：未找到 fuser 命令，跳过结束占用进程（请手工处理）"
    fi
    umount_points "$name" 1
}

# 整盘拒绝：后续步骤全部跳过并登记失败（不擦除、不动 partprobe/blkid）
# $3 = 从第几步开始跳过（LVM 拒绝传 3，RAID 拒绝传 4）
refuse_disk() {
    local dev="$1" reason="$2" from="${3:-4}"
    if [ "$from" -le 3 ]; then
        echo "  [3/8] 跳过 停 RAID"
    fi
    echo "  [4/8] 跳过 卸载挂载点"
    echo "  [5/8] 跳过 强制释放"
    echo "  [6/8] 跳过 wipefs $dev"
    echo "  [7/8] 跳过 partprobe $dev"
    echo "  [8/8] 跳过 blkid 校验 $dev"
    echo "  结论：$dev 未清空（$reason）"
    FAILS+=("未清空：$dev（$reason）")
}

# dry-run 用：打印某盘的完整释放链（零执行）
print_release_plan() {
    local name="$1" force="${2:-0}" dev="/dev/$1"
    echo ""
    echo "  -- $dev 释放链（DRY RUN：只打印，不执行任何命令）"
    echo "     [1/8] swap：该盘或其分区在 swap 中 → swapoff <设备>"
    echo "     [2/8] LVM：分区 blkid=LVM2_member → pvs 查所属 VG → vgchange -an <VG>；dmsetup 残留映射 → dmsetup remove"
    echo "     [3/8] RAID：分区为 md/raid 成员 → mdadm --stop /dev/mdX"
    echo "     安全校验：VG 含系统盘 PV、或 md 成员含系统盘 → 整盘拒绝（不 stop/不擦除）；"
    echo "               vgchange/mdadm 失败、或擦前仍存在 lvm/raid/crypt 映射 → 该盘不擦除"
    echo "     [4/8] 卸载挂载点（先子后父）：umount <挂载点>；失败再 umount -l <挂载点>"
    if [ "$force" = "1" ]; then
        echo "     [5/8] 强制释放（--force）：仅当本盘仍有未卸载挂载点或 wipefs 报设备忙时执行"
        echo "           systemctl stop udisks2（全机副作用：所有桌面自动挂载暂停，含被保护的 U 盘）→ fuser -km $dev → umount -l 重试"
        echo "     [6/8] 擦除签名：wipefs -a $dev（wipefs 报忙或已强制释放时改用 wipefs -a -f）"
    else
        echo "     [5/8] 强制释放：仅交互输入 FORCE 时执行（systemctl stop udisks2 → fuser -km $dev → umount -l 重试）"
        echo "     [6/8] 擦除签名：wipefs -a $dev（强制路径改用 wipefs -a -f）"
    fi
    echo "     [7/8] 刷新分区表：partprobe $dev"
    echo "     [8/8] 校验：blkid $dev"
}

# ---------- 单盘清空 ----------

FAILS=()

wipe_disk() {
    local name="$1" dev="/dev/$1" i sigs rc=0 btmp err forced=0 ans="" wok=0 mp_failed="" maps=""
    i=$(disk_index_of "$name")
    REL_MP_LEFT=""
    REL_BLOCK_REASON=""
    echo ""
    echo "----------------------------------------------------------------"
    echo "== 清空 $dev（$(fmt_size "${DISK_SIZES[$i]}")）"
    echo "----------------------------------------------------------------"

    # [1/8] swap：该盘或其分区在 swap 中 → swapoff
    echo "  [1/8] 释放 swap"
    release_swap "$name"

    # [2/8] LVM：LVM2_member → 系统盘校验 → vgchange -an → dmsetup remove 残留映射
    echo "  [2/8] 释放 LVM（vgchange -an）"
    if ! release_lvm "$name"; then
        refuse_disk "$dev" "$REL_BLOCK_REASON" 3
        return 1
    fi

    # [3/8] RAID：md 成员 → 系统盘校验 → mdadm --stop
    echo "  [3/8] 停 RAID（mdadm --stop）"
    if ! release_raid "$name"; then
        refuse_disk "$dev" "$REL_BLOCK_REASON"
        return 1
    fi

    # [4/8] 卸载全部挂载点（先子后父；失败的挂载点再试 -l 懒卸载）
    echo "  [4/8] 卸载挂载点（先子后父，失败再懒卸载）"
    umount_points "$name" 0

    # [5/8] 强制释放：仅在本盘确有未卸载的挂载点时执行（干净盘 --force 不做全机副作用）
    echo "  [5/8] 强制释放（停 udisks2 / 结束占用进程 / 懒卸载）"
    if [ -z "$(trim "$REL_MP_LEFT")" ]; then
        echo "        无残留挂载点，无需强制释放"
        if [ "$FORCE_ALL" = "1" ]; then
            echo "        （已指定 --force，但本盘无占用：跳过 systemctl stop udisks2 / fuser -km 等全机副作用）"
        fi
    elif [ "$FORCE_ALL" = "1" ]; then
        forced=1
        force_release "$name"
    elif [ "$ASSUME_YES" = "1" ]; then
        echo "        提示：仍有挂载点未卸载，但已指定 --yes（非交互）且未指定 --force，跳过强制释放"
    else
        mp_failed=$(printf '%s' "$REL_MP_LEFT" | awk 'NF && !seen[$0]++ { printf "%s%s", (n++ ? "、" : ""), $0 }')
        occupancy_report "$name"
        echo ""
        echo "  $dev 仍被占用（挂载点：$mp_failed；进程见上）。"
        printf "  输入 FORCE 强制处理该盘（会停止 udisks2、结束占用进程、懒卸载），其它输入跳过该盘："
        IFS= read -r ans || ans=""
        echo ""
        if [ "$(trim "$ans")" = "FORCE" ]; then
            forced=1
            force_release "$name"
        else
            echo "        已跳过 $dev（未输入 FORCE，未对其做任何写操作）"
        fi
    fi

    # fail-safe：强制后仍有挂载点未卸载 → 不擦除，判“未清空（仍有挂载点）”
    if [ -n "$(trim "$REL_MP_LEFT")" ]; then
        mp_failed=$(printf '%s' "$REL_MP_LEFT" | awk 'NF && !seen[$0]++ { printf "%s%s", (n++ ? ", " : ""), $0 }')
        echo "  [6/8] 跳过 wipefs $dev（仍有挂载点未卸载：$mp_failed）"
        echo "  [7/8] 跳过 partprobe $dev"
        echo "  [8/8] 跳过 blkid 校验 $dev"
        echo "        占用排查："
        echo "          fuser -vm $dev"
        echo "          lsof | grep $name"
        occupancy_report "$name"
        if [ "$forced" = "1" ]; then
            echo "  结论：$dev 未清空（仍有挂载点：$mp_failed；已强制释放仍未释放）"
            FAILS+=("未清空：$dev（仍有挂载点未卸载：$mp_failed；已强制释放仍未释放，排查：fuser -vm $dev / lsof | grep $name）")
        else
            echo "  结论：$dev 未清空（仍有挂载点：$mp_failed；可加 --force 或输入 FORCE 强制释放后重跑）"
            FAILS+=("未清空：$dev（仍有挂载点未卸载：$mp_failed；可加 --force 强制释放；排查：fuser -vm $dev / lsof | grep $name）")
        fi
        return 1
    fi

    # 释放不彻底：盘树上仍有 lvm/raid/crypt 映射（holders）→ 不擦除
    maps=$(disk_live_mappings "$name")
    if [ -n "$(trim "$maps")" ]; then
        echo "  [6/8] 跳过 wipefs $dev（仍有未停用的块设备映射）"
        echo "  [7/8] 跳过 partprobe $dev"
        echo "  [8/8] 跳过 blkid 校验 $dev"
        echo "        残留映射："
        printf '%s\n' "$maps"
        echo "        排查：lsblk $dev ; dmsetup ls ; vgchange -an <VG> ; mdadm --stop <md>"
        echo "  结论：$dev 未清空（仍有未停用的块设备映射）"
        FAILS+=("未清空：$dev（仍有未停用的块设备映射，未擦除；排查：lsblk $dev / dmsetup ls）")
        return 1
    fi

    # [6/8] wipefs 擦除整盘签名（强制路径用 -f：内核仍认为在用时也强制写）
    if [ "$forced" = "1" ]; then
        echo "  [6/8] 擦除签名：wipefs -a -f $dev（强制写）"
        if "$WIPEFS_BIN" -a -f "$dev"; then wok=1; fi
    else
        echo "  [6/8] 擦除签名：wipefs -a $dev"
        if "$WIPEFS_BIN" -a "$dev"; then wok=1; fi
    fi
    if [ "$wok" -eq 1 ]; then
        echo "        wipefs 完成"
    elif [ "$FORCE_ALL" = "1" ] && [ "$forced" -ne 1 ]; then
        # 干净盘 --force 首次用 -a 被拒（报设备忙）：此时才做全机副作用并改用 -a -f
        echo "        wipefs 报设备忙，按 --force 走强制路径重试（停止 udisks2 / 结束占用进程）"
        forced=1
        force_release "$name"
        echo "  [6/8] 擦除签名：wipefs -a -f $dev（强制写）"
        if "$WIPEFS_BIN" -a -f "$dev"; then
            wok=1
            echo "        wipefs 完成"
        fi
    elif [ "$forced" -ne 1 ] && [ "$ASSUME_YES" -ne 1 ]; then
        # wipefs 报设备忙：交互模式给一次 FORCE 机会
        occupancy_report "$name"
        echo ""
        echo "  $dev 仍被占用（wipefs 报设备忙；进程见上）。"
        printf "  输入 FORCE 强制处理该盘（会停止 udisks2、结束占用进程、懒卸载），其它输入跳过该盘："
        IFS= read -r ans || ans=""
        echo ""
        if [ "$(trim "$ans")" = "FORCE" ]; then
            forced=1
            force_release "$name"
            echo "  [6/8] 擦除签名：wipefs -a -f $dev（强制写）"
            if "$WIPEFS_BIN" -a -f "$dev"; then
                wok=1
                echo "        wipefs 完成"
            fi
        else
            echo "        已跳过 $dev（未输入 FORCE）"
        fi
    fi
    if [ "$wok" -ne 1 ]; then
        echo "  wipefs 失败：$dev（盘被占用或设备忙）"
        echo "        占用排查："
        echo "          fuser -vm $dev"
        echo "          lsof | grep $name"
        occupancy_report "$name"
        echo "  结论：$dev 未清空（设备忙：按上面的排查命令释放占用后重跑本脚本）"
        FAILS+=("未清空：$dev（设备忙：wipefs 失败；排查：fuser -vm $dev / lsof | grep $name）")
        return 1
    fi

    # [7/8] partprobe 刷新分区表（缺命令跳过）
    if command -v "$PARTPROBE_BIN" >/dev/null 2>&1; then
        echo "  [7/8] 刷新分区表：partprobe $dev"
        if ! "$PARTPROBE_BIN" "$dev"; then
            echo "        警告：partprobe 返回非 0（签名已清空，必要时重启或手工 partprobe $dev）"
        fi
    else
        echo "  [7/8] 未找到 partprobe 命令，跳过刷新分区表（签名已清空，可手工 partprobe $dev）"
    fi

    # [8/8] blkid 校验（按 util-linux 语义，stderr 单独捕获，不混入签名列表）：
    #   有 stderr / 退出码非 0、2  → 校验失败（未验证）
    #   退出码 0、2 且有输出       → 仍有签名（未清空）
    #   退出码 0 且无输出          → 已清空（无签名）
    #   退出码 2 且无输出          → 已清空（util-linux：2 = 未找到任何签名，属正常清空结果）
    echo "  [8/8] 校验：blkid $dev"
    btmp="${TMPDIR:-/tmp}/.disk-wipe-blkid.$$"
    sigs=$("$BLKID_BIN" "$dev" 2>"$btmp")
    rc=$?
    err=$(cat "$btmp" 2>/dev/null)
    rm -f "$btmp"

    if [ -n "$(trim "$err")" ]; then
        echo "        校验失败（未验证，请手工执行 blkid $dev 确认）"
        echo "        blkid 错误输出："
        printf '%s\n' "$err" | awk 'NF { print "          " $0 }'
        echo "  结论：$dev 未验证（blkid 报错，无法确认是否已清空）"
        FAILS+=("未验证：$dev（blkid 报错：$(printf '%s' "$err" | awk 'NF { print; exit }')；请手工执行 blkid $dev 确认）")
        return 1
    fi
    case "$rc" in
        0|2)
            if [ -z "$sigs" ]; then
                echo "        已清空（无签名）"
            else
                echo "        仍有签名："
                printf '%s\n' "$sigs" | awk 'NF { print "          " $0 }'
                echo "  结论：$dev 未清空（仍有签名）"
                FAILS+=("未清空：$dev（blkid 仍检出签名）")
                return 1
            fi
            ;;
        *)
            echo "        校验失败（未验证，请手工执行 blkid $dev 确认）"
            echo "  结论：$dev 未验证（blkid 返回 $rc，无法确认是否已清空）"
            FAILS+=("未验证：$dev（blkid 返回 $rc，请手工执行 blkid $dev 确认）")
            return 1
            ;;
    esac

    echo "  结论：$dev 已清空"
    return 0
}

# ---------- 主流程 ----------

SELECTED=()

main() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                usage
                exit 0
                ;;
            --dry-run)
                DRY_RUN=1
                shift
                ;;
            --yes)
                ASSUME_YES=1
                shift
                ;;
            --force)
                FORCE_ALL=1
                shift
                ;;
            --disks)
                if [ $# -lt 2 ]; then
                    echo "--disks 缺少参数（示例：--disks sda,sde）"
                    usage
                    exit 1
                fi
                DISKS_OPT="$2"
                shift 2
                ;;
            *)
                echo "未知参数：$1"
                usage
                exit 1
                ;;
        esac
    done

    if [ "$SKIP_ROOT_CHECK" != "1" ] && [ "$(id -u)" -ne 0 ]; then
        echo "请以 root 运行：sudo bash disk-wipe.sh"
        exit 1
    fi

    collect_disks
    if [ "${#DISK_NAMES[@]}" -eq 0 ]; then
        echo "未发现任何物理盘（lsblk 中 TYPE=disk 为 0），无可清理对象"
        echo "排查：lsblk -dno NAME,SIZE,TYPE 确认盘已被内核识别；RAID 机型需先在 HDM 配好虚拟盘或切换直通"
        exit 1
    fi
    detect_sys_disks
    fill_disk_details
    print_table

    # 系统盘识别不可靠：非 dry-run 时中止（fail-closed，避免误清系统盘）
    if [ "$SYS_ID_OK" != "1" ] && [ "$DRY_RUN" != "1" ]; then
        echo ""
        echo "无法可靠识别系统盘（findmnt / → ${SYS_SRC:-未知} 上溯不到整盘），已中止：未做任何操作"
        echo "排查：lsblk -s -o NAME,TYPE \"\$(findmnt -no SOURCE /)\""
        exit 1
    fi

    local rejected=0
    if [ -n "$DISKS_OPT" ]; then
        # ---------- 非交互：--disks ----------
        local raws=() raw item reason
        IFS=',' read -ra raws <<< "$DISKS_OPT"
        for raw in "${raws[@]}"; do
            item=$(normalize_name "$raw")
            [ -n "$item" ] || continue
            reason=$(reject_reason "$item")
            if [ -n "$reason" ]; then
                echo "拒绝：/dev/$item — $reason"
                rejected=1
                continue
            fi
            case " ${SELECTED[*]-} " in
                *" $item "*) continue ;;
            esac
            SELECTED+=("$item")
        done
        if [ "$rejected" -eq 1 ]; then
            echo ""
            echo "存在被拒绝的盘，已中止：未做任何操作"
            exit 1
        fi
        if [ "${#SELECTED[@]}" -eq 0 ]; then
            echo ""
            echo "--disks 未指定任何有效盘，未做任何操作"
            exit 1
        fi
    elif [ "$DRY_RUN" = "1" ]; then
        echo ""
        echo "（DRY RUN：以上为盘清单，未询问、未执行任何写操作）"
        local c
        for c in "${DISK_NAMES[@]}"; do
            [ -z "$(reject_reason "$c")" ] || continue
            print_release_plan "$c" "$FORCE_ALL"
        done
        echo ""
        echo "（DRY RUN：以上为候选盘的释放链，实际清空时按此顺序执行；--force 决定是否走强制路径）"
        exit 0
    else
        # ---------- 交互：序号勾选 ----------
        local ans="" tok idx name reason cand=0 c
        for c in "${DISK_NAMES[@]}"; do
            [ -z "$(reject_reason "$c")" ] && cand=$((cand + 1))
        done
        if [ "$cand" -eq 0 ]; then
            echo ""
            echo "未发现可清空的候选盘（清单中的物理盘均为系统盘或 U 盘），无可清理对象"
            exit 1
        fi
        echo ""
        echo "说明：输入要清空的序号（空格分隔，如 1 3；直接回车 = 取消）"
        printf "序号："
        IFS= read -r ans || ans=""
        ans=$(printf '%s' "$ans" | sed 's/,/ /g')
        ans=$(trim "$ans")
        if [ -z "$ans" ]; then
            # 直接回车 / 空输入 = 取消（与输入非 YES 口径一致：退出码 2、零写操作）
            echo ""
            echo "已取消，未做任何操作"
            exit 2
        fi
        for tok in $ans; do
            case "$tok" in
                *[!0-9]*)
                    echo "  [忽略] 无效序号：$tok（请输入清单中的数字序号）"
                    continue
                    ;;
            esac
            # 前导 0 先归一为十进制：否则 010 会被算术展开当八进制（选中第 8 块）、08 报 value too great for base
            tok=$((10#$tok))
            if [ "$tok" -lt 1 ] || [ "$tok" -gt "${#DISK_NAMES[@]}" ]; then
                echo "  [忽略] 序号 $tok 越界（有效范围 1-${#DISK_NAMES[@]}）"
                continue
            fi
            idx=$((tok - 1))
            name="${DISK_NAMES[$idx]}"
            reason=$(reject_reason "$name")
            if [ -n "$reason" ]; then
                echo "  [拒绝] 序号 $tok（/dev/$name）：$reason，不计入"
                continue
            fi
            case " ${SELECTED[*]-} " in
                *" $name "*)
                    echo "  [跳过] 序号 $tok（/dev/$name）已选过"
                    continue
                    ;;
            esac
            SELECTED+=("$name")
            echo "  [选中] 序号 $tok → /dev/$name（$(fmt_size "${DISK_SIZES[$idx]}")）"
        done
        if [ "${#SELECTED[@]}" -eq 0 ]; then
            echo ""
            echo "未选择任何可清空的盘，未做任何操作"
            exit 1
        fi
    fi

    print_selection "${#SELECTED[@]}"

    if [ "$DRY_RUN" = "1" ]; then
        for name in "${SELECTED[@]}"; do
            print_release_plan "$name" "$FORCE_ALL"
        done
        echo ""
        echo "（DRY RUN，未执行任何写操作）"
        exit 0
    fi

    if [ "$ASSUME_YES" -ne 1 ]; then
        local ok_ans=""
        echo ""
        printf "以上 %d 块盘将被清空且不可恢复，输入 YES 确认（其它任意输入取消）：" "${#SELECTED[@]}"
        IFS= read -r ok_ans || ok_ans=""
        if [ "$ok_ans" != "YES" ]; then
            echo ""
            echo "已取消，未做任何操作"
            exit 2
        fi
    else
        echo ""
        echo "（已指定 --yes，跳过 YES 确认；清单如上）"
    fi

    if [ "$FORCE_ALL" = "1" ]; then
        echo "（已指定 --force：不再逐盘询问 FORCE；仅本盘确有占用（挂载点未卸载 / wipefs 报忙）时才停 udisks2、结束占用进程）"
    fi

    local name ok_count=0 fail_count=0
    for name in "${SELECTED[@]}"; do
        if wipe_disk "$name"; then
            ok_count=$((ok_count + 1))
        else
            fail_count=$((fail_count + 1))
        fi
    done

    echo ""
    echo "==== 清空汇总 ===="
    echo "  已清空 $ok_count 块，未清空/未验证 $fail_count 块"
    if [ "${#FAILS[@]}" -gt 0 ]; then
        local f
        for f in "${FAILS[@]}"; do
            echo "  - $f"
        done
        echo ""
        echo "存在未清空的盘（区分：仍有挂载点 / 设备忙 / 未验证），请按上面的失败原因处理后重跑（退出码 1）"
        echo "提示：盘被占用时可加 --force（停 udisks2 + 结束占用进程 + wipefs -a -f）重跑。"
        exit 1
    fi

    echo "  全部清空成功"
    echo ""
    echo "==== 下一步：直接跑压测 ===="
    echo "清空后盘为无分区空盘，压测会整盘 mkfs.ext4 后挂载（无需再手工分区）。"
    echo "可直接复制执行："
    echo "  cd /root"
    echo "  sudo bash offline-stress-pkg/oneclick.sh full --timeout 10h"
    exit 0
}

main "$@"

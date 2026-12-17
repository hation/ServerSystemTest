now() { date '+%Y-%m-%d %H:%M:%S'; }

usage() {
    cat <<'EOF'
用法:
  bash disk-mount.sh list
  bash disk-mount.sh mount [--disks sdb,sdc] [--yes] [--rebuild] [--dry-run]
  bash disk-mount.sh umount [--all]
  bash disk-mount.sh clean [--disks sdb,sdc] [--yes] [--dry-run]

说明:
  list    列出全部块设备，标出系统盘（永不测试）、分区状态与挂载点
  mount   收集非系统盘 → 交互选择或 --disks（all=全部）→ 打印完整执行计划
           → 单个 y 确认后执行：挂载到 /mnt/HDDxx
           默认模式（不清盘）：有分区→按分区序号取第一个容量 ≥ 12G 的非扩展分区（门槛可由
             STRESS_MIN_PART_MIB 调整；全部不足则跳过该盘并计失败），有文件系统直接
             挂载，无文件系统先 mkfs.ext4 -m 0 该分区；无分区→有文件系统直接挂载整盘，
             空盘整盘 mkfs；LVM 物理卷（LVM2_member）→ 计划阶段解析其 VG 与逻辑卷，
             VG 内含系统盘 PV 或找不到达标逻辑卷则跳过计失败
             swap/crypto_LUKS/linux_raid_member 分区不可直接挂载，计划阶段跳过并提示
             已挂载的盘跳过；blkid 重试 5 次仍失败则跳过该盘且绝不格式化；
             挂载成功后复核可用空间（门槛 STRESS_MIN_AVAIL_MIB，默认 10G），不足立即卸载并跳过该盘
           --rebuild  重建模式：卸载 /mnt/HDD* 旧挂载 → 清空分区表 → 建 1 个 GPT 分区
                      → mkfs.ext4 -m 0 该分区 → 挂载该分区（会清空数据盘）
           --dry-run  只打印计划，不执行任何写操作（等价 DRY_RUN=1）
           --yes      跳过 y 确认，供 oneclick.sh 调用（仍须指定 --disks，系统盘校验不变）
  umount  列出已挂载测试盘（/mnt/HDD*）并确认后逐个卸载（--all 跳过确认）
  clean   卸载目标盘全部子树挂载点 → wipefs -a 整盘 → partprobe（一键清空非系统盘、非U盘）
          默认范围：全部非系统盘、非U盘（含业务挂载点盘，计划中醒目标注，默认 y/N 确认）
          --disks 显式指定（分区自动归一为整盘；系统盘/U 盘/不存在盘一律拒绝退出 1）
          --dry-run 只打印计划，零写操作；系统盘识别不可靠时非 dry-run 中止零写

测试接缝（本地测试用）:
  DRY_RUN=1           只打印计划不执行
  SKIP_ROOT_CHECK=1   跳过 root 检查
EOF
}

root_check() {
    if [ "$SKIP_ROOT_CHECK" != "1" ] && [ "$(id -u)" -ne 0 ]; then
        echo "请以 root 运行：sudo bash disk-mount.sh"
        exit 1
    fi
}

# ---------- 系统盘识别（df / 的底层设备，任何分支硬跳过） ----------

# 反向依赖链解析（lsblk -s）：从 df / 的底层设备出发，沿链收集所有 TYPE=disk
# 的整盘名（-P 键值格式，避免空列错位）→ 存入 SYS_DISKS（系统盘集合）。
# 覆盖 LVM/mapper 布局，含**LVM 跨盘**（同一 LV 的 PV 分布在多块盘）：
#   /dev/mapper/vg00-lv_root（lvm）→ PV 分区 sda2（part）→ 整盘 sda（disk）
#   跨盘时链路上有多块整盘（如 sda + sde），它们全部是系统盘，一起纳入保护（保护范围只增不减）。
# 可靠性标记 SYS_ID_OK（fail-closed）：
#   df / 不是 /dev/* 设备（overlay、UUID= 等）、链路上 0 个整盘（lsblk 不认识
#   /dev/root 等）、兜底后最终设备不是 TYPE=disk → 0。
#   SYS_ID_OK=0 时 SYS_BASE/SYS_DISKS 仅供 list 展示，mount 流程不得执行任何写操作。
# SYS_BASE 仅为展示用的首个系统盘，判定一律走 SYS_DISKS。
SYS_BASE=""
SYS_DISKS=()
SYS_ID_OK=0

# 系统盘展示串：多块时用 + 连接（如 sda+sde），无系统盘集合时回退 SYS_BASE
sys_disk_label() {
    if [ "${#SYS_DISKS[@]}" -ge 1 ]; then
        local IFS='+'
        echo "${SYS_DISKS[*]}"
    else
        echo "$SYS_BASE"
    fi
}

sys_disk_base() {
    local dev base disks d n
    dev=$($DF_BIN / 2>/dev/null | awk 'NR==2{print $1}')
    [ -n "$dev" ] || return 1
    case "$dev" in
        /dev/*) ;;
        *) return 1 ;;
    esac
    # lsblk -s 反转依赖链（叶→根），收集链路上所有 TYPE=disk 且 NAME 非空的整盘名
    # （-P 键值输出，避免空列错位），去重后写入 SYS_DISKS
    disks=$($LSBLK_BIN -s -P -o NAME,TYPE "$dev" 2>/dev/null | awk '
        function v(line, key,   re, s) {
            re = key "=\""
            if (match(line, re)) {
                s = substr(line, RSTART + length(re))
                return substr(s, 1, index(s, "\"") - 1)
            }
            return ""
        }
        { if (v($0,"TYPE")=="disk" && v($0,"NAME")!="") print v($0,"NAME") }')
    SYS_DISKS=()
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        case " ${SYS_DISKS[*]} " in *" $d "*) continue ;; esac
        SYS_DISKS+=("$d")
    done <<< "$disks"
    n=${#SYS_DISKS[@]}
    if [ "$n" -ge 1 ]; then
        SYS_BASE="${SYS_DISKS[0]}"
        SYS_ID_OK=1
        return 0
    fi
    # 兜底：正则去分区号（仅用于展示；是否可靠由 SYS_ID_OK 表示）
    base=$(echo "$dev" | sed -E 's#^/dev/(sd[a-z]+)[0-9]*$#\1#; s#^/dev/(nvme[0-9]+n[0-9]+)p[0-9]+$#\1#; s#^/dev/(vd[a-z]+)[0-9]*$#\1#; s#^/dev/(mmcblk[0-9]+)p[0-9]+$#\1#; s#^/dev/##')
    SYS_BASE="$base"
    if [ -n "$base" ] && [ "$($LSBLK_BIN -no TYPE "/dev/$base" 2>/dev/null | head -1)" = "disk" ]; then
        SYS_ID_OK=1
        SYS_DISKS=("$base")
    fi
    return 0
}

sys_disk_base

# 是否系统盘（或其分区/成员）：SYS_DISKS 全部成员及其分区一律视为系统盘
is_sys_disk_or_part() {
    local n="$1" s
    if [ "${#SYS_DISKS[@]}" -ge 1 ]; then
        for s in "${SYS_DISKS[@]}"; do
            [ "$n" = "$s" ] && return 0
            case "$n" in
                "${s}"[0-9]*|"${s}"p[0-9]*) return 0 ;;
            esac
        done
        return 1
    fi
    [ -n "$SYS_BASE" ] || return 1
    [ "$n" = "$SYS_BASE" ] && return 0
    case "$n" in
        "${SYS_BASE}"[0-9]*|"${SYS_BASE}"p[0-9]*) return 0 ;;
    esac
    return 1
}

# ---------- 块设备收集 ----------

# 读取块设备（TYPE=disk 的整盘，不限盘符前缀：sd*/nvme*/vd*/mmcblk*/xvd*/pmem*/mpatha 等一律纳入，
# 仅排除 loop/ram/zram/sr/nbd/dm-/md 这类非物理整盘名；部分 RAID/HBA 或 ARM 平台盘符不在 sd* 白名单内）。
# eMMC 的 boot0/boot1/rpmb 虽然是 TYPE=disk，但只有几百 KB～几 MB 且不可格式化，显式排除。
# 输出行：盘符 容量 分区数 已挂载 首分区 首分区容量 首分区PARTTYPE
# 首分区 = 第一个“非扩展分区”（排除 msdos 扩展容器 0x5/0xf/0x85，其本身无文件系统）。
# PARTTYPE 放在 MOUNTPOINT 之前：空挂载点时 lsblk 空格分列会错位，避免 PARTTYPE 缺失。
# 兼容：优先带 PARTTYPE 列；若 lsblk 报错/无输出（旧假件只认 4 列）则退回 4 列重试。
disk_lines() {
    local out
    out=$($LSBLK_BIN -o NAME,SIZE,TYPE,PARTTYPE,MOUNTPOINT -l 2>/dev/null)
    [ -n "$out" ] || out=$($LSBLK_BIN -o NAME,SIZE,TYPE,MOUNTPOINT -l 2>/dev/null)
    printf '%s\n' "$out" | awk '
        function is_ext(t, x) {
            if (t=="") return 0
            x=tolower(t); sub(/^0x/, "", x)
            return (x=="5" || x=="f" || x=="85")
        }
        function is_emmc_boot(n) {
            return (n ~ /^mmcblk.*boot[01]$/ || n ~ /^mmcblk.*rpmb$/)
        }
        $3=="disk" && $1 !~ /^(loop|ram|zram|sr|fd|nbd|dm-|md)/ && !is_emmc_boot($1) {
            if (d!="") print d, sz, np, mnt, fp, fpsz, fpt
            d=$1; sz=$2; np=0; mnt=($5!="" ? 1 : 0); fp=""; fpsz=""; fpt=""; next
        }
        $3=="part" && d!="" && substr($1,1,length(d))==d {
            np++
            if (fp=="" && !is_ext($4)) { fp=$1; fpsz=$2; fpt=$4 }
            if ($5!="") mnt=1
            next
        }
        END { if (d!="") print d, sz, np, mnt, fp, fpsz, fpt }
    '
}

DISK_NAMES=() DISK_SIZES=() DISK_NPARTS=() DISK_MOUNTED=() DISK_FPARTS=() DISK_FPARTSZ=() DISK_FPARTTYPE=()

collect_non_sys_disks() {
    local line n
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        set -- $line
        n="$1"
        is_sys_disk_or_part "$n" && continue   # 系统盘硬跳过
        DISK_NAMES+=("$n"); DISK_SIZES+=("$2"); DISK_NPARTS+=("$3"); DISK_MOUNTED+=("$4"); DISK_FPARTS+=("$5"); DISK_FPARTSZ+=("$6"); DISK_FPARTTYPE+=("$7")
    done < <(disk_lines)
}

disk_is_known() {
    local i
    for i in "${!DISK_NAMES[@]}"; do
        [ "${DISK_NAMES[$i]}" = "$1" ] && return 0
    done
    return 1
}

# 该盘是否为 U 盘：lsblk -P -o NAME,TRAN 中该盘 TRAN==usb。
# 解析失败/无输出视为非 USB（安全方向：宁可多清不误排，排除逻辑只认明确 usb）。
disk_is_usb() {
    local n="$1"
    $LSBLK_BIN -P -o NAME,TRAN 2>/dev/null | awk -v n="$n" '
        function v(line, key,   re, s) {
            re = key "=\""
            if (match(line, re)) {
                s = substr(line, RSTART + length(re))
                return substr(s, 1, index(s, "\"") - 1)
            }
            return ""
        }
        v($0,"NAME")==n && v($0,"TRAN")=="usb" { found=1; exit }
        END { exit (found ? 0 : 1) }
    '
}

# 设备（盘或分区）的父整盘名：经 lsblk -ln -no PKNAME 解析（sdb1→sdb、nvme0n1p1→nvme0n1）；
# 无父盘（本身即整盘）则原样返回。
disk_parent() {
    local n="$1" p
    p=$($LSBLK_BIN -ln -no PKNAME "/dev/$n" 2>/dev/null | awk 'NF{print; exit}')
    [ -n "$p" ] || p="$n"
    printf '%s' "${p#/dev/}"
}

disk_is_mounted() {
    [ "$(disk_mounted_flag "$1")" = "1" ]
}

# 该盘（含全部分区/LVM/RAID 后代设备）是否已挂载（1/0）
disk_mounted_flag() {
    if [ -n "$(disk_mountpoints "$1")" ]; then echo 1; else echo 0; fi
}

disk_size() {
    local i
    for i in "${!DISK_NAMES[@]}"; do
        [ "${DISK_NAMES[$i]}" = "$1" ] && { echo "${DISK_SIZES[$i]}"; return 0; }
    done
}

disk_fpart() {
    local i
    for i in "${!DISK_NAMES[@]}"; do
        [ "${DISK_NAMES[$i]}" = "$1" ] && { echo "${DISK_FPARTS[$i]}"; return 0; }
    done
}

disk_fpartsz() {
    local i
    for i in "${!DISK_NAMES[@]}"; do
        [ "${DISK_NAMES[$i]}" = "$1" ] && { echo "${DISK_FPARTSZ[$i]}"; return 0; }
    done
}

# 该盘分区表类型（gpt/dos/空）
pt_type() {
    $LSBLK_BIN -no PTTYPE "/dev/$1" 2>/dev/null | awk 'NF{print; exit}'
}

disk_nparts() {
    local i
    for i in "${!DISK_NAMES[@]}"; do
        [ "${DISK_NAMES[$i]}" = "$1" ] && { echo "${DISK_NPARTS[$i]}"; return 0; }
    done
    echo 0
}

# 该盘及其全部后代设备（分区/LVM/crypt/RAID 成员）当前的挂载点，每行一个。
# 用 lsblk 的子树输出（默认会列出子孙设备），不自行解析表格，避免漏掉 LVM/RAID 挂载。
disk_mountpoints() {
    $LSBLK_BIN -ln -o MOUNTPOINT "/dev/$1" 2>/dev/null | awk 'NF{print}'
}

# 该盘的非测试挂载点（不匹配 ^/mnt/HDD[0-9][0-9]*$），每行一个
disk_non_test_mountpoints() {
    disk_mountpoints "$1" | awk '$0 !~ /^\/mnt\/HDD[0-9][0-9]*$/'
}

# 整盘是否已有文件系统（blkid 探测）。上一轮已格式化过的盘无分区但带 ext4，
# 直接挂载即可；只有真正无文件系统的空盘才需要 mkfs（避免 mkfs 二次格式化提示/挂起）。
disk_has_fs() {
    local dev="$1"
    [ -n "$($BLKID_BIN -s TYPE -o value "$dev" 2>/dev/null)" ]
}

# 设备文件系统类型串（blkid 单次只读探测）：入参可带 /dev/ 前缀；
# 无文件系统/探测失败输出空。probe_fs/probe_fs_retry 只回结果码，取类型用本函数。
disk_fs_type() {
    $BLKID_BIN -s TYPE -o value "/dev/${1#/dev/}" 2>/dev/null
}

# 文件系统探测三态：0=有文件系统（stdout 为类型）；1=确认无文件系统；2=探测失败
# 契约：stdout 非空→0；输出为空且结果码 0/2 且 stderr 为空→1；其余（结果码非 0/2、
# stderr 非空、命令不可用）→2。调用形式固定为 -s TYPE -o value <dev>（既有假件依赖）。
probe_fs() {
    local dev="$1" out err rc errf
    errf=$(mktemp "${TMPDIR:-/tmp}/dm-probe.XXXXXX") || return 2
    out=$($BLKID_BIN -s TYPE -o value "$dev" 2>"$errf")
    rc=$?
    err=$(cat "$errf" 2>/dev/null)
    rm -f "$errf"
    if [ -n "$out" ]; then
        return 0
    fi
    if [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ]; then
        [ -z "$err" ] && return 1
    fi
    return 2
}

# 探测重试：最多 5 次尝试，间隔 1 秒；每次失败后若 udevadm 可用则先 settle。
# 仍失败返回 2（调用方据此跳过该盘，绝不格式化）。
probe_fs_retry() {
    local dev="$1" i=0 rc
    while [ "$i" -lt 5 ]; do
        probe_fs "$dev"
        rc=$?
        [ "$rc" -ne 2 ] && return "$rc"
        i=$((i + 1))
        [ "$i" -lt 5 ] || break
        if command -v "$UDEVADM_BIN" >/dev/null 2>&1; then
            "$UDEVADM_BIN" settle >/dev/null 2>&1 || true
        fi
        sleep 1
    done
    return 2
}

# 重建后解析分区设备：lsblk -ln -o NAME,TYPE 中第一个 TYPE=part，最多 5 次、间隔 1 秒。
# 不盲拼 "1"：NVMe 为 nvme0n1p1、mmcblk 为 mmcblk0p1，均按实际名称返回。
resolve_part() {
    local dev="$1" i=0 name
    while [ "$i" -lt 5 ]; do
        name=$($LSBLK_BIN -ln -o NAME,TYPE "$dev" 2>/dev/null | awk '$2=="part"{print $1; exit}')
        if [ -n "$name" ]; then
            echo "/dev/$name"
            return 0
        fi
        i=$((i + 1))
        [ "$i" -lt 5 ] && sleep 1
    done
    return 1
}

# 计划展示用的预期分区名（仅用于打印，实际设备由 resolve_part 解析）
expect_part_name() {
    case "$1" in
        nvme*|mmcblk*) echo "/dev/${1}p1" ;;
        *) echo "/dev/${1}1" ;;
    esac
}

# 容量换算为 MiB（支持 K/M/G/T 及 *iB 后缀）；无法换算返回 1
size_to_mib() {
    local s="$1" num unit
    num="${s%%[!0-9.]*}"
    unit="${s#"$num"}"
    [ -n "$num" ] || return 1
    case "$unit" in
        ""|B|b) awk -v n="$num" 'BEGIN{printf "%d", n/1048576}' ;;
        K|k|Ki|KiB) awk -v n="$num" 'BEGIN{printf "%d", n/1024}' ;;
        M|m|Mi|MiB) awk -v n="$num" 'BEGIN{printf "%d", n}' ;;
        G|g|Gi|GiB) awk -v n="$num" 'BEGIN{printf "%d", n*1024}' ;;
        T|t|Ti|TiB) awk -v n="$num" 'BEGIN{printf "%d", n*1048576}' ;;
        *) return 1 ;;
    esac
}

# ---------- 分区/逻辑卷容量探测（只读，不改动任何设备） ----------

# 该盘的分区列表：lsblk -ln -o NAME,SIZE,TYPE,PARTTYPE /dev/<盘> 中 TYPE=part 的行，
# 排除 msdos 扩展分区容器（PARTTYPE 0x5/0xf/0x85，本身无文件系统、只是逻辑分区的容器，
# 对其 mkfs 会覆盖 EBR 导致全部逻辑分区不可访问），规则与 disk_lines 的 is_ext 一致；
# 按分区序号（名称末尾数字）升序，每行输出 "名称 容量"（如 "sda2 446G"）。
# 兼容：优先带 PARTTYPE 列；旧版本 lsblk 不支持该列（报错/无输出）时退回 3 列。
# 退回 3 列时拿不到 PARTTYPE，无法区分扩展容器与普通主分区：此时若该盘存在逻辑分区
# （编号 ≥ 5，说明 1..4 号槽位里必然有一个是扩展容器），1..4 号槽位一律不选（fail-closed），
# 只允许选逻辑分区；没有逻辑分区时不存在会被容器覆盖的逻辑分区，按原样全部保留。
disk_parts() {
    local out with_pt=1
    out=$($LSBLK_BIN -ln -o NAME,SIZE,TYPE,PARTTYPE "/dev/$1" 2>/dev/null)
    if [ -z "$out" ]; then
        with_pt=0
        out=$($LSBLK_BIN -ln -o NAME,SIZE,TYPE "/dev/$1" 2>/dev/null)
    fi
    printf '%s\n' "$out" | awk -v with_pt="$with_pt" '
        function is_ext(t, x) {
            if (t=="") return 0
            x=tolower(t); sub(/^0x/, "", x)
            return (x=="5" || x=="f" || x=="85")
        }
        function part_num(n, num) { num=n; sub(/.*[^0-9]/, "", num); return num + 0 }
        $3 == "part" {
            k++
            nm[k]=$1; sz[k]=$2; num[k]=part_num($1)
            ext[k]=(with_pt == "1") ? is_ext($4) : 0
            if (num[k] >= 5) has_logical=1
        }
        END {
            for (i=1; i<=k; i++) {
                if (ext[i]) continue
                if (with_pt != "1" && has_logical && num[i] <= 4) continue
                printf "%08d %s %s\n", num[i], nm[i], sz[i]
            }
        }' | sort | awk 'NF >= 2 { print $2, $3 }'
}

# 设备容量（MiB）：入参可带 /dev/ 前缀，经 lsblk 取 SIZE 后复用 size_to_mib 换算。
# 设备不存在或容量无法解析时返回 1（不输出）。
disk_part_size_mib() {
    local n="$1" sz mib
    n="${n#/dev/}"
    sz=$($LSBLK_BIN -ln -o NAME,SIZE "/dev/$n" 2>/dev/null | awk -v n="$n" '$1 == n { print $2; exit }')
    [ -n "$sz" ] || return 1
    mib=$(size_to_mib "$sz" || true)
    [ -n "$mib" ] || return 1
    echo "$mib"
}

# 按分区序号升序取第一个容量 ≥ 门槛（MiB）的分区：标准输出 "名称 容量"，无达标分区返回 1。
disk_pick_part() {
    local c="$1" min="$2" name sz mib
    while read -r name sz; do
        [ -n "$name" ] || continue
        mib=$(disk_part_size_mib "$name" || true)
        [ -n "$mib" ] || continue
        [ "$mib" -ge "$min" ] || continue
        echo "$name $sz"
        return 0
    done < <(disk_parts "$c")
    return 1
}

# 该盘最大分区容量（lsblk 原始展示串，如 "8000M"，仅用于提示）；无分区或无法解析输出空
disk_max_part_size() {
    local c="$1" name sz mib max="" maxmib=-1
    while read -r name sz; do
        [ -n "$name" ] || continue
        mib=$(disk_part_size_mib "$name" || true)
        [ -n "$mib" ] || continue
        if [ "$mib" -gt "$maxmib" ]; then
            maxmib="$mib"; max="$sz"
        fi
    done < <(disk_parts "$c")
    printf '%s' "$max"
}

# MiB 数值的展示串：12288 → 12G（整除 1024 时用 G），否则 "NMiB"
mib_label() {
    local mib="$1"
    case "$mib" in
        ""|*[!0-9]*) printf '%s' "$mib"; return 0 ;;
    esac
    if [ "$mib" -ge 1024 ] && [ $((mib % 1024)) -eq 0 ]; then
        echo "$((mib / 1024))G"
    else
        echo "${mib}MiB"
    fi
}

# 挂载点可用空间（MiB）：优先 df -P --output=avail（KiB），该参数不被支持时回退
# df -P 第 4 列（同为 KiB）；两者都取不到返回 1（调用方按“无法复核”处理）。
avail_mib() {
    local mp="$1" out
    out=$($DF_BIN -P --output=avail "$mp" 2>/dev/null | awk 'NR==2 { print $1 }')
    case "$out" in
        ""|*[!0-9]*) out=$($DF_BIN -P "$mp" 2>/dev/null | awk 'NR==2 { print $4 }') ;;
    esac
    case "$out" in
        ""|*[!0-9]*) return 1 ;;
    esac
    echo $((out / 1024))
}

# list 展示用提示（不改动 disk_status 的输出结构）：分区容量全不足门槛 / LVM 物理卷。
# 用实际会被选中的分区（disk_pick_part，与 build_plan 同一规则），不用首分区：
# “首分区小 + 次分区 LVM 物理卷”时提示才与实际计划一致。
disk_stress_hint() {
    local c="$1" nparts src fstype pick
    nparts=$(disk_nparts "$c")
    if [ "$nparts" -gt 0 ]; then
        pick=$(disk_pick_part "$c" "$STRESS_MIN_PART_MIB")
        if [ -z "$pick" ]; then
            echo "（分区均小于 $(mib_label "$STRESS_MIN_PART_MIB")，压测会跳过，需 --rebuild）"
            return 0
        fi
        src="/dev/${pick%% *}"
    else
        src="/dev/$c"
    fi
    fstype=$(disk_fs_type "$src")
    [ "$fstype" = "LVM2_member" ] && echo "（LVM 物理卷，压测会尝试激活并挂载其逻辑卷）"
    return 0
}

disk_status() {
    local i
    for i in "${!DISK_NAMES[@]}"; do
        [ "${DISK_NAMES[$i]}" = "$1" ] || continue
        if [ "$(disk_mounted_flag "${DISK_NAMES[$i]}")" = "1" ]; then echo "已挂载（跳过）"
        elif [ "${DISK_NPARTS[$i]}" -gt 0 ]; then echo "有分区 ${DISK_FPARTS[$i]}（默认测首个容量达标的分区）"
        elif disk_has_fs "/dev/${DISK_NAMES[$i]}"; then echo "未分区但已有文件系统（将直接挂载，不重新格式化）"
        else echo "未分区空盘（将 mkfs.ext4 -m 0）"; fi
        return 0
    done
    echo "未知"
    return 1
}

trim() {
    local v="$1"
    v="${v#"${v%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    printf '%s' "$v"
}

# ---------- LVM 只读解析（计划阶段一次判定，执行阶段不再重复查询） ----------

# PV 所属 VG 名：pvs --noheadings -o pv_name,vg_name（PV 名可能带或不带 /dev/ 前缀、
# 输出带前导空格）；找不到输出空
pvs_vg_of() {
    local pv="$1"
    $PVS_BIN --noheadings -o pv_name,vg_name 2>/dev/null | awk -v p="$pv" '
        function base(x) { sub(/^\/dev\//, "", x); return x }
        base($1) == base(p) && $2 != "" { print $2; exit }'
}

# 该 VG 的全部 PV（每行一个，如 /dev/sda2）。查询命令失败返回 1（结果为空不算失败）。
lvm_vg_pvs() {
    local vg="$1" out rc
    [ -n "$vg" ] || return 1
    out=$($PVS_BIN --noheadings -o pv_name -S "vg_name=$vg" 2>/dev/null)
    rc=$?
    [ "$rc" -eq 0 ] || return 1
    printf '%s\n' "$out" | awk 'NF { print $1 }'
}

# VG 是否“可以安全挂载其逻辑卷”（只读，fail-closed）：
# 该 VG 的任一 PV（或其父盘）属于系统盘 → 不安全（返回 1，调用方必须跳过该盘）；
# pvs 查询失败或结果为空（VG 不存在/无法解析）→ 同样不安全。全部为非系统盘才返回 0。
# 目的：数据盘 PV 与系统盘分区同属一个 VG 时，VG 里的 LV 可能落在系统盘上，
# 挂上去写压测数据会写坏系统卷，因此在计划阶段就硬性拒绝。
lvm_vg_pvs_safe() {
    local vg="$1" pvlist pv parent ok=0
    [ -n "$vg" ] || return 1
    pvlist=$(lvm_vg_pvs "$vg") || return 1
    [ -n "$pvlist" ] || return 1
    while IFS= read -r pv; do
        [ -n "$pv" ] || continue
        ok=1
        is_sys_disk_or_part "${pv#/dev/}" && return 1
        parent=$(disk_parent "${pv#/dev/}")
        is_sys_disk_or_part "$parent" && return 1
    done <<< "$pvlist"
    [ "$ok" -eq 1 ] || return 1
    return 0
}

# 该 VG 的 LV 列表（只读）：每行 "lv_path lv_size_mib devices lv_attr"。
# lvs 查询失败返回 1（结果为空不算失败）。
lvm_lvs_rows() {
    local vg="$1" out rc
    [ -n "$vg" ] || return 1
    out=$($LVS_BIN --noheadings --units m --nosuffix -o lv_path,lv_size,devices,lv_attr -S "vg_name=$vg" 2>/dev/null)
    rc=$?
    [ "$rc" -eq 0 ] || return 1
    printf '%s\n' "$out" | awk 'NF >= 2 { printf "%s %d %s %s\n", $1, $2, $3, $4 }'
}

# 从 VG 里挑一个可直接挂载的 LV：只保留 devices 列含本次 PV（同一 VG 跨多块数据盘时，
# 各盘只会选中落在自己 PV 上的 LV）、卷类型为普通线性卷（lv_attr 首位 -，或稀疏卷 V）、
# 容量 ≥ min_mib、且未在使用（lv_attr 出现 o，或 lsblk 显示已有挂载点）的 LV，
# 按 lv_path 排序取第一个；输出 LV 路径，找不到输出空。
lvm_pick_lv() {
    local vg="$1" pv="$2" min="${3:-$STRESS_MIN_PART_MIB}" lv
    [ -n "$vg" ] && [ -n "$pv" ] || return 1
    while IFS= read -r lv; do
        [ -n "$lv" ] || continue
        [ -z "$(disk_mountpoints "${lv#/dev/}")" ] || continue
        printf '%s\n' "$lv"
        return 0
    done < <(lvm_lvs_rows "$vg" | awk -v pv="${pv#/dev/}" -v min="$min" '
        {
            lv=$1; size=$2+0; devs=$3; attr=$4
            # 卷类型白名单（fail-closed）：只看 lv_attr 第 1 位类型字符，不做长度假设
            # （attr 形如 "-wi-a-----"、"twi-a-tz--"，长度不等且含 "-"）。
            # 只接受普通线性卷（-）与稀疏卷（V）；thin pool(t)/快照(s,S)/raid(r,R)/
            # 虚拟(v)/镜像(i,I)/数据(d)/其它类型一律退出，attr 为空或无法解析同样退出，
            # 避免选中不可挂载的逻辑卷让执行期 mount 必然失败
            t=substr(attr, 1, 1)
            if (t != "-" && t != "V") next
            # 已打开的 LV（在使用）不选：lvm2 的 lv_attr 第 6 位为 o，
            # 兼容把状态位（第 5 位）也当 o 的写法，任一位为 o 一律排除
            if (substr(attr, 5, 1) == "o" || substr(attr, 6, 1) == "o") next
            if (size < min) next
            n=split(devs, arr, ",")
            hit=0
            for (i=1; i<=n; i++) {
                d=arr[i]
                sub(/\(.*$/, "", d)
                sub(/^.*\//, "", d)
                if (d == pv) { hit=1; break }
            }
            if (hit) print lv
        }' | sort)
    return 1
}

# LV 容量展示串（如 488G）：复用同一次只读 lvs 查询；取不到输出空
lvm_lv_size_label() {
    local vg="$1" lv="$2" mib
    [ -n "$vg" ] && [ -n "$lv" ] || return 1
    mib=$(lvm_lvs_rows "$vg" | awk -v l="$lv" '$1 == l { print $2; exit }')
    [ -n "$mib" ] || return 1
    mib_label "$mib"
}

# LV 路径 → VG 名（/dev/vg00/lv_data → vg00）；非 /dev/<vg>/<lv> 形式返回 1
lvm_vg_of_lv_path() {
    local lv="$1" rest
    case "$lv" in
        /dev/*/*) rest="${lv#/dev/}"; printf '%s' "${rest%%/*}" ;;
        *) return 1 ;;
    esac
}

# 缺失的 LVM 命令（空格分隔；全部可用则输出空）
lvm_missing_cmds() {
    local out="" cmd
    for cmd in "$PVS_BIN" "$LVS_BIN" "$VGCHANGE_BIN"; do
        command -v "$cmd" >/dev/null 2>&1 || out="${out:+$out }$(basename "$cmd")"
    done
    printf '%s' "$out"
}


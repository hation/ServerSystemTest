#!/usr/bin/env bash
# 存储与 HBA 采集（设计 §4.4 / 计划 Task 4）
#
# 契约：collect_storage <fast|full>（无返回值要求，恒返回 0）
#   写 $FACTS_DIR/storage.tsv（5 列，见 lib/facts.sh），原始证据落 ${RAW_DIR:-$SH_TMP/raw}；
#   evidence 写 `raw/<file>:<line>`，行号指向原始输出里真实命中的那一行。
#
# storage.disk.<dev>.*（dev = /sys/block 下的内核盘名；loop/ram/zram/dm-/md/sr/fd 不算盘）
#   model      /sys/block/<dev>/device/model；**读不到型号的块设备整盘跳过**（虚拟设备没有型号）
#   serial     优先 /sys/block/<dev>/device/serial；SCSI 盘不在 sysfs 里 → 退 `lsblk -dno SERIAL /dev/<dev>`
#   size_gb    /sys/block/<dev>/size（512B 扇区）换算 GiB，保留 1 位小数（**截断**，不四舍五入，
#              否则 447.13 会被写成 447.2）
#   rota       /sys/block/<dev>/queue/rotational
#
# storage.hba.<vendor:device>.*（class 0100/0101/0104/0107/0c04 才算 HBA；
#   **0108 NVMe 控制器不算** —— 本机 NVMe 根盘不该被判成"在 HBA 后"）
#   driver             `lspci -Dnnk` 的 `Kernel driver in use:`；同型号多卡只写一份
#   modinfo.vermagic   `modinfo -F vermagic <driver>`（STO-002 用它跟内核版本比对）
#   modinfo.version    `modinfo -F version <driver>`
#
# storage.root.disk / storage.root.on_hba
#   root.disk   `findmnt -no SOURCE /` → 去掉 /dev/ 与分区号（sda2→sda、nvme0n1p1→nvme0n1）
#   on_hba      yes|no|unknown —— `readlink -f $SH_ROOT/sys/block/<根盘>/device` 的链路里
#               出现某块 HBA 的 BDF → yes；链路与 HBA 集合都拿到但没命中 → no；
#               任一方拿不到（findmnt/readlink/lspci 缺失、根盘不是块设备）→ unknown
#               （**不猜 no**：unknown 只会让规则层退 SKIP，猜 no 会放过"禁止 rmmod"这条）
#
# storage.df.<mount>.<use_pct|inode_pct>
#   `df -hP` / `df -iP` 的行格式固定为 "...容量% <挂载点>"，挂载点一律取**行尾原文**：
#   `/mnt/My USB` 不许被空格分词（按字段切会把 key 写成 `My` / `USB`）。
#   挂载点归一化：`/` → `root`，去掉前导 `/`，其余非 `[A-Za-z0-9._:-]` 字符压成 `_`。
#   表头（没有 `NN%`）不产生 fact；df 缺失/失败 → 整组不写（规则层退 SKIP）。
#
# storage.smart.<dev>.health（PASSED/FAILED/...）、.reallocated（只有 full 才有）
#   fast 只跑 `smartctl -H`；full 跑 `smartctl -a` 并附加 Reallocated_Sector_Ct 原始值。
#   smartctl 退出码 **bit0-2 才算"没读到"**；bit3（8）= 盘自评 FAILED，输出仍可信，
#   按"非零即丢弃"处理会把最该报的盘丢掉。
#   没有 smartctl（或该盘没取到 health）时，NVMe 退 `nvme smart-log`
#   （critical_warning=0 → OK，非 0 → WARN）；NVMe 之外的盘没有兜底来源就不写 health。
#
# storage.lvm.vg.count（`vgs`，20 秒超时）/ storage.md.degraded.count（/proc/mdstat）
#   LVM/RAID 一律只读探测：pvs / lvs / mdadm --detail 只落 raw 作证据，不写 fact。
#   mdstat 里 `[n/m]` 的 n≠m 或 `[U_...]` 带下划线 → 该阵列降级；
#   /proc/mdstat 可读就写（0 也是事实，不是 SKIP）。
#
# 约束：系统文件一律 read_sys、外部命令一律 run_cmd；命令缺失/非零返回（含 124 超时）
#       只跳过对应 key，**不写 unknown 顶位**、不中断其它盘；单盘 SMART 超时 30 秒。

SH_STO_TIMEOUT=${SH_STO_TIMEOUT:-30}
SH_STO_LVM_TIMEOUT=${SH_STO_LVM_TIMEOUT:-20}
SH_STO_SMART_TIMEOUT=${SH_STO_SMART_TIMEOUT:-30}

_STO_RAW=''        # 原始证据目录（collect_storage 入口设置）
_STO_DISK_LIST=' ' # 已采到型号的盘名（空格分隔，前后各一个空格）
_STO_ROOT_DISK=''  # 根盘内核盘名（空 = 没定位到）
_STO_HBA_OK=0      # 1 = lspci 成功，HBA 集合可信（可用于 on_hba 判定）
_STO_HBA_BDFS=' '  # HBA 的 BDF（空格分隔）

# _sto_raw_dir → 原始证据目录（自动创建；不可用则 log_warn 并返回 1）
_sto_raw_dir() {
  local d=${RAW_DIR:-${SH_TMP:-/tmp}/raw}
  if ! mkdir -p "$d" 2>/dev/null || [ ! -w "$d" ]; then
    log_warn "存储采集跳过：原始证据目录不可用: $d（set RAW_DIR 到可写目录）"
    return 1
  fi
  printf '%s' "$d"
}

# _sto_trim <str> → 去首尾空白与尾部 CR
_sto_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _sto_rc <rc_file> → 退出码（读不到按 1，即"没查成"）
_sto_rc() {
  local f=${1-}
  local rc=1
  if [ -r "$f" ]; then
    rc=$(<"$f")
  fi
  printf '%s' "${rc:-1}"
}

# _sto_first_line_no <file> → 首个非空行的行号（无则空）
_sto_first_line_no() {
  awk 'NF { print NR; exit }' "${1-}" 2>/dev/null
}

# _sto_sys_fact <domain> <key> <abs_path> <rawfile>
#   read_sys 整份落 raw 作证据，取首个非空行作 value；读不到/空 → 不写 fact，返回 1
_sto_sys_fact() {
  local domain=${1-} key=${2-} path=${3-} file=${4-}
  local line value
  if [ -z "$_STO_RAW" ]; then
    return 1
  fi
  if ! read_sys "$path" >"$_STO_RAW/$file" 2>/dev/null; then
    rm -f "$_STO_RAW/$file"
    return 1
  fi
  line=$(_sto_first_line_no "$_STO_RAW/$file")
  if [ -z "$line" ]; then
    rm -f "$_STO_RAW/$file"
    return 1
  fi
  value=$(_sto_trim "$(awk -v n="$line" 'NR == n { print; exit }' "$_STO_RAW/$file")")
  if [ -z "$value" ]; then
    rm -f "$_STO_RAW/$file"
    return 1
  fi
  fact_add "$domain" "$key" "$value" "raw/$file:$line"
}

# _sto_serial_fallback <dev>：sysfs 没有 serial 时用 `lsblk -dno SERIAL`（SCSI 序列号走 VPD）
_sto_serial_fallback() {
  local dev=${1-}
  local file="storage-lsblk-serial-$dev.txt" rc line value
  if ! have lsblk; then
    log_warn "lsblk 不存在：$dev 的序列号采不到（不写 storage.disk.$dev.serial）"
    return 0
  fi
  run_cmd "$SH_STO_TIMEOUT" "$_STO_RAW/$file" lsblk -dno SERIAL "/dev/$dev"
  rc=$(_sto_rc "$_STO_RAW/$file.rc")
  if [ "$rc" != 0 ]; then
    log_warn "lsblk -dno SERIAL /dev/$dev 失败（rc=$rc）：跳过该盘序列号"
    rm -f "$_STO_RAW/$file"
    return 0
  fi
  line=$(_sto_first_line_no "$_STO_RAW/$file")
  if [ -z "$line" ]; then
    rm -f "$_STO_RAW/$file"
    return 0
  fi
  value=$(_sto_trim "$(awk -v n="$line" 'NR == n { print; exit }' "$_STO_RAW/$file")")
  if [ -z "$value" ]; then
    rm -f "$_STO_RAW/$file"
    return 0
  fi
  fact_add storage "storage.disk.$dev.serial" "$value" "raw/$file:$line"
}

# _sto_size_gb <dev>：/sys/block/<dev>/size（512B 扇区）→ GiB，1 位小数截断
_sto_size_gb() {
  local dev=${1-}
  local file="storage-sys-$dev-size.txt" sect tenths
  if ! read_sys "/sys/block/$dev/size" >"$_STO_RAW/$file" 2>/dev/null; then
    rm -f "$_STO_RAW/$file"
    return 0
  fi
  sect=$(_sto_trim "$(awk 'NF { print $1; exit }' "$_STO_RAW/$file")")
  case "$sect" in
    '' | *[!0-9]*)
      rm -f "$_STO_RAW/$file"
      return 0
      ;;
  esac
  if [ "$sect" -le 0 ]; then
    rm -f "$_STO_RAW/$file"
    return 0
  fi
  tenths=$((sect * 5120 / 1073741824))
  fact_add storage "storage.disk.$dev.size_gb" "$((tenths / 10)).$((tenths % 10))" "raw/$file:1"
}

# _sto_disks：枚举 /sys/block，写 disk.* 并登记盘名供 SMART 复用
_sto_disks() {
  local d name base
  _STO_DISK_LIST=' '
  for d in "$SH_ROOT"/sys/block/*; do
    [ -d "$d" ] || continue
    name=${d##*/}
    case "$name" in
      loop* | ram* | zram* | dm-* | md* | sr* | fd* | nbd*) continue ;;
    esac
    base="/sys/block/$name"
    # 型号是"这是一块真盘"的最低证据：读不到型号（dm-/虚拟设备）就不写任何 disk fact
    if ! _sto_sys_fact storage "storage.disk.$name.model" "$base/device/model" "storage-sys-$name-model.txt"; then
      continue
    fi
    _STO_DISK_LIST="$_STO_DISK_LIST$name "
    if ! _sto_sys_fact storage "storage.disk.$name.serial" "$base/device/serial" "storage-sys-$name-serial.txt"; then
      _sto_serial_fallback "$name"
    fi
    _sto_size_gb "$name"
    _sto_sys_fact storage "storage.disk.$name.rota" "$base/queue/rotational" "storage-sys-$name-rotational.txt"
  done
}

# _sto_modinfo <vendor:device> <driver>：vermagic / version（拿不到就单独跳过）
_sto_modinfo() {
  local id=${1-} drv=${2-}
  local f file rc line value
  if ! have modinfo; then
    log_warn "modinfo 不存在：跳过 $drv 的 vermagic/version（STO-002 会退 SKIP）"
    return 0
  fi
  for f in vermagic version; do
    file="storage-modinfo-$drv-$f.txt"
    run_cmd 10 "$_STO_RAW/$file" modinfo -F "$f" "$drv"
    rc=$(_sto_rc "$_STO_RAW/$file.rc")
    if [ "$rc" != 0 ]; then
      log_warn "modinfo -F $f $drv 失败（rc=$rc）：跳过 storage.hba.$id.modinfo.$f"
      rm -f "$_STO_RAW/$file"
      continue
    fi
    line=$(_sto_first_line_no "$_STO_RAW/$file")
    if [ -z "$line" ]; then
      rm -f "$_STO_RAW/$file"
      continue
    fi
    value=$(_sto_trim "$(awk -v n="$line" 'NR == n { print; exit }' "$_STO_RAW/$file")")
    if [ -z "$value" ]; then
      rm -f "$_STO_RAW/$file"
      continue
    fi
    fact_add storage "storage.hba.$id.modinfo.$f" "$value" "raw/$file:$line"
  done
}

# _sto_hba：`lspci -Dnnk` 里挑出存储控制器，写 driver / modinfo.*，登记 HBA 的 BDF
_sto_hba() {
  local file=storage-lspci.txt rc recs tag f1 f2 f3
  _STO_HBA_OK=0
  _STO_HBA_BDFS=' '

  if ! have lspci; then
    log_warn 'lspci 不存在：跳过 HBA 采集（storage.hba.* 不写，storage.root.on_hba 退 unknown）'
    return 0
  fi

  run_cmd "$SH_STO_TIMEOUT" "$_STO_RAW/$file" lspci -Dnnk
  rc=$(_sto_rc "$_STO_RAW/$file.rc")
  if [ "$rc" != 0 ] || [ ! -s "$_STO_RAW/$file" ]; then
    log_warn "lspci -Dnnk 失败（rc=$rc）：跳过 HBA 采集（storage.hba.* 不写，storage.root.on_hba 退 unknown）"
    return 0
  fi
  _STO_HBA_OK=1

  # 类码取自设备行的第一个 [xxxx]，vendor:device 取自其后的 [vvvv:dddd]
  # （Subsystem 行里也有 [vvvv:dddd]，所以先切走类码再取，避免认错）
  recs=$(awk '
    /^[0-9a-fA-F]+:[0-9a-fA-F]+:[0-9a-fA-F]+\.[0-9a-fA-F]+[[:space:]]/ {
      bdf = $1
      rest = $0
      cls = ""
      if (match(rest, /\[[0-9a-fA-F]+\]/)) {
        cls = substr(rest, RSTART + 1, RLENGTH - 2)
        rest = substr(rest, RSTART + RLENGTH)
      }
      id = ""
      if (match(rest, /\[[0-9a-fA-F]+:[0-9a-fA-F]+\]/)) {
        id = tolower(substr(rest, RSTART + 1, RLENGTH - 2))
      }
      cur = ""
      if (id == "") next
      # 0100 SCSI / 0101 IDE / 0104 RAID / 0107 SAS / 0c04 FC 才算 HBA；0108 NVMe 控制器不算
      if (cls == "0100" || cls == "0101" || cls == "0104" || cls == "0107" || cls == "0c04") {
        cur = id
        printf "B\t%s\t%d\n", bdf, NR
      }
      next
    }
    /^[[:space:]]+Kernel driver in use:/ {
      if (cur == "") next
      drv = $0
      sub(/^[^:]*:[[:space:]]*/, "", drv)
      sub(/[[:space:]]+$/, "", drv)
      if (drv == "" || (cur in driven)) next
      driven[cur] = 1
      printf "R\t%s\t%s\t%d\n", cur, drv, NR
    }
  ' "$_STO_RAW/$file")

  while IFS=$'\t' read -r tag f1 f2 f3; do
    [ -n "${tag:-}" ] || continue
    case "$tag" in
      B) _STO_HBA_BDFS="$_STO_HBA_BDFS$f1 " ;;
      R)
        fact_add storage "storage.hba.$f1.driver" "$f2" "raw/$file:${f3:-1}"
        _sto_modinfo "$f1" "$f2"
        ;;
    esac
  done <<<"$recs"
}

# _sto_dev_to_disk <源设备> → 内核盘名（/dev/sda2 → sda、/dev/nvme0n1p1 → nvme0n1）
_sto_dev_to_disk() {
  local n=${1-}
  n=${n#/dev/}
  case "$n" in
    */*) n=${n##*/} ;;
  esac
  case "$n" in
    nvme*n[0-9]p[0-9]*) n=${n%p[0-9]*} ;;
    mmcblk[0-9]p[0-9]*) n=${n%p[0-9]*} ;;
    sd[a-z]*[0-9] | vd[a-z]*[0-9] | hd[a-z]*[0-9]) n=${n%%[0-9]*} ;;
  esac
  printf '%s' "$n"
}

# _sto_root：根盘名 + 根盘是否在 HBA 之后（拿不到链路或 HBA 集合 → unknown，绝不猜 no）
_sto_root() {
  local file=storage-findmnt-root.txt link_file=storage-readlink-root.txt
  local rc src disk link res b res_line
  _STO_ROOT_DISK=''

  if ! have findmnt; then
    log_warn 'findmnt 不存在：无法定位根盘（storage.root.disk 不写，storage.root.on_hba 退 unknown）'
    rm -f "$_STO_RAW/$file"
  else
    run_cmd "$SH_STO_TIMEOUT" "$_STO_RAW/$file" findmnt -no SOURCE /
    rc=$(_sto_rc "$_STO_RAW/$file.rc")
    if [ "$rc" != 0 ] || [ ! -s "$_STO_RAW/$file" ]; then
      log_warn "findmnt -no SOURCE / 失败（rc=$rc）：无法定位根盘（storage.root.on_hba 退 unknown）"
      rm -f "$_STO_RAW/$file"
    else
      src=$(_sto_trim "$(awk 'NF { print; exit }' "$_STO_RAW/$file")")
      disk=$(_sto_dev_to_disk "$src")
      if [ -n "$disk" ]; then
        _STO_ROOT_DISK=$disk
        fact_add storage storage.root.disk "$disk" "raw/$file:1"
      fi
    fi
  fi

  # 链路：真实机 /sys/block/<盘>/device 是指向 PCI 层级的软链，链路里能看出这块盘挂在哪个 BDF 下
  link=''
  if [ -n "$_STO_ROOT_DISK" ]; then
    if have readlink; then
      run_cmd 5 "$_STO_RAW/$link_file" readlink -f "$SH_ROOT/sys/block/$_STO_ROOT_DISK/device"
      rc=$(_sto_rc "$_STO_RAW/$link_file.rc")
      if [ "$rc" = 0 ]; then
        link=$(_sto_trim "$(awk 'NF { print; exit }' "$_STO_RAW/$link_file")")
      fi
    else
      log_warn 'readlink 不存在：拿不到根盘链路（storage.root.on_hba 退 unknown）'
    fi
  fi

  res=unknown
  if [ -n "$link" ] && [ "$_STO_HBA_OK" = 1 ]; then
    res=no
    for b in $_STO_HBA_BDFS; do
      [ -n "$b" ] || continue
      case "$link/" in
        *"/$b/"*)
          res=yes
          break
          ;;
      esac
    done
  fi

  # 派生证据：把判定输入与结论一起落 raw，现场可逐行回溯
  {
    printf 'root_disk=%s\n' "${_STO_ROOT_DISK:-unknown}"
    printf 'readlink=%s\n' "${link:-unavailable}"
    printf 'hba_bdfs=%s\n' "${_STO_HBA_BDFS# }"
    printf 'on_hba=%s\n' "$res"
  } >"$_STO_RAW/storage-root-on-hba.txt"
  res_line=4
  fact_add storage storage.root.on_hba "$res" "raw/storage-root-on-hba.txt:$res_line"
}

# _sto_mount_key <mount> → fact key 片段（`/` → root；`/mnt/My USB` → mnt_My_USB）
_sto_mount_key() {
  local m=${1-}
  local k
  m=${m#/}
  if [ -z "$m" ]; then
    printf 'root'
    return 0
  fi
  k=${m//[^A-Za-z0-9._:-]/_}
  printf '%s' "$k"
}

# _sto_df_one <-hP|-iP> <rawfile> <use_pct|inode_pct>
_sto_df_one() {
  local opt=${1-} file=${2-} field=${3-} rc recs pct mount line key
  run_cmd "$SH_STO_TIMEOUT" "$_STO_RAW/$file" df "$opt"
  rc=$(_sto_rc "$_STO_RAW/$file.rc")
  if [ "$rc" != 0 ] || [ ! -s "$_STO_RAW/$file" ]; then
    log_warn "df $opt 失败（rc=$rc）：跳过分区使用率（storage.df.*.$field 不写，规则层退 SKIP）"
    return 0
  fi

  # 只认含 `NN%` 的数据行；**挂载点取行尾原文**（含空格也不切），表头没有百分比自然被丢掉
  recs=$(awk '
    {
      if (!match($0, /[0-9]+%/)) next
      pct = substr($0, RSTART, RLENGTH - 1)
      rest = substr($0, RSTART + RLENGTH)
      sub(/^[[:space:]]+/, "", rest)
      sub(/[[:space:]]+$/, "", rest)
      if (rest == "") next
      printf "%s\t%s\t%d\n", pct, rest, NR
    }
  ' "$_STO_RAW/$file")

  while IFS=$'\t' read -r pct mount line; do
    [ -n "${pct:-}" ] || continue
    key=$(_sto_mount_key "${mount:-}")
    [ -n "$key" ] || continue
    fact_add storage "storage.df.$key.$field" "$pct" "raw/$file:${line:-1}"
  done <<<"$recs"
}

# _sto_df：分区使用率（容量 + inode）
_sto_df() {
  if ! have df; then
    log_warn 'df 不存在：跳过分区使用率（storage.df.* 不写，规则层退 SKIP）'
    return 0
  fi
  _sto_df_one -hP storage-df-h.txt use_pct
  _sto_df_one -iP storage-df-i.txt inode_pct
}

# _sto_lvm：vgs 计数写 fact；pvs/lvs 只读探测只落 raw（pvs 20 秒超时，超时就跳过）
_sto_lvm() {
  local rc cnt line file

  if ! have vgs; then
    log_warn 'vgs 不存在：跳过 LVM 探测（storage.lvm.* 不写）'
  else
    file=storage-vgs.txt
    run_cmd "$SH_STO_LVM_TIMEOUT" "$_STO_RAW/$file" vgs --noheadings -o vg_name
    rc=$(_sto_rc "$_STO_RAW/$file.rc")
    if [ "$rc" != 0 ]; then
      log_warn "vgs 失败或超时（rc=$rc）：storage.lvm.vg.count 不写"
      rm -f "$_STO_RAW/$file"
    else
      cnt=$(awk 'NF { c++ } END { print c + 0 }' "$_STO_RAW/$file")
      line=$(_sto_first_line_no "$_STO_RAW/$file")
      fact_add storage storage.lvm.vg.count "$cnt" "raw/$file:${line:-1}"
    fi
  fi

  if have pvs; then
    run_cmd "$SH_STO_LVM_TIMEOUT" "$_STO_RAW/storage-pvs.txt" pvs --noheadings -o pv_name,vg_name
  else
    log_warn 'pvs 不存在：跳过 PV 探测（只影响 raw 证据）'
  fi
  if have lvs; then
    run_cmd "$SH_STO_LVM_TIMEOUT" "$_STO_RAW/storage-lvs.txt" lvs --noheadings -o lv_name,vg_name
  else
    log_warn 'lvs 不存在：跳过 LV 探测（只影响 raw 证据）'
  fi
}

# _sto_md：/proc/mdstat 派生降级阵列计数；mdadm --detail 只落 raw
_sto_md() {
  local file=storage-md.txt info cnt line dev
  if ! read_sys /proc/mdstat >"$_STO_RAW/$file" 2>/dev/null || [ ! -s "$_STO_RAW/$file" ]; then
    rm -f "$_STO_RAW/$file"
    log_warn '/proc/mdstat 不可读：storage.md.degraded.count 不写（规则层退 SKIP）'
    return 0
  fi

  # `[n/m]` 的 n≠m 或 `[U_...]` 带下划线 → 该阵列降级；空行结束一个阵列块
  info=$(awk '
    /^md[0-9]+[[:space:]]*:/ {
      cur = $1
      next
    }
    /^[[:space:]]*$/ { cur = ""; next }
    {
      if (cur == "") next
      hit = 0
      if (match($0, /\[[0-9]+\/[0-9]+\]/)) {
        s = substr($0, RSTART + 1, RLENGTH - 2)
        split(s, a, "/")
        if (a[1] + 0 != a[2] + 0) hit = 1
      }
      if (!hit && match($0, /\[U_+\]/)) {
        if (index(substr($0, RSTART, RLENGTH), "_") > 0) hit = 1
      }
      if (hit && !(cur in deg)) {
        deg[cur] = 1
        if (firstline == 0) firstline = NR
      }
    }
    END {
      n = 0
      for (d in deg) n++
      printf "%d\t%d\n", n, firstline + 0
    }
  ' "$_STO_RAW/$file")

  cnt=${info%%$'\t'*}
  line=${info##*$'\t'}
  if [ "${line:-0}" -le 0 ]; then
    line=1
  fi
  fact_add storage storage.md.degraded.count "$cnt" "raw/$file:$line"

  # RAID 只读探测：逐阵列落 --detail 原始输出（不写 fact）
  if have mdadm; then
    for dev in $(awk '/^md[0-9]+[[:space:]]*:/ { print $1 }' "$_STO_RAW/$file"); do
      run_cmd "$SH_STO_TIMEOUT" "$_STO_RAW/storage-mdadm-$dev.txt" mdadm --detail "/dev/$dev"
    done
  else
    log_warn 'mdadm 不存在：跳过 mdadm --detail（只影响 raw 证据）'
  fi
}

# _sto_smart_run <dev> <-H|-a> <rawfile> <fast|full>：单盘 SMART，成功写出 health 返回 0
_sto_smart_run() {
  local dev=${1-} opt=${2-} file=${3-} mode=${4-}
  local rc line value rline rv
  run_cmd "$SH_STO_SMART_TIMEOUT" "$_STO_RAW/$file" smartctl "$opt" "/dev/$dev"
  rc=$(_sto_rc "$_STO_RAW/$file.rc")

  # smartctl 退出码bit0-2 才是"没读到"；bit3（8）= 盘自评 FAILED，输出仍可信
  if [ $((rc & 7)) -ne 0 ]; then
    log_warn "smartctl $opt /dev/$dev 未取到数据（rc=$rc）：跳过该盘 SMART"
    rm -f "$_STO_RAW/$file"
    return 1
  fi

  line=$(awk '/SMART overall-health self-assessment test result:/ { print NR; exit }' "$_STO_RAW/$file")
  if [ -z "$line" ]; then
    log_warn "smartctl $opt /dev/$dev 输出里没有健康自评行：跳过该盘 health"
    return 1
  fi
  value=$(awk -v n="$line" 'NR == n {
      sub(/^.*result:[[:space:]]*/, "")
      sub(/[[:space:]]+$/, "")
      sub(/!+$/, "")
      print
      exit
    }' "$_STO_RAW/$file")
  value=$(_sto_trim "$value")
  if [ -z "$value" ]; then
    return 1
  fi
  fact_add storage "storage.smart.$dev.health" "$value" "raw/$file:$line"

  if [ "$mode" = full ]; then
    # Reallocated_Sector_Ct 的 RAW_VALUE 是行尾最后一个字段（ATA 属性表口径）
    rline=$(awk '/^[[:space:]]*[0-9]+[[:space:]]+Reallocated_Sector_Ct[[:space:]]/ { print NR; exit }' "$_STO_RAW/$file")
    if [ -n "$rline" ]; then
      rv=$(awk -v n="$rline" 'NR == n { print $NF }' "$_STO_RAW/$file")
      case "$rv" in
        '' | *[!0-9]*) ;;
        *) fact_add storage "storage.smart.$dev.reallocated" "$rv" "raw/$file:$rline" ;;
      esac
    fi
  fi
  return 0
}

# _sto_nvme_health <dev>：缺 smartctl 时的 NVMe 健康来源（critical_warning）
_sto_nvme_health() {
  local dev=${1-}
  local file="storage-nvme-smart-log-$dev.txt" rc line cw health
  if ! have nvme; then
    log_warn "nvme 不存在：$dev 没有 SMART 来源（storage.smart.$dev.health 不写，规则层退 SKIP）"
    return 1
  fi
  run_cmd "$SH_STO_SMART_TIMEOUT" "$_STO_RAW/$file" nvme smart-log "/dev/$dev"
  rc=$(_sto_rc "$_STO_RAW/$file.rc")
  if [ "$rc" != 0 ]; then
    log_warn "nvme smart-log /dev/$dev 失败（rc=$rc）：跳过该盘 health"
    rm -f "$_STO_RAW/$file"
    return 1
  fi
  line=$(awk 'tolower($0) ~ /^critical_warning/ { print NR; exit }' "$_STO_RAW/$file")
  if [ -z "$line" ]; then
    rm -f "$_STO_RAW/$file"
    return 1
  fi
  cw=$(_sto_trim "$(awk -v n="$line" 'NR == n { sub(/^[^:]*:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print; exit }' "$_STO_RAW/$file")")
  case "$cw" in
    '') return 1 ;;
    0) health=OK ;;
    *) health=WARN ;;
  esac
  fact_add storage "storage.smart.$dev.health" "$health" "raw/$file:$line"
  return 0
}

# _sto_smart <fast|full>：逐盘 SMART（fast 只 -H；full 取 -a 并附加 reallocated）
_sto_smart() {
  local mode=${1-} dev have_smart=0 ok
  if have smartctl; then
    have_smart=1
  else
    log_warn 'smartctl 不存在：跳过 smartctl SMART 采集（NVMe 走 nvme smart-log 兜底）'
  fi

  for dev in $_STO_DISK_LIST; do
    [ -n "$dev" ] || continue
    ok=1
    if [ "$have_smart" = 1 ]; then
      if [ "$mode" = full ]; then
        _sto_smart_run "$dev" -a "storage-smartctl-a-$dev.txt" full
      else
        _sto_smart_run "$dev" -H "storage-smartctl-h-$dev.txt" fast
      fi
      ok=$?
    fi
    # 兜底只在 NVMe 上做（nvme smart-log 拿到 SATA 盘会给出无关结果），且 fast 模式只取 -H
    if [ "$ok" != 0 ] && [ "$mode" = full ]; then
      case "$dev" in
        nvme*) _sto_nvme_health "$dev" ;;
      esac
    fi
  done

  if [ "$mode" = full ] && have lsscsi; then
    # SCSI 拓扑只作全量证据（挂载层级靠 sysfs 链路判，这里不写 fact）
    run_cmd "$SH_STO_TIMEOUT" "$_STO_RAW/storage-lsscsi.txt" lsscsi -g
  fi
  return 0
}

# collect_storage <fast|full>：存储 / HBA / 根盘 / 使用率 / SMART / LVM / RAID
collect_storage() {
  local mode=${1:-fast} raw
  case "$mode" in
    fast | full) ;;
    *) mode=fast ;;
  esac

  raw=$(_sto_raw_dir) || return 0
  _STO_RAW=$raw

  _sto_disks
  _sto_hba
  _sto_root
  _sto_df
  _sto_lvm
  _sto_md
  _sto_smart "$mode"

  return 0
}

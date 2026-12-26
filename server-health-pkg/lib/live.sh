#!/usr/bin/env bash
# server-health Live / WinPE / 只读介质 / 脱敏 / 采集前自检（计划 Task 13；设计 §8.3 §8.4 §9）
#
# 提供（编排层契约，改名需评审）：
#   live_detect                → 设 SH_MODE=inband|live、SH_MODE_REASON、SH_LIVE_MARKERS；恒返回 0
#   live_is_live               → 0 = 当前是 Live（U 盘/ISO 引导）
#   live_winpe_detect          → 设 SH_WINPE=yes|no、SH_WINPE_REASON；恒返回 0
#   live_winpe_oob_only        → 0 = 本机是 WinPE，**只跑带外**（编排层据此跳过全部带内采集）
#   live_mount_info <path>     → 打印 "<挂载点>|<fstype>|<挂载选项>"；查不到返回 1
#   live_media_writable <dir>  → 0 = 可写；1 = 不可写（原因在 SH_WRITE_PROBE_REASON，中文）
#   live_resolve_out [dir]     → 打印可写输出目录（默认 ./server-health-out）；0/1/2
#                                （2 = 拒绝的路径：/ 、/proc、/sys、/dev 与系统目录 /etc /boot /usr
#                                  /bin /sbin /lib /lib64 /var/lib；/opt /root /var/log 允许但 WARN）
#   live_suggest_out           → 打印可写候选目录（每行一个，供人照抄到 --out）
#   live_free_mb <dir>         → 打印该目录所在文件系统剩余 MB；读不到返回 1
#   live_verify_pre [--profile X] [--out D] [--raw D] [--min-free-mb N]
#                              → 逐项 PASS/WARN/FAIL（中文原因）；0=可继续 1=需中止 2=参数错
#   live_trim_raw [raw_dir] [--limit-mb N] [--findings F] [--keep-lines N]
#                              → raw 超限时"非关键文件保留头尾各 N 行（默认 200）"；
#                                0=已在上限内 1=仍超限 2=参数错误（含 raw 目录不存在）
#   live_sanitize_dir <dir>    → 整目录脱敏（幂等）；*.json 整类跳过（交给报告层按字段脱敏）；
#                                0=成功 2=参数/目录错误或**有文件写回失败**（绝不假绿）
#   sanitize_stream            → stdin 行级过滤（与 lib/common.sh 的 sanitize_text 同一词表）
#
# 硬约束（违背即返工）：
#   - 纯 bash 4 + GNU awk + coreutils，零运行时依赖（不引 jq/python/yq）。
#   - 严格只读：不写目标系统盘（/etc /boot /usr /bin /sbin /lib /lib64 /var/lib 一律拒绝；
#     /opt /root /var/log 属于"工具装在 /opt、root 的 cwd 就是 /root"的常见现场，允许写但 WARN 提示落在系统盘）、
#     不改分区、**不 mount/remount**、不装包、不联网。
#   - 默认输出 ./server-health-out；**绝不静默退 /tmp 或 /var/lib**（不可写时给中文原因 + 替代建议）。
#   - 可写性一律用"探针文件实测"，不用 [ -w ]（root 下恒真）。
#   - 所有路径加引号；find 用 -print0 处理空格路径。
#
# 可注入项（测试与编排层用，生产默认值见下）：
#   SH_ROOT           假根目录（系统文件读取前缀，与 common.sh 同口径）
#   SH_MOUNTS_FILE    显式指定挂载表（不设时：有 SH_ROOT 用 $SH_ROOT/proc/mounts，否则 /proc/self/mounts）
#   SH_TMP            临时目录（命令输出与统计用的中间文件，**不是**产物目录）
#   SH_OUT            输出目录（live_resolve_out 的默认请求值；仍受可写性校验）
#   RAW_DIR           原始证据目录（live_trim_raw / live_verify_pre 的默认值）

# 敏感词表唯一来源是 lib/common.sh（本文件**不再复制一份**：两处词表漂移＝某处漏脱敏）
if ! declare -F sanitize_pattern >/dev/null 2>&1; then
  # shellcheck source=common.sh
  . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
fi
SH_SANITIZE_PATTERN=${SH_SANITIZE_PATTERN:-$(sanitize_pattern)}
SH_SANITIZE_MARK=${SH_SANITIZE_MARK:-（已脱敏）}

# _live_uint <值> <默认值>：非负整数校验（空/非数字 → 默认值；0 是合法值，测试用它强制触发裁剪）
_live_uint() {
  local v=${1-}
  case "$v" in
    '' | *[!0-9]*) printf '%s' "${2-0}" ;;
    *) printf '%s' "$v" ;;
  esac
}

SH_RAW_LIMIT_MB=$(_live_uint "${SH_RAW_LIMIT_MB:-}" 200)
SH_PRE_MIN_FREE_MB=$(_live_uint "${SH_PRE_MIN_FREE_MB:-}" 200)
SH_TRIM_HEAD_LINES=$(_live_uint "${SH_TRIM_HEAD_LINES:-}" 200)
SH_TRIM_TAIL_LINES=$(_live_uint "${SH_TRIM_TAIL_LINES:-}" 200)

SH_MODE=${SH_MODE:-inband}
SH_MODE_REASON=${SH_MODE_REASON:-}
SH_LIVE_MARKERS=${SH_LIVE_MARKERS:-}
SH_WINPE=${SH_WINPE:-no}
SH_WINPE_REASON=${SH_WINPE_REASON:-}
SH_WRITE_PROBE_REASON=${SH_WRITE_PROBE_REASON:-}
SH_SANITIZE_HITS=${SH_SANITIZE_HITS:-0}

# ---------------------------------------------------------------- 脱敏

# sanitize_stream：从 stdin 读，整行命中敏感词则丢弃（与 lib/common.sh 的 sanitize_text 同一词表）
sanitize_stream() {
  grep -avEi "$SH_SANITIZE_PATTERN" || true
}

# _live_sanitize_textfile <file>：按行脱敏（就地改写），命中行整行剔除
#   结果落 SH_SANITIZE_HITS（本次剔除的行数）；0 = 已写回并校验通过，1 = 失败（调用方必须报错）
#   两条硬约束：
#     1) 写回后要**校验**（文件还在、行数没变多）：mv 失败不能静默 return 0，否则凭据仍在却报"脱敏完成"；
#     2) 整文件命中时留一行占位说明：不能凭空产出 0 字节文件把证据抹掉。
_live_sanitize_textfile() {
  local file=${1-} tmp before kept after
  tmp="$file.sh-sanitize.$$"
  before=$(wc -l <"$file" 2>/dev/null | tr -d ' ')
  before=${before:-0}
  if ! sanitize_stream <"$file" >"$tmp" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null
    return 1
  fi
  kept=$(wc -l <"$tmp" 2>/dev/null | tr -d ' ')
  kept=${kept:-0}
  if [ "$kept" -eq 0 ] && [ "$before" -gt 0 ]; then
    printf '[已脱敏：原文 %s 行全部命中敏感词，已整体剔除；如需原文请回现场重新采集]\n' "$before" >"$tmp"
  fi
  if ! mv -f "$tmp" "$file" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null
    return 1
  fi
  after=$(wc -l <"$file" 2>/dev/null | tr -d ' ')
  after=${after:-0}
  if [ ! -e "$file" ] || [ "$after" -gt "$before" ]; then
    return 1
  fi
  SH_SANITIZE_HITS=$((before - kept))
  return 0
}

# _live_sanitize_tsv <file>：TSV 按**列**脱敏（命中列整格替换成标记）
#   为什么不是整行剔除：findings.tsv（11 列）与 facts/*.tsv（5 列）是跨任务契约，
#   整行删掉会丢判定/丢事实，比脱敏本身更危险。所以这里只替换命中单元格，列数恒定。
#   用 split($0, f, "\t") 而不是 NF：行尾空列（如 facts 第 5 列为空）必须算一列。
_live_sanitize_tsv() {
  local file=${1-} tmp hits before after
  tmp="$file.sh-sanitize.$$"
  before=$(wc -l <"$file" 2>/dev/null | tr -d ' ')
  before=${before:-0}
  hits=$(grep -acEi "$SH_SANITIZE_PATTERN" "$file" 2>/dev/null || true)
  if ! SH_SANITIZE_PATTERN="$SH_SANITIZE_PATTERN" SH_SANITIZE_MARK="$SH_SANITIZE_MARK" \
    awk '
      BEGIN {
        pat = ENVIRON["SH_SANITIZE_PATTERN"]
        mark = ENVIRON["SH_SANITIZE_MARK"]
      }
      {
        len = split($0, f, "\t")
        if (len == 0) {
          print ""
          next
        }
        for (i = 1; i <= len; i++) {
          if (tolower(f[i]) ~ pat) {
            f[i] = mark
          }
        }
        out = f[1]
        for (i = 2; i <= len; i++) {
          out = out "\t" f[i]
        }
        print out
      }
    ' "$file" >"$tmp"; then
    rm -f "$tmp" 2>/dev/null
    return 1
  fi
  after=$(wc -l <"$tmp" 2>/dev/null | tr -d ' ')
  after=${after:-0}
  if [ "$after" -ne "$before" ]; then
    # 列替换不得增删行（行数必须恒定）；不一致说明中间产物不完整，宁可不动也不写坏契约
    rm -f "$tmp" 2>/dev/null
    return 1
  fi
  if ! mv -f "$tmp" "$file" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null
    return 1
  fi
  SH_SANITIZE_HITS=${hits:-0}
  return 0
}

# live_sanitize_dir <dir>：对整个输出目录脱敏（幂等）
#   - *.json → **整类跳过**并 WARN：health.json/redfish *.json 是"逐属性一行"的多行 JSON，
#     命中对象最后一个属性（或键名）时删行会留下悬挂逗号 → 直接产出非法 JSON（JSONDecodeError）；
#     这类文件的脱敏职责在 lib/report.sh 的字段级替换（redact）与 windows 侧 Protect-Text。
#   - *.tsv → 按列替换（列数恒定）
#   - 其它文本 → 按行剔除（整文件命中留一行占位说明）
#   - 二进制/空文件跳过（不改内容）
#   幂等：脱敏后不再有命中，第二遍产出与第一遍逐字节一致。
#   返回：0 = 全部处理成功；2 = 参数/目录错误，或**有文件写回失败**（绝不假绿）
live_sanitize_dir() {
  local dir=${1-} f total=0 changed=0 skipped=0 json_skipped=0 failed=0 lines=0 cells=0 hits=0
  if [ -z "$dir" ]; then
    log_err "live_sanitize_dir 需要目录参数"
    return 2
  fi
  if [ ! -d "$dir" ]; then
    log_err "脱敏失败：目录不存在：$dir"
    return 2
  fi

  while IFS= read -r -d '' f; do
    total=$((total + 1))
    case "${f##*/}" in
      .*sh-sanitize.* | *sh-sanitize.*) continue ;;
    esac
    case "$f" in
      *.json)
        json_skipped=$((json_skipped + 1))
        log_warn "跳过 JSON 文件（按行删会产生非法 JSON；脱敏由报告层按字段替换）：${f#"$dir"/}"
        continue
        ;;
    esac
    if ! grep -Iq . "$f" 2>/dev/null; then
      skipped=$((skipped + 1))
      continue
    fi
    hits=0
    SH_SANITIZE_HITS=0
    case "$f" in
      *.tsv)
        if _live_sanitize_tsv "$f"; then
          hits=$SH_SANITIZE_HITS
          cells=$((cells + hits))
        else
          failed=$((failed + 1))
          log_err "脱敏未写回：${f#"$dir"/}（TSV 列替换失败或行数变了，原文件保持不动，不能当作已脱敏）"
        fi
        ;;
      *)
        if _live_sanitize_textfile "$f"; then
          hits=$SH_SANITIZE_HITS
          lines=$((lines + hits))
        else
          failed=$((failed + 1))
          log_err "脱敏未写回：${f#"$dir"/}（写回失败，原文件里的凭据可能仍在，必须人工处理）"
        fi
        ;;
    esac
    if [ "${hits:-0}" -gt 0 ]; then
      changed=$((changed + 1))
    fi
  done < <(find "$dir" -type f -print0 2>/dev/null)

  log_info "脱敏完成：扫描 ${total} 个文件，改写 ${changed} 个（文本行 ${lines} / TSV 命中行 ${cells}），跳过二进制或空文件 ${skipped} 个、JSON ${json_skipped} 个（JSON 由报告层字段级脱敏）"
  if [ "$failed" -gt 0 ]; then
    log_err "脱敏未完成：${failed} 个文件写回失败（见上面 [ERR] 行；这些文件里的凭据可能仍在，不能当作已脱敏）"
    return 2
  fi
  return 0
}

# ---------------------------------------------------------------- 路径与挂载

# _live_abs <path>：纯文本绝对化（不要求路径存在），去掉 . 与 ..、重复斜杠
_live_abs() {
  local p=${1-}
  if [ -z "$p" ]; then
    return 1
  fi
  case "$p" in
    /*) ;;
    *) p="$PWD/$p" ;;
  esac
  local out='' comp
  local -a parts=()
  local _ifs=$IFS
  IFS='/'
  read -r -a parts <<<"$p"
  IFS=$_ifs
  for comp in ${parts[@]+"${parts[@]}"}; do
    case "$comp" in
      '' | '.') continue ;;
      '..') out=${out%/*} ; continue ;;
    esac
    out="$out/$comp"
  done
  printf '%s\n' "${out:-/}"
}

# _live_mounts_file → 挂载表路径（SH_MOUNTS_FILE > $SH_ROOT/proc/mounts > /proc/self/mounts）
_live_mounts_file() {
  if [ -n "${SH_MOUNTS_FILE:-}" ]; then
    if [ -r "$SH_MOUNTS_FILE" ]; then
      printf '%s\n' "$SH_MOUNTS_FILE"
      return 0
    fi
    return 1
  fi
  if [ -n "${SH_ROOT:-}" ]; then
    if [ -r "$SH_ROOT/proc/mounts" ]; then
      printf '%s\n' "$SH_ROOT/proc/mounts"
      return 0
    fi
    return 1
  fi
  if [ -r /proc/self/mounts ]; then
    printf '%s\n' /proc/self/mounts
    return 0
  fi
  return 1
}

# live_mount_info <path> → "<挂载点>|<fstype>|<挂载选项>"（按最长前缀匹配）
#   等价于 `findmnt -no TARGET,FSTYPE,OPTIONS -T <path>`，但直接解析挂载表：
#   少一次 fork，且测试能用 SH_MOUNTS_FILE 注入假挂载表（findmnt 是 gawk 之外的额外二进制）。
#   /proc/mounts 把空格写成 \040，这里解回真空格（U 盘挂载点 /mnt/My USB）。
live_mount_info() {
  local path=${1-} mf abs
  if [ -z "$path" ]; then
    return 1
  fi
  abs=$(_live_abs "$path") || return 1
  mf=$(_live_mounts_file) || return 1
  SH_LIVE_MOUNT_PATH="$abs" awk '
    function unesc(s) {
      gsub(/\\040/, " ", s)
      gsub(/\\011/, "\t", s)
      gsub(/\\012/, " ", s)
      gsub(/\\134/, "\\", s)
      return s
    }
    BEGIN { p = ENVIRON["SH_LIVE_MOUNT_PATH"]; best = ""; bestlen = -1 }
    /^[[:space:]]*#/ { next }
    NF >= 4 {
      tgt = unesc($2)
      if (p == tgt || tgt == "/" || index(p, tgt "/") == 1) {
        if (length(tgt) > bestlen) {
          best = tgt
          fstype = $3
          opts = $4
          bestlen = length(tgt)
        }
      }
    }
    END {
      if (bestlen < 0) { exit 1 }
      print best "|" fstype "|" opts
    }
  ' "$mf"
}

# _live_probe_fail_reason <path> <fstype> <挂载点> → 写不进去的中文原因
#   按"能区分的先区分"排序（都只用只读手段判断，不试写第二遍）：
#     剩余空间 0 → 磁盘已满；[ -w ] 为假 → 权限不足；可移动介质文件系统 → 介质写保护
_live_probe_fail_reason() {
  local path=${1-} fstype=${2-} mp=${3-} free
  if free=$(live_free_mb "$path" 2>/dev/null) && [ "${free:-1}" = '0' ]; then
    printf '磁盘已满：%s 所在文件系统剩余 0 MB（清理空间或换介质后再采集）' "$path"
    return 0
  fi
  if [ ! -w "$path" ]; then
    printf '权限不足：当前用户对 %s 没有写权限（换有权限的目录，或用 --out 指到可写位置）' "$path"
    return 0
  fi
  case "$fstype" in
    vfat | msdos | exfat | ntfs | ntfs3 | iso9660 | udf)
      printf '介质写保护：%s 位于可移动介质 %s（%s），介质可能处于写保护（U 盘写保护开关 / 读卡器只读）' \
        "$path" "${mp:-未知挂载点}" "$fstype"
      ;;
    *)
      printf '写入探针失败：无法在 %s 创建文件（挂载点 %s，文件系统 %s；可能是只读挂载、介质写保护或权限不足）' \
        "$path" "${mp:-未知}" "${fstype:-未知}"
      ;;
  esac
}

# live_media_writable <dir>：0 = 可写；1 = 不可写（中文原因写 SH_WRITE_PROBE_REASON）
#   两级判定：
#     1) 挂载层：落在 opts 含 ro 的挂载点 → 直接给"只读挂载点"的中文原因（root 也写不进去）；
#     2) 探针实测：真建一个文件再删掉（**不用 [ -w ]**，root 下恒真，会假绿）。
#   探针失败时按 _live_probe_fail_reason 区分磁盘满 / 权限 / 写保护，便于现场直接对症处理。
live_media_writable() {
  local dir=${1-} abs info mp='' rest fstype='' opts='' probe
  SH_WRITE_PROBE_REASON=''
  if [ -z "$dir" ]; then
    SH_WRITE_PROBE_REASON='未提供目录'
    return 1
  fi
  abs=$(_live_abs "$dir") || {
    SH_WRITE_PROBE_REASON="路径不合法：$dir"
    return 1
  }

  if [ ! -d "$abs" ]; then
    if ! mkdir -p "$abs" 2>/dev/null; then
      SH_WRITE_PROBE_REASON="目录不存在且无法创建：$abs（上级目录只读或权限不足）"
      return 1
    fi
  fi

  if info=$(live_mount_info "$abs" 2>/dev/null); then
    mp=${info%%|*}
    rest=${info#*|}
    fstype=${rest%%|*}
    opts=${rest#*|}
    case ",$opts," in
      *,ro,*)
        SH_WRITE_PROBE_REASON="位于只读挂载点：${mp}（文件系统 ${fstype}，挂载选项含 ro）"
        return 1
        ;;
    esac
  fi

  probe="$abs/.sh-write-probe.$$"
  if ! ( : >"$probe" ) 2>/dev/null; then
    SH_WRITE_PROBE_REASON=$(_live_probe_fail_reason "$abs" "$fstype" "$mp")
    return 1
  fi
  rm -f "$probe" 2>/dev/null
  return 0
}

# live_suggest_out → 可写候选目录（每行一个；不写任何提示到 stdout）
#   只从常见可写介质挑：/mnt/*、/media/*、/run/media/*，再加当前目录。
#   /tmp 与 /var/lib 永远不作为建议（重启/清理即丢）。
live_suggest_out() {
  local mf cand n=0
  mf=$(_live_mounts_file) || mf=''
  local -a cands=()
  if [ -n "$mf" ]; then
    while IFS= read -r cand; do
      [ -n "$cand" ] || continue
      cands+=("$cand")
    done <<EOF
$(awk '
  function unesc(s) {
    gsub(/\\040/, " ", s)
    gsub(/\\011/, "\t", s)
    gsub(/\\012/, " ", s)
    gsub(/\\134/, "\\", s)
    return s
  }
  $2 ~ /^\/(mnt|media|run\/media)\// { print unesc($2) }
' "$mf" 2>/dev/null)
EOF
  fi
  cands+=("$PWD")

  for cand in ${cands[@]+"${cands[@]}"}; do
    [ "$n" -ge 3 ] && break
    case "$cand" in
      /tmp | /tmp/* | /var/lib | /var/lib/*) continue ;;
    esac
    if live_media_writable "$cand"; then
      printf '%s\n' "${cand%/}/server-health-out"
      n=$((n + 1))
    fi
  done
  return 0
}

# live_resolve_out [requested] → 打印可用输出目录
#   0 = 成功（stdout 是可写绝对路径）；1 = 请求路径不可写；2 = 参数非法（拒绝的路径）
#   不可写时：中文原因 + 替代路径建议；**绝不静默退 /tmp 或 /var/lib**（设计红线）。
live_resolve_out() {
  local requested=${1:-${SH_OUT:-}} abs sug
  if [ -z "$requested" ]; then
    requested='./server-health-out'
  fi
  abs=$(_live_abs "$requested") || {
    log_err "输出目录不合法：$requested"
    return 2
  }

  case "$abs" in
    /)
      log_err "拒绝把输出写到根目录 /：证据会灌进系统盘根。请用 --out 指到工作目录或 U 盘上的新建目录。"
      return 2
      ;;
    /proc | /proc/* | /sys | /sys/* | /dev | /dev/*)
      log_err "拒绝把输出写到伪文件系统：$abs（/proc、/sys、/dev 不是可写存储）"
      return 2
      ;;
    /etc | /etc/* | /boot | /boot/* | /usr | /usr/* | /bin | /bin/* | /sbin | /sbin/* | \
      /lib | /lib/* | /lib64 | /lib64/* | /var/lib | /var/lib/*)
      log_err "拒绝把输出写到系统目录：$abs（/etc、/boot、/usr、/bin、/sbin、/lib、/lib64、/var/lib 属于目标系统盘；巡检严格只读，不往这里写）"
      return 2
      ;;
    # 可用性口径：工具装在 /opt、以 root 的 cwd（/root）直接跑默认路径都是常见现场，
    # 这三个位置**允许写但要让操作者知道"落在系统盘"**（重启/重装即丢，不是 U 盘）。
    /opt | /opt/* | /root | /root/* | /var | /var/*)
      log_warn "注意：输出目录在 $abs（系统盘而非 U 盘）：重装/清盘/清理会一并丢失，交付前请先拷到 U 盘"
      ;;
    /tmp | /tmp/*)
      log_warn "注意：输出目录在 $abs（/tmp 会在重启或清理时丢失；本工具只按你显式指定的路径写，不会把它当默认值）"
      ;;
  esac

  if ! live_media_writable "$abs"; then
    log_err "输出目录不可用：$SH_WRITE_PROBE_REASON"
    sug=$(live_suggest_out)
    if [ -n "$sug" ]; then
      log_warn "建议改用可写路径（--out <目录>）：$sug"
    else
      log_warn "未找到可写介质：请插好 U 盘后用 --out 指到其挂载点下的新建目录（例：--out /mnt/USB/server-health-out）"
    fi
    log_warn "本工具不会自动改写到 /tmp 或 /var/lib：那样证据会在重启或清理后丢失"
    return 1
  fi

  printf '%s\n' "$abs"
  return 0
}

# ---------------------------------------------------------------- 运行环境识别

# live_detect：识别 Live（U 盘/ISO 引导）还是已安装系统
#   强标记（Live 专有路径，存在即判 live）：/run/live、/lib/live/mount、/run/casper、
#     /run/initramfs/live、/run/archiso
#   弱标记（安装系统上也常有空目录/数据光盘，**单独不足以判 live**）：/cdrom、/rofs、/media/cdrom
#   根文件系统：squashfs / iso9660 / udf，或只读 overlay → live
#   判定顺序：强标记 → 根文件系统不是已安装系统 → 弱标记（仅在根也不是已安装系统时才判 live）。
#   已安装系统插一张 iso9660 数据光盘会让 /media/cdrom 只读挂载，那不是 Live。
#   注意：**输出目录不可写不再改 SH_MODE**（那是 live_resolve_out 的职责），
#   否则会把"已安装系统但目录只读"错标成 Live，报告里的 rootfs 结论就假了。
live_detect() {
  local marker weak weak_hit='' info mp rest fstype opts
  local rootfs_mp='' rootfs_fstype='' rootfs_opts='' rootfs_live=0
  SH_LIVE_MARKERS=''

  for marker in /run/live /lib/live/mount /run/casper /run/initramfs/live /run/archiso; do
    if [ -e "$SH_ROOT$marker" ]; then
      SH_LIVE_MARKERS="${SH_LIVE_MARKERS}${SH_LIVE_MARKERS:+ }$marker"
    fi
  done

  for weak in /cdrom /rofs /media/cdrom; do
    [ -e "$SH_ROOT$weak" ] || continue
    info=$(live_mount_info "$SH_ROOT$weak" 2>/dev/null) || continue
    mp=${info%%|*}
    rest=${info#*|}
    fstype=${rest%%|*}
    opts=${rest#*|}
    case "$fstype" in
      iso9660 | udf | squashfs)
        weak_hit="$weak（${fstype}）"
        break
        ;;
    esac
    case ",$opts," in
      *,ro,*)
        weak_hit="$weak（只读挂载 ${fstype}）"
        break
        ;;
    esac
  done

  if info=$(live_mount_info "${SH_ROOT:-}/" 2>/dev/null); then
    rootfs_mp=${info%%|*}
    rest=${info#*|}
    rootfs_fstype=${rest%%|*}
    rootfs_opts=${rest#*|}
    case "$rootfs_fstype" in
      squashfs | iso9660 | udf) rootfs_live=1 ;;
      overlay)
        case ",$rootfs_opts," in
          *,ro,*) rootfs_live=1 ;;
        esac
        ;;
    esac
  fi

  if [ -n "$SH_LIVE_MARKERS" ]; then
    SH_MODE=live
    SH_MODE_REASON="检测到 Live 运行标记：$SH_LIVE_MARKERS"
  elif [ "$rootfs_live" -eq 1 ]; then
    SH_MODE=live
    SH_MODE_REASON="根文件系统为 ${rootfs_fstype}（${rootfs_opts}），不是已安装系统${weak_hit:+；另有只读介质 $weak_hit}"
  elif [ -n "$weak_hit" ]; then
    # 弱标记只说明"有只读介质"，不能说明"这就是 Live"：已安装系统插一张数据光盘同样会命中。
    # 根是已安装系统 → 判 inband，并把"为什么不算 live"写进原因，避免报告里 rootfs 结论失真。
    SH_MODE=inband
    SH_MODE_REASON="根文件系统为 ${rootfs_fstype:-未知}（已安装系统），只读介质 ${weak_hit} 不构成 Live 运行环境"
  else
    SH_MODE=inband
    if [ -n "$rootfs_fstype" ]; then
      SH_MODE_REASON="未发现 Live 标记，根文件系统为 ${rootfs_fstype}（${rootfs_mp}）"
    else
      SH_MODE_REASON='未发现 Live 标记，也未读到根文件系统类型（按已安装系统处理）'
    fi
  fi

  export SH_MODE SH_MODE_REASON SH_LIVE_MARKERS
  log_info "运行环境：${SH_MODE}（${SH_MODE_REASON}）"
  return 0
}

# live_is_live：0 = Live
live_is_live() {
  [ "${SH_MODE:-inband}" = 'live' ]
}

# live_winpe_detect：Linux 侧够不到 WinPE 本体，只能按"WinPE 的目录结构/显式声明"判定
#   标记：$SH_ROOT/Windows/System32、$SH_ROOT/sources/boot.wim；或调用方显式给 SH_WINPE_HINT=1
#   产出 SH_WINPE=yes|no 与中文原因；恒返回 0
live_winpe_detect() {
  local m hit='' rc=''
  for m in /Windows/System32 /sources/boot.wim; do
    if [ -e "$SH_ROOT$m" ]; then
      hit="$m"
      break
    fi
  done
  case "${SH_WINPE_HINT:-}" in
    1 | yes | true) rc='调用方显式声明 SH_WINPE_HINT=1' ;;
  esac

  if [ -n "$hit" ]; then
    SH_WINPE=yes
    SH_WINPE_REASON="检测到 WinPE 目录结构：${hit}（WinPE 里没有 bash/lspci/dmidecode，带内采集不可用）"
  elif [ -n "$rc" ]; then
    SH_WINPE=yes
    SH_WINPE_REASON="$rc"
  else
    SH_WINPE=no
    SH_WINPE_REASON='未发现 WinPE 标记（按普通系统处理）'
  fi

  export SH_WINPE SH_WINPE_REASON
  return 0
}

# live_winpe_oob_only：0 = 本机是 WinPE，**只跑带外**（编排层据此跳过全部带内采集器）
#   非 WinPE 返回 1（不打印任何东西，保持编排层 `if live_winpe_oob_only; then ...` 干净）
live_winpe_oob_only() {
  live_winpe_detect
  if [ "$SH_WINPE" = 'yes' ]; then
    log_warn "本机判定为 WinPE：只做带外（BMC）采集，带内采集全部跳过。原因：${SH_WINPE_REASON}"
    return 0
  fi
  return 1
}

# ---------------------------------------------------------------- 采集前自检

# _live_tmp_file <名字> → 临时文件名（在 SH_TMP 下，不是产物目录）
_live_tmp_file() {
  local name=${1-} dir
  dir=${SH_TMP:-${TMPDIR:-/tmp}}
  mkdir -p "$dir" 2>/dev/null
  printf '%s\n' "$dir/$name"
}

# live_free_mb <dir> → 该目录所在文件系统剩余 MB；读不到返回 1
live_free_mb() {
  local dir=${1-} out rc avail abs
  if ! have df; then
    return 1
  fi
  abs=$(_live_abs "$dir") || return 1
  out=$(_live_tmp_file "live-df.$$.txt")
  run_cmd 10 "$out" df -Pk "$abs"
  rc=''
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  if [ "${rc:-1}" != 0 ]; then
    rm -f "$out" "$out.rc" 2>/dev/null
    return 1
  fi
  avail=$(awk 'NR > 1 { v = $4; gsub(/[^0-9]/, "", v); if (v != "") { print v; exit } }' "$out" 2>/dev/null)
  rm -f "$out" "$out.rc" 2>/dev/null
  if [ -z "$avail" ]; then
    return 1
  fi
  printf '%s\n' $((avail / 1024))
  return 0
}

SH_PRE_PASS=0
SH_PRE_WARN=0
SH_PRE_FAIL=0

_pre_pass() {
  SH_PRE_PASS=$((SH_PRE_PASS + 1))
  printf '[PASS] %s\n' "$*"
}

_pre_warn() {
  SH_PRE_WARN=$((SH_PRE_WARN + 1))
  printf '[WARN] %s\n' "$*"
}

_pre_fail() {
  SH_PRE_FAIL=$((SH_PRE_FAIL + 1))
  printf '[FAIL] %s\n' "$*"
}

# live_verify_pre [--profile X] [--out D] [--raw D] [--min-free-mb N]
#   逐项 PASS/WARN/FAIL + 中文原因；0=可继续 1=需中止（有 FAIL）2=参数错误
#   副作用：会创建输出目录与 RAW_DIR（后续采集本来也要建），不写任何证据。
live_verify_pre() {
  local profile=${SH_PROFILE:-generic-linux} out=${OUT_DIR:-} raw=${RAW_DIR:-} minfree=$SH_PRE_MIN_FREE_MB
  local out_abs='' raw_abs='' free_mb missing='' cmd gnu_awk=''

  while [ "$#" -gt 0 ]; do
    # 每个带值选项都必须先判 $# >= 2：`shift 2` 在 $#=1 时**不改变位置参数**，
    # 而 health.sh 没有 set -e，会让 while 永久成立（现场表现是"卡死、零输出、rc=124"）。
    case "${1-}" in
      --profile)
        if [ "$#" -lt 2 ]; then
          log_err '--profile 缺少参数值（例：--profile h620-g50）'
          return 2
        fi
        profile=$2
        shift 2
        ;;
      --out)
        if [ "$#" -lt 2 ]; then
          log_err '--out 缺少参数值（例：--out /mnt/USB/server-health-out）'
          return 2
        fi
        out=$2
        shift 2
        ;;
      --raw)
        if [ "$#" -lt 2 ]; then
          log_err '--raw 缺少参数值（例：--raw ./server-health-out/raw）'
          return 2
        fi
        raw=$2
        shift 2
        ;;
      --min-free-mb)
        if [ "$#" -lt 2 ]; then
          log_err '--min-free-mb 缺少参数值（例：--min-free-mb 200）'
          return 2
        fi
        minfree=$2
        shift 2
        ;;
      -h | --help)
        printf '用法：live_verify_pre [--profile X] [--out D] [--raw D] [--min-free-mb N]\n'
        return 0
        ;;
      *)
        log_err "live_verify_pre 未知参数：${1-}"
        return 2
        ;;
    esac
  done

  minfree=$(_live_uint "$minfree" 200)

  SH_PRE_PASS=0
  SH_PRE_WARN=0
  SH_PRE_FAIL=0

  printf '== 采集前自检（verify-pre）==\n'

  # 1) bash 版本
  if [ "${BASH_VERSINFO[0]:-0}" -ge 4 ]; then
    _pre_pass "bash ${BASH_VERSION}（要求 >= 4.0）"
  else
    _pre_fail "bash 版本过低：${BASH_VERSION:-未知}（要求 >= 4.0，Ubuntu 22.04/Kylin V10 自带版本都满足）"
  fi

  # 2) awk（要求 GNU awk）
  if ! have awk; then
    _pre_fail '缺少 awk：TSV/规则解析与全部统计都要用 awk（请安装 gawk，Ubuntu/Kylin 通常已自带）'
  else
    gnu_awk=$(awk --version 2>&1 | head -n 1 || true)
    case "$gnu_awk" in
      *GNU\ Awk* | *GNU\ awk*) _pre_pass "awk 为 ${gnu_awk}" ;;
      *) _pre_warn "awk 不是 GNU awk（当前：${gnu_awk:-未知}）；规则与 TSV 解析按 gawk 语义编写，建议安装 gawk" ;;
    esac
  fi

  # 3) 必需基础命令（缺任何一项都会让采集/打包降级或失败）
  for cmd in cat date mkdir rm mv cp find du wc tr sort head tail grep sed od mktemp dirname basename df; do
    if ! have "$cmd"; then
      missing="${missing}${missing:+ }$cmd"
    fi
  done
  if [ -n "$missing" ]; then
    _pre_fail "缺少必需命令：${missing}（属于 coreutils/findutils/grep/sed，装好后再采集）"
  else
    _pre_pass '必需基础命令齐全（coreutils/findutils/grep/sed）'
  fi

  # 4) 输出目录可写（探针实测，不静默退 /tmp）
  if [ -z "$out" ]; then
    out='./server-health-out'
  fi
  if out_abs=$(live_resolve_out "$out" 2>/dev/null); then
    _pre_pass "输出目录可写：${out_abs}"
    case "$out_abs" in
      /tmp/* | /var/lib/*)
        _pre_warn "输出目录在 ${out_abs}：重启或清理后证据会丢，建议指到 U 盘或工作目录"
        ;;
    esac
  else
    out_abs=$(_live_abs "$out" 2>/dev/null) || out_abs=$out
    _pre_fail "输出目录不可写：${SH_WRITE_PROBE_REASON:-未知原因}（请用 --out 指到可写目录，如 U 盘挂载点）"
  fi

  # 5) 磁盘剩余空间（raw 上限 200MB + 报告产物）
  if free_mb=$(live_free_mb "$out_abs" 2>/dev/null); then
    if [ "${free_mb:-0}" -lt "${minfree:-0}" ]; then
      _pre_fail "磁盘剩余 ${free_mb} MB，低于巡检所需的 ${minfree} MB（raw 上限 ${SH_RAW_LIMIT_MB} MB 加报告产物；请清理空间或换介质）"
    else
      _pre_pass "磁盘剩余 ${free_mb} MB（要求 >= ${minfree} MB）"
    fi
  else
    _pre_warn "读不到磁盘剩余空间（df 不可用或目录不可访问），跳过空间检查"
  fi

  # 6) Profile 可加载
  if [ -z "$profile" ]; then
    _pre_warn '未指定 Profile：编排层将退到默认 Profile（generic-linux）'
  elif declare -F profile_load >/dev/null 2>&1; then
    if profile_load "$profile" >/dev/null 2>&1; then
      _pre_pass "Profile 可加载：${profile}"
    else
      _pre_fail "Profile 无法加载：${profile}（在 ${SH_PKG_DIR}/profiles/ 下找不到或缺 [meta] 段）"
    fi
  elif [ -r "$SH_PKG_DIR/profiles/$profile.profile" ]; then
    _pre_pass "Profile 可加载：${profile}（${SH_PKG_DIR}/profiles/${profile}.profile）"
  else
    _pre_fail "Profile 无法加载：${profile}（${SH_PKG_DIR}/profiles/${profile}.profile 不存在）"
  fi

  # 7) RAW_DIR 可写
  if [ -z "$raw" ]; then
    raw="${out_abs%/}/raw"
  fi
  if live_media_writable "$raw"; then
    raw_abs=$(_live_abs "$raw")
    _pre_pass "原始证据目录可写：${raw_abs}"
  else
    _pre_fail "原始证据目录不可写：${SH_WRITE_PROBE_REASON:-未知原因}（用 --raw 或 RAW_DIR 指到可写目录）"
  fi

  printf -- '-- 自检汇总：PASS %s / WARN %s / FAIL %s --\n' "$SH_PRE_PASS" "$SH_PRE_WARN" "$SH_PRE_FAIL"
  if [ "$SH_PRE_FAIL" -gt 0 ]; then
    printf '自检结论：需中止（先补齐上面 %s 项 FAIL 再采集）\n' "$SH_PRE_FAIL"
    return 1
  fi
  printf '自检结论：可继续（WARN 项不阻塞采集，但报告里会注明）\n'
  return 0
}

# ---------------------------------------------------------------- raw 裁剪

# _live_file_kb <file> → 文件占用 KB
_live_file_kb() {
  local file=${1-} out rc kb=0
  if ! have du; then
    printf '0\n'
    return 0
  fi
  out=$(_live_tmp_file "live-du-file.$$.txt")
  run_cmd 10 "$out" du -k "$file"
  rc=''
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  if [ "${rc:-1}" = 0 ]; then
    kb=$(awk 'NR == 1 { print $1 + 0; exit }' "$out" 2>/dev/null)
  fi
  rm -f "$out" "$out.rc" 2>/dev/null
  printf '%s\n' "${kb:-0}"
}

# _live_dir_kb <dir> → 目录总占用 KB
_live_dir_kb() {
  local dir=${1-} out rc kb=0
  if ! have du; then
    printf '0\n'
    return 0
  fi
  out=$(_live_tmp_file "live-du-dir.$$.txt")
  run_cmd 30 "$out" du -sk "$dir"
  rc=''
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  if [ "${rc:-1}" = 0 ]; then
    kb=$(awk 'NR == 1 { print $1 + 0; exit }' "$out" 2>/dev/null)
  fi
  rm -f "$out" "$out.rc" 2>/dev/null
  printf '%s\n' "${kb:-0}"
}

# _live_critical_raws <文件> <列号> → 逐行打印该列引用的 raw 文件名（basename）
#   为什么不用"按分隔符 split"：证据列在现场可能是逗号/分号/中文顿号/竖线/空格混用，
#   少列一种分隔符就会漏保护（曾实测顿号分隔时前一个文件被裁）。这里改成**只认路径字符**：
#   把不在 [A-Za-z0-9._/-] 里的字符（含 :区间、顿号、空格、逗号）统统当分隔符，
#   再只保留带 "/" 的片段。路径字符集是 ASCII，不受 locale 影响（C locale 下也稳）。
_live_critical_raws() {
  local file=${1-} col=${2-7}
  [ -r "$file" ] || return 0
  SH_LIVE_CRIT_COL="$col" awk -F'\t' '
    BEGIN { col = ENVIRON["SH_LIVE_CRIT_COL"] + 0 }
    {
      cell = $col
      gsub(/[^A-Za-z0-9._\/-]+/, "\n", cell)
      n = split(cell, toks, "\n")
      for (i = 1; i <= n; i++) {
        t = toks[i]
        if (t == "" || index(t, "/") == 0) { continue }
        sub(/:[^:]*$/, "", t)
        sub(/^.*\//, "", t)
        if (t == "" || t == "." || t == "..") { continue }
        print t
      }
    }
  ' "$file" 2>/dev/null
}

# _live_critical_files <findings.tsv> → 打印被判定引用的 raw 文件名（basename）
#   证据列是第 7 列，可能一格多项，形如 `raw/x.txt:12-35、raw/y.txt:3`。
_live_critical_files() {
  local findings=${1-}
  _live_critical_raws "$findings" 7
}

# _live_critical_collect <产品目录> <findings 路径> → 全部关键证据文件名（去重）
#   两个来源都要护住：
#     1) findings 第 7 列（判定引用，报告会把这些 raw 打进对外包）；
#     2) facts/*.tsv 第 4 列（evidence，事实行也直接指向 raw，报告会引用）。
_live_critical_collect() {
  local out_dir=${1-} findings=${2-} f
  if [ -n "$findings" ] && [ -r "$findings" ]; then
    _live_critical_files "$findings"
  elif [ -r "$out_dir/findings.tsv" ]; then
    _live_critical_files "$out_dir/findings.tsv"
  fi
  for f in "$out_dir"/facts/*.tsv; do
    [ -r "$f" ] || continue
    _live_critical_raws "$f" 4
  done
}

# _live_in_list <name> <换行分隔清单>：0 = 命中
_live_in_list() {
  local needle=${1-} list=${2-} item
  [ -n "$list" ] || return 1
  while IFS= read -r item; do
    if [ "$item" = "$needle" ]; then
      return 0
    fi
  done <<<"$list"
  return 1
}

# _live_raw_candidates <raw> <critical 清单> → "<KB>\t<路径>"（按大小降序，跳过关键文件）
_live_raw_candidates() {
  local raw=${1-} critical=${2-} f base kb
  local -a rows=()
  while IFS= read -r -d '' f; do
    base=${f##*/}
    if _live_in_list "$base" "$critical"; then
      continue
    fi
    kb=$(_live_file_kb "$f")
    rows+=("${kb:-0}	$f")
  done < <(find "$raw" -type f -print0 2>/dev/null)
  if [ "${#rows[@]}" -eq 0 ]; then
    return 0
  fi
  printf '%s\n' "${rows[@]}" | sort -rn -k1,1
}

# _live_trim_one <file> <head> <tail>：把文件裁成 头 N 行 + 说明 1 行 + 尾 N 行
#   返回 0 = 已裁剪（SH_TRIM_BEFORE/AFTER 记录行数）；1 = 文件太小，不裁
_live_trim_one() {
  local file=${1-} headn=${2-} tailn=${3-} before tmp
  before=$(wc -l <"$file" 2>/dev/null | tr -d ' ')
  before=${before:-0}
  if [ "$before" -le $((headn + tailn + 1)) ]; then
    return 1
  fi
  tmp="$file.sh-trim.$$"
  {
    head -n "$headn" "$file"
    printf '[已裁剪：原 %s 行，仅保留头 %s 行与尾 %s 行；完整证据请回现场重新采集]\n' "$before" "$headn" "$tailn"
    tail -n "$tailn" "$file"
  } >"$tmp" 2>/dev/null
  if [ ! -s "$tmp" ]; then
    rm -f "$tmp" 2>/dev/null
    return 1
  fi
  mv -f "$tmp" "$file"
  SH_TRIM_BEFORE=$before
  SH_TRIM_AFTER=$(wc -l <"$file" 2>/dev/null | tr -d ' ')
  return 0
}

# live_trim_raw [raw_dir] [--limit-mb N] [--findings F] [--keep-lines N]
#   超过上限时按"非关键文件保留头尾各 N 行（默认 200）"裁剪；findings/facts 引用的关键文件一个字节都不动。
#   说明写在 raw/RAW-TRIM-NOTICE.txt 与 <run>/summary-raw-trim.txt（后者供 summary 侧拼接），
#   说明里的行数取**实际生效的** head/tail（--keep-lines 改过就写改过的值，不能写死 200）。
#   返回：0 = 已在上限内（含裁到上限内）；1 = 裁完仍超限（关键文件不能裁）；2 = 参数错误（含 raw 目录不存在）
live_trim_raw() {
  local raw=${RAW_DIR:-} limit=$SH_RAW_LIMIT_MB findings='' headn=$SH_TRIM_HEAD_LINES tailn=$SH_TRIM_TAIL_LINES
  local out_dir total_kb critical='' notice_body cand f kb before_kb after_kb trimmed=0 rc=0

  while [ "$#" -gt 0 ]; do
    # 同 live_verify_pre：带值选项必须先判 $# >= 2，否则 shift 2 空转会死循环
    case "${1-}" in
      --limit-mb)
        if [ "$#" -lt 2 ]; then
          log_err '--limit-mb 缺少参数值（例：--limit-mb 200）'
          return 2
        fi
        limit=$2
        shift 2
        ;;
      --findings)
        if [ "$#" -lt 2 ]; then
          log_err '--findings 缺少参数值（例：--findings <run>/findings.tsv）'
          return 2
        fi
        findings=$2
        shift 2
        ;;
      --keep-lines)
        if [ "$#" -lt 2 ]; then
          log_err '--keep-lines 缺少参数值（例：--keep-lines 200）'
          return 2
        fi
        headn=$2
        tailn=$2
        shift 2
        ;;
      -h | --help)
        printf '用法：live_trim_raw [raw_dir] [--limit-mb N] [--findings F] [--keep-lines N]\n'
        return 0
        ;;
      -*)
        log_err "live_trim_raw 未知参数：${1-}"
        return 2
        ;;
      *)
        raw=${1-}
        shift
        ;;
    esac
  done

  # 数值项一律校验：非数字回退 200（与 lib/report.sh 同口径），0 合法
  limit=$(_live_uint "$limit" 200)
  headn=$(_live_uint "$headn" 200)
  tailn=$(_live_uint "$tailn" 200)

  if [ -z "$raw" ]; then
    log_err 'live_trim_raw 需要 raw 目录（参数或 RAW_DIR）'
    return 2
  fi
  if [ ! -d "$raw" ]; then
    # 用 2（参数/环境错误）而不是 1：1 的语义是"裁完仍超限"，否则编排层会误报一条裁剪 WARN
    log_err "raw 目录不存在：${raw}（参数或 RAW_DIR 必须指向已存在的采集目录）"
    return 2
  fi
  out_dir=$(dirname "$raw")

  critical=$(_live_critical_collect "$out_dir" "$findings" | sed '/^$/d' | sort -u)

  total_kb=$(_live_dir_kb "$raw")
  total_kb=${total_kb:-0}

  if [ "$total_kb" -le $((limit * 1024)) ]; then
    log_info "raw 总量 ${total_kb} KB 未超过上限 ${limit} MB，无需裁剪"
    return 0
  fi

  notice_body=$(_live_tmp_file "live-raw-trim.$$.txt")
  : >"$notice_body"
  log_info "raw 总量 ${total_kb} KB 超过上限 ${limit} MB，开始裁剪（非关键文件保留头尾各 ${headn}/${tailn} 行）"

  cand=$(_live_raw_candidates "$raw" "$critical")
  if [ -n "$cand" ]; then
    while IFS=$'\t' read -r kb f; do
      [ -n "${f:-}" ] || continue
      if [ "$total_kb" -le $((limit * 1024)) ]; then
        break
      fi
      before_kb=${kb:-0}
      if ! _live_trim_one "$f" "$headn" "$tailn"; then
        continue
      fi
      after_kb=$(_live_file_kb "$f")
      total_kb=$((total_kb - before_kb + after_kb))
      trimmed=$((trimmed + 1))
      printf '  - %s：%s 行 → %s 行（%s KB → %s KB）\n' \
        "${f#"$raw"/}" "$SH_TRIM_BEFORE" "$SH_TRIM_AFTER" "$before_kb" "${after_kb:-0}" >>"$notice_body"
    done <<<"$cand"
  fi

  if [ "$total_kb" -gt $((limit * 1024)) ]; then
    rc=1
    log_warn "裁剪后 raw 仍有 ${total_kb} KB，超过上限 ${limit} MB（findings 引用的关键证据不裁，需靠清理非证据文件或分段归档）"
  else
    log_info "裁剪完成：改写 ${trimmed} 个文件，raw 现为 ${total_kb} KB（上限 ${limit} MB）"
  fi

  _live_write_trim_notice "$raw" "$out_dir" "$limit" "$total_kb" "$trimmed" "$critical" "$notice_body" "$rc" \
    "$headn" "$tailn"
  rm -f "$notice_body" 2>/dev/null
  return "$rc"
}

# _live_trim_notice_text <limit> <total_kb> <trimmed> <critical> <明细文件> <rc> <headn> <tailn>
#   打印一份中文裁剪说明（供 raw/ 与 summary 侧两处各写一次，内容完全相同）
#   headn/tailn 由调用方传入**实际生效值**（--keep-lines 改过就写改过的值，不能写死 200）。
_live_trim_notice_text() {
  local limit=${1-} total_kb=${2-} trimmed=${3-} critical=${4-} body=${5-} rc=${6-} mb f
  local headn=${7-200} tailn=${8-200}
  mb=$(awk -v k="${total_kb:-0}" 'BEGIN { printf "%.1f", k / 1024 }')

  printf '== 原始证据裁剪说明 ==\n'
  printf '生成时间：%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z 2>/dev/null)"
  printf '原因：raw/ 总量超过上限 %s MB\n' "$limit"
  printf '规则：非关键文件保留头尾各 %s / %s 行，中间以「[已裁剪]」标记；findings 与 facts 引用的关键证据不裁。\n' \
    "$headn" "$tailn"
  printf '本次裁剪 %s 个文件：\n' "$trimmed"
  if [ -s "${body:-}" ]; then
    cat "$body"
  else
    printf '  （无）\n'
  fi
  if [ -n "$critical" ]; then
    printf '未裁剪的关键证据（findings / facts 引用，保留完整内容）：\n'
    while IFS= read -r f; do
      [ -n "$f" ] && printf '  - %s\n' "$f"
    done <<<"$critical"
  fi
  printf '裁剪后 raw 总量：%s MB（上限 %s MB）\n' "$mb" "$limit"
  if [ "${rc:-0}" -ne 0 ]; then
    printf '注意：裁剪后仍超过上限（关键证据不能裁），完整性优先，需人工决定是否分段归档。\n'
  fi
}

# _live_write_trim_notice <raw> <out_dir> <limit> <total_kb> <trimmed> <critical> <明细文件> <rc> <headn> <tailn>
#   写两份同样的中文说明：raw/ 内随包走，<run>/ 侧供 summary 拼接。
_live_write_trim_notice() {
  local raw=${1-} out_dir=${2-} limit=${3-} total_kb=${4-} trimmed=${5-} critical=${6-} body=${7-} rc=${8-}
  local headn=${9-200} tailn=${10-200}
  local notice_raw="$raw/RAW-TRIM-NOTICE.txt" notice_sum="$out_dir/summary-raw-trim.txt"

  if ! _live_trim_notice_text "$limit" "$total_kb" "$trimmed" "$critical" "$body" "$rc" "$headn" "$tailn" >"$notice_raw" 2>/dev/null; then
    log_warn "无法写裁剪说明：$notice_raw（raw 目录不可写？）"
  fi
  if ! _live_trim_notice_text "$limit" "$total_kb" "$trimmed" "$critical" "$body" "$rc" "$headn" "$tailn" >"$notice_sum" 2>/dev/null; then
    log_warn "无法写裁剪说明：$notice_sum（编排层可改用 raw/RAW-TRIM-NOTICE.txt）"
  fi
  log_info "裁剪说明已写：${notice_raw}（summary 侧：${notice_sum}）"
}

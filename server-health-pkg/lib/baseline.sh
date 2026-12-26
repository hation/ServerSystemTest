#!/usr/bin/env bash
# 基线保存与前后差异对比（设计 §7.4 / 计划 Task 9）
#
# 契约（Task 10 的 cmd_snapshot / cmd_diff 直接调用）：
#   baseline_dir_resolve <out_dir>          → stdout 输出第一个可写的基线目录（绝对路径）
#       优先级：BASELINE_DIR > <out_dir>/_baseline > <pkg>/../server-health-baseline >
#               ./server-health-baseline；全不可写 → 返回 1 并在 stderr 列清尝试过的目录
#   baseline_save <health.json> <dir>       → 复制到 <dir>/<machine_id>/<ts>.json，stdout 输出保存路径
#   baseline_latest <dir> <machine_id>      → stdout 输出该机最新基线路径；没有 → 返回 1
#   baseline_diff <base.json> <target.json> → stdout 输出中文文本 diff；文件不可读 → 返回 1
#
# 说明与副作用：
# - `--baseline-dir` 的取值直接写进 BASELINE_DIR（与环境变量同名），所以上面前两级是同一个变量。
# - 可写性用**探针文件**实测（mkdir + 建临时文件再删），不用 `[ -w ]`：以 root 运行时 `-w` 恒真，
#   会把只读挂载点误判成可写。**不允许降级到 /tmp**：重装会清掉 /tmp，基线等于没存。
# - baseline_save 只在 <dir> 下建子目录并复制一份文件，不改源 health.json；时间戳用
#   `%Y%m%dT%H%M%S`（文件名安全，不用 ts_now 的冒号），同秒重名追加 `-1`、`-2`。
# - machine_id 取 health.json 的 run.machine_id；取不到记 `unknown` 并 log_warn。进目录名前按
#   `[A-Za-z0-9._-]` 白名单归一化（SN / 占位串可能带空格、斜杠）。
# - baseline_diff 纯读：只额外用 mktemp 建一个临时目录放归一化中间文件，结束即删。JSON 解析
#   全部手写 awk（不引 jq / python / yq）：整份文件压平后按出现顺序取 `"id"`+`"status"` 配对，
#   metrics 按 5 个已知分组（temps/fans/counters/smart/dmesg）取 `"key": 数值`。
#   findings 与 metrics 的**比较口径**见 baseline_diff 上方注释。

# _baseline_dir_writable <dir>：建目录 + 探针文件实测，0 = 可写
_baseline_dir_writable() {
  local d=${1-}
  if [ -z "$d" ]; then
    return 1
  fi
  mkdir -p "$d" 2>/dev/null || return 1
  local probe="$d/.sh-write-probe.$$"
  if ! ( : >"$probe" ) 2>/dev/null; then
    return 1
  fi
  rm -f "$probe" 2>/dev/null
  return 0
}

# _baseline_safe_name <str>：目录名归一化，只留 [A-Za-z0-9._-]，其余压成 _
_baseline_safe_name() {
  local s=${1-}
  s=${s//[^A-Za-z0-9._-]/_}
  case "$s" in
    '' | '.' | '..') s='unknown' ;;
  esac
  printf '%s' "$s"
}

# _baseline_machine_id <health.json>：取 run.machine_id（取不到输出空串，返回 0）
_baseline_machine_id() {
  awk '
    BEGIN { RS = "\001" }
    {
      t = $0
      gsub(/[\r\n\t]+/, " ", t)
      if (match(t, /"machine_id"[ ]*:[ ]*"[^"]*"/)) {
        s = substr(t, RSTART, RLENGTH)
        sub(/^"[^"]*"[ ]*:[ ]*"/, "", s)
        sub(/"$/, "", s)
        printf "%s", s
      }
    }
  ' "$1"
}

# _baseline_extract <health.json>：把 health.json 归一化成行式记录（供 baseline_diff 比较）
#   F<TAB>id<TAB>status      findings
#   M<TAB>group<TAB>key<TAB>value    metrics（只认 temps/fans/counters/smart/dmesg）
#   E<TAB>field<TAB>value     env 版本字段
#   U<TAB>id                 findings 不成对（id 没有配对的 status）→ baseline_diff 整份判不可解析
# 整份文件当一条记录（RS=\001）后压平空白，这样多行缩进写法和单行紧凑写法都能解析。
_baseline_extract() {
  awk '
    BEGIN { RS = "\001"; GROUPS = "temps fans counters smart dmesg" }
    {
      text = $0
      gsub(/[\r\n\t]+/, " ", text)

      # env 版本字段（key 自带引号，避免 "id" 误吃 "id_quality" 这类前缀）
      n = split("model serial bios bmc os kernel arch secure_boot", ev, " ")
      for (i = 1; i <= n; i++) {
        re = "\"" ev[i] "\"[ ]*:[ ]*\"[^\"]*\""
        if (match(text, re)) {
          seg = substr(text, RSTART, RLENGTH)
          sub(/^"[^"]*"[ ]*:[ ]*"/, "", seg)
          sub(/"$/, "", seg)
          printf "E\t%s\t%s\n", ev[i], seg
        }
      }

      # findings：按出现顺序把 "id" 与紧随其后的 "status" 配对；
      # run.collectors 里没有 id 的 status 会被自动丢掉。
      # 成对性保护：一条 finding 必须 `id` + `status` 成对出现，否则说明压平后的文本里有伪造/截断的
      # 片段（例如 finding 正文里混进 `"status":`），配对照样会错位 —— 这时输出 U 行，让调用方整份判
      # 不可解析，而不是给出错误的 diff。
      cur = ""
      s = text
      fre = "\"(id|status)\"[ ]*:[ ]*\"[^\"]*\""
      while (match(s, fre)) {
        seg = substr(s, RSTART, RLENGTH)
        s = substr(s, RSTART + RLENGTH)
        k = seg
        sub(/^"/, "", k)
        sub(/".*$/, "", k)
        v = seg
        sub(/^"[^"]*"[ ]*:[ ]*"/, "", v)
        sub(/"$/, "", v)
        if (k == "id") {
          if (cur != "") printf "U\t%s\n", cur
          cur = v
        } else if (cur != "") {
          printf "F\t%s\t%s\n", cur, v
          cur = ""
        }
      }
      if (cur != "") printf "U\t%s\n", cur

      # metrics：先定位分组对象，再按深度感知切逗号取 "key": value
      m = split(GROUPS, gs, " ")
      for (i = 1; i <= m; i++) {
        gre = "\"" gs[i] "\"[ ]*:[ ]*\\{"
        if (!match(text, gre)) continue
        rest = substr(text, RSTART + RLENGTH)
        depth = 1; end = 0
        for (j = 1; j <= length(rest); j++) {
          ch = substr(rest, j, 1)
          if (ch == "{" || ch == "[") depth++
          else if (ch == "}" || ch == "]") { depth--; if (depth == 0) { end = j; break } }
        }
        if (!end) end = length(rest) + 1
        body = substr(rest, 1, end - 1)

        cnt = 0; buf = ""; d = 0
        for (j = 1; j <= length(body); j++) {
          ch = substr(body, j, 1)
          if (ch == "{" || ch == "[") { d++; buf = buf ch; continue }
          if (ch == "}" || ch == "]") { d--; buf = buf ch; continue }
          if (ch == "," && d == 0) { cnt++; part[cnt] = buf; buf = ""; continue }
          buf = buf ch
        }
        if (buf != "") { cnt++; part[cnt] = buf }

        for (j = 1; j <= cnt; j++) {
          p = part[j]
          if (p !~ /^[ ]*"[^"]*"[ ]*:/) continue
          kk = p
          sub(/^[ ]*"/, "", kk)
          sub(/".*$/, "", kk)
          vv = p
          sub(/^[ ]*"[^"]*"[ ]*:[ ]*/, "", vv)
          sub(/[ ]+$/, "", vv)
          if (vv ~ /^"/) {
            sub(/^"/, "", vv)
            sub(/"$/, "", vv)
          } else if (vv ~ /^[{[]/) {
            continue
          }
          printf "M\t%s\t%s\t%s\n", gs[i], kk, vv
        }
        for (j = cnt; j >= 1; j--) delete part[j]
      }
    }
  ' "$1"
}

# baseline_dir_resolve <out_dir>：取第一个可写的基线目录，stdout 输出绝对路径
baseline_dir_resolve() {
  local out_dir=${1-}
  local pkg=${SH_PKG_DIR:-}
  local candidates=()
  local d

  if [ -n "${BASELINE_DIR:-}" ]; then
    candidates+=("$BASELINE_DIR")
  fi
  if [ -n "$out_dir" ]; then
    candidates+=("$out_dir/_baseline")
  fi
  if [ -n "$pkg" ]; then
    candidates+=("$pkg/../server-health-baseline")
  fi
  candidates+=("./server-health-baseline")

  local tried=''
  for d in "${candidates[@]}"; do
    if _baseline_dir_writable "$d"; then
      (cd "$d" && pwd)
      return 0
    fi
    tried="$tried  $d"$'\n'
  done

  log_err "找不到可写的基线目录（不会降级到 /tmp，请用 --baseline-dir 指定可写目录）"
  printf '尝试过的目录：\n%s' "$tried" >&2
  return 1
}

# baseline_save <health.json> <dir>：落到 <dir>/<machine_id>/<ts>.json，stdout 输出保存路径
baseline_save() {
  local src=${1-}
  local dir=${2-}

  if [ -z "$src" ] || [ ! -r "$src" ] || [ -d "$src" ]; then
    log_err "基线源文件不可读: ${src:-<空>}"
    return 1
  fi
  if [ -z "$dir" ]; then
    log_err "baseline_save 需要基线目录（先跑 baseline_dir_resolve）"
    return 1
  fi

  local mid
  mid=$(_baseline_machine_id "$src")
  if [ -z "$mid" ]; then
    log_warn "health.json 里没有可用的 machine_id，基线目录退化为 unknown"
    mid='unknown'
  fi
  mid=$(_baseline_safe_name "$mid")

  local target_dir="$dir/$mid"
  if ! mkdir -p "$target_dir"; then
    log_err "无法创建基线目录: $target_dir"
    return 1
  fi

  local ts
  ts=$(date +%Y%m%dT%H%M%S)
  local dest="$target_dir/$ts.json"
  local n=1
  while [ -e "$dest" ]; do
    dest="$target_dir/$ts-$n.json"
    n=$((n + 1))
  done

  if ! cp "$src" "$dest"; then
    log_err "基线复制失败: $src → $dest"
    return 1
  fi

  printf '%s\n' "$dest"
}

# baseline_latest <dir> <machine_id>：按文件名时间戳取最新一份；没有 → 返回 1
baseline_latest() {
  local dir=${1-}
  local mid=${2-}
  if [ -z "$dir" ] || [ -z "$mid" ]; then
    return 1
  fi
  mid=$(_baseline_safe_name "$mid")
  local md="$dir/$mid"
  if [ ! -d "$md" ]; then
    return 1
  fi
  local latest
  latest=$(find "$md" -maxdepth 1 -type f -name '*.json' -print 2>/dev/null | sort | tail -n 1)
  if [ -z "$latest" ]; then
    return 1
  fi
  printf '%s\n' "$latest"
}

# baseline_diff <base.json> <target.json>：stdout 输出中文文本 diff
#
# 比较口径（设计 §7.4）：只比归一化项，不整段文本对比。
#   findings：id → status。状态优劣序 FAIL(4) > WARN(3) > PASS(2) > INFO(1) > SKIP(0)，
#             target 更差（含 PASS/INFO 退成 SKIP：失去判定）算 `退化`，更好算 `改善`；
#             只在一侧出现的算 `新增` / `消失`。
#   metrics：数值变化，温度记 `温度上升/温度下降`，风扇记 `转速上升/下降`，
#            计数器/SMART 记 `计数上升/下降`，dmesg 签名记 `次数上升/下降`。
#   env：机型/序列号/BMC/BIOS/OS/内核/架构/SecureBoot 的版本变化。
# 结论行只统计会拉低现场判定的事项：判定退化 + 新增 FAIL/WARN + 温度上升；
# 风扇转速上升、计数下降等只记录不算退化。退出码只看能否完成比较（0 成功 / 1 不可读）。
baseline_diff() {
  local base=${1-}
  local target=${2-}

  if [ -z "$base" ] || [ ! -r "$base" ] || [ -d "$base" ]; then
    log_err "基线文件不可读: ${base:-<空>}"
    return 1
  fi
  if [ -z "$target" ] || [ ! -r "$target" ] || [ -d "$target" ]; then
    log_err "目标文件不可读: ${target:-<空>}"
    return 1
  fi

  local tmpd
  tmpd=$(mktemp -d "${TMPDIR:-/tmp}/sh-baseline.XXXXXX") || {
    log_err "无法创建临时目录用于基线比较"
    return 1
  }

  _baseline_extract "$base" >"$tmpd/base.tsv"
  _baseline_extract "$target" >"$tmpd/target.tsv"

  # findings 成对性保护（M7）：有 U 行说明"id 有、status 没有"或反之，压平配对会错配，
  # 整份判不可解析，绝不拿错配结果去报"退化/改善"。
  if awk -F'\t' '$1 == "U" { f = 1 } END { exit(f ? 0 : 1) }' "$tmpd/base.tsv" "$tmpd/target.tsv"; then
    log_err "health.json 的 findings 段落不可解析：id 与 status 不成对（疑似字段被截断或正文混进 status 片段），已停止比较"
    rm -rf "$tmpd"
    return 1
  fi

  printf '== 基线差异 ==\n基线: %s\n本次: %s\n' "$base" "$target"

  awk -F'\t' '
    function rank(s) {
      if (s == "FAIL") return 4
      if (s == "WARN") return 3
      if (s == "PASS") return 2
      if (s == "INFO") return 1
      if (s == "SKIP") return 0
      return 1
    }
    function upword(g) {
      if (g == "temps") return "温度上升"
      if (g == "fans") return "转速上升"
      if (g == "dmesg") return "次数上升"
      return "计数上升"
    }
    function dnword(g) {
      if (g == "temps") return "温度下降"
      if (g == "fans") return "转速下降"
      if (g == "dmesg") return "次数下降"
      return "计数下降"
    }
    function label(k) {
      if (k == "model") return "机型"
      if (k == "serial") return "序列号"
      if (k == "bios") return "BIOS"
      if (k == "bmc") return "BMC"
      if (k == "os") return "操作系统"
      if (k == "kernel") return "内核"
      if (k == "arch") return "架构"
      if (k == "secure_boot") return "SecureBoot"
      return k
    }
    FNR == NR {
      if ($1 == "F") {
        bstat[$2] = $3
        if (!($2 in bseen)) { bseen[$2] = 1; bid[++bn] = $2 }
      } else if ($1 == "M") {
        mbk = $2 SUBSEP $3
        bm[mbk] = $4
        if (!(mbk in bmseen)) { bmseen[mbk] = 1; bmk[++bmn] = mbk }
      } else if ($1 == "E") {
        if (!($2 in beenvseen)) { beenvseen[$2] = 1; benvorder[++ben] = $2 }
        beenv[$2] = $3
      }
      next
    }
    {
      if ($1 == "F") {
        tstat[$2] = $3
        if (!($2 in tseen)) { tseen[$2] = 1; tid[++tn] = $2 }
      } else if ($1 == "M") {
        mtk = $2 SUBSEP $3
        tm[mtk] = $4
        if (!(mtk in tmseen)) { tmseen[mtk] = 1; tmk[++tmn] = mtk }
      } else if ($1 == "E") {
        if (!($2 in tenvseen)) { tenvseen[$2] = 1; tenvorder[++ten] = $2 }
        tenv[$2] = $3
      }
    }
    END {
      regress = 0

      print "-- 判定变化 --"
      fchg = 0
      for (i = 1; i <= tn; i++) {
        id = tid[i]
        s = tstat[id]
        if (!(id in bstat)) {
          printf "新增：%s %s\n", id, s
          fchg++
          if (s == "FAIL" || s == "WARN") regress++
        } else if (bstat[id] != s) {
          if (rank(s) > rank(bstat[id])) {
            printf "退化：%s %s → %s\n", id, bstat[id], s
            regress++
          } else {
            printf "改善：%s %s → %s\n", id, bstat[id], s
          }
          fchg++
        }
      }
      for (i = 1; i <= bn; i++) {
        id = bid[i]
        if (!(id in tstat)) { printf "消失：%s %s\n", id, bstat[id]; fchg++ }
      }
      if (fchg == 0) print "（无）"

      print "-- 指标变化 --"
      mchg = 0
      for (i = 1; i <= tmn; i++) {
        k = tmk[i]
        split(k, a, SUBSEP)
        grp = a[1]; key = a[2]
        if (!(k in bm)) {
          printf "指标新增：%s/%s %s\n", grp, key, tm[k]
          mchg++
          continue
        }
        if (bm[k] == tm[k]) continue
        if (bm[k] ~ /^-?[0-9]+(\.[0-9]+)?$/ && tm[k] ~ /^-?[0-9]+(\.[0-9]+)?$/) {
          if (tm[k] + 0 > bm[k] + 0) {
            printf "%s：%s %s → %s\n", upword(grp), key, bm[k], tm[k]
            if (grp == "temps") regress++
          } else {
            printf "%s：%s %s → %s\n", dnword(grp), key, bm[k], tm[k]
          }
        } else {
          printf "指标变更：%s/%s %s → %s\n", grp, key, bm[k], tm[k]
        }
        mchg++
      }
      for (i = 1; i <= bmn; i++) {
        k = bmk[i]
        if (!(k in tm)) {
          split(k, a, SUBSEP)
          printf "指标消失：%s/%s %s\n", a[1], a[2], bm[k]
          mchg++
        }
      }
      if (mchg == 0) print "（无）"

      print "-- 版本变化 --"
      echg = 0
      for (i = 1; i <= ten; i++) {
        fld = tenvorder[i]
        if (!(fld in beenv)) { printf "版本新增：%s %s\n", label(fld), tenv[fld]; echg++; continue }
        if (beenv[fld] != tenv[fld]) {
          printf "变更：%s %s → %s\n", label(fld), beenv[fld], tenv[fld]
          echg++
        }
      }
      for (i = 1; i <= ben; i++) {
        fld = benvorder[i]
        if (!(fld in tenv)) { printf "版本消失：%s %s\n", label(fld), beenv[fld]; echg++ }
      }
      if (echg == 0) print "（无）"

      print "-- 结论 --"
      if (regress == 0) {
        print "无退化（判定与指标均未变差）"
      } else {
        printf "检测到 %d 项退化\n", regress
      }
    }
  ' "$tmpd/base.tsv" "$tmpd/target.tsv"

  rm -rf "$tmpd"
  return 0
}

#!/usr/bin/env bash
# Profile 加载与查询（设计 §4.4：INI 风格 key = value，列表用 | 分隔，不引 YAML 解析器）
#
# 契约（Task 2 冻结）：
#   profile_load <name>                    → 0/1；导出 PROFILE_NAME / PROFILE_FILE
#   profile_get <section> <key> [default]  → 打印值（缺失打印 default），返回 0/1
#   profile_expected_pci                   → 每行 `id|count|driver|role`（空字段保留占位，不省略分隔符）
#   profile_threshold <key> <default>      → 数字（缺失回退 default）
#   profile_ignored <text>                 → 0 表示命中 [ignore] 列表（子串 + * 通配同时生效）
#   profile_verified                       → yes|no（[meta] verified，默认 no）
#   profile_kernel_lock_mode               → base|exact|off（[target] kernel_lock，默认 base）
#
# 期望值分级（本任务只提供查询，判定由规则层 Task 7 执行）：
#   [meta]   verified = yes|no            该机型的期望值是否已在真机核对（默认 no）。
#                                         未 verified 时"资产/固件比对""PCI 期望数量比对"最高只能 WARN。
#   [target] kernel_lock = base|exact|off 内核校验精度（默认 base）：
#                                         base  = 只比 X.Y.Z 基础版本，-N-xxx 补丁号差异 → WARN
#                                         exact = 逐字比较，不一致 → 允许 FAIL
#                                         off   = 不校验
#                                         兼容旧值：yes→base、no→off，其它未知值按 base。
#
# 解析规则：`#` 开头为注释、空行忽略、`[section]` 段名固定；值原样取 `=` 右侧并去首尾空白。
# <name> 不带 `.profile` 后缀；也接受显式文件路径（便于现场临时 Profile）。

PROFILE_NAME=''
PROFILE_FILE=''

# _profile_trim <str> → 去掉首尾空白与尾部 CR
_profile_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _profile_section <section-filter> <mode>：按段输出
#   mode=kv   → 每行 `key\tvalue`（保留原值）
#   mode=vals → 每行一个 value（非空）
_profile_section() {
  local want=${1-} mode=${2-kv}
  awk -v want="$want" -v mode="$mode" '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*\[/ {
      cur = $0
      sub(/^[[:space:]]*\[/, "", cur)
      sub(/\][[:space:]]*$/, "", cur)
      gsub(/[[:space:]]/, "", cur)
      next
    }
    {
      eq = index($0, "=")
      if (eq == 0) { next }
      k = substr($0, 1, eq - 1)
      v = substr($0, eq + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
      if (cur != want) { next }
      if (mode == "vals") {
        if (v != "") { print v }
      } else {
        print k "\t" v
      }
    }
  ' "$PROFILE_FILE"
}

# profile_load <name>
profile_load() {
  local name=${1-} file=''
  if [ -z "$name" ]; then
    log_err "profile_load 需要 Profile 名（不带 .profile 后缀）"
    return 1
  fi
  if [ -r "$SH_PKG_DIR/profiles/$name.profile" ]; then
    file="$SH_PKG_DIR/profiles/$name.profile"
  elif [ -r "$SH_PKG_DIR/profiles/$name" ]; then
    file="$SH_PKG_DIR/profiles/$name"
  elif [ -r "$name" ]; then
    file="$name"
  else
    log_err "Profile 不存在: $name（查找 $SH_PKG_DIR/profiles/）"
    return 1
  fi

  PROFILE_FILE=$file
  if ! grep -q '^[[:space:]]*\[meta\]' "$file"; then
    log_err "Profile 缺少 [meta] 段: $file"
    PROFILE_FILE=''
    return 1
  fi
  PROFILE_NAME=$(profile_get meta name "$name")
  export PROFILE_NAME PROFILE_FILE
  return 0
}

# profile_get <section> <key> [default]
profile_get() {
  local section=${1-} key=${2-} default=${3-} out rc
  if [ -z "${PROFILE_FILE:-}" ] || [ ! -r "$PROFILE_FILE" ]; then
    printf '%s\n' "$default"
    return 1
  fi
  out=$(_profile_section "$section" kv | awk -F'\t' -v k="$key" '$1 == k { print $2; found = 1; exit }
                                                             END { exit(found ? 0 : 1) }')
  rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '%s\n' "$default"
    return 1
  fi
  printf '%s\n' "$out"
  return 0
}

# profile_expected_pci：输出格式固定 `id|count|driver|role`，空字段保留占位
profile_expected_pci() {
  local raw
  if [ -z "${PROFILE_FILE:-}" ] || [ ! -r "$PROFILE_FILE" ]; then
    return 1
  fi
  raw=$(_profile_section expected_pci kv)
  if [ -z "$raw" ]; then
    return 0
  fi
  awk -F'\t' '
    {
      v = $2
      n = split(v, a, "\\|")
      for (i = 1; i <= 4; i++) {
        f[i] = (i <= n) ? a[i] : ""
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", f[i])
      }
      print f[1] "|" f[2] "|" f[3] "|" f[4]
    }
  ' <<<"$raw"
}

# profile_threshold <key> <default>
profile_threshold() {
  local key=${1-} default=${2-}
  profile_get thresholds "$key" "$default"
}

# profile_ignored <text>：命中 [ignore] 任一条即返回 0
#   子串匹配与 `*` 通配同时生效（pattern 不带引号进 case，通配符才有效；
#   例：`warning: file /usr/lib/systemd/system/*: No such file` 可命中带时间戳前缀的 journalctl 行）。
profile_ignored() {
  local text=${1-} pattern
  if [ -z "${PROFILE_FILE:-}" ] || [ ! -r "$PROFILE_FILE" ] || [ -z "$text" ]; then
    return 1
  fi
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254 # 故意不加引号：Profile 里的 * 必须当通配符
    case "$text" in
      *$pattern*) return 0 ;;
    esac
  done <<<"$(_profile_section ignore vals)"
  return 1
}

# profile_verified：该 Profile 的期望值是否已在真机核对（yes|no，默认 no）
#   未 verified 时规则层把"期望比对不符"降级为 WARN，避免估算值造成假 FAIL。
profile_verified() {
  local v
  v=$(profile_get meta verified no)
  v=$(_profile_trim "$v")
  case "${v,,}" in
    yes | y | true) printf 'yes\n' ;;
    *) printf 'no\n' ;;
  esac
}

# profile_kernel_lock_mode：内核校验精度（base|exact|off，默认 base）
#   base  = 只比较 X.Y.Z 基础版本，补丁号（-N-xxx）差异由规则层判 WARN
#   exact = 逐字比较，不一致允许 FAIL；off = 不校验
#   兼容旧写法：yes→base、no→off；未知值按 base（宁可 WARN，不误 FAIL）。
profile_kernel_lock_mode() {
  local v
  v=$(profile_get target kernel_lock base)
  v=$(_profile_trim "$v")
  case "${v,,}" in
    base | exact | off) printf '%s\n' "${v,,}" ;;
    yes | on | true) printf 'base\n' ;;
    no | off) printf 'off\n' ;;
    *) printf 'base\n' ;;
  esac
}

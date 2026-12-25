#!/usr/bin/env bash
# server-health fact 契约实现（设计 §4.1）
#
# facts/<domain>.tsv 每行 5 列，\t 分隔：
#   <key>	<value>	<source>	<evidence_file>:<line_range>	<raw_excerpt>
#
# 契约（后续 14 个任务的采集器/规则引擎都按这里来，改动需评审）：
# - key 小写 + 点分层级，同一 key 允许多行（多网口/多盘/多传感器）。
# - key 字符集限 `[A-Za-z0-9._:-]`，**不允许 `*` 与 `?`**：通配只属于 fact_count 的
#   pattern 参数，采集器写进来的 key 必须是一条确定的事实。含其它字符直接拒绝写入。
#   domain 字符集限 `[A-Za-z0-9_-]`（domain 会拼进文件名，必须掐死路径分隔符）。
# - evidence 必填且非空：空证据的 fact 无法回溯，直接拒绝写入。
# - 写入前把 key/value/evidence/excerpt 里的制表符、换行、回车压成空格，保证列数恒为 5。
#
# source 取值域（白名单，非法值拒绝写入）：
#   in-band / oob-ipmi / redfish / os / vendor-cli / manual
# 取值优先级（裁定）：fact_add 第 6 个参数 > 环境变量 SH_FACT_SOURCE > 默认 in-band。
#   1) 绝大多数采集器什么都不用做，默认就是 in-band；
#   2) 带外/厂商 CLI 采集器**推荐**用作用域助手，避免粘性全局态串味：
#        with_fact_source redfish collect_bmc_redfish      # 期间写 redfish，函数返回后自动复位
#   3) 也可以 `export SH_FACT_SOURCE=redfish`，但**必须在采集器入口显式复位**
#      （不起子 shell 时会一直生效，后续 in-band 采集器会被错标）：
#        export SH_FACT_SOURCE=redfish; collect_bmc_redfish; fact_source_reset
#   4) 单条特例直接给第 6 参数：fact_add nic k v ev '' vendor-cli
#
# fact_get 空值语义（写死，勿改）：
#   - key 不存在（或缺文件）→ 返回 1，不输出；
#   - key 存在但 value 为空 → 返回 0，输出空串（"读不到就不写行"由采集器负责，
#     既然写了行就说明这条 fact 存在，只是值为空）。
#
# 判定层只读 facts/，不读 raw/。

# 合法 source 白名单
_FACT_SOURCES='in-band oob-ipmi redfish os vendor-cli manual'

# _fact_source_ok <src>：白名单校验，0 = 合法
_fact_source_ok() {
  case "${1-}" in
    in-band | oob-ipmi | redfish | os | vendor-cli | manual) return 0 ;;
    *) return 1 ;;
  esac
}

# _fact_key_ok <key>：字符集校验，0 = 合法
_fact_key_ok() {
  case "${1-}" in
    '') return 1 ;;
    *[!A-Za-z0-9._:-]*) return 1 ;;
    *) return 0 ;;
  esac
}

# _fact_domain_ok <domain>：字符集校验，0 = 合法
_fact_domain_ok() {
  case "${1-}" in
    '') return 1 ;;
    *[!A-Za-z0-9_-]*) return 1 ;;
    *) return 0 ;;
  esac
}

# _fact_flatten <str>：制表符、换行、回车 → 空格
_fact_flatten() {
  local s=${1-}
  s=${s//$'\t'/ }
  s=${s//$'\n'/ }
  s=${s//$'\r'/ }
  printf '%s' "$s"
}

# fact_source_reset：把 SH_FACT_SOURCE 复位成默认（in-band）
# 采集器入口/出口用它清掉粘性全局态；不写死 export 值，交给 fact_add 的默认值。
fact_source_reset() {
  unset SH_FACT_SOURCE
  return 0
}

# with_fact_source <src> <cmd...>：在作用域内以指定 source 执行命令，返回后复位
#   用法：with_fact_source redfish collect_bmc_redfish
# 用 push/pop（不套子 shell），这样被调函数里的其它副作用（写 raw/、计数）照常生效。
with_fact_source() {
  local src=${1-}
  shift

  if ! _fact_source_ok "$src"; then
    log_err "非法 source: $src（允许：$_FACT_SOURCES）"
    return 1
  fi
  if [ "$#" -eq 0 ]; then
    log_err "with_fact_source 需要至少一个命令"
    return 1
  fi

  local prev_set=${SH_FACT_SOURCE+set}
  local prev=${SH_FACT_SOURCE-}

  SH_FACT_SOURCE=$src
  export SH_FACT_SOURCE
  "$@"
  local rc=$?

  if [ -n "$prev_set" ]; then
    SH_FACT_SOURCE=$prev
    export SH_FACT_SOURCE
  else
    unset SH_FACT_SOURCE
  fi

  return $rc
}

# fact_reset：清空本次运行的 facts 输出目录
fact_reset() {
  local dir=${FACTS_DIR:-}
  if [ -z "$dir" ]; then
    log_err "FACTS_DIR 未设置，无法重置 facts"
    return 1
  fi
  if ! mkdir -p "$dir"; then
    log_err "无法创建 facts 目录: $dir"
    return 1
  fi
  rm -f "$dir"/*.tsv
  return 0
}

# fact_add <domain> <key> <value> <evidence> [excerpt] [source]
#   source 优先级：第 6 参数 > SH_FACT_SOURCE > in-band，三者统一过白名单。
fact_add() {
  local domain=${1-}
  local key=${2-}
  local value=${3-}
  local evidence=${4-}
  local excerpt=${5:-}
  local source=${6:-${SH_FACT_SOURCE:-in-band}}
  local dir=${FACTS_DIR:-}

  if [ -z "$dir" ]; then
    log_err "FACTS_DIR 未设置，无法写 fact"
    return 1
  fi
  if ! _fact_domain_ok "$domain"; then
    log_err "非法 domain: '$domain'（只允许 [A-Za-z0-9_-]）"
    return 1
  fi
  if ! _fact_key_ok "$key"; then
    log_err "非法 fact key: '$key'（只允许 [A-Za-z0-9._:-]，不含通配符 * 与 ?）"
    return 1
  fi
  if [ -z "$evidence" ]; then
    log_err "fact_add 的 evidence 不能为空（key=$key）"
    return 1
  fi
  if ! _fact_source_ok "$source"; then
    log_err "非法 source: '$source'（允许：$_FACT_SOURCES）"
    return 1
  fi
  if ! mkdir -p "$dir"; then
    log_err "无法创建 facts 目录: $dir"
    return 1
  fi

  printf '%s\t%s\t%s\t%s\t%s\n' \
    "$(_fact_flatten "$key")" \
    "$(_fact_flatten "$value")" \
    "$(_fact_flatten "$source")" \
    "$(_fact_flatten "$evidence")" \
    "$(_fact_flatten "$excerpt")" >>"$dir/$domain.tsv"
}

# fact_get <domain> <key>：精确匹配 key，取第一行的值
#   key 不存在 → 返回 1；key 存在但值为空 → 返回 0 并输出空串（详见文件头）
fact_get() {
  local domain=${1-}
  local key=${2-}
  local file="$FACTS_DIR/$domain.tsv"
  if [ ! -r "$file" ]; then
    return 1
  fi
  local value
  value=$(awk -F'\t' -v k="$key" '$1 == k { print $2; found = 1; exit } END { exit(found ? 0 : 1) }' "$file")
  if [ "$?" -ne 0 ]; then
    return 1
  fi
  printf '%s\n' "$value"
}

# _fact_glob_to_re <glob>：把 fact_count 的 pattern 转成 ERE，**只把 * 与 ? 当通配符**，
# 其余字符一律按字面量匹配（含正则元字符 . ^ $ + ( ) { } | [ ] 与反斜杠）。
#
# 两个坑都在这儿踩过，改动前先读：
#   1) 反斜杠不能靠 `awk -v re=…` 传：-v 会自己解释转义序列（gawk 会打
#      "escape sequence `\[' treated as plain `['"），正则里的 `\.` `\^` 会被吃掉。
#      所以 fact_count 改用 ENVIRON 传（见下），本函数可以放心输出带反斜杠的 ERE。
#   2) case 模式里写 '\\' 表示"**两个**字面反斜杠"，匹配不到单个 `\`；必须写 '\'。
#      （已实测：写成 '\\' 时 `a\b` 会被原样透传成 `^a\b$`，gawk 把 `\b` 当退格符。）
#
# `[` `]` 用 POSIX 括号表达式 `[[]` / `[]]` 转义（gawk/mawk/nawk 一致），不用 `\[` `\]`
# （POSIX ERE 未定义，各实现行为不一致）。
_fact_glob_to_re() {
  local glob=${1-}
  local re='^'
  local i ch
  for ((i = 0; i < ${#glob}; i++)); do
    ch=${glob:i:1}
    case "$ch" in
      '*') re+='.*' ;;
      '?') re+='.' ;;
      '.') re+='[.]' ;;
      '[') re+='[[]' ;;
      ']') re+='[]]' ;;
      '^' | '$' | '+' | '(' | ')' | '{' | '}' | '|' | '\') re+="\\$ch" ;;
      *) re+=$ch ;;
    esac
  done
  re+='$'
  printf '%s' "$re"
}

# fact_count <domain> <key_pattern>：匹配行数（pattern 支持 * / ? 通配）；无文件返回 0
fact_count() {
  local domain=${1-}
  local pattern=${2-}
  local file="$FACTS_DIR/$domain.tsv"
  if [ ! -r "$file" ]; then
    printf '0\n'
    return 0
  fi
  local re
  re=$(_fact_glob_to_re "$pattern")
  # 通过 ENVIRON 传正则：变量赋值前缀只对本次命令生效，且 awk 不会对它做转义解释
  SH_FACT_COUNT_RE=$re awk -F'\t' \
    'BEGIN { re = ENVIRON["SH_FACT_COUNT_RE"] } $1 ~ re { c++ } END { print c + 0 }' \
    "$file"
}

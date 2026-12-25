#!/usr/bin/env bash
# server-health fact 契约实现（设计 §4.1）
#
# facts/<domain>.tsv 每行 5 列，\t 分隔：
#   <key>	<value>	<source>	<evidence_file>:<line_range>	<raw_excerpt>
#
# - key 小写 + 点分层级，同一 key 允许多行（多网口/多盘/多传感器）。
# - source 取 SH_FACT_SOURCE（默认 in-band），取值域：
#   in-band / oob-ipmi / redfish / os / vendor-cli / manual
# - 写入前把 key/value/evidence/excerpt 里的制表符与换行压成空格，保证列数恒为 5。
# - 判定层只读 facts/，不读 raw/。

# _fact_flatten <str>：制表符、换行、回车 → 空格
_fact_flatten() {
  local s=${1-}
  s=${s//$'\t'/ }
  s=${s//$'\n'/ }
  s=${s//$'\r'/ }
  printf '%s' "$s"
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

# fact_add <domain> <key> <value> <evidence> [excerpt]
fact_add() {
  local domain=${1-}
  local key=${2-}
  local value=${3-}
  local evidence=${4-}
  local excerpt=${5:-}
  local dir=${FACTS_DIR:-}
  local source=${SH_FACT_SOURCE:-in-band}

  if [ -z "$dir" ]; then
    log_err "FACTS_DIR 未设置，无法写 fact"
    return 1
  fi
  if [ -z "$domain" ] || [ -z "$key" ]; then
    log_err "fact_add 需要 domain 与 key"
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

# fact_get <domain> <key>：精确匹配 key，取第一行的值；缺文件或缺 key 返回 1
fact_get() {
  local domain=${1-}
  local key=${2-}
  local file="$FACTS_DIR/$domain.tsv"
  if [ ! -r "$file" ]; then
    return 1
  fi
  local value
  value=$(awk -F'\t' -v k="$key" '$1 == k { print $2; exit }' "$file")
  if [ -z "$value" ]; then
    return 1
  fi
  printf '%s\n' "$value"
}

# _fact_glob_to_re <glob>：只把 * 与 ? 当通配符，其余正则元字符转字面量
# 用 [x] 包裹转义，避免反斜杠被 awk -v 吃掉；fact key 由采集器生成，限定 [a-z0-9.:_-]，
# 因此 \ 与 ^ 不做特殊处理。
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
      '+' | '(' | ')' | '|' | '{' | '}' | '[' | ']') re+="[$ch]" ;;
      *) re+=$ch ;;
    esac
  done
  re+='$'
  printf '%s' "$re"
}

# fact_count <domain> <key_pattern>：匹配行数（key 支持 * / ? 通配）；无文件返回 0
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
  awk -F'\t' -v re="$re" '$1 ~ re { c++ } END { print c + 0 }' "$file"
}

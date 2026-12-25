#!/usr/bin/env bash
# server-health 公共库：初始化、日志、命令探测、可移植超时执行、/sys 读取、JSON 转义、脱敏
#
# 依赖约定：只用 bash 4 内建 + POSIX 工具（grep/sed/awk/date/cat/mktemp），
# 不引入 jq / python / yq。GNU timeout 存在时优先使用，不存在时退化为后台进程 + 轮询。

if [ -z "${SH_PKG_DIR:-}" ]; then
  SH_PKG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fi
SH_ROOT="${SH_ROOT:-}"

# sh_init：导出 SH_ROOT（默认空，测试可指向假 /sys 根）、SH_PKG_DIR、SH_VERSION、SH_TMP
sh_init() {
  SH_ROOT="${SH_ROOT:-}"
  if [ -z "${SH_TMP:-}" ]; then
    SH_TMP=$(mktemp -d "${TMPDIR:-/tmp}/server-health.XXXXXX")
    SH_TMP_OWNED=1
  fi
  SH_TMP_OWNED="${SH_TMP_OWNED:-0}"
  if [ -r "$SH_PKG_DIR/VERSION" ]; then
    SH_VERSION=$(tr -d '[:space:]' <"$SH_PKG_DIR/VERSION")
  else
    SH_VERSION=unknown
  fi
  export SH_ROOT SH_PKG_DIR SH_VERSION SH_TMP SH_TMP_OWNED
}

log_info() { printf '[INFO] %s\n' "$*" >&2; }
log_warn() { printf '[WARN] %s\n' "$*" >&2; }
log_err() { printf '[ERR] %s\n' "$*" >&2; }

# have <cmd> → 0/1
have() {
  command -v "$1" >/dev/null 2>&1
}

# run_cmd <timeout_s> <outfile> <cmd...>
#   stdout+stderr 落 <outfile>，退出码写 <outfile>.rc，超时写 124；本函数恒返回 0，调用方读 .rc
run_cmd() {
  local timeout_s=${1-}
  local outfile=${2-}
  shift 2

  local rc_file="$outfile.rc"
  : >"$outfile"
  rm -f "$rc_file"

  local rc=0
  if have timeout; then
    timeout -k 5 "$timeout_s" "$@" >"$outfile" 2>&1
    rc=$?
  else
    "$@" >"$outfile" 2>&1 &
    local pid=$!
    local waited=0
    while kill -0 "$pid" 2>/dev/null; do
      if [ "$waited" -ge "$timeout_s" ]; then
        kill -TERM "$pid" 2>/dev/null
        sleep 1
        if kill -0 "$pid" 2>/dev/null; then
          kill -KILL "$pid" 2>/dev/null
        fi
        wait "$pid" 2>/dev/null
        printf '%s\n' 124 >"$rc_file"
        return 0
      fi
      sleep 1
      waited=$((waited + 1))
    done
    wait "$pid"
    rc=$?
  fi

  printf '%s\n' "$rc" >"$rc_file"
  return 0
}

# read_sys <abs_path>：读 "$SH_ROOT$abs_path"，文件不存在返回 1 且不输出
read_sys() {
  local path=${1-}
  local file="$SH_ROOT$path"
  if [ ! -r "$file" ] || [ -d "$file" ]; then
    return 1
  fi
  cat "$file"
}

# json_escape <str> → 转义后的字符串（\ " 制表 换行 回车 其它控制符 → \u00XX）
json_escape() {
  local s=${1-}
  local out=''
  local i ch code

  s=${s//\\/\\\\}
  s=${s//\"/\\\"}

  for ((i = 0; i < ${#s}; i++)); do
    ch=${s:i:1}
    case "$ch" in
      $'\t') out+='\t' ;;
      $'\n') out+='\n' ;;
      $'\r') out+='\r' ;;
      $'\b') out+='\b' ;;
      $'\f') out+='\f' ;;
      *)
        printf -v code '%d' "'$ch"
        if [ "$code" -lt 32 ] || [ "$code" -eq 127 ]; then
          printf -v ch '\\u%04x' "$code"
        fi
        out+=$ch
        ;;
    esac
  done

  printf '%s' "$out"
}

# sanitize_text：从 stdin 读，整行命中敏感词则丢弃（脱敏前置到写入时）
sanitize_text() {
  grep -avEi 'password|passwd|token|secret|authorization|private[ _-]?key|psk' || true
}

# ts_now → %Y-%m-%dT%H:%M:%S%z
ts_now() {
  date +%Y-%m-%dT%H:%M:%S%z
}

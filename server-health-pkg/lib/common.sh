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

# _kill_group <pid> <SIG>：pid 是进程组长时按进程组终止（连带孙进程），否则退化为只杀该 pid
_kill_group() {
  local pid=${1-}
  local sig=${2-}
  kill -"$sig" -"$pid" 2>/dev/null && return 0
  kill -"$sig" "$pid" 2>/dev/null
  return 0
}

# run_cmd <timeout_s> <outfile> <cmd...>
#   stdout+stderr 落 <outfile>，退出码写 <outfile>.rc，超时写 124；本函数恒返回 0，调用方读 .rc
#
# 脱敏归属（约定，勿改）：run_cmd 不做任何过滤，raw 证据保持原样落盘。可能含凭据的输出由
# **调用方**在用完后立刻过一层 `sanitize_text`（`sanitize_text < raw/x.txt > raw/x.redacted.txt`，
# 或采集时直接 `cmd | sanitize_text > raw/x.txt`）。判定层只读 facts/，不受影响。
#
# 超时实现按可用性三档降级：
#   1) 有 GNU timeout → `timeout -k 5 N`（目标机 Ubuntu/Kylin 都走这档）；
#   2) 无 timeout 有 setsid → setsid 让作业自成会话+进程组，超时按进程组 kill；
#   3) 两者都没有 → 临时打开作业控制（set -m）让后台作业自成进程组，超时按进程组 kill。
# 2/3 都是按**进程组**终止，避免只杀直接子进程而把孙进程（如 bash -c 'sleep 30' 里的 sleep）留下。
run_cmd() {
  local timeout_s=${1-}
  local outfile=${2-}
  shift 2

  local rc_file="$outfile.rc"
  : >"$outfile"
  rm -f "$rc_file"

  if have timeout; then
    timeout -k 5 "$timeout_s" "$@" >"$outfile" 2>&1
    printf '%s\n' "$?" >"$rc_file"
    return 0
  fi

  local prev_monitor=0
  case $- in *m*) prev_monitor=1 ;; esac

  # 退化路径整体放进子 shell：`exec 2>/dev/null` 把作业控制的 "[1]+ Terminated" 通知丢掉，
  # 避免污染调用方 stderr；子 shell 自身阻塞轮询，run_cmd 仍是同步语义。
  # 父 shell 已开作业控制时（prev_monitor=1）后台作业本来就自成进程组，不再套 setsid，
  # 直接走 set -m 档，保持"作业分组语义只看父 shell"这一条规则。
  (
    exec 2>/dev/null
    if [ "$prev_monitor" -eq 0 ] && have setsid; then
      setsid "$@" >"$outfile" 2>&1 &
    else
      set -m
      "$@" >"$outfile" 2>&1 &
    fi
    bg_pid=$!
    bg_waited=0
    while kill -0 "$bg_pid" 2>/dev/null; do
      if [ "$bg_waited" -ge "$timeout_s" ]; then
        _kill_group "$bg_pid" TERM
        sleep 1
        if kill -0 "$bg_pid" 2>/dev/null; then
          _kill_group "$bg_pid" KILL
        fi
        wait "$bg_pid"
        printf '124\n' >"$rc_file"
        exit 0
      fi
      sleep 1
      bg_waited=$((bg_waited + 1))
    done
    wait "$bg_pid"
    printf '%s\n' "$?" >"$rc_file"
  )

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

# 脱敏敏感词表（**全仓唯一来源**）：
#   lib/live.sh 通过 sanitize_pattern / SH_SANITIZE_PATTERN 取用，不得在别处再复制一份
#   （两处词表漂移会让某个写入点漏脱敏，形成凭据红线的假绿）。
SH_SANITIZE_PATTERN=${SH_SANITIZE_PATTERN:-'password|passwd|token|secret|authorization|private[ _-]?key|psk'}

# sanitize_pattern → 打印敏感词表（供 awk ENVIRON 与其它库按需取用）
sanitize_pattern() {
  printf '%s' "$SH_SANITIZE_PATTERN"
}

# sanitize_text：从 stdin 读，整行命中敏感词则丢弃（脱敏前置到写入时）
sanitize_text() {
  grep -avEi "$SH_SANITIZE_PATTERN" || true
}

# ts_now → %Y-%m-%dT%H:%M:%S%z
ts_now() {
  date +%Y-%m-%dT%H:%M:%S%z
}

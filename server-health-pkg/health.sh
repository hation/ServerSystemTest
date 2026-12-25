#!/usr/bin/env bash
# server-health 巡检入口（骨架）
#
# 用法：
#   health.sh              交互菜单（后续任务实现，当前打印帮助）
#   health.sh --version    打印版本
#   health.sh --help       打印帮助
#   health.sh <cmd> [...]  分发到 cmd_<cmd>；未知子命令退出码 2
set -uo pipefail

SH_PKG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export SH_PKG_DIR

# shellcheck source=lib/common.sh
. "$SH_PKG_DIR/lib/common.sh"
# shellcheck source=lib/facts.sh
. "$SH_PKG_DIR/lib/facts.sh"

sh_init

# 输出目录与 facts 输出目录（后续任务由报告层/采集层接管，默认落在 SH_TMP 下）
FACTS_DIR="${FACTS_DIR:-$SH_TMP/facts}"
export FACTS_DIR

usage() {
  cat <<EOF
server-health $SH_VERSION —— 服务器健康巡检

用法：
  health.sh                 交互菜单
  health.sh --version       打印版本
  health.sh --help          打印本帮助
  health.sh <子命令> [...]  执行子命令

子命令由各任务以 cmd_<name> 函数注册；未识别的子命令退出码 2。
输出目录：\${OUT_DIR:-./server-health-out}   facts：$FACTS_DIR
EOF
}

main() {
  local cmd=${1:-}

  case "$cmd" in
    '' | -h | --help | help)
      usage
      return 0
      ;;
    -V | --version | version)
      printf 'server-health %s\n' "$SH_VERSION"
      return 0
      ;;
  esac

  shift
  if declare -F "cmd_$cmd" >/dev/null 2>&1; then
    "cmd_$cmd" "$@"
    local rc=$?
    # 退出码归一化（设计 §7.2）：0 无 FAIL / 1 存在 FAIL / 2 参数或运行错误 / 3 保留
    # 子命令内部若因命令不存在(127)、不可执行(126)、被信号终止(>128) 等非契约码结束，
    # 统一折成 2（运行错误），避免把 127/143 这类码泄漏给调用脚本。
    case "$rc" in
      0 | 1 | 2 | 3) return "$rc" ;;
      *)
        log_err "子命令 $cmd 以非契约退出码 $rc 结束，归一化为 2"
        return 2
        ;;
    esac
  fi

  log_err "未知子命令: $cmd"
  usage >&2
  return 2
}

# 直接执行时才跑 main；被 source 时只暴露函数（便于 tests 直接调 main 验证退出码归一化）
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
  exit $?
fi

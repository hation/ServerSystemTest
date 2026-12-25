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
    return $?
  fi

  log_err "未知子命令: $cmd"
  usage >&2
  return 2
}

main "$@"
exit $?

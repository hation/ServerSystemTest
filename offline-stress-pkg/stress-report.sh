#!/bin/bash
# stress-report.sh —— 压测报告自动生成入口（单机报告 + 批次汇总）
# 用法：
#   bash stress-report.sh --dir <结果根目录> [--dir <另一台机器结果根目录> ...] [--out <输出目录>] [--title <批次名>]
# 说明：
#   --dir   一台机器的结果根（内含 oneclick-*/ 与 <YYYYMMDD-HHMMSS>-<type>/ 子目录）；可重复，或一条里用逗号分隔；
#           传 2 个及以上时额外生成批次汇总。只读该目录，绝不写入/修改原始数据。
#   --out   输出目录（默认 ./压测报告-<YYYYMMDD>），不存在时自动 mkdir -p。
#   --title 批次名（默认取本批第一台机器的模式，如 full），用于汇总文件名「批次汇总-<N>机-<模式>-<时长>-<YYYYMMDD>.md」。
# 环境变量（测试接缝）：
#   STRESS_REPORT_DATE  覆盖报告日期（YYYYMMDD），用于幂等校验与历史补报告
# 退出码：0=报告生成成功；1=用法错误/目录无效/缺模块文件
# 判定口径见 stress-lib-report.sh 头部注释与 operation-manual.md 第 13 节。

SCRIPT="$(readlink -f "$0" 2>/dev/null || echo "$0")"
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT")" && pwd)"
REPORT_PKG_DIR="$SCRIPT_DIR"

usage() {
    cat <<'EOF'
用法:
  bash stress-report.sh --dir <结果根目录> [--dir <另一台机器结果根目录> ...] [--out <输出目录>] [--title <批次名>]

参数:
  --dir   一台机器的结果根（内含 oneclick-*/ 与 <YYYYMMDD-HHMMSS>-<type>/）；可重复或用逗号分隔，≥2 个时生成批次汇总
  --out   输出目录（默认 ./压测报告-<YYYYMMDD>，自动创建）
  --title 批次名（默认取本批第一台机器的模式，如 full；仅影响汇总文件名与标题）
  -h/--help 显示本帮助

产物:
  服务器综合压力测试报告-<机型>-<设备标识>-<YYYYMMDD>.md   每台机器一份（结论先行，8 个章节）
  批次汇总-<N>机-<模式>-<时长>-<YYYYMMDD>.md              2 台及以上时生成

示例:
  bash stress-report.sh --dir /root/stress-test --out ./压测报告-20261218
  bash stress-report.sh --dir /mnt/usb/A1 --dir /mnt/usb/B1 --out /tmp/rpt --title full
EOF
}

# 缺库 fail-fast：入口只做参数解析与分发，全部实现（含判定规则）在 stress-lib-report.sh
for _lib in stress-lib-report; do
    if [ -f "$SCRIPT_DIR/$_lib.sh" ]; then
        # shellcheck disable=SC1090
        source "$SCRIPT_DIR/$_lib.sh"
    else
        echo "缺少模块文件：$SCRIPT_DIR/$_lib.sh"
        exit 1
    fi
done

# 参数解析：--dir 可重复/逗号分隔；重复路径按出现顺序去重
parse_args() {
    DIRS=()
    OUT_DIR=""
    TITLE=""
    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help) usage; exit 0 ;;
            --dir)
                [ $# -ge 2 ] || { echo "--dir 缺少参数（结果根目录）"; exit 1; }
                add_dirs "$2"; shift 2 ;;
            --dir=*)
                add_dirs "${1#*=}"; shift ;;
            --out)
                [ $# -ge 2 ] || { echo "--out 缺少参数（输出目录）"; exit 1; }
                OUT_DIR="$2"; shift 2 ;;
            --out=*)
                OUT_DIR="${1#*=}"; shift ;;
            --title)
                [ $# -ge 2 ] || { echo "--title 缺少参数（批次名）"; exit 1; }
                TITLE="$2"; shift 2 ;;
            --title=*)
                TITLE="${1#*=}"; shift ;;
            *)
                echo "未知参数：$1"
                usage
                exit 1 ;;
        esac
    done
}

# 收一个 --dir 取值（支持逗号分隔多路径），绝对化后按出现顺序去重
add_dirs() {
    local raw="$1" p abs seen d
    local IFS=','
    for p in $raw; do
        [ -n "$p" ] || continue
        abs="$(cd "$p" 2>/dev/null && pwd)" || { echo "结果目录不存在：$p"; exit 1; }
        seen=0
        for d in "${DIRS[@]}"; do [ "$d" = "$abs" ] && seen=1; done
        [ "$seen" -eq 1 ] || DIRS+=("$abs")
    done
    unset IFS
}

main() {
    parse_args "$@"
    if [ "${#DIRS[@]}" -eq 0 ]; then
        echo "缺少 --dir（至少一台机器的结果根目录）"
        usage
        exit 1
    fi
    local today
    today="${STRESS_REPORT_DATE:-$(date '+%Y%m%d')}"
    [ -n "$OUT_DIR" ] || OUT_DIR="./压测报告-${today}"
    mkdir -p "$OUT_DIR" || { echo "输出目录创建失败：$OUT_DIR"; exit 1; }
    OUT_DIR="$(cd "$OUT_DIR" && pwd)"
    REPORT_GEN_TIME="$(date '+%Y-%m-%d %H:%M:%S')"

    local d
    for d in ${DIRS[@]+"${DIRS[@]}"}; do
        [ -d "$d" ] || { echo "结果目录不存在：$d"; exit 1; }
    done

    echo "输出目录：$OUT_DIR"
    rp_report_all ${DIRS[@]+"${DIRS[@]}"}
}

main "$@"

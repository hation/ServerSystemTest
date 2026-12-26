#!/usr/bin/env bash
# 15 组现场场景夹具回归（设计 §11.1 / 计划 Task 14）
#
# 口径：每个场景都**端到端**跑 `health.sh`（子命令 + 夹具假根 + 假命令），断言
#   - 产物四件套：summary.txt / health.json / report.html / manifest.sha256
#   - findings.tsv 的 11 列契约
#   - 关键 finding 的 **具体 id 与 status**（不是"退出码 0 就算过"）
#   - 退出码（0 无 FAIL / 1 有 FAIL / 2 参数或运行错误）
# 期望写在 tests/expectations/<场景>.expected（`id=STATUS`、`exit=N`、`id.actual~文本`）。
#
# 夹具形态：
#   fixtures/scenario-h620/    健康机基线（H620-G50 + Ubuntu 24.04 + 4 网口 + ps3stor HBA + 带内 IPMI）
#   fixtures/scenario-*/       每个场景只覆盖与基线不同的那一层（假命令或假 /sys 文件）
# 每个用例自己造假根与 PATH（互不共享 SH_TMP 状态），跑完只写 $SH_TMP，不污染仓库。

SH_TEST_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCN_FIXTURES="$SH_TEST_ROOT/fixtures"
SCN_EXPECT="$SH_TEST_ROOT/expectations"
SCN_BASE='scenario-h620'

_SCN_ORIG_PATH=${_SCN_ORIG_PATH:-$PATH}
_SCN_LOG=''
_SCN_RC=0

# _scn_iso <tag> → 只含最小 coreutils 的目录
#   把宿主机的 lspci/lsblk/ip/dmesg/systemctl 等一律藏起来：同一份用例在别的机器上才能得到同样结论。
_scn_iso() {
  local tag=${1-}
  local dir="$SH_TMP/iso-scn-$tag" c p
  (PATH="$_SCN_ORIG_PATH"; rm -rf "$dir"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp od \
    ls sort head tail tee ln chmod cp mv find du wc dirname basename sha256sum cksum tar gzip; do
    p=$( (PATH="$_SCN_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_SCN_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

# _scn_pci_tree <假根>：在临时根里按 sysfs 真实形态构造 PCI 设备树
#   BDF 里的冒号（0000:3b:00.0）在 Windows/NTFS 下无法作为被 git 检出的文件名，
#   所以不入库：每次运行时重建 sys/bus/pci/devices/<bdf>/class 与 uevent，
#   内容与现场一致（板载 igb 双口 3b:00.x + 25G mlx5 双口 5e:00.x，均 0x020000 以太网类）。
_scn_pci_tree() {
  local root=${1-}
  local base="$root/sys/bus/pci/devices" d drv
  (PATH="$_SCN_ORIG_PATH"; mkdir -p "$base/0000:3b:00.0" "$base/0000:3b:00.1" \
    "$base/0000:5e:00.0" "$base/0000:5e:00.1")
  for d in 0000:3b:00.0 0000:3b:00.1 0000:5e:00.0 0000:5e:00.1; do
    case "$d" in
      0000:3b:*) drv=igb ;;
      *) drv=mlx5_core ;;
    esac
    (
      PATH="$_SCN_ORIG_PATH"
      printf '0x020000\n' >"$base/$d/class"
      printf 'DRIVER=%s\nPCI_CLASS=20000\nPCI_SLOT_NAME=%s\n' "$drv" "$d" >"$base/$d/uevent"
    )
  done
}

# _scn_root <tag> [覆盖层夹具...] → 假根目录（健康机基线 + 覆盖层，后覆盖前）
_scn_root() {
  local tag=${1-}
  shift
  local dest="$SH_TMP/root-$tag" fx
  (PATH="$_SCN_ORIG_PATH"; rm -rf "$dest"; mkdir -p "$dest")
  for fx in "$SCN_BASE" "$@"; do
    [ -d "$SCN_FIXTURES/$fx/root" ] || continue
    (PATH="$_SCN_ORIG_PATH"; cp -a "$SCN_FIXTURES/$fx/root/." "$dest/")
  done
  _scn_pci_tree "$dest"
  printf '%s' "$dest"
}

# _scn_path <tag> [覆盖层夹具...] → PATH（覆盖层 bin > 健康机 bin > 最小 coreutils）
_scn_path() {
  local tag=${1-}
  shift
  local out='' fx
  for fx in "$@"; do
    [ -d "$SCN_FIXTURES/$fx/bin" ] || continue
    out="$out${out:+:}$SCN_FIXTURES/$fx/bin"
  done
  printf '%s' "${out:+$out:}$SCN_FIXTURES/$SCN_BASE/bin:$(_scn_iso "$tag")"
}

# _scn_path_without <tag> <命令...> → 复制健康机 bin 并删掉指定命令（模拟"缺工具"）
_scn_path_without() {
  local tag=${1-}
  shift
  local dir="$SH_TMP/bin-${tag}-$#" c
  (PATH="$_SCN_ORIG_PATH"; rm -rf "$dir"; mkdir -p "$dir"; cp -a "$SCN_FIXTURES/$SCN_BASE/bin/." "$dir/")
  for c in "$@"; do
    (PATH="$_SCN_ORIG_PATH"; rm -f "$dir/$c")
  done
  printf '%s' "$dir:$(_scn_iso "$tag")"
}

# _scn_run <tag> <假根> <PATH 目录> <health.sh 参数...> → 返回 health.sh 的退出码
#   stdout+stderr 落 $SH_TMP/log-<tag>.txt（失败时能直接看原因）；输出目录固定 $SH_TMP/out-<tag>，
#   stdin 固定 /dev/null（保证"非 tty"语义可复现）。
_scn_run() {
  local tag=${1-} root=${2-} pdir=${3-}
  shift 3
  local out="$SH_TMP/out-$tag" cwd="$SH_TMP/cwd-$tag"
  _SCN_LOG="$SH_TMP/log-$tag.txt"
  rm -rf "$out"
  mkdir -p "$cwd"
  (
    cd "$cwd" || exit 1
    export SH_ROOT="$root"
    export PATH="$pdir"
    timeout 300 bash "$SH_PKG_DIR/health.sh" "$@" --no-color --out "$out" >"$_SCN_LOG" 2>&1 </dev/null
  )
  return $?
}

# _scn_run_dir <tag>：该场景的 run 目录（唯一 server-health-*）
_scn_run_dir() {
  find "$SH_TMP/out-${1-}" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1
}

# _scn_phase <tag>：正式产物目录（phase-post 优先）
_scn_phase() {
  local run
  run=$(_scn_run_dir "${1-}")
  if [ -d "$run/phase-post" ]; then
    printf '%s' "$run/phase-post"
  else
    printf '%s' "$run/phase-pre"
  fi
}

# _scn_fval <tag> <id> <列号>：findings.tsv 里该 id 第一行的某列
_scn_fval() {
  local f
  f="$(_scn_phase "${1-}")/findings.tsv"
  [ -r "$f" ] || return 1
  awk -F'\t' -v id="${2-}" -v col="${3:-2}" '$1 == id { print $col; found = 1; exit } END { exit(found ? 0 : 1) }' "$f"
}

_scn_status() { _scn_fval "${1-}" "${2-}" 2; }
_scn_actual() { _scn_fval "${1-}" "${2-}" 5; }

# _scn_count <tag> <STATUS>：某状态的条数
_scn_count() {
  local f
  f="$(_scn_phase "${1-}")/findings.tsv"
  [ -r "$f" ] || {
    printf '0\n'
    return 0
  }
  awk -F'\t' -v s="${2-}" '$2 == s { c++ } END { print c + 0 }' "$f"
}

# _scn_rows <tag>：判定的总条数（= 规则 id 数）
_scn_rows() {
  local f
  f="$(_scn_phase "${1-}")/findings.tsv"
  [ -r "$f" ] || {
    printf '0\n'
    return 0
  }
  awk -F'\t' 'END { print NR + 0 }' "$f"
}

# _scn_expect <tag> <期望文件名>：按 tests/expectations/<名字>.expected 逐条断言
#   支持：exit=N / FAIL_COUNT=N / WARN_COUNT=N / ROWS=N /
#         <ID>=<STATUS> / <ID>.actual~<文本> / <ID>.actual!~<文本> / <ID>.summary~<文本>
_scn_expect() {
  local tag=${1-} name=${2-}
  local ef="$SCN_EXPECT/$name.expected" line key val id txt
  assert_file_exists "$ef" "期望文件存在：$name.expected"
  if [ ! -r "$ef" ]; then
    return 0
  fi
  while IFS= read -r line; do
    case "$line" in
      '' | '#'*) continue ;;
    esac
    key=${line%%=*}
    val=${line#*=}
    case "$key" in
      *'!~'*)
        id=${key%%!~*}
        txt=${key#*!~}
        case "$id" in
          summary) assert_not_contains "$(cat "$(_scn_phase "$tag")/summary.txt" 2>/dev/null)" "$txt" "$tag：summary 不应包含「$txt」" ;;
          *.actual) assert_not_contains "$(_scn_actual "$tag" "${id%.actual}")" "$txt" "$tag：${id%.actual} 的 actual 不应包含「$txt」" ;;
          *) assert_eq "用例写法" "ID.actual!~文本 / summary!~文本" "$tag：不认识的期望写法 $key" ;;
        esac
        ;;
      *'~'*)
        id=${key%%~*}
        txt=${key#*~}
        case "$id" in
          summary) assert_contains "$(cat "$(_scn_phase "$tag")/summary.txt" 2>/dev/null)" "$txt" "$tag：summary 应包含「$txt」" ;;
          *.actual) assert_contains "$(_scn_actual "$tag" "${id%.actual}")" "$txt" "$tag：${id%.actual} 的 actual 应包含「$txt」" ;;
          *) assert_eq "用例写法" "ID.actual~文本 / summary~文本" "$tag：不认识的期望写法 $key" ;;
        esac
        ;;
      exit)
        assert_eq "$val" "$_SCN_RC" "$tag：退出码应为 $val（日志：$_SCN_LOG）"
        ;;
      FAIL_COUNT)
        assert_eq "$val" "$(_scn_count "$tag" FAIL)" "$tag：FAIL 条数应为 $val"
        ;;
      WARN_COUNT)
        assert_eq "$val" "$(_scn_count "$tag" WARN)" "$tag：WARN 条数应为 $val"
        ;;
      ROWS)
        assert_eq "$val" "$(_scn_rows "$tag")" "$tag：判定条数应为 $val（规则 id 数）"
        ;;
      *)
        assert_eq "$val" "$(_scn_status "$tag" "$key")" "$tag：$key 状态应为 $val"
        ;;
    esac
  done <"$ef"
}

# _scn_assert_artifacts <tag>：产物四件套 + 契约列数（每个场景都要过）
_scn_assert_artifacts() {
  local tag=${1-} phase run
  phase=$(_scn_phase "$tag")
  run=$(_scn_run_dir "$tag")
  assert_file_exists "$run" "$tag：run 目录已产出（日志：$_SCN_LOG）"
  assert_file_exists "$phase/summary.txt" "$tag：summary.txt 已产出"
  assert_file_exists "$phase/health.json" "$tag：health.json 已产出"
  assert_file_exists "$phase/report.html" "$tag：report.html 已产出"
  assert_file_exists "$run/manifest.sha256" "$tag：manifest.sha256 已产出（run 目录根）"
  assert_file_exists "$phase/NEXT-STEPS.txt" "$tag：NEXT-STEPS.txt 已产出"
  assert_tsv_columns "$phase/findings.tsv" 11 "$tag：findings.tsv 每行 11 列"
  assert_contains "$(cat "$phase/summary.txt" 2>/dev/null)" '总判定：' "$tag：summary 有总判定段"
  # health.json 必须是"有 findings 的合法结构"（这里只做朴素结构检查，避免引 JSON 工具）
  local hj
  hj=$(cat "$phase/health.json" 2>/dev/null)
  assert_contains "$hj" '"schema_version": "1.0"' "$tag：health.json 有 schema_version"
  assert_contains "$hj" '"findings": [' "$tag：health.json 有 findings 数组"
  # 判定引用的证据路径必须真实存在（FAIL/WARN 不许空证据）
  local ev bad=''
  while IFS= read -r ev; do
    [ -n "$ev" ] || continue
    [ -f "$phase/$ev" ] || bad="$bad $ev"
  done < <(awk -F'\t' '$2 == "FAIL" || $2 == "WARN" {
      n = split($7, a, /[,;]/)
      for (i = 1; i <= n; i++) {
        p = a[i]
        gsub(/^[ ]+|[ ]+$/, "", p)
        sub(/:[^:]*$/, "", p)
        if (p != "") print p
      }
    }' "$phase/findings.tsv" 2>/dev/null | sort -u)
  assert_eq '' "${bad# }" "$tag：FAIL/WARN 引用的 raw 证据文件都应真实存在"
}

# _scn_finish <tag> <期望文件名>：断言产物四件套 + 按期望文件断言 id/status/退出码
_scn_finish() {
  local tag=${1-} name=${2-}
  _scn_assert_artifacts "$tag"
  _scn_expect "$tag" "$name"
}

# ---------------------------------------------------------------------------
# ① 旧内核无 15b3（期望 PCI 缺失）→ NET-001 FAIL，提示交叉核对
# ---------------------------------------------------------------------------
testcase_scn01_old_kernel_missing_15b3() {
  local tag=scn01 root pdir rc
  root=$(_scn_root "$tag" scenario-oldkernel-no-15b3)
  pdir=$(_scn_path "$tag" scenario-oldkernel-no-15b3)
  _scn_run "$tag" "$root" "$pdir" snapshot --full --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn01-oldkernel-missing-15b3
}

# ---------------------------------------------------------------------------
# ② Mellanox 高温 fatal → NET-008 FAIL
# ---------------------------------------------------------------------------
testcase_scn02_mlx5_thermal_fatal() {
  local tag=scn02 root pdir rc
  root=$(_scn_root "$tag" scenario-mlx5-fatal)
  pdir=$(_scn_path "$tag" scenario-mlx5-fatal)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn02-mlx5-fatal
}

# ---------------------------------------------------------------------------
# ③ 驱动绑定但无网口 → NET-003 FAIL（只落在该实例上）
# ---------------------------------------------------------------------------
testcase_scn03_nic_bound_without_netdev() {
  local tag=scn03 root pdir rc
  root=$(_scn_root "$tag")
  # 25G 第二口没有 netdev（驱动已绑定）：真机上常见于固件/驱动初始化失败
  (PATH="$_SCN_ORIG_PATH"; rm -rf "$root/sys/class/net/enp94s0f1np1")
  pdir=$(_scn_path "$tag")
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn03-nic-bound-no-netdev
}

# ---------------------------------------------------------------------------
# ④ 四口全 DOWN 且无 IP → NET-004/005/009 WARN，绝不允许 FAIL
# ---------------------------------------------------------------------------
testcase_scn04_four_ports_down() {
  local tag=scn04 root pdir rc
  root=$(_scn_root "$tag" scenario-net-four-down)
  pdir=$(_scn_path "$tag" scenario-net-four-down)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn04-four-ports-down
}

# ---------------------------------------------------------------------------
# ⑤ 光模块 RX 低（告警位 On）→ NET-006 WARN（full 模式才采 ethtool -m）
# ---------------------------------------------------------------------------
testcase_scn05_sfp_rx_low() {
  local tag=scn05 root pdir rc
  root=$(_scn_root "$tag" scenario-sfp-rx-low)
  pdir=$(_scn_path "$tag" scenario-sfp-rx-low)
  _scn_run "$tag" "$root" "$pdir" snapshot --full --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn05-sfp-rx-low
}

# ---------------------------------------------------------------------------
# ⑥ HBA 驱动 vermagic 与运行内核不符 → STO-002 FAIL
# ---------------------------------------------------------------------------
testcase_scn06_hba_vermagic_mismatch() {
  local tag=scn06 root pdir rc
  root=$(_scn_root "$tag" scenario-hba-vermagic)
  pdir=$(_scn_path "$tag" scenario-hba-vermagic)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn06-hba-vermagic-mismatch
}

# ---------------------------------------------------------------------------
# ⑦ Secure Boot 开启 → SYS-004 FAIL
# ---------------------------------------------------------------------------
testcase_scn07_secure_boot_enabled() {
  local tag=scn07 root pdir rc
  root=$(_scn_root "$tag" scenario-secureboot-on)
  pdir=$(_scn_path "$tag" scenario-secureboot-on)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn07-secureboot-on
}

# ---------------------------------------------------------------------------
# ⑧ 缺工具（smartctl / ipmitool / lspci）→ 对应项 SKIP，其余正常，退出码 0
# ---------------------------------------------------------------------------
testcase_scn08_missing_tools() {
  local tag=scn08 root pdir rc
  root=$(_scn_root "$tag")
  pdir=$(_scn_path_without "$tag" smartctl ipmitool lspci)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn08-missing-tools
}

# ---------------------------------------------------------------------------
# ⑨ 非 root（受限）→ 受影响项 SKIP 且有中文原因；STO-009 的 unknown 不许沉默 PASS
#   模拟方式与"当前用户是不是 root"无关：受限项在假根里构造成**读不出来**
#   （DMI 路径换成同名目录 —— read_sys 对目录直接返回 1，等价于"一读就失败"），
#   再把需要特权或不存在的命令从 PATH 摘掉。
# ---------------------------------------------------------------------------
testcase_scn09_nonroot_restricted() {
  local tag=scn09 root pdir rc f
  root=$(_scn_root "$tag")
  # 受限：DMI（机型/序列号/BIOS）与 EDAC 计数器都读不到
  (
    PATH="$_SCN_ORIG_PATH"
    rm -rf "$root/sys/devices/system/edac"
    for f in product_name product_serial product_uuid board_name bios_version bios_date; do
      rm -f "$root/sys/class/dmi/id/$f"
      mkdir -p "$root/sys/class/dmi/id/$f"
    done
  )
  pdir=$(_scn_path_without "$tag" dmidecode smartctl ipmitool lspci mokutil findmnt nvme)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn09-nonroot-restricted
}

# ---------------------------------------------------------------------------
# ⑩ 正常机 → 全部判定无 FAIL，summary「总判定：PASS」
# ---------------------------------------------------------------------------
testcase_scn10_healthy_machine() {
  local tag=scn10 root pdir rc
  root=$(_scn_root "$tag")
  pdir=$(_scn_path "$tag")
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  # 追加：逐行扫一遍，断言没有任何一行是 FAIL（不止看计数）
  local bad
  bad=$(awk -F'\t' '$2 == "FAIL" { print $1 }' "$(_scn_phase "$tag")/findings.tsv" 2>/dev/null | tr '\n' ' ')
  assert_eq '' "${bad% }" "正常机不得出现任何 FAIL 判定"
  _scn_finish "$tag" scn10-healthy
}

# ---------------------------------------------------------------------------
# ⑪ 白牌占位序列号 → 资产不完整 WARN（APP-003），不 FAIL
# ---------------------------------------------------------------------------
testcase_scn11_whitelabel_placeholder_sn() {
  local tag=scn11 root pdir rc
  root=$(_scn_root "$tag" scenario-whitelabel-sn)
  pdir=$(_scn_path "$tag" scenario-whitelabel-sn)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile generic-linux
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn11-whitelabel-sn
}

# ---------------------------------------------------------------------------
# ⑫ 裸机空（无 CPU / 无内存 / 无盘）→ 全部 PASS/INFO/SKIP，无假 FAIL
#   注：这里跑 fast（快检不采 PCI 清单 → PCI 规则 SKIP）。**full 模式目前会假 FAIL**：
#   Profile [expected_pci] 里写成 `1ff2:20a2 = 0`（裸机就是没有 HBA）时，采集不到该设备
#   会被判成 "未枚举到设备（期望 0 个）" FAIL —— 这是 lib/rules.sh 的 profile_pci 语义缺陷，
#   不在本任务的改动范围内，已单列在交付报告的"场景暴露的实现缺陷"里。
# ---------------------------------------------------------------------------
testcase_scn12_barebone_empty() {
  local tag=scn12 root pdir rc
  root=$(_scn_root "$tag" scenario-barebone)
  # 裸机：没有盘（覆盖层只能加文件，所以"没有"要在假根里显式删掉）
  (PATH="$_SCN_ORIG_PATH"; rm -rf "$root/sys/block" "$root/dev/ipmi0")
  pdir=$(_scn_path "$tag" scenario-barebone)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile r3215-barebone
  rc=$?
  _SCN_RC=$rc
  _scn_finish "$tag" scn12-barebone-empty
}

# ---------------------------------------------------------------------------
# ⑬ Kylin / rpm 系：rpm -Va 生效、dnf 缺失不影响、Profile 不锁内核
# ---------------------------------------------------------------------------
testcase_scn13_kylin_rpm() {
  local tag=scn13 root pdir rc mgr
  root=$(_scn_root "$tag" scenario-kylin-rpm)
  # 覆盖层（rpm）必须先于"去掉 dpkg 的副本"，否则 rpm 会被 dpkg 抢先判成 apt
  pdir="$SCN_FIXTURES/scenario-kylin-rpm/bin:$(_scn_path_without "$tag" dpkg rpm)"
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile generic-kylin-v10
  rc=$?
  _SCN_RC=$rc
  mgr=$(awk -F'\t' '$1 == "sw.pkg.mgr" { print $2; exit }' "$(_scn_phase "$tag")/facts/sw.tsv" 2>/dev/null)
  assert_eq 'rpm' "$mgr" "Kylin 现场包管理器必须判成 rpm（dpkg 不在 PATH）"
  _scn_finish "$tag" scn13-kylin-rpm
}

# ---------------------------------------------------------------------------
# ⑭ 四口坏一口 → NET-003 只在坏的那个实例上 FAIL（验证 {inst} 作用域）
# ---------------------------------------------------------------------------
testcase_scn14_one_bad_port_of_four() {
  local tag=scn14 root pdir rc act
  root=$(_scn_root "$tag")
  # 板载第二口（0000:3b:00.1）驱动已绑定但没有 netdev，其余三口正常
  (PATH="$_SCN_ORIG_PATH"; rm -rf "$root/sys/class/net/eno2")
  pdir=$(_scn_path "$tag")
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  act=$(_scn_actual "$tag" NET-003)
  assert_contains "$act" '0000:3b:00.1' "NET-003 的 actual 必须指到坏的那个实例"
  assert_not_contains "$act" '0000:3b:00.0' "好口 3b:00.0 不得被算进 NET-003"
  assert_not_contains "$act" '0000:5e:00.0' "25G 口 5e:00.0 不得被算进 NET-003"
  _scn_finish "$tag" scn14-one-bad-port
}

# ---------------------------------------------------------------------------
# ⑮ 两档交付包：内部全量含 raw 全量；对外只含 FAIL/WARN 引用的证据；
#    产物名/格式说明必须与实际一致（本机没有 zip 时对外退化为 tar.gz）。
# ---------------------------------------------------------------------------
testcase_scn15_two_tier_package() {
  local tag=scn15 root pdir rc run phase
  root=$(_scn_root "$tag" scenario-secureboot-on)
  pdir=$(_scn_path "$tag" scenario-secureboot-on)
  _scn_run "$tag" "$root" "$pdir" snapshot --fast --profile h620-g50-ubuntu2404
  rc=$?
  _SCN_RC=$rc
  run=$(_scn_run_dir "$tag")
  phase=$(_scn_phase "$tag")

  # 1) 内部全量包：server-health-<机器>-<时间>.tar.gz（不含 -summary-）
  local internal
  internal=$(find "$run" -maxdepth 1 -type f -name 'server-health-*.tar.gz' ! -name 'server-health-summary-*' 2>/dev/null | head -n 1)
  assert_file_exists "$internal" "内部全量包已产出（server-health-*.tar.gz）"
  if [ -n "$internal" ]; then
    local raw_in_phase raw_in_tar facts_in_tar
    raw_in_phase=$(find "$phase/raw" -type f 2>/dev/null | wc -l | tr -d ' ')
    # 只数普通文件条目（tar 里目录条目以 / 结尾）
    raw_in_tar=$(tar -tzf "$internal" 2>/dev/null | grep '^\./raw/' | grep -vc '/$' || true)
    facts_in_tar=$(tar -tzf "$internal" 2>/dev/null | grep '^\./facts/' | grep -vc '/$' || true)
    assert_eq "$raw_in_phase" "${raw_in_tar:-0}" "内部包必须包含 raw/ 全量（phase raw 文件数 = 包内 raw 文件条目数）"
    assert_eq 'yes' "$([ "${facts_in_tar:-0}" -gt 0 ] && echo yes || echo no)" "内部包必须包含 facts/（至少一个文件）"
  fi

  # 2) 对外精简包：有 zip 时是 .zip，否则退化为同名 .tar.gz（内容一致）
  local external
  external=$(find "$run" -maxdepth 1 -type f -name 'server-health-summary-*' 2>/dev/null | head -n 1)
  assert_file_exists "$external" "对外精简包已产出（server-health-summary-*）"
  if [ -n "$external" ]; then
    local listing=''
    case "$external" in
      *.zip) listing=$(unzip -Z1 "$external" 2>/dev/null) ;;
      *.tar.gz) listing=$(tar -tzf "$external" 2>/dev/null) ;;
    esac
    assert_contains "$listing" 'summary.txt' "对外包含 summary.txt"
    assert_contains "$listing" 'health.json' "对外包含 health.json"
    assert_contains "$listing" 'report.html' "对外包含 report.html"
    assert_contains "$listing" 'evidence/' "对外证据放在 evidence/ 下"
    assert_eq '0' "$(printf '%s\n' "$listing" | grep -c '^\./raw/')" "对外包不得带 raw/ 全量（只带 evidence/）"

    # 对外 evidence 里的每个文件都必须被某条 FAIL/WARN 引用（多带一份就是泄露）
    local ev rel hit bad=''
    while IFS= read -r ev; do
      [ -n "$ev" ] || continue
      rel=${ev#./}
      rel=${rel#evidence/}
      hit=$(awk -F'\t' -v p="$rel" '($2 == "FAIL" || $2 == "WARN") && index($7, p) > 0 { c++ } END { print c + 0 }' "$phase/findings.tsv")
      [ "${hit:-0}" -gt 0 ] || bad="$bad $rel"
    done < <(printf '%s\n' "$listing" | grep '^\./evidence/' | grep -v '/$')
    assert_eq '' "${bad# }" "对外 evidence/ 里的文件必须都是 FAIL/WARN 引用过的证据"

    # 对外包的 NEXT-STEPS 不得带发送方本机绝对路径（内部包保持原文）
    local nxt
    nxt=''
    case "$external" in
      *.zip) nxt=$(unzip -p "$external" NEXT-STEPS.txt 2>/dev/null) ;;
      *.tar.gz) nxt=$(tar -xzOf "$external" ./NEXT-STEPS.txt 2>/dev/null) ;;
    esac
    assert_contains "$nxt" '下一步' "对外包内含 NEXT-STEPS.txt"
    assert_not_contains "$nxt" '/tmp/' "对外 NEXT-STEPS 不含发送方本机路径（/tmp/）"
    assert_not_contains "$nxt" 'C:\' "对外 NEXT-STEPS 不含 Windows 本机路径（C:\\）"
    assert_contains "$(cat "$phase/NEXT-STEPS.txt" 2>/dev/null)" "$phase" "内部包的 NEXT-STEPS 仍保留原始绝对路径"

    # 3) 产物名/格式说明与实际一致：summary 末行的「实际打包格式」必须点名实际文件
    local fmtline
    fmtline=$(grep '^实际打包格式：' "$phase/summary.txt" 2>/dev/null | tail -n 1)
    assert_contains "$fmtline" "$(basename "$external")" "summary 的「实际打包格式」必须点名实际对外包文件名"
    assert_contains "$fmtline" '内部全量' "summary 的「实际打包格式」必须说明内部包"
    case "$external" in
      *.zip) assert_contains "$fmtline" 'zip' "有 zip 时说明里要写 zip" ;;
      *.tar.gz) assert_contains "$fmtline" 'tar.gz' "退化时必须写明 tar.gz" ;;
    esac
  fi

  assert_contains "$(cat "$phase/NEXT-STEPS.txt" 2>/dev/null)" '对外精简包' "NEXT-STEPS 说明对外精简包"
  assert_contains "$(cat "$phase/NEXT-STEPS.txt" 2>/dev/null)" '内部全量包' "NEXT-STEPS 说明内部全量包"
  _scn_finish "$tag" scn15-two-tier-pack
}

# ---------------------------------------------------------------------------
# 跨层契约守卫：collect_* 产出的 key 必须覆盖 rules/*.rules 引用的每一个 key
#   任一侧把 key 改名（采集侧改名 / 规则侧改名）都会让这里报红。
#   覆盖不到的 key 必须在 tests/expectations/contract-allowlist.txt 里写明原因，
#   并且仍然要能在**约定的产出方**里 grep 到（改名照样报红）。
# ---------------------------------------------------------------------------
_scn_key_regex() {
  local k=${1-}
  k=${k//\{inst\}/$'\001'}
  k=${k//./\\.}
  k=${k//\*/.*}
  k=${k//$'\001'/.*}
  printf '^%s$' "$k"
}

testcase_contract_rule_keys_covered_by_facts() {
  local tag=contract root pdir keys rules allow missing='' k re
  root=$(_scn_root "$tag")
  pdir=$(_scn_path "$tag")

  _scn_run "$tag-fast" "$root" "$pdir" snapshot --fast --profile generic-linux
  assert_eq 0 "$?" "契约守卫：健康机快检退出码 0（日志：$_SCN_LOG）"
  _scn_run "$tag-full" "$root" "$pdir" full --profile generic-linux
  assert_eq 0 "$?" "契约守卫：健康机全量退出码 0（日志：$_SCN_LOG）"

  keys=$(
    {
      cat "$(_scn_phase "$tag-fast")"/facts/*.tsv 2>/dev/null
      cat "$(_scn_phase "$tag-full")"/facts/*.tsv 2>/dev/null
    } | awk -F'\t' 'NF >= 2 { print $1 }' | sort -u
  )
  assert_contains "$keys" 'platform.cpu.count' "契约守卫：健康机应产出 platform.cpu.count（采集侧未改名）"
  assert_contains "$keys" 'nic.0000:5e:00.0.netdev_count' "契约守卫：健康机应产出 nic.*.netdev_count"

  rules=$(awk -F'|' '!/^[[:space:]]*#/ && NF >= 10 { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $4); if ($4 != "") print $4 }' \
    "$SH_PKG_DIR"/rules/*.rules | sort -u)
  [ -n "$rules" ] || assert_eq '有规则 key' '空' "契约守卫：必须能从 rules/*.rules 读出 key"

  # 1) 允许清单：带内夹具刻意覆盖不到的 key（每条都要写明原因 + 约定产出方）
  local allow_file="$SCN_EXPECT/contract-allowlist.txt"
  assert_file_exists "$allow_file" "契约守卫：允许清单存在"
  local aline akey afile alit areason
  local -a allowed=()
  while IFS='|' read -r akey afile alit areason; do
    case "${akey:-}" in '' | '#'*) continue ;; esac
    allowed+=("$akey")
    local n
    n=$(grep -c -F "$alit" "$SH_PKG_DIR/$afile" 2>/dev/null || true)
    assert_eq 'yes' "$([ "${n:-0}" -gt 0 ] && echo yes || echo no)" \
      "契约守卫：允许清单里的 $akey 必须在 $afile 里仍能 grep 到「$alit」（改名即报红）"
  done <"$allow_file"

  # 2) 其余 key：必须至少有 fixture 事实被它匹配到
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    re=$(_scn_key_regex "$k")
    if printf '%s\n' "$keys" | grep -qxE "$re"; then
      continue
    fi
    local skip=0 a
    for a in ${allowed[@]+"${allowed[@]}"}; do
      if [ "$a" = "$k" ]; then
        skip=1
        break
      fi
    done
    [ "$skip" -eq 1 ] && continue
    missing="$missing $k"
  done <<<"$rules"

  assert_eq '' "${missing# }" "契约守卫：rules/*.rules 引用的 key 必须都被夹具事实覆盖（未被覆盖的 key 列在这里）"
}

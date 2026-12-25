#!/usr/bin/env bash
# 平台/固件采集用例（计划 Task 3）
#
# 夹具全部在 $SH_TMP 里现造：/proc 与 /sys/class/dmi 用目录树模拟（read_sys 只认 $SH_ROOT 前缀），
# dmidecode 用假脚本（真 dmidecode 需要 root 且内容随机型变化，无法作断言）。
. "$SH_PKG_DIR/lib/collect-platform.sh"

_PLAT_ORIG_PATH=${_PLAT_ORIG_PATH:-$PATH}

# _plat_isolated_path <tag> → 只含最小 coreutils 的目录；刻意不含 dmidecode（验证缺命令不中断）
_plat_isolated_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-plat-$tag"
  local c p
  (PATH="$_PLAT_ORIG_PATH"; rm -rf "$dir")
  (PATH="$_PLAT_ORIG_PATH"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp ls sort head tail tee ln; do
    p=$( (PATH="$_PLAT_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_PLAT_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

# _plat_reset_facts：同一用例文件里的 testcase 共用一个 FACTS_DIR，起步先清掉上一轮输出
_plat_reset_facts() {
  rm -f "${FACTS_DIR:-}/platform.tsv" "${FACTS_DIR:-}/env.tsv"
}

# _plat_fact_evidence <domain> <key> → 该 fact 的 evidence 列
_plat_fact_evidence() {
  awk -F'\t' -v k="${2-}" '$1 == k { print $4; exit }' "${FACTS_DIR:-}/${1-}.tsv" 2>/dev/null
}

# _plat_make_root <dir> [cpu数]：造 /proc/cpuinfo、/proc/cmdline、tainted、DMI bios_version
_plat_make_root() {
  local root=${1-} cpus=${2:-2} i
  mkdir -p "$root/proc/sys/kernel" "$root/sys/class/dmi/id"
  : >"$root/proc/cpuinfo"
  for ((i = 0; i < cpus; i++)); do
    {
      printf 'processor\t: %d\n' "$i"
      printf 'vendor_id\t: GenuineIntel\n'
      printf 'model name\t: Intel(R) Xeon(R) Gold 6230 CPU @ 2.10GHz\n'
      printf '\n'
    } >>"$root/proc/cpuinfo"
  done
  printf 'BOOT_IMAGE=/vmlinuz-6.8.0-71-generic root=/dev/mapper/vg-root ro quiet splash\n' >"$root/proc/cmdline"
  printf '0\n' >"$root/proc/sys/kernel/tainted"
  printf '5.30\n' >"$root/sys/class/dmi/id/bios_version"
}

# _plat_make_dmidecode <dir> [basic|all-empty]：造假 dmidecode（只认 -t 17）
_plat_make_dmidecode() {
  local bin=${1-} variant=${2:-basic}
  mkdir -p "$bin"
  if [ "$variant" = all-empty ]; then
    cat >"$bin/dmidecode" <<'EOF'
#!/usr/bin/env bash
cat <<'DMI'
# dmidecode 3.3
Handle 0x0010, DMI type 17, 40 bytes
Memory Device
	Total Width: Unknown
	Size: No Module Installed
	Locator: DIMM0000

Handle 0x0011, DMI type 17, 40 bytes
Memory Device
	Total Width: Unknown
	Size: Not Installed
	Locator: DIMM0001
DMI
EOF
  else
    cat >"$bin/dmidecode" <<'EOF'
#!/usr/bin/env bash
cat <<'DMI'
# dmidecode 3.3
Getting SMBIOS data from sysfs.
SMBIOS 3.2.0 present.

Handle 0x0010, DMI type 17, 40 bytes
Memory Device
	Array Handle: 0x0009
	Total Width: 72 bits
	Data Width: 64 bits
	Size: 64 GB (Single Rank)
	Form Factor: DIMM
	Locator: DIMM0000
	Speed: 2933 MT/s
	Manufacturer: Hynix

Handle 0x0011, DMI type 17, 40 bytes
Memory Device
	Array Handle: 0x0009
	Total Width: 72 bits
	Data Width: 64 bits
	Size: 32768 MB
	Form Factor: DIMM
	Locator: DIMM0001
	Speed: 2933 MT/s
	Manufacturer: Hynix

Handle 0x0012, DMI type 17, 40 bytes
Memory Device
	Array Handle: 0x0009
	Total Width: Unknown
	Size: No Module Installed
	Locator: DIMM0002
DMI
EOF
  fi
  chmod +x "$bin/dmidecode"
}

testcase_platform_cpu_bios_cmdline_dimm() {
  _plat_reset_facts
  local RAW_DIR="$SH_TMP/raw-plat-basic"
  local root="$SH_TMP/platroot-basic"
  _plat_make_root "$root" 4
  local bin="$SH_TMP/plat-bin-basic"
  _plat_make_dmidecode "$bin"
  local SH_ROOT="$root"
  local PATH="$bin:$PATH"

  collect_platform

  assert_eq '4' "$(fact_get platform 'platform.cpu.count')" "4 个逻辑 CPU"
  assert_eq 'Intel(R) Xeon(R) Gold 6230 CPU @ 2.10GHz' "$(fact_get platform 'platform.cpu.model')" "CPU 型号"
  assert_eq '5.30' "$(fact_get platform 'platform.bios.version')" "BIOS 版本（read_sys）"
  assert_contains "$(fact_get platform 'platform.kernel.cmdline')" 'quiet' "内核命令行原文"
  assert_eq '0' "$(fact_get platform 'platform.tainted')" "taint 原值"
  assert_eq '2' "$(fact_get platform 'platform.dimm.count')" "已插 2 条 DIMM（空槽不计）"
  assert_eq '2' "$(fact_count platform 'platform.dimm.size_mb')" "每条 DIMM 一行"
  assert_eq '65536' "$(fact_get platform 'platform.dimm.size_mb')" "GB 换算成 MB（「32 GB (Single Rank)」这类尾随修饰语也要能解析）"
  assert_eq '' "$([ -s "$RAW_DIR/collect-platform-dmidecode-t17.txt" ] || printf 'missing')" "dmidecode 原始证据已落盘"
}

testcase_platform_all_slots_empty() {
  _plat_reset_facts
  local RAW_DIR="$SH_TMP/raw-plat-empty"
  local root="$SH_TMP/platroot-empty"
  _plat_make_root "$root" 2
  local bin="$SH_TMP/plat-bin-empty"
  _plat_make_dmidecode "$bin" all-empty
  local SH_ROOT="$root"
  local PATH="$bin:$PATH"

  collect_platform

  assert_eq '0' "$(fact_get platform 'platform.dimm.count')" "dmidecode 成功但没有已插 DIMM → 写 0"
  assert_eq '0' "$(fact_count platform 'platform.dimm.size_mb')" "空槽不写 size_mb"
}

testcase_platform_no_dmidecode_keeps_other_keys() {
  _plat_reset_facts
  local RAW_DIR="$SH_TMP/raw-plat-nodmi"
  local root="$SH_TMP/platroot-nodmi"
  _plat_make_root "$root" 2
  local SH_ROOT="$root"
  local PATH
  PATH=$(_plat_isolated_path nodmi)

  local rc
  collect_platform
  rc=$?

  assert_eq 0 "$rc" "缺 dmidecode 时正常返回"
  assert_eq '2' "$(fact_get platform 'platform.cpu.count')" "CPU 计数不受影响"
  assert_eq '5.30' "$(fact_get platform 'platform.bios.version')" "BIOS 版本不受影响"
  fact_get platform 'platform.dimm.count' >/dev/null
  assert_eq 1 "$?" "缺 dmidecode → 不写 dimm 计数（规则层退 SKIP）"
}

testcase_platform_arm_cpuinfo_fallback() {
  _plat_reset_facts
  local RAW_DIR="$SH_TMP/raw-plat-arm"
  local root="$SH_TMP/platroot-arm"
  mkdir -p "$root/proc"
  {
    printf 'processor\t: 0\n'
    printf 'BogoMIPS\t: 50.00\n'
    printf '\n'
    printf 'Hardware\t: H3C S920X00\n'
  } >"$root/proc/cpuinfo"
  local SH_ROOT="$root"
  local PATH
  PATH=$(_plat_isolated_path arm)

  collect_platform

  assert_eq '1' "$(fact_get platform 'platform.cpu.count')" "1 个 CPU"
  assert_eq 'H3C S920X00' "$(fact_get platform 'platform.cpu.model')" "无 model name 时退 Hardware 行"
  fact_get platform 'platform.bios.version' >/dev/null
  assert_eq 1 "$?" "DMI 读不到 → 不写 bios.version"
}

testcase_platform_bmc_version_from_env() {
  _plat_reset_facts
  local RAW_DIR="$SH_TMP/raw-plat-bmc"
  local root="$SH_TMP/platroot-bmc"
  _plat_make_root "$root" 2
  local SH_ROOT="$root"
  local PATH
  PATH=$(_plat_isolated_path bmc)

  fact_add env bmc.version '2.15.0' 'raw/detect-ipmitool-mc-info.txt:7'
  collect_platform

  assert_eq '2.15.0' "$(fact_get platform 'platform.bmc.version')" "复用 env 的 bmc.version"
  assert_eq 'raw/detect-ipmitool-mc-info.txt:7' "$(_plat_fact_evidence platform 'platform.bmc.version')" "证据也复用 env"

  # env.tsv 里有值但第 4 列（evidence）为空 → 不写：绝不编造 raw/detect-ipmitool-mc-info.txt:1 这种假证据
  _plat_reset_facts
  printf 'bmc.version\t2.15.0\tin-band\t\t\n' >"${FACTS_DIR:-}/env.tsv"
  collect_platform
  fact_get platform 'platform.bmc.version' >/dev/null
  assert_eq 1 "$?" "env.tsv 无 evidence 列 → 不写 platform.bmc.version"

  # env 里没有 bmc.version（detect_env 未跑或无带内 IPMI）时不写该 key
  _plat_reset_facts
  collect_platform
  fact_get platform 'platform.bmc.version' >/dev/null
  assert_eq 1 "$?" "env 无 bmc.version → 不写 platform.bmc.version"
}

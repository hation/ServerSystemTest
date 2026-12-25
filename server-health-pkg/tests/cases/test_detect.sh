#!/usr/bin/env bash
# 环境探测用例：SH_ROOT 指向夹具 /sys、
# PATH 收紧到"最小 coreutils 软链 + 夹具 bin"，让宿主机的 uname/mokutil/dpkg/
# systemd-detect-virt/rpm 一律不可见（否则 kernel/virtual/pkgmgr 由宿主环境决定，用例不可复现）。
. "$SH_PKG_DIR/lib/detect.sh"

# _isolated_path <tag> → 只含最小 coreutils 的目录（run_cmd 依赖 timeout/setsid，
# 测试框架本身依赖 awk/grep/sort，故一并软链）
# 注意：用例会**改写并保留** PATH，后一个 testcase 起步时 PATH 已经被收窄；
# 因此建软链必须用 source 时刻记下的原始 PATH，否则第二个用例连 ln/rm/mkdir 都找不到。
_DETECT_ORIG_PATH=${_DETECT_ORIG_PATH:-$PATH}

_isolated_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-$tag"
  local c p
  (PATH="$_DETECT_ORIG_PATH"; rm -rf "$dir")
  (PATH="$_DETECT_ORIG_PATH"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp od ls sort head tail tee ln; do
    p=$( (PATH="$_DETECT_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_DETECT_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

testcase_detect_h620() {
  local RAW_DIR="$SH_TMP/raw-h620"
  SH_ROOT="$FIXTURES/detect-h620/root"
  PATH="$(_isolated_path h620):$FIXTURES/detect-h620/bin"
  detect_env

  assert_eq 'H620-G50' "$(fact_get env 'model')" "机型"
  assert_eq '6.8.0-71-generic' "$(fact_get env 'kernel')" "内核"
  assert_eq 'disabled' "$(fact_get env 'secure_boot')" "Secure Boot"
  assert_eq 'sn' "$(fact_get env 'id_quality')" "序列号可信"
  assert_eq 'H620G50SN0001' "$(fact_get env 'machine_id')" "machine_id 取可信序列号"
  assert_eq 'ubuntu' "$(fact_get env 'os.id')" "发行版 ID"
  assert_eq '24.04' "$(fact_get env 'os.version')" "发行版版本"
  assert_eq 'x86_64' "$(fact_get env 'arch')" "架构"
  assert_eq '5.30' "$(fact_get env 'bios.version')" "BIOS 版本"
  assert_eq 'h620g50' "$(fact_get env 'hostname')" "主机名"
  assert_eq '0' "$(fact_get env 'tainted')" "tainted 标记"
  assert_eq 'apt' "$(fact_get env 'pkgmgr')" "包管理器（夹具 dpkg）"

  # 宿主隔离自证：隔离 PATH 里没有 ipmitool / systemd-detect-virt，两个 key 必须不写
  fact_get env 'bmc.version' >/dev/null
  assert_eq 1 "$?" "无带内 IPMI 时不写 bmc.version（由规则层退 SKIP）"
  fact_get env 'virtual' >/dev/null
  assert_eq 1 "$?" "无 systemd-detect-virt 时不写 virtual（不受宿主 WSL 影响）"
}

testcase_detect_placeholder_id() {
  local RAW_DIR="$SH_TMP/raw-placeholder"
  SH_ROOT="$FIXTURES/detect-placeholder/root"
  PATH="$(_isolated_path placeholder):$FIXTURES/detect-placeholder/bin"
  detect_env

  assert_eq 'placeholder' "$(fact_get env 'id_quality')" "白牌占位序列号降级"
  assert_eq 'To be filled by O.E.M.' "$(fact_get env 'machine_id')" "machine_id 保留原值但标 placeholder"

  fact_get env 'model' >/dev/null
  assert_eq 1 "$?" "机型读不到时不写 key（不写 unknown 顶位）"
  fact_get env 'pkgmgr' >/dev/null
  assert_eq 1 "$?" "无 dpkg/rpm 时不写 pkgmgr（不写 unknown 顶位）"

  assert_eq 'unknown' "$(fact_get env 'secure_boot')" "mokutil 无结论且无 efivars 时写 unknown"
}

testcase_detect_warns_when_raw_dir_unset() {
  local RAW_DIR=''
  SH_ROOT="$FIXTURES/detect-h620/root"
  PATH="$(_isolated_path warn):$FIXTURES/detect-h620/bin"
  local out
  out=$(detect_env 2>&1)

  assert_contains "$out" 'RAW_DIR 未设置' "未设置 RAW_DIR 时提示调用方 export"
  assert_eq 'H620-G50' "$(fact_get env 'model')" "仍能探测（回退临时目录）"
}

testcase_detect_raw_dir_unwritable_returns_1() {
  # /proc 只读：mkdir 必然失败，用来模拟"输出目录不可写"
  local RAW_DIR='/proc/server-health-unwritable/raw'
  SH_ROOT="$FIXTURES/detect-h620/root"
  PATH="$(_isolated_path nowrite):$FIXTURES/detect-h620/bin"

  local out rc
  out=$(detect_env 2>&1)
  rc=$?
  assert_eq 1 "$rc" "raw 目录不可写时 detect_env 返回 1（不产出假绿）"
  assert_contains "$out" '/proc/server-health-unwritable/raw' "告警里带出错路径"
  assert_contains "$out" '原始证据目录' "告警里说明原因（原始证据目录）"

  fact_get env 'model' >/dev/null 2>&1
  assert_eq 1 "$?" "失败时不写任何 env fact"
}

testcase_machine_id_quality_placeholder_variants() {
  assert_eq 'placeholder' "$(machine_id_quality 'To be filled by O.E.M.' sn)" "DMI 占位串（带句点）"
  assert_eq 'placeholder' "$(machine_id_quality 'To be filled by O.E.M' sn)" "DMI 占位串（无句点）"
  assert_eq 'placeholder' "$(machine_id_quality 'To Be Filled By O.E.M' sn)" "DMI 占位串（首字母大写、无句点）"
  assert_eq 'placeholder' "$(machine_id_quality 'to be filled by o.e.m.' sn)" "DMI 占位串（小写）"
  assert_eq 'placeholder' "$(machine_id_quality 'System Serial Number' sn)" "System Serial Number"
  assert_eq 'placeholder' "$(machine_id_quality 'None' sn)" "None"
  assert_eq 'placeholder' "$(machine_id_quality 'Not Applicable' sn)" "Not Applicable"
  assert_eq 'placeholder' "$(machine_id_quality '' sn)" "空值"
  assert_eq 'sn' "$(machine_id_quality 'H620G50SN0001' sn)" "正常序列号仍可信"
  assert_eq 'uuid' "$(machine_id_quality '8f2a1c3e-4b5d-6e7f-8a9b-0c1d2e3f4a5b' uuid)" "正常 UUID"
}

#!/usr/bin/env bash
# 环境探测用例：SH_ROOT 指向夹具 /sys、假命令放 PATH，零硬件复现"这台机器是什么"（设计 §4.3）
. "$SH_PKG_DIR/lib/detect.sh"

testcase_detect_h620() {
  SH_ROOT="$FIXTURES/detect-h620/root"
  PATH="$FIXTURES/detect-h620/bin:$PATH"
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
  assert_eq 'apt' "$(fact_get env 'pkgmgr')" "包管理器"

  fact_get env 'bmc.version' >/dev/null
  assert_eq 1 "$?" "无带内 IPMI 时不写 bmc.version（由规则层退 SKIP）"
}

testcase_detect_placeholder_id() {
  SH_ROOT="$FIXTURES/detect-placeholder/root"
  PATH="$FIXTURES/detect-placeholder/bin:$PATH"
  detect_env

  assert_eq 'placeholder' "$(fact_get env 'id_quality')" "白牌占位序列号降级"
  assert_eq 'To be filled by O.E.M.' "$(fact_get env 'machine_id')" "machine_id 保留原值但标 placeholder"

  fact_get env 'model' >/dev/null
  assert_eq 1 "$?" "机型读不到时不写 key（不写 unknown 顶位）"

  assert_eq 'unknown' "$(fact_get env 'secure_boot')" "mokutil 无结论且无 efivars 时写 unknown"
}

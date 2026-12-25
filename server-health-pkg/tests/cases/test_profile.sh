#!/usr/bin/env bash
# Profile 用例：INI 解析、期望 PCI、阈值回退、ignore 命中、裸机 expected_absent（设计 §4.4 / §10）
. "$SH_PKG_DIR/lib/profile.sh"

testcase_profile_h620() {
  profile_load h620-g50-ubuntu2404
  assert_eq 0 "$?" "Profile 加载成功"
  assert_eq 'h620-g50-ubuntu2404' "${PROFILE_NAME:-}" "导出 PROFILE_NAME"
  assert_eq 'H620-G50' "$(profile_get target model)" "机型"
  assert_eq '15b3:101d|2|mlx5_core|25g-data' "$(profile_expected_pci | head -1)" "期望 PCI 首行"
  assert_eq '105' "$(profile_threshold temp.mlx_asic_warn_c 999)" "阈值来自 profile"
  assert_eq '999' "$(profile_threshold temp.not_exist_c 999)" "缺省回退"
  profile_ignored 'ps3stor module verification failed'
  assert_eq 0 "$?" "命中 ignore"
  profile_ignored '一条无害的日志'
  assert_eq 1 "$?" "未命中 ignore"
}

testcase_profile_kylin_not_locked() {
  profile_load generic-kylin-v10
  assert_eq '' "$(profile_get target kernel)" "麒麟通用 Profile 不锁内核"
  assert_eq 'rpm' "$(profile_get target pkgmgr)" "包管理器为 rpm"
}

testcase_profile_barebone_expected_absent() {
  profile_load r3215-barebone
  assert_eq 'cpu | 0' "$(profile_get expected_absent cpu.1)" "无 CPU 用 expected_absent 表达（不是 FAIL 期望）"
  assert_eq 'dimm | 0' "$(profile_get expected_absent dimm.1)" "无内存用 expected_absent 表达"
  assert_eq '1ff2:20a2|0||hba-slot' "$(profile_expected_pci | tail -1)" "空字段保留占位不省略"
}

testcase_profile_whitelabel_barebone() {
  profile_load r6240h0-whitelabel-barebone
  assert_eq 'unknown' "$(profile_get target vendor)" "白牌 vendor=unknown"
  assert_eq '12' "$(profile_get target backplane.bays)" "12 盘位背板"
}

testcase_profile_load_unknown_returns_1() {
  profile_load no-such-profile >/dev/null 2>&1
  assert_eq 1 "$?" "未知 Profile 返回 1"
}

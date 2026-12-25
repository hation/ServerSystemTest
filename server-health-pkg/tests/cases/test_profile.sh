#!/usr/bin/env bash
# Profile 用例：INI 解析、期望 PCI、阈值回退、ignore 命中、裸机 expected_absent、
# 期望值分级（profile_verified / profile_kernel_lock_mode）可读（设计 §4.4 / §10）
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

# ignore 里的 * 必须当通配符：journalctl 行永远带时间戳/主机名前缀与 unit 后缀
testcase_profile_ignored_glob_matches_prefixed_line() {
  profile_load generic-kylin-v10
  local line
  line='2026-12-25T10:00:00+0800 kylin01 systemd[1]: warning: file /usr/lib/systemd/system/docker.service: No such file or directory'
  profile_ignored "$line"
  assert_eq 0 "$?" "带时间戳前缀的 journalctl 行命中含 * 的 ignore 规则"
  profile_ignored '2026-12-25T10:00:00+0800 kylin01 kernel: unrelated message'
  assert_eq 1 "$?" "无关行不命中"
}

# 期望值分级：估算值不硬 FAIL（verified=no 由规则层降级 WARN）
testcase_profile_verified() {
  local p
  for p in h620-g50-ubuntu2404 r3215-barebone r6240h0-whitelabel-barebone generic-linux; do
    profile_load "$p"
    assert_eq 'yes' "$(profile_verified)" "$p 有明确设计依据 → verified=yes"
  done
  for p in generic-kylin-v10 r6240h0-ubuntu2404-gpu; do
    profile_load "$p"
    assert_eq 'no' "$(profile_verified)" "$p 含估算字段 → verified=no（比对不符降 WARN）"
  done
}

# 内核校验精度：base 只比 X.Y.Z（补丁号差异 WARN），exact 逐字，off 不校验
testcase_profile_kernel_lock_mode() {
  profile_load h620-g50-ubuntu2404
  assert_eq 'base' "$(profile_kernel_lock_mode)" "H620 只比基础版本（补丁号差异只 WARN）"
  profile_load generic-kylin-v10
  assert_eq 'off' "$(profile_kernel_lock_mode)" "麒麟通用不锁内核"
  profile_load r6240h0-ubuntu2404-gpu
  assert_eq 'off' "$(profile_kernel_lock_mode)" "GPU 机型不锁内核"
}

testcase_profile_kernel_lock_mode_and_verified_defaults() {
  local tmp="$SH_TMP/bare.profile"
  printf '[meta]\nname = bare\n\n[target]\nmodel = X\n' >"$tmp"
  profile_load "$tmp"
  assert_eq 'base' "$(profile_kernel_lock_mode)" "缺 kernel_lock 时默认 base"
  assert_eq 'no' "$(profile_verified)" "缺 verified 时默认 no"

  # 旧写法兼容：yes→base、no→off；未知值按 base（宁可 WARN，不误 FAIL）
  printf '[meta]\nname = bare2\nverified = YES\n\n[target]\nkernel_lock = yes\n' >"$tmp"
  profile_load "$tmp"
  assert_eq 'base' "$(profile_kernel_lock_mode)" "旧值 yes 映射为 base"
  assert_eq 'yes' "$(profile_verified)" "verified 大小写不敏感"

  printf '[meta]\nname = bare3\n\n[target]\nkernel_lock = no\n' >"$tmp"
  profile_load "$tmp"
  assert_eq 'off' "$(profile_kernel_lock_mode)" "旧值 no 映射为 off"

  printf '[meta]\nname = bare4\n\n[target]\nkernel_lock = typo\n' >"$tmp"
  profile_load "$tmp"
  assert_eq 'base' "$(profile_kernel_lock_mode)" "未知值按 base 兜底"
}

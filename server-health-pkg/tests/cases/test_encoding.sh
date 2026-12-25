#!/usr/bin/env bash
# 编码红线：脚本 / 规则 / Profile / 模板一律 LF，禁止 CRLF 混入

testcase_no_crlf_in_scripts() {
  local bad
  bad=$(grep -rlU $'\r' "$SH_PKG_DIR" --include='*.sh' --include='*.rules' --include='*.profile' --include='*.tpl' || true)
  assert_eq '' "$bad" "禁止 CRLF 混入脚本/规则/模板"
}

#!/usr/bin/env bash
# Live / WinPE / 只读介质 / 脱敏 / 采集前自检（计划 Task 13；设计 §8.3 §8.4 §9）
#
# 覆盖：
#   1) Live 判定：/run/live 标记 → live；安装系统的空 /cdrom 目录 → inband；根为 squashfs → live
#   2) WinPE 判定：给出"只跑带外"的判定函数（供编排层调用）
#   3) 只读介质保护：输出目录落在只读挂载点 → 中文原因 + 非 0，且不写 /tmp、/var/lib，不留探针
#   4) 路径含空格（/mnt/My USB/out）全流程可用
#   5) verify-pre：全 PASS 可继续；缺 awk / 缺基础命令 / 磁盘不足 / RAW_DIR 不可写 / Profile 不存在 各一条
#   6) trim-raw：超限按头尾各 200 行裁剪、findings 引用的关键文件不动、summary 侧有说明；未超限不动
#   7) sanitize-dir：整目录凭据剔除、幂等、不破坏 findings 11 列与 facts 5 列
. "$SH_PKG_DIR/lib/live.sh"

# ---------------------------------------------------------------------------
# 用例内小工具（不进 lib，避免污染运行时契约）
# ---------------------------------------------------------------------------

# _live_sandbox：每个用例独立沙箱目录（落在 CASE_DIR 下，由测试入口统一清理）
_live_sandbox() {
  mktemp -d "$CASE_DIR/tc.XXXXXX"
}

# _live_reset_env：清掉上一个用例留下的运行环境（SH_ROOT / 挂载表 / 判定结果）
_live_reset_env() {
  SH_ROOT=''
  SH_MOUNTS_FILE=''
  SH_WRITE_PROBE_REASON=''
  SH_MODE=inband
  SH_MODE_REASON=''
  SH_WINPE=no
  SH_WINPE_REASON=''
}

# _live_stub_bin <目标目录> [要排除的命令...]：把真实命令软链进一个裁剪后的 PATH 目录
#   用来模拟目标机"缺 awk / 缺 coreutils"，不依赖真去卸载软件包
_live_stub_bin() {
  local dest=$1
  shift
  local c p skip excl
  mkdir -p "$dest"
  for c in bash grep sed cat date mkdir rm mv cp find du wc tr sort head tail od mktemp dirname basename timeout df uname chmod ln ls; do
    skip=0
    for excl in "$@"; do
      if [ "$c" = "$excl" ]; then
        skip=1
      fi
    done
    if [ "$skip" -eq 1 ]; then
      continue
    fi
    p=$(command -v "$c" 2>/dev/null) || continue
    ln -sf "$p" "$dest/$c"
  done
}

# _live_gen_lines <文件> <行数> <标签>：造大文件（每行 ~40 字节，10 万行 ≈ 4MB）
_live_gen_lines() {
  awk -v n="$2" -v tag="$3" 'BEGIN {
    for (i = 1; i <= n; i++) printf "%s-第%06d行 填充内容 abcdefghijklmnopqrst\n", tag, i
  }' >"$1"
}

# _live_dir_cksum <目录>：目录下全部文件的 cksum 汇总（用于幂等比对，路径含空格也安全）
_live_dir_cksum() {
  local dir=${1-}
  local f sum=''
  while IFS= read -r -d '' f; do
    sum="$sum${f#$dir}=$(cksum <"$f" 2>/dev/null)"
  done < <(find "$dir" -type f -print0 2>/dev/null)
  printf '%s' "$sum"
}

# ---------------------------------------------------------------------------
# 1) Live 判定
# ---------------------------------------------------------------------------

testcase_live_detect_marker_run_live() {
  _live_reset_env
  local d
  d=$(_live_sandbox)
  mkdir -p "$d/root/run/live"
  SH_ROOT="$d/root"
  printf '/dev/loop0 / squashfs ro 0 0\n' >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  live_detect >"$d/out.txt" 2>&1
  assert_eq 0 "$?" "live_detect 恒返回 0"
  assert_eq 'live' "$SH_MODE" "有 /run/live 标记 → live"
  assert_contains "$SH_MODE_REASON" '/run/live' "中文原因指名命中的标记"
  assert_eq 0 "$(live_is_live; echo $?)" "live_is_live 返回 0"
}

testcase_live_detect_installed_when_no_marker() {
  _live_reset_env
  local d
  d=$(_live_sandbox)
  # 安装系统上 /cdrom、/media/cdrom 是空挂载点目录（常见误判源），不能只凭"目录存在"就判 live
  mkdir -p "$d/root/cdrom" "$d/root/media/cdrom" "$d/root/var/log"
  SH_ROOT="$d/root"
  printf '/dev/sda2 / ext4 rw,relatime 0 0\n' >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  live_detect >"$d/out.txt" 2>&1
  assert_eq 'inband' "$SH_MODE" "无 Live 标记 → inband（不是 live）"
  assert_contains "$SH_MODE_REASON" 'ext4' "原因里给出根文件系统类型"
  live_is_live
  assert_eq 1 "$?" "inband 时 live_is_live 返回 1"
}

testcase_live_detect_squashfs_root() {
  _live_reset_env
  local d
  d=$(_live_sandbox)
  mkdir -p "$d/root"
  SH_ROOT="$d/root"
  printf '/dev/loop2 %s squashfs ro,relatime 0 0\n' "$d/root" >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  live_detect >"$d/out.txt" 2>&1
  assert_eq 'live' "$SH_MODE" "根文件系统为 squashfs → live"
  assert_contains "$SH_MODE_REASON" 'squashfs' "原因里给出 squashfs"
}

testcase_live_detect_cdrom_only_is_not_live() {
  _live_reset_env
  local d
  d=$(_live_sandbox)
  mkdir -p "$d/root/cdrom"
  SH_ROOT="$d/root"
  # /cdrom 存在但只是 ext4 的可写目录（不是镜像介质），不能误判成 Live
  printf '/dev/sda2 %s/cdrom ext4 rw 0 0\n/dev/sda2 / ext4 rw 0 0\n' "$d/root" >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  live_detect >"$d/out.txt" 2>&1
  assert_eq 'inband' "$SH_MODE" "可写 /cdrom 目录不判 live"
}

# ---------------------------------------------------------------------------
# 2) WinPE：只跑带外
# ---------------------------------------------------------------------------

testcase_winpe_detect_oob_only() {
  _live_reset_env
  local d rc
  d=$(_live_sandbox)
  mkdir -p "$d/root/Windows/System32"
  SH_ROOT="$d/root"

  live_winpe_detect >"$d/w.out" 2>&1
  assert_eq 'yes' "$SH_WINPE" "WinPE 目录结构 → SH_WINPE=yes"
  assert_contains "$SH_WINPE_REASON" 'WinPE' "给出中文原因"

  live_winpe_oob_only >"$d/oob.out" 2>&1
  rc=$?
  assert_eq 0 "$rc" "WinPE → 只跑带外（返回 0）"
  assert_contains "$(cat "$d/oob.out")" '只做带外' "提示只做带外"

  _live_reset_env
  mkdir -p "$d/root2"
  SH_ROOT="$d/root2"
  live_winpe_oob_only >"$d/normal.out" 2>&1
  assert_eq 1 "$?" "普通环境不强制只跑带外"
  assert_eq 'no' "$SH_WINPE" "普通环境 SH_WINPE=no"
}

# ---------------------------------------------------------------------------
# 3) 只读介质保护 / 输出目录解析
# ---------------------------------------------------------------------------

testcase_resolve_out_default_not_tmp() {
  _live_reset_env
  local d p
  d=$(_live_sandbox)
  # 默认值必须由"当前目录"推出（./server-health-out），而不是写死 /tmp 或 /var/lib。
  # 说明：测试沙箱本身落在 /tmp 下，所以这里断言的是"默认相对当前目录"，不是"路径不含 /tmp"。
  p=$(cd "$d" && live_resolve_out 2>/dev/null)
  assert_eq "$d/server-health-out" "$p" "默认输出目录为 ./server-health-out"
  assert_not_contains "$p" '/tmp/server-health-out' "默认输出不得直接落 /tmp/server-health-out"
  assert_not_contains "$p" '/var/lib' "默认输出不得落 /var/lib"
  assert_file_exists "$p" "默认输出目录被创建"
}

testcase_resolve_out_readonly_mount_refuses() {
  _live_reset_env
  local d out tmpw rc txt leaked
  d=$(_live_sandbox)
  out="$d/out"
  mkdir -p "$out"
  printf '/dev/sdb1 %s iso9660 ro,nosuid,nodev 0 0\n' "$out" >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"
  tmpw="$d/tmpdir"
  mkdir -p "$tmpw"

  txt=$(TMPDIR="$tmpw" live_resolve_out "$out" 2>&1)
  rc=$?
  assert_eq 1 "$rc" "输出目录在只读挂载点 → 返回非 0（不静默降级）"
  assert_contains "$txt" '只读' "中文原因说明只读"
  assert_contains "$txt" "$out" "原因里给出具体路径"
  assert_contains "$txt" '--out' "给出替代路径建议"
  assert_dir_empty "$out" "只读挂载点下不留任何探针文件"
  assert_dir_empty "$tmpw" "没有偷偷写临时目录"

  leaked=$(find /var/lib -maxdepth 1 -name 'server-health*' 2>/dev/null | wc -l | tr -d ' ')
  assert_eq 0 "${leaked:-0}" "不得在 /var/lib 下建产物目录"
}

testcase_resolve_out_rejects_root() {
  _live_reset_env
  local d rc txt
  d=$(_live_sandbox)
  txt=$(cd "$d" && live_resolve_out / 2>&1)
  rc=$?
  assert_eq 2 "$rc" "拒绝把输出写到根目录（参数错误码 2）"
  assert_contains "$txt" '根目录' "中文原因说明拒绝根目录"
}

# ---------------------------------------------------------------------------
# 4) 路径含空格：全流程
# ---------------------------------------------------------------------------

testcase_space_path_full_flow() {
  _live_reset_env
  local d base escaped out rc
  d=$(_live_sandbox)
  base="$d/My USB"
  mkdir -p "$base"
  # 挂载表里空格按 \040 转义（与 /proc/mounts 一致）
  escaped=$(printf '%s' "$base" | sed 's/ /\\040/g')
  printf '/dev/sdc1 %s vfat rw,relatime 0 0\n' "$escaped" >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  assert_contains "$(live_mount_info "$base/out")" 'My USB' "挂载表里的 \\040 能被解回真空格"

  out=$(live_resolve_out "$base/out" 2>"$d/resolve.err")
  rc=$?
  assert_eq 0 "$rc" "含空格路径可解析"
  assert_eq "$base/out" "$out" "输出路径原样返回（stdout 只有路径，提示走 stderr）"

  mkdir -p "$out/raw" "$out/facts"
  printf 'k\tv\tin-band\traw/x.txt:1\t\n' >"$out/facts/env.tsv"
  printf '正常行\npassword=SpacePwd9\n' >"$out/raw/t.txt"

  live_verify_pre --out "$out" --raw "$out/raw" --profile generic-linux >"$d/verify.out" 2>&1
  rc=$?
  assert_eq 0 "$rc" "含空格路径自检通过"
  assert_contains "$(cat "$d/verify.out")" '[PASS]' "自检输出 PASS 项"

  live_sanitize_dir "$out" >"$d/san.out" 2>&1
  assert_eq 0 "$?" "含空格路径脱敏成功"
  assert_eq 0 "$(grep -c 'SpacePwd9' "$out/raw/t.txt" 2>/dev/null || true)" "含空格路径里的凭据也被清除"

  live_trim_raw "$out/raw" >"$d/trim.out" 2>&1
  assert_eq 0 "$?" "含空格路径裁剪不报错"
}

# ---------------------------------------------------------------------------
# 5) verify-pre
# ---------------------------------------------------------------------------

testcase_verify_pre_all_pass() {
  _live_reset_env
  local d out rc txt
  d=$(_live_sandbox)
  out="$d/out"
  live_verify_pre --out "$out" --raw "$out/raw" --profile generic-linux >"$d/v.out" 2>&1
  rc=$?
  txt=$(cat "$d/v.out")
  assert_eq 0 "$rc" "自检结果：可继续"
  assert_contains "$txt" '[PASS] bash' "bash 版本项 PASS"
  assert_contains "$txt" '[PASS] awk' "awk 项 PASS"
  assert_contains "$txt" 'Profile' "Profile 项有输出"
  assert_contains "$txt" '可继续' "结论为可继续"
  assert_not_contains "$txt" '[FAIL]' "无 FAIL 项"
}

testcase_verify_pre_missing_awk_fails() {
  _live_reset_env
  local d bin out rc txt
  d=$(_live_sandbox)
  bin="$d/bin"
  _live_stub_bin "$bin" awk
  out="$d/out"
  (PATH="$bin"; live_verify_pre --out "$out" --raw "$out/raw" --profile generic-linux) >"$d/v.out" 2>&1
  rc=$?
  txt=$(cat "$d/v.out")
  assert_eq 1 "$rc" "缺 awk → 需中止（返回 1）"
  assert_contains "$txt" '[FAIL]' "有 FAIL 项"
  assert_contains "$txt" 'awk' "FAIL 项指名缺 awk"
  assert_contains "$txt" '需中止' "结论为需中止"
}

testcase_verify_pre_missing_coreutils_fails() {
  _live_reset_env
  local d bin out rc txt
  d=$(_live_sandbox)
  bin="$d/bin"
  _live_stub_bin "$bin" find wc tr
  out="$d/out"
  (PATH="$bin"; live_verify_pre --out "$out" --raw "$out/raw" --profile generic-linux) >"$d/v.out" 2>&1
  rc=$?
  txt=$(cat "$d/v.out")
  assert_eq 1 "$rc" "缺基础命令 → 需中止"
  assert_contains "$txt" 'find' "FAIL 项列出缺 find"
  assert_contains "$txt" 'wc' "FAIL 项列出缺 wc"
}

testcase_verify_pre_low_disk_fails() {
  _live_reset_env
  local d bin out rc txt
  d=$(_live_sandbox)
  bin="$d/bin"
  mkdir -p "$bin"
  cat >"$bin/df" <<'STUB'
#!/usr/bin/env bash
echo 'Filesystem     1024-blocks     Used Available Capacity Mounted on'
echo '/dev/sda1        472000000 471900000    100000      100% /'
STUB
  chmod +x "$bin/df"
  out="$d/out"
  (PATH="$bin:$PATH"; live_verify_pre --out "$out" --raw "$out/raw" --profile generic-linux) >"$d/v.out" 2>&1
  rc=$?
  txt=$(cat "$d/v.out")
  assert_eq 1 "$rc" "磁盘剩余不足 → 需中止"
  assert_contains "$txt" '磁盘' "FAIL 项说明磁盘剩余不足"
  assert_contains "$txt" '97' "FAIL 项给出实测剩余（97 MB）"
}

testcase_verify_pre_raw_dir_unwritable_fails() {
  _live_reset_env
  local d out raw rc txt
  d=$(_live_sandbox)
  out="$d/out"
  raw="$d/raw"
  mkdir -p "$raw"
  printf '/dev/sdd1 %s ext4 ro 0 0\n' "$raw" >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  live_verify_pre --out "$out" --raw "$raw" --profile generic-linux >"$d/v.out" 2>&1
  rc=$?
  txt=$(cat "$d/v.out")
  assert_eq 1 "$rc" "RAW_DIR 不可写 → 需中止"
  assert_contains "$txt" '原始证据目录' "FAIL 项指名原始证据目录"
  assert_contains "$txt" 'ro' "FAIL 项给出只读原因"
}

testcase_verify_pre_profile_missing_fails() {
  _live_reset_env
  local d out rc txt
  d=$(_live_sandbox)
  out="$d/out"
  live_verify_pre --out "$out" --raw "$out/raw" --profile no-such-profile >"$d/v.out" 2>&1
  rc=$?
  txt=$(cat "$d/v.out")
  assert_eq 1 "$rc" "Profile 不存在 → 需中止"
  assert_contains "$txt" 'Profile' "FAIL 项说明 Profile"
  assert_contains "$txt" 'no-such-profile' "FAIL 项给出具体的 Profile 名"
}

# ---------------------------------------------------------------------------
# 6) trim-raw
# ---------------------------------------------------------------------------

testcase_trim_raw_over_limit_keeps_critical() {
  _live_reset_env
  local d run raw rc big1 big2 crit_before crit_after txt
  d=$(_live_sandbox)
  run="$d/run"
  raw="$run/raw"
  mkdir -p "$raw"

  # 关键文件：被 findings 证据引用 → 一律不裁
  _live_gen_lines "$raw/dmesg-mlx5.txt" 3000 'crit'
  # 非关键大文件：每个 ≈ 4MB
  _live_gen_lines "$raw/nonkey-a.txt" 100000 'aaa'
  _live_gen_lines "$raw/nonkey-b.txt" 100000 'bbb'
  big1="$raw/nonkey-a.txt"
  big2="$raw/nonkey-b.txt"

  printf 'NET-008\tFAIL\tP0\t高温\t命中 High temperature\t期望：无\traw/dmesg-mlx5.txt:12-35\t影响\t建议\tdocs/runbook/NET-008.md\tin-band\n' \
    >"$run/findings.tsv"

  crit_before=$(cksum <"$raw/dmesg-mlx5.txt")
  live_trim_raw "$raw" --limit-mb 1 >"$d/trim.out" 2>&1
  rc=$?
  crit_after=$(cksum <"$raw/dmesg-mlx5.txt")
  txt=$(cat "$d/trim.out")

  assert_eq 0 "$rc" "裁剪后回到上限内"
  assert_eq "$crit_before" "$crit_after" "findings 引用的关键文件一个字节都不动"
  assert_line_count "$big1" 401 "非关键文件只剩头尾各 200 行 + 1 行说明"
  assert_line_count "$big2" 401 "第二个非关键文件同样被裁到 401 行"
  assert_contains "$(sed -n '1p' "$big1")" 'aaa-第000001行' "头 200 行是原文开头"
  assert_contains "$(sed -n '201p' "$big1")" '已裁剪' "第 201 行是裁剪说明"
  assert_contains "$(sed -n '401p' "$big1")" 'aaa-第100000行' "最后一行是原文结尾"
  assert_contains "$txt" '裁剪' "命令输出说明发生了裁剪"

  assert_file_exists "$raw/RAW-TRIM-NOTICE.txt" "raw/ 内留下裁剪说明"
  assert_file_exists "$run/summary-raw-trim.txt" "summary 侧留下可读说明"
  assert_contains "$(cat "$run/summary-raw-trim.txt")" '已裁剪' "summary 侧说明含裁剪清单"
  assert_contains "$(cat "$run/summary-raw-trim.txt")" 'dmesg-mlx5.txt' "summary 侧说明列出未裁剪的关键文件"
}

testcase_trim_raw_under_limit_untouched() {
  _live_reset_env
  local d run raw rc before after
  d=$(_live_sandbox)
  run="$d/run"
  raw="$run/raw"
  mkdir -p "$raw"
  _live_gen_lines "$raw/small.txt" 50 'small'
  printf 'oob\tyes\tin-band\traw/small.txt:1\t\n' >"$run/facts.tsv"

  before=$(cksum <"$raw/small.txt")
  live_trim_raw "$raw" >"$d/trim.out" 2>&1
  rc=$?
  after=$(cksum <"$raw/small.txt")

  assert_eq 0 "$rc" "未超限：返回 0"
  assert_eq "$before" "$after" "未超限：文件不动"
  assert_line_count "$raw/small.txt" 50 "行数保持 50"
  assert_file_absent "$raw/RAW-TRIM-NOTICE.txt" "未超限不产生裁剪说明"
  assert_file_absent "$run/summary-raw-trim.txt" "未超限不产生 summary 侧说明"
}

# ---------------------------------------------------------------------------
# 7) 脱敏
# ---------------------------------------------------------------------------

testcase_sanitize_stream_blocks_credentials() {
  local out
  out=$(printf 'user=admin\npassword=Secret123\nAuthorization: Basic eHg=\n--private key--\n正常行\n' | sanitize_stream)
  assert_eq 0 "$(printf '%s' "$out" | grep -ci 'secret123\|basic eHg' || true)" "凭据被清除"
  assert_contains "$out" '正常行' "正常行保留"
  assert_contains "$out" 'user=admin' "非敏感行原样保留"
}

testcase_sanitize_dir_removes_credentials_and_is_idempotent() {
  _live_reset_env
  local d first second rc hits
  d=$(_live_sandbox)
  mkdir -p "$d/run/raw" "$d/run/facts"
  printf 'user=admin\npassword=Secret123\nAuthorization: Bearer eyJhbGciOiJIUzI1NiJ9\n正常行 ok\n' \
    >"$d/run/raw/mixed.txt"
  printf 'token=abc123\n' >"$d/run/raw/token.txt"
  printf 'key\tvalue\tin-band\traw/mixed.txt:1\t\n' >"$d/run/facts/env.tsv"

  live_sanitize_dir "$d/run" >"$d/s1.out" 2>&1
  rc=$?
  assert_eq 0 "$rc" "脱敏退出码 0"
  hits=$(grep -rli 'secret123\|eyJhbGciOiJIUzI1NiJ9\|token=abc123' "$d/run" 2>/dev/null | wc -l | tr -d ' ')
  assert_eq 0 "${hits:-0}" "整目录不含任何凭据残留"
  assert_contains "$(cat "$d/run/raw/mixed.txt")" '正常行 ok' "正常行保留"
  assert_contains "$(cat "$d/run/raw/mixed.txt")" 'user=admin' "非敏感行保留"

  first=$(_live_dir_cksum "$d/run")
  live_sanitize_dir "$d/run" >"$d/s2.out" 2>&1
  second=$(_live_dir_cksum "$d/run")
  assert_eq "$first" "$second" "幂等：连跑两次结果完全一致"
}

testcase_sanitize_dir_keeps_tsv_structure() {
  _live_reset_env
  local d
  d=$(_live_sandbox)
  mkdir -p "$d/run/facts"
  # findings 11 列：命中的是 actual 列（第 5 列）。整行删掉会丢一条 FAIL，必须按列替换。
  printf 'NET-001\tFAIL\tP0\t登录口令检查\tpassword=Hunter2\t期望：无\traw/x.txt:1\t影响\t建议\tdocs/runbook/NET-001.md\tin-band\n' \
    >"$d/run/findings.tsv"
  # facts 5 列，第 5 列为空（行尾仍是 4 个 Tab）
  printf 'bmc.available\tyes\tin-band\traw/oob.log:1\t\n' >"$d/run/facts/bmc.tsv"
  printf 'k\ttoken=T0K3N\tin-band\traw/y.txt:1\t摘录\n' >"$d/run/facts/app.tsv"

  live_sanitize_dir "$d/run" >"$d/s.out" 2>&1
  assert_eq 0 "$?" "脱敏退出码 0"
  assert_eq 0 "$(grep -ci 'hunter2' "$d/run/findings.tsv" 2>/dev/null || true)" "findings 里的凭据被清除"
  assert_eq 0 "$(grep -ci 't0k3n' "$d/run/facts/app.tsv" 2>/dev/null || true)" "facts 里的凭据被清除"
  assert_tsv_columns "$d/run/findings.tsv" 11 "findings.tsv 仍是 11 列"
  assert_tsv_columns "$d/run/facts/bmc.tsv" 5 "facts 仍是 5 列（行尾空列不丢）"
  assert_tsv_columns "$d/run/facts/app.tsv" 5 "facts 行尾有值也是 5 列"
  assert_contains "$(cat "$d/run/findings.tsv")" 'FAIL' "FAIL 行没有被整行删掉"
  assert_contains "$(cat "$d/run/findings.tsv")" '已脱敏' "命中列被替换成脱敏标记"
}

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
#   8) T13 评审修复：JSON 整类跳过（不再产出非法 JSON）、写失败必须报错、参数缺值不得死循环、
#      已安装系统插数据光盘不判 live、--keep-lines 与说明口径一致、顿号/空格分隔的关键证据保护、
#      系统目录拒绝写入（/opt /root /var/log 改为允许 + WARN）、raw 目录不存在按参数错、
#      敏感词表单一来源、整文件命中留占位、
#      上限非数字回退 200、探针失败原因区分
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

# _live_run_isolated <bash 片段>：在独立 bash（加载 common.sh + live.sh）里跑片段，返回片段退出码
#   用 timeout 兜住"参数缺值导致的死循环"：超时 → 返回 124，调用方据此判红。
#   输出：片段 stdout+stderr，末尾附一行 RC=<片段退出码>。
_live_run_isolated() {
  local body=${1-} out rc
  out=$(timeout 5 bash -c "
    SH_PKG_DIR='$SH_PKG_DIR'
    SH_ROOT=''
    . \"\$SH_PKG_DIR/lib/common.sh\"
    . \"\$SH_PKG_DIR/lib/live.sh\"
    $body
    printf 'RC=%s\n' \"\$?\"
  " 2>&1)
  rc=$?
  printf '%s\n' "$out"
  return "$rc"
}

# _live_fake_cmd <目录> <命令名> <脚本正文>：造一个假命令（PATH 前置即可生效）
_live_fake_cmd() {
  local dir=$1 name=$2 body=$3
  mkdir -p "$dir"
  printf '%s\n' "$body" >"$dir/$name"
  chmod +x "$dir/$name"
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

# ---------------------------------------------------------------------------
# 8) C1：JSON 整类跳过（按行删会留下悬挂逗号 → 非法 JSON）
# ---------------------------------------------------------------------------

testcase_sanitize_dir_skips_json_entirely() {
  _live_reset_env
  local d rc before_sum before_raw txt
  d=$(_live_sandbox)
  mkdir -p "$d/run/raw"
  # 敏感词同时出现在「对象最后一个属性」的值里和「键名」上：
  # 按行剔除会删掉最后一行属性 → 留下悬挂逗号 → json.tool 直接 JSONDecodeError。
  cat >"$d/run/health.json" <<'JSON'
{
  "run": {
    "mode": "inband",
    "notes": "正常"
  },
  "password": "Hidden9",
  "tail_note": "password=Hidden9"
}
JSON
  cat >"$d/run/raw/redfish-manager.json" <<'JSON'
{
  "Id": "1",
  "FirmwareVersion": "2.30",
  "Password": "P@ss9"
}
JSON
  before_sum=$(cksum <"$d/run/health.json")
  before_raw=$(cksum <"$d/run/raw/redfish-manager.json")

  txt=$(live_sanitize_dir "$d/run" 2>&1)
  rc=$?
  assert_eq 0 "$rc" "跳过 JSON 不改变脱敏整体退出码"
  assert_eq "$before_sum" "$(cksum <"$d/run/health.json")" "health.json 一个字都不改（脱敏归属报告层字段级替换）"
  assert_eq "$before_raw" "$(cksum <"$d/run/raw/redfish-manager.json")" "raw/ 里的 JSON 同样整类跳过"
  assert_contains "$txt" 'JSON' "对跳过的 JSON 给出说明"
  assert_contains "$txt" '跳过' '说明里写清「跳过」而不是默默不动'

  if have python3; then
    python3 -m json.tool "$d/run/health.json" >/dev/null 2>&1
    assert_eq 0 "$?" "跳过 JSON 后 health.json 仍是合法 JSON（json.tool 通过）"
    python3 -m json.tool "$d/run/raw/redfish-manager.json" >/dev/null 2>&1
    assert_eq 0 "$?" "raw/ 里的 JSON 仍是合法 JSON"
  fi
}

# ---------------------------------------------------------------------------
# 9) C2：脱敏写失败必须报错（不能假绿 + 不能残留临时文件）
# ---------------------------------------------------------------------------

testcase_sanitize_dir_fails_loudly_when_write_fails() {
  _live_reset_env
  local d bin rc txt leftover
  d=$(_live_sandbox)
  bin="$d/bin"
  mkdir -p "$d/run/raw" "$d/run/facts"
  printf 'user=admin\npassword=Hidden9\n正常行 ok\n' >"$d/run/raw/mixed.txt"
  printf 'NET-001\tFAIL\tP0\t标题\tpassword=Hunter2\t期望\td\t影响\t建议\tdocs/r.md\tin-band\n' \
    >"$d/run/findings.tsv"
  # 假 mv：写回必失败（模拟只读介质 / 磁盘满 / 权限不足）
  _live_fake_cmd "$bin" mv '#!/usr/bin/env bash
echo "mv: 模拟写回失败" >&2
exit 1'

  txt=$(PATH="$bin:$PATH" live_sanitize_dir "$d/run" 2>&1)
  rc=$?
  assert_eq 2 "$rc" '写回失败必须返回非 0（不得报「脱敏完成」）'
  assert_contains "$txt" '[ERR]' "写回失败必须打 [ERR]"
  assert_contains "$txt" '脱敏' "错误信息说明是脱敏写回失败"
  leftover=$(find "$d/run" -name '*sh-sanitize*' 2>/dev/null | wc -l | tr -d ' ')
  assert_eq 0 "${leftover:-0}" "失败后不得残留 *.sh-sanitize.* 临时文件"
  assert_eq 1 "$(grep -c 'Hidden9' "$d/run/raw/mixed.txt" 2>/dev/null || true)" "文件确实没被改写（错误必须显式报出，不能假绿）"
}

# ---------------------------------------------------------------------------
# 10) C3：CLI 参数缺值必须返回 2（不能 shift 空转成死循环）
# ---------------------------------------------------------------------------

testcase_arg_missing_value_returns_2_not_hang() {
  _live_reset_env
  local opt out rc
  for opt in --profile --out --raw --min-free-mb; do
    out=$(_live_run_isolated "live_verify_pre $opt")
    rc=$?
    assert_eq 0 "$rc" "live_verify_pre $opt 缺值不得死循环（timeout 124 即失败）"
    assert_contains "$out" 'RC=2' "live_verify_pre $opt 缺值返回 2"
    assert_contains "$out" '缺少参数值' "live_verify_pre $opt 缺值给出中文原因"
  done

  for opt in --limit-mb --findings --keep-lines; do
    out=$(_live_run_isolated "live_trim_raw $opt")
    rc=$?
    assert_eq 0 "$rc" "live_trim_raw $opt 缺值不得死循环"
    assert_contains "$out" 'RC=2' "live_trim_raw $opt 缺值返回 2"
    assert_contains "$out" '缺少参数值' "live_trim_raw $opt 缺值给出中文原因"
  done
}

# ---------------------------------------------------------------------------
# 11) I1：已安装系统插数据光盘不得判成 Live
# ---------------------------------------------------------------------------

testcase_live_detect_installed_with_data_cdrom() {
  _live_reset_env
  local d
  d=$(_live_sandbox)
  mkdir -p "$d/root/media/cdrom"
  SH_ROOT="$d/root"
  # 已安装系统（根 ext4 rw）+ 光驱里插了一张 iso9660 数据盘：弱标记命中的是 /media/cdrom，不是根
  # 说明：SH_ROOT 是假根前缀，挂载表里的挂载点要跟着加前缀（真机上 SH_ROOT 为空，即 /media/cdrom）
  printf '/dev/sr0 %s/media/cdrom iso9660 ro,nosuid,nodev 0 0\n/dev/sda2 / ext4 rw,relatime 0 0\n' "$d/root" >"$d/mounts"
  SH_MOUNTS_FILE="$d/mounts"

  live_detect >"$d/out.txt" 2>&1
  assert_eq 'inband' "$SH_MODE" "根是已安装系统时，光驱里的只读光盘不构成 Live"
  assert_contains "$SH_MODE_REASON" 'ext4' "原因里给出根文件系统类型"

  # 反向保护：根是 squashfs（真 Live）时，弱标记/根文件系统判定仍要判 live
  printf '/dev/sr0 %s/media/cdrom iso9660 ro,nosuid,nodev 0 0\n/dev/loop0 / squashfs ro,relatime 0 0\n' "$d/root" >"$d/mounts2"
  SH_MOUNTS_FILE="$d/mounts2"
  live_detect >"$d/out2.txt" 2>&1
  assert_eq 'live' "$SH_MODE" "根是 squashfs 时仍判 live"
}

# ---------------------------------------------------------------------------
# 12) I2：--keep-lines 与裁剪说明口径必须一致
# ---------------------------------------------------------------------------

testcase_trim_raw_notice_reflects_keep_lines() {
  _live_reset_env
  local d run raw rc notice
  d=$(_live_sandbox)
  run="$d/run"
  raw="$run/raw"
  mkdir -p "$raw"
  _live_gen_lines "$raw/big.txt" 3000 'aaa'

  live_trim_raw "$raw" --limit-mb 0 --keep-lines 10 >"$d/trim.out" 2>&1
  rc=$?
  assert_eq 1 "$rc" "上限 0 MB 时裁完仍超限 → 1"
  assert_line_count "$raw/big.txt" 21 "按 --keep-lines 10 裁成 10 + 1 + 10 = 21 行"
  notice=$(cat "$run/summary-raw-trim.txt" 2>/dev/null)
  assert_contains "$notice" '头尾各 10 / 10' "summary 侧说明按实际 10/10 写"
  assert_not_contains "$notice" '200 / 200' "不得再写死头尾各 200 行"
  assert_contains "$(cat "$raw/RAW-TRIM-NOTICE.txt" 2>/dev/null)" '头尾各 10 / 10' "raw/ 侧说明同样按 10/10 写"
}

# ---------------------------------------------------------------------------
# 13) I3：关键证据按顿号分隔 / facts 引用的 raw 也要保护
# ---------------------------------------------------------------------------

testcase_trim_raw_keeps_critical_with_cjk_separator() {
  _live_reset_env
  local d run raw rc
  d=$(_live_sandbox)
  run="$d/run"
  raw="$run/raw"
  mkdir -p "$raw" "$run/facts"
  _live_gen_lines "$raw/a.txt" 3000 'aaa'
  _live_gen_lines "$raw/b.txt" 3000 'bbb'
  _live_gen_lines "$raw/c.txt" 3000 'ccc'
  _live_gen_lines "$raw/d.txt" 100000 'ddd'

  # 证据列用中文顿号分隔两个文件（现场手写/粘贴很常见）
  printf 'NET-008\tFAIL\tP0\t标题\t命中\td\traw/a.txt:1-9、raw/b.txt:20-30\t影响\t建议\tdocs/runbook/NET-008.md\tin-band\n' \
    >"$run/findings.tsv"
  # facts 第 4 列（evidence）引用的 raw 同样是关键证据
  printf 'k\tv\tin-band\traw/c.txt:1-5\t摘录\n' >"$run/facts/env.tsv"

  live_trim_raw "$raw" --limit-mb 0 >"$d/trim.out" 2>&1
  rc=$?
  assert_eq 1 "$rc" "关键证据不裁 → 裁完仍超限按 1 返回"
  assert_line_count "$raw/a.txt" 3000 "顿号前一个证据文件不裁"
  assert_line_count "$raw/b.txt" 3000 "顿号后一个证据文件不裁"
  assert_line_count "$raw/c.txt" 3000 "facts 第 4 列引用的 raw 不裁"
  assert_line_count "$raw/d.txt" 401 "没有被引用的文件照常裁到 401 行"
}

# ---------------------------------------------------------------------------
# 14) I4：系统目录不得成为输出目录（不写目标系统盘）
# ---------------------------------------------------------------------------

testcase_resolve_out_rejects_system_dirs() {
  _live_reset_env
  local d dir txt rc
  d=$(_live_sandbox)
  for dir in /etc /boot /usr /bin /sbin /lib /lib64 /var/lib; do
    txt=$(cd "$d" && live_resolve_out "$dir/sh-probe-t13" 2>&1)
    rc=$?
    assert_eq 2 "$rc" "拒绝把输出写到系统目录 $dir（参数错误码 2，不依赖权限）"
    assert_contains "$txt" '拒绝' "中文原因说明拒绝（$dir）"
  done
  assert_file_absent /etc/sh-probe-t13 "系统目录下不得真建出目录"
}

# ---------------------------------------------------------------------------
# 14b) 可用性口径：/opt 与 /root（root 的 cwd）允许写但要提示"落在系统盘"
#      工具装在 /opt、以 root 身份直接跑默认路径都是常见现场，硬拒会让工具没法用。
# ---------------------------------------------------------------------------

testcase_resolve_out_allows_opt_root_with_warn() {
  _live_reset_env
  local d dir txt rc
  d=$(_live_sandbox)
  for dir in /opt /root /var/log; do
    # 只验"路径策略"：把写探针替换成恒可写，避免用例依赖测试机对 /opt、/root 的写权限
    # （非 root 环境这两处本来不可写，但策略判定与权限无关）。
    txt=$(cd "$d" && live_media_writable() { return 0; }; live_resolve_out "$dir/sh-probe-t14" 2>&1)
    rc=$?
    assert_eq 0 "$rc" "允许把输出写到 $dir（不依赖权限）"
    assert_contains "$txt" '[WARN]' "允许但要提示（$dir）"
    assert_contains "$txt" '系统盘' "提示写明输出落在系统盘、不是 U 盘（$dir）"
    assert_not_contains "$txt" '拒绝' "不再硬拒（$dir）"
  done
  # /var/lib 仍在硬拒名单里（重启/清理即丢，且明确不许当输出）
  txt=$(cd "$d" && live_resolve_out /var/lib/sh-probe-t14 2>&1)
  rc=$?
  assert_eq 2 "$rc" "/var/lib 仍硬拒（2）"
  assert_contains "$txt" '拒绝' "/var/lib 给出中文拒绝原因"
}

# ---------------------------------------------------------------------------
# 15) Minor：raw 目录不存在按参数错（2），不与"仍超限(1)"混淆
# ---------------------------------------------------------------------------

testcase_trim_raw_missing_dir_is_param_error() {
  _live_reset_env
  local d rc txt
  d=$(_live_sandbox)
  txt=$(live_trim_raw "$d/no-such-raw" 2>&1)
  rc=$?
  assert_eq 2 "$rc" 'raw 目录不存在 → 参数错误 2（1 的含义是「裁完仍超限」）'
  assert_contains "$txt" '不存在' "给出中文原因"
}

# ---------------------------------------------------------------------------
# 16) Minor：敏感词表单一来源（只在 lib/common.sh 定义）
# ---------------------------------------------------------------------------

testcase_sanitize_pattern_single_source() {
  _live_reset_env
  local n out
  n=$(grep -c 'private\[ _-\]?key' "$SH_PKG_DIR/lib/live.sh" 2>/dev/null || true)
  assert_eq 0 "${n:-0}" "lib/live.sh 不得再自建一份敏感词表（防两处漂移）"
  assert_eq "$(sanitize_pattern)" "$SH_SANITIZE_PATTERN" "live.sh 的敏感词表取自 lib/common.sh"
  out=$(printf 'user=admin\npassword=Secret123\n正常行\n' | sanitize_stream)
  assert_not_contains "$out" 'Secret123' "sanitize_stream 仍按同一词表剔除凭据"
  assert_contains "$out" '正常行' "正常行保留"
}

# ---------------------------------------------------------------------------
# 17) Minor：整文件命中敏感词不得变成 0 字节（留占位说明）
# ---------------------------------------------------------------------------

testcase_sanitize_dir_all_lines_hit_keeps_notice() {
  _live_reset_env
  local d rc
  d=$(_live_sandbox)
  mkdir -p "$d/run/raw"
  printf 'password=OnlyLine1\ntoken=OnlyLine2\n' >"$d/run/raw/all-hidden.txt"

  live_sanitize_dir "$d/run" >"$d/s.out" 2>&1
  rc=$?
  assert_eq 0 "$rc" "整文件命中仍算脱敏成功"
  assert_line_count "$d/run/raw/all-hidden.txt" 1 "不能变成 0 字节：留一行脱敏占位说明"
  assert_contains "$(cat "$d/run/raw/all-hidden.txt")" '已脱敏' "占位行写明已脱敏"
  assert_eq 0 "$(grep -ci 'onlyline' "$d/run/raw/all-hidden.txt" 2>/dev/null || true)" "占位行不含任何原文凭据"
}

# ---------------------------------------------------------------------------
# 18) Minor：上限/裁剪行数非数字时回退 200（与 lib/report.sh 同口径）
# ---------------------------------------------------------------------------

testcase_trim_raw_invalid_limit_falls_back_200() {
  _live_reset_env
  local d run raw rc txt
  d=$(_live_sandbox)
  run="$d/run"
  raw="$run/raw"
  mkdir -p "$raw"
  _live_gen_lines "$raw/small.txt" 50 'small'

  txt=$(SH_RAW_LIMIT_MB='abc' live_trim_raw "$raw" 2>&1)
  rc=$?
  assert_eq 0 "$rc" "上限非数字时回退 200，小目录不裁剪"
  assert_contains "$txt" '200' "回退值 200 要写进日志"

  txt=$(live_trim_raw "$raw" --limit-mb 'xyz' 2>&1)
  rc=$?
  assert_eq 0 "$rc" "命令行 --limit-mb 非数字同样回退 200"
  assert_contains "$txt" '200' "回退值写进日志（--limit-mb）"
}

# ---------------------------------------------------------------------------
# 19) Minor：写探针失败原因要能区分（只读挂载 / 磁盘满 / 权限 / 写保护）
# ---------------------------------------------------------------------------

testcase_write_probe_reason_distinguishes_causes() {
  _live_reset_env
  local d bin txt
  d=$(_live_sandbox)
  bin="$d/bin"
  mkdir -p "$d/target"

  # 1) 可移动介质文件系统 → 介质写保护（vfat 上探针失败最常见的原因就是写保护开关）
  txt=$(_live_probe_fail_reason "$d/target" vfat /mnt/USB)
  assert_contains "$txt" '写保护' "vfat 上探针失败要判为介质写保护"
  assert_contains "$txt" 'vfat' "原因里带上文件系统类型"

  # 2) 剩余空间 0 → 磁盘已满（用假 df 制造）
  _live_fake_cmd "$bin" df '#!/usr/bin/env bash
echo "Filesystem     1024-blocks     Used Available Capacity Mounted on"
echo "/dev/sda1        472000000 472000000         0      100% /"'
  txt=$(PATH="$bin:$PATH" _live_probe_fail_reason "$d/target" ext4 /)
  assert_contains "$txt" '磁盘已满' "剩余 0 MB 要判为磁盘已满"

  # 3) 权限不足（非 root 才可构造）
  if [ "$(id -u 2>/dev/null)" != '0' ]; then
    mkdir -p "$d/locked"
    chmod 000 "$d/locked"
    txt=$(_live_probe_fail_reason "$d/locked" ext4 /)
    assert_contains "$txt" '权限不足' "目录不可写要判为权限不足"
    chmod 755 "$d/locked"
  fi
}

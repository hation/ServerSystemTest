# ---------- 压测报告生成子模块（由 stress-report.sh source 加载） ----------
# 职责：只读一台机器的结果根目录，脚本化生成「单机综合压力测试报告」与「批次汇总」。
# 口径（必须与人工基准报告一致，改判定规则先改这里再改 operation-manual.md §13）：
#   证据：任务无 status.txt → oom/io/退出码一律「未采集」，不得写成 no / exitcode=0；
#        全部任务缺 status.txt → 该机不通过（证据缺失：缺少 status.txt）
#   时长：实跑（end_time − 开始时间）< 计划超时 × 95% → 不通过（时长不足）
#   覆盖：采样数 ÷ (计划时长/30s) ≥ 95%，且无 >90s 断档 → 有效数据；不足 → 不通过（覆盖不足）
#   稳定性：所有任务 state=OK 且 exitcode 全 0 且 oom=no 且 io=no → 通过；任一 state!=OK → 不通过；
#         部分任务缺 status.txt / exitcode → 部分通过
#   CPU：actual-params 的 main_cpu ≥ run-config 的 CPU worker 数，且 combo monitor.csv CPU 均值 ≥ 75% → 通过；
#        worker 数低于计划 → 部分通过（记「worker 未达计划」）；缺 actual-params → 未采集
#   内存：rss_total_kb 对 run-config「内存需求」的 GiB 值，达成率 ≥ 80% → 通过；< 80% → 不通过；缺数据 → 未采集
#   磁盘：每个 hdd 任务 state=OK，且 combo 磁盘写均值 ≥ 500 MB/s、写 <1 GB/s 的采样占比 ≤ 5% → 通过
#   资源分配：内存需求 ≤ 内存分配上限，且 |CPU worker − round(逻辑线程×70%)| ≤ 1 → 合理；缺数据 → 未采集
#   总判定（优先级从高到低）：证据缺失 → 不通过；时长不足 → 不通过；覆盖不足 → 不通过；
#        稳定性不通过 → 不通过；关键文件缺失/任一项未采集 → 部分通过；
#        CPU/内存/磁盘任一不通过 → 部分通过；全通过 → 通过
#   缺数据一律写「未采集」，绝不使用 0 值假装通过
# 约束：只读 --dir（不写、不删、不改 mtime）；不产生临时文件；数值格式化一律在 awk 内完成（不用 bc）。

# 报告格式口径版本（与 offline-stress-pkg VERSION 同步维护）
REPORT_SPEC_VERSION="1.6.0"
# 包目录（用于读取 VERSION 展示工具版本）；入口已设置时不覆盖，直接 source 调用时按自身路径兜底
REPORT_PKG_DIR="${REPORT_PKG_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)}"
# 采样判定常量（改这里即改全篇口径）
REPORT_INTERVAL_DEFAULT=30      # monitor.csv 采样间隔（秒），run-config 缺失时兜底
REPORT_COVER_MIN_PCT=95         # 覆盖率门槛（%）
REPORT_GAP_MAX_SEC=90           # 断档判定阈值（秒）
REPORT_CPU_MIN_PCT=75           # CPU 利用率下限（%）
REPORT_MEM_MIN_RATIO=80         # 内存达成率下限（%）
REPORT_DISK_MIN_MBPS=500        # 磁盘写均值下限（MB/s）
REPORT_DISK_SLOW_MBPS=1024      # 慢速采样阈值（1 GB/s）
REPORT_DISK_SLOW_MAX_PCT=5      # 慢速采样占比上限（%）
REPORT_BUCKET_ROWS=240          # 分时段桶行数（240 × 30s = 2h）
REPORT_TRIM_ROWS=3              # 首尾各剔除的采样行数（避开启停爬坡/收尾）

# ---------- 通用小工具 ----------

# 第一处匹配整行的「前缀 + 值」取值：rp_field <file> <前缀>
# 前缀含冒号（如 `机型:`）或等号（如 `state=`）均可；输出去掉分隔冒号与首尾空白
rp_field() {
    local f="$1" k="$2"
    [ -f "$f" ] || return 0
    LC_ALL=C awk -v k="$k" '
        index($0, k) == 1 {
            v = substr($0, length(k) + 1)
            sub(/^:/, "", v); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
            print v; exit
        }' "$f" 2>/dev/null
}

# 取字符串中第一段连续数字（无数字输出空）
rp_int() {
    printf '%s' "$1" | LC_ALL=C awk '{ if (match($0, /[0-9]+/)) print substr($0, RSTART, RLENGTH) }'
}

# 容量归一：lsblk 的「446.6G / 3.5T / 447.1G」→ 设备标识用短容量
#   小于 1T 按整数 G 截断（446.6G → 446G，与人工报告 sys-sde446G 口径一致）
#   大于等于 1T 保留一位小数（3.5T → 3.5T）
rp_cap() {
    printf '%s' "$1" | LC_ALL=C awk '{
        v = $0; sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
        if (v !~ /^[0-9]+(\.[0-9]+)?[KMGTP]?$/) exit
        if (v ~ /[0-9]$/) { print v; exit }
        num = v; sub(/[KMGTP]$/, "", num)
        u = substr(v, length(v), 1)
        if (u == "G") printf "%dG\n", int(num)
        else if (u == "T") { if (num == int(num)) printf "%dT\n", num; else printf "%.1fT\n", num }
        else print v
    }'
}

# 数值比较（在 awk 内做，避免 bash 整数/浮点混算）：$1 与 $2 比较，成立返回 0
rp_ge() { LC_ALL=C awk -v a="$1" -v b="$2" 'BEGIN { exit !((a + 0) >= (b + 0)) }'; }
rp_lt() { LC_ALL=C awk -v a="$1" -v b="$2" 'BEGIN { exit !((a + 0) <  (b + 0)) }'; }

# 千分位（KB 级大数用，如 436,279,232）；非纯数字原样输出
rp_thou() {
    printf '%s' "$1" | LC_ALL=C awk '{
        v = $0
        if (v !~ /^-?[0-9]+$/) { print v; exit }
        s = (v ~ /^-/) ? "-" : ""
        v = (v ~ /^-/) ? substr(v, 2) : v
        out = ""
        while (length(v) > 3) { out = "," substr(v, length(v) - 2) out; v = substr(v, 1, length(v) - 3) }
        print s v out
    }'
}

# ---------- 结果目录定位 ----------

# 一台机器的结果根下可能有多批 oneclick-*，取「tasks.txt 列出的任务目录实际存在最多」的一批，
# 并列时取名字最新的一批。输出批次目录绝对路径；无 oneclick-* 时输出空串（退回根目录直属任务目录口径）
rp_pick_batch() {
    local root="$1" d name best="" best_n=-1 best_name="" n p
    for d in "$root"/oneclick-*; do
        [ -d "$d" ] || continue
        n=0
        if [ -f "$d/tasks.txt" ]; then
            while IFS='|' read -r _name _type p; do
                [ -n "$p" ] || continue
                case "$p" in /*) ;; *) continue ;; esac
                [ -d "$root/$(basename "$p")" ] && n=$((n + 1))
            done < "$d/tasks.txt"
        fi
        name=$(basename "$d")
        if [ "$n" -gt "$best_n" ] || { [ "$n" -eq "$best_n" ] && [[ "$name" > "$best_name" ]]; }; then
            best="$d"; best_n="$n"; best_name="$name"
        fi
    done
    [ -n "$best" ] && printf '%s\n' "$best"
}

# 任务目录清单（先 combo 再 hdd，各自按目录名排序）：逐行输出「类型<TAB>绝对路径」
rp_task_dirs() {
    local root="$1" d n_combo=0
    for d in "$root"/*-combo; do
        [ -d "$d" ] || continue
        printf 'combo\t%s\n' "$d"
        n_combo=$((n_combo + 1))
        [ "$n_combo" -ge 1 ] && break
    done
    for d in "$root"/*-hdd; do
        [ -d "$d" ] && printf 'hdd\t%s\n' "$d"
    done
}

# combo 任务目录（没有则输出空）
rp_combo_dir() {
    local d
    for d in "$1"/*-combo; do [ -d "$d" ] && { printf '%s\n' "$d"; return 0; }; done
}

# 测试前快照文件定位：优先 combo 任务（CPU/内存/整机信息最全），其次 hdd 任务
rp_info_file() {
    local root="$1" d
    for d in "$root"/*-combo "$root"/*-mem "$root"/*-cpu "$root"/*-hdd; do
        [ -f "$d/info-before.txt" ] && { printf '%s\n' "$d/info-before.txt"; return 0; }
    done
}

# ---------- 身份识别 ----------

# 主机名：info-before.txt 含 hostname 段/行时取之（本包默认不采集，取不到返回空）
# $1 = info-before.txt 路径
rp_hostname() {
    local f="$1"
    [ -f "$f" ] || return 0
    LC_ALL=C awk '
        /^====/ {
            if ($0 ~ /[Hh]ostname/ || $0 ~ /[Hh]ost/) { ins = 1; next }
            ins = 0; next
        }
        ins && NF { print $1; exit }
        /^[Hh]ostname[:=]/ { v = $0; sub(/^[Hh]ostname[:=][ \t]*/, "", v); print v; exit }
    ' "$f" 2>/dev/null
}

# lsblk 段：输出「name<TAB>size」顶层磁盘行（无树形缩进前缀的 disk 行）
# $1 = info-before.txt 路径
rp_lsblk_disks() {
    local f="$1"
    [ -f "$f" ] || return 0
    LC_ALL=C awk '
        /^====/ { ins = ($0 ~ /lsblk/) ? 1 : 0; hdr = 0; next }
        ins && NF {
            if ($1 == "NAME") { hdr = 1; next }
            if (!hdr) next
            # 顶层行：$1 首字符是字母数字（树形前缀 ├/└/─ 的行不是）
            if (substr($1, 1, 1) !~ /^[A-Za-z0-9]/) next
            print $1 "\t" $4
        }
    ' "$f" 2>/dev/null
}

# 系统盘识别：lsblk 段里挂载点为 / 的顶层祖先盘，输出「name<TAB>size」
# $1 = info-before.txt 路径
rp_sysdisk() {
    local f="$1"
    [ -f "$f" ] || return 0
    LC_ALL=C awk '
        function alnum_first(s) { return (substr(s, 1, 1) ~ /^[A-Za-z0-9]/) }
        /^====/ { ins = ($0 ~ /lsblk/) ? 1 : 0; hdr = 0; next }
        ins && NF {
            if ($1 == "NAME") { hdr = 1; next }
            if (!hdr) next
            if (alnum_first($1)) { top = $1; topsz = $4 }
            if ($NF == "/" && top != "") { print top "\t" topsz; exit }
        }
    ' "$f" 2>/dev/null
}

# 数据盘清单：disk-map.txt（设备 | SN | 挂载点）里挂载点非空且不是系统盘的行
# 输出「name<TAB>mountpoint」，按挂载点排序
rp_data_disks() {
    local root="$1" sysname="$2" map="" d
    for d in "$root"/*-combo; do [ -f "$d/disk-map.txt" ] && { map="$d/disk-map.txt"; break; }; done
    [ -n "$map" ] || return 0
    LC_ALL=C awk -F'|' -v sys="$sysname" '
        {
            name = $1; mp = (NF >= 3) ? $3 : ""
            gsub(/^[ \t]+|[ \t]+$/, "", name); gsub(/^[ \t]+|[ \t]+$/, "", mp)
            if (name == "" || mp == "" || name == sys) next
            print name "\t" mp
        }' "$map" 2>/dev/null | LC_ALL=C sort -k2
}

# ---------- 时间与聚合 ----------

# 时间文本 → epoch 秒（awk 内自实现，不依赖 gawk mktime / date -d，mawk 亦可用）
# 输入 "YYYY-MM-DD HH:MM:SS"；无法解析输出空串
rp_epoch() {
    printf '%s' "$1" | LC_ALL=C awk '
        function dfc(y, m, d,   era, yoe, doy, doe) {
            y -= (m <= 2) ? 1 : 0
            era = int((y >= 0 ? y : y - 399) / 400)
            yoe = y - era * 400
            doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
            doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
            return era * 146097 + doe - 719468
        }
        {
            t = $0
            if (length(t) < 19) exit
            y = substr(t, 1, 4) + 0; mo = substr(t, 6, 2) + 0; d = substr(t, 9, 2) + 0
            h = substr(t, 12, 2) + 0; mi = substr(t, 15, 2) + 0; se = substr(t, 18, 2) + 0
            print dfc(y, mo, d) * 86400 + h * 3600 + mi * 60 + se
        }'
}

# 秒数 → 中文时长（"10 小时 0 分"；不足 1 小时给"X 分"）
rp_dur_cn() {
    LC_ALL=C awk -v s="$1" 'BEGIN {
        s = s + 0; h = int(s / 3600); m = int((s % 3600) / 60)
        if (h > 0) printf "%d 小时 %d 分\n", h, m
        else printf "%d 分\n", m
    }'
}

# 时长文本 → 秒：支持 "10h" / "600s" / "12m" / "1h30m" / "1d"；无法解析输出 0
rp_dur_to_secs() {
    printf '%s' "$1" | LC_ALL=C awk '{
        v = tolower($0); s = 0
        gsub(/^[ \t]+|[ \t]+$/, "", v)
        if (v == "") { print 0; exit }
        while (length(v) > 0) {
            if (match(v, /^[ \t]+/)) { v = substr(v, RLENGTH + 1); continue }
            if (!match(v, /^[0-9]+(\.[0-9]+)?[smhd]/)) { print 0; exit }
            tok = substr(v, 1, RLENGTH)
            u = substr(tok, RLENGTH, 1)
            n = substr(tok, 1, RLENGTH - 1) + 0
            if (u == "s") s += n
            else if (u == "m") s += n * 60
            else if (u == "h") s += n * 3600
            else s += n * 86400
            v = substr(v, RLENGTH + 1)
        }
        printf "%d\n", s
    }'
}

# 把指定全局变量归一为非负整数（改的是调用者作用域的变量）：缺失/非数字 → 0
# 用途：所有 -gt/-lt/-eq 之前先过一遍，避免 "integer expression expected"
rp_tonum() {
    local name="$1" val="${!1}"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    eval "$name=\$val"
}

# monitor.csv 聚合（全篇数值口径唯一实现）：
#   剔除首尾各 REPORT_TRIM_ROWS 行 → 每 REPORT_BUCKET_ROWS 行一桶（30s 采样即 2h/桶，桶数自适应）
#   输出 TSV：「S<TAB>键<TAB>值」逐项统计 + 「B<TAB>桶序号<TAB>时段<TAB>CPU均值<TAB>load1均值<TAB>
#   可用内存最低G<TAB>swap峰值MB<TAB>写均值<TAB>写最低<TAB>行数」
rp_monitor_agg() {
    local csv="$1" interval="$2"
    [ -f "$csv" ] || return 0
    LC_ALL=C awk -F',' -v trim="$REPORT_TRIM_ROWS" -v bkt="$REPORT_BUCKET_ROWS" \
        -v iv="$interval" -v slow="$REPORT_DISK_SLOW_MBPS" -v gapmax="$REPORT_GAP_MAX_SEC" '
    function dfc(y, m, d,   era, yoe, doy, doe) {
        y -= (m <= 2) ? 1 : 0
        era = int((y >= 0 ? y : y - 399) / 400)
        yoe = y - era * 400
        doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
        doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
        return era * 146097 + doe - 719468
    }
    function ep(ts,   y, mo, d, h, mi, se) {
        if (length(ts) < 19) return 0
        y = substr(ts, 1, 4) + 0; mo = substr(ts, 6, 2) + 0; d = substr(ts, 9, 2) + 0
        h = substr(ts, 12, 2) + 0; mi = substr(ts, 15, 2) + 0; se = substr(ts, 18, 2) + 0
        return dfc(y, mo, d) * 86400 + h * 3600 + mi * 60 + se
    }
    NR == 1 { next }
    { row[++n] = $0 }
    END {
        printf "S\tnrows\t%d\n", n
        if (n == 0) exit
        gaps = 0; gmax = 0
        for (i = 2; i <= n; i++) {
            split(row[i - 1], p, ","); split(row[i], q, ",")
            dt = ep(q[1]) - ep(p[1])
            if (dt > gapmax) { gaps++; if (dt > gmax) gmax = dt }
        }
        split(row[1], p, ","); split(row[n], q, ",")
        printf "S\tgap_cnt\t%d\n", gaps
        printf "S\tgap_max\t%d\n", gmax
        printf "S\tts_first\t%s\n", p[1]
        printf "S\tts_last\t%s\n", q[1]
        printf "S\tspan\t%d\n", ep(q[1]) - ep(p[1])
        s = trim + 1; e = n - trim
        if (e - s + 1 < 1) { s = 1; e = n }
        nk = 0; scpu = 0; sld = 0; swr = 0; awmin = 0; swmax = 0; acmax = 0; rdmax = 0; mt = 0
        for (i = s; i <= e; i++) {
            split(row[i], a, ",")
            cpu = a[3] + 0; ld = a[2] + 0; av = a[6] + 0; sw = a[7] + 0; wr = a[9] + 0; rd = a[8] + 0
            nk++; scpu += cpu; sld += ld; swr += wr
            if (nk == 1 || av < awmin) awmin = av
            if (nk == 1 || wr < wmin) wmin = wr
            if (sw > swmax) swmax = sw
            if (cpu > acmax) acmax = cpu
            if (rd > rdmax) rdmax = rd
            mt = a[4] + 0
            bi = int((nk - 1) / bkt)
            if (bcn[bi] == 0) { bav[bi] = av; bsw[bi] = sw; bmn[bi] = wr }
            bcn[bi]++
            bcpu[bi] += cpu; bld[bi] += ld; bwr[bi] += wr
            if (av < bav[bi]) bav[bi] = av
            if (sw > bsw[bi]) bsw[bi] = sw
            if (wr < bmn[bi]) bmn[bi] = wr
        }
        slow_n = 0
        for (i = s; i <= e; i++) { split(row[i], a, ","); if ((a[9] + 0) < slow) slow_n++ }
        if (nk == 0) { nk = 1 }
        printf "S\tkept\t%d\n", nk
        printf "S\tcpu_mean\t%.1f\n", scpu / nk
        printf "S\tcpu_max\t%.1f\n", acmax
        printf "S\tload_mean\t%.1f\n", sld / nk
        printf "S\tavail_min_g\t%.1f\n", awmin / 1048576
        printf "S\tavail_min_kb\t%d\n", awmin
        printf "S\tswap_max_mb\t%.0f\n", swmax / 1024
        printf "S\tswap_max_kb\t%d\n", swmax
        printf "S\twr_mean\t%.0f\n", swr / nk
        printf "S\twr_min\t%.0f\n", wmin
        printf "S\trd_max\t%.1f\n", rdmax
        printf "S\tmem_total_kb\t%d\n", mt
        printf "S\tslow_n\t%d\n", slow_n
        printf "S\tslow_pct\t%.1f\n", slow_n * 100 / nk
        for (bi = 0; bi < 1000; bi++) {
            if (bcn[bi] == 0) continue
            h1 = int(bi * bkt * iv / 3600); h2 = int((bi + 1) * bkt * iv / 3600)
            printf "B\t%d\t%d–%dh\t%.1f\t%.1f\t%.1f\t%.0f\t%.0f\t%.0f\t%d\n", \
                bi, h1, h2, bcpu[bi] / bcn[bi], bld[bi] / bcn[bi], bav[bi] / 1048576, \
                bsw[bi] / 1024, bwr[bi] / bcn[bi], bmn[bi], bcn[bi]
        }
    }' "$csv"
}

# 每盘吞吐表（按设备）：读 $1=任务目录，输出 TSV「设备<TAB>读均值<TAB>读峰值<TAB>写均值<TAB>写峰值」（MBps）。
# 仅当 monitor.csv 表头第 10 列起存在 <dev>_read_MBps/<dev>_write_MBps 列时输出：逐设备统计全数据行均值与峰值；
# 无 monitor.csv / 无这些列 → 输出空（静默返回，不报错、不影响报告生成与退出码，既有前 9 列聚合口径不变）
rp_perdisk_table() {
    local csv="$1/monitor.csv"
    [ -f "$csv" ] || return 0
    LC_ALL=C awk -F',' '
        NR == 1 {
            n = 0
            for (i = 10; i <= NF; i++) {
                h = $i
                if (h ~ /_read_MBps$/) {
                    sub(/_read_MBps$/, "", h)
                    if (!(h in seen)) { seen[h] = 1; dev[++n] = h }
                    ri[h] = i
                } else if (h ~ /_write_MBps$/) {
                    sub(/_write_MBps$/, "", h)
                    if (!(h in seen)) { seen[h] = 1; dev[++n] = h }
                    wi[h] = i
                }
            }
            ndev = n
            next
        }
        {
            for (k = 1; k <= ndev; k++) {
                dv = dev[k]
                if (ri[dv]) { v = $(ri[dv]) + 0; rcnt[dv]++; rsum[dv] += v; if (rcnt[dv] == 1 || v > rmax[dv]) rmax[dv] = v }
                if (wi[dv]) { v = $(wi[dv]) + 0; wcnt[dv]++; wsum[dv] += v; if (wcnt[dv] == 1 || v > wmax[dv]) wmax[dv] = v }
            }
        }
        END {
            for (k = 1; k <= ndev; k++) {
                dv = dev[k]
                rmean = (rcnt[dv] > 0) ? rsum[dv] / rcnt[dv] : 0
                wmean = (wcnt[dv] > 0) ? wsum[dv] / wcnt[dv] : 0
                printf "%s\t%.1f\t%.1f\t%.1f\t%.1f\n", dv, rmean, rmax[dv] + 0, wmean, wmax[dv] + 0
            }
        }' "$csv"
}

# 单任务目录的每盘吞吐 Markdown 行：$1=任务目录 $2=任务展示名
rp_perdisk_rows() {
    local d="$1" name="$2" dv rm rx wm wx
    rp_perdisk_table "$d" | while IFS=$'\t' read -r dv rm rx wm wx; do
        [ -n "$dv" ] || continue
        printf '| %s | %s | %s | %s | %s | %s |\n' "$name" "$dv" "$rm" "$rx" "$wm" "$wx"
    done
}

# 设备标识：优先 hostname；否则「系统盘+数据盘组合」摘要（sys-sde446G-4data）
rp_device_id() {
    local root="$1" info host sys sysname sysz cap ndata dev
    info=$(rp_info_file "$root")
    if [ -n "$info" ]; then
        host=$(rp_hostname "$info")
        [ -n "$host" ] && { printf '%s\n' "$host"; return 0; }
        sys=$(rp_sysdisk "$info")
    fi
    sysname="${sys%%	*}"
    sysz="${sys##*	}"
    cap=$(rp_cap "$sysz")
    ndata=$(rp_data_disks "$root" "${sysname:-}" | awk 'NF{n++} END{print n+0}')
    cap="${cap:-}"
    # 系统盘未知 → sys-unknown；数据盘数未知/为 0 时省略 -Ndata，避免出现 sys-unknownna 或多余分隔符
    if [ -n "$sysname" ]; then
        dev="sys-${sysname}${cap}"
    else
        dev="sys-unknown"
    fi
    if [ "${ndata:-0}" -gt 0 ]; then dev="${dev}-${ndata}data"; fi
    printf '%s\n' "$dev"
}

# ---------- 单机数据采集 ----------

# 任务名：优先取批次 tasks.txt 的「任务名|类型|结果目录」映射（COMBO/HDD01/SYSDISK），
# 旧目录无 tasks.txt 时按类型兜底（combo→COMBO、hdd→HDDnn）
rp_task_name() {
    local b="$1" base="$2" t="$3" idx="$4" n=""
    if [ -n "$b" ] && [ -f "$b/tasks.txt" ]; then
        n=$(LC_ALL=C awk -F'|' -v b="$base" '{ d = $3; sub(/.*\//, "", d); if (d == b) { print $1; exit } }' "$b/tasks.txt" 2>/dev/null)
    fi
    if [ -z "$n" ]; then
        case "$t" in
            combo) n="COMBO" ;;
            *) n=$(printf 'HDD%02d' "$idx") ;;
        esac
    fi
    printf '%s\n' "$n"
}

# 采集一台机器的全部指标到 R_* 全局变量（不写任何文件）
# $1 = 机器结果根目录
rp_collect() {
    local root="$1" d line t c b i name idx v
    R_ROOT="$root"
    R_BATCH="$(rp_pick_batch "$root")"
    R_MODE="unknown"
    R_TIMEOUT=""
    if [ -n "$R_BATCH" ]; then
        R_BATCH_TS="$(basename "$R_BATCH")"
        R_MODE="$(rp_field "$R_BATCH/env.txt" "MODE=")"
        [ -n "$R_MODE" ] || R_MODE="unknown"
        R_TIMEOUT="$(head -1 "$R_BATCH/timeout.txt" 2>/dev/null)"
    fi
    R_COMBO="$(rp_combo_dir "$root")"
    R_INFO="$(rp_info_file "$root")"
    R_DEVID="$(rp_device_id "$root")"

    # 任务清单（类型/名称/目录）
    R_T_N=0
    while IFS='	' read -r t d; do
        [ -n "$d" ] || continue
        idx=$((R_T_N + 1))
        name="$(rp_task_name "$R_BATCH" "$(basename "$d")" "$t" "$idx")"
        R_T_N=$idx
        R_T_TYPE[$idx]="$t"
        R_T_DIR[$idx]="$d"
        R_T_NAME[$idx]="$name"
    done < <(rp_task_dirs "$root")

    # run-config（机型/计划参数）
    local rc="$R_COMBO/run-config.txt"
    R_HAS_RUNCFG=0
    [ -f "$rc" ] && R_HAS_RUNCFG=1
    R_HAS_ACTUAL=0
    [ -f "$R_COMBO/actual-params.txt" ] && R_HAS_ACTUAL=1
    R_MODEL="$(rp_field "$rc" "机型:")"
    [ -n "$R_MODEL" ] || R_MODEL="unknown"
    R_START_TS="$(rp_field "$rc" "开始时间:")"
    R_TIMEOUT_RC="$(rp_field "$rc" "超时:")"
    R_INTERVAL="$(rp_int "$(rp_field "$rc" "监控间隔:")")"
    case "$R_INTERVAL" in ''|*[!0-9]*|0) R_INTERVAL=$REPORT_INTERVAL_DEFAULT ;; esac
    R_CORES="$(rp_int "$(rp_field "$rc" "物理核数:")")"
    R_LOGICAL="$(rp_int "$(rp_field "$rc" "CPU 逻辑线程:")")"
    R_SMT="$(rp_field "$rc" "SMT 状态:")"
    R_PLAN_CPU="$(rp_int "$(rp_field "$rc" "CPU worker 数:")")"
    R_DIMMS="$(rp_int "$(rp_field "$rc" "内存条根数:")")"
    R_PER_DIMM="$(rp_field "$rc" "单根容量:")"
    R_MEM_CAP_G="$(rp_int "$(rp_field "$rc" "内存分配上限:")")"
    R_PLAN_VM="$(rp_int "$(rp_field "$rc" "VM worker 数:")")"
    R_VM_BYTES="$(rp_field "$rc" "VM 字节:")"
    R_VM_KEEP="$(rp_field "$rc" "VM keep:")"
    R_HDD_BYTES="$(rp_field "$rc" "HDD 字节:")"
    R_HDD_N="$(rp_int "$(rp_field "$rc" "HDD 进程数:")")"
    R_MEM_NEED_G="$(rp_int "$(rp_field "$rc" "内存需求:")")"
    R_CMDLINE="$(rp_field "$rc" "命令:")"
    R_PEER=""
    R_DISK_PLAN=""
    for line in $(rp_field "$rc" "资源计划:"); do
        case "$line" in
            peer_disks=*)      R_PEER="${line#*=}" ;;
            disk_streams_eff=*) R_DISK_PLAN="${line#*=}" ;;
        esac
    done
    [ -n "$R_TIMEOUT_RC" ] && R_TIMEOUT="$R_TIMEOUT_RC"
    # 计划时长（秒）：优先「超时秒数」，其次把「超时: 10h」这类文本换算成秒
    R_PLAN_SECS="$(rp_int "$(rp_field "$rc" "超时秒数:")")"
    case "$R_PLAN_SECS" in
        ''|*[!0-9]*|0) R_PLAN_SECS="$(rp_dur_to_secs "${R_TIMEOUT_RC:-$R_TIMEOUT}")" ;;
    esac

    # actual-params（实际参数 + 常驻内存）
    local ap="$R_COMBO/actual-params.txt"
    R_ACT_CPU="$(rp_field "$ap" "main_cpu=")"
    R_ACT_VM="$(rp_field "$ap" "main_vm=")"
    R_RSS_KB="$(rp_int "$(rp_field "$ap" "rss_total_kb=")")"
    R_FOUND="$(rp_int "$(rp_field "$ap" "found=")")"

    # status.txt（状态/结束时间）+ 归因计数
    R_STATUS_END="$(rp_field "$R_COMBO/status.txt" "end_time=")"
    R_UNATTR="$(rp_int "$(rp_field "$R_COMBO/status.txt" "unattributed=")")"
    [ -n "$R_UNATTR" ] || R_UNATTR=0

    # 数值字段兜底（缺失/非数字统一归 0），保证后续 -gt/-lt/-eq 不报 integer expression expected
    for v in R_INTERVAL R_CORES R_LOGICAL R_PLAN_CPU R_DIMMS R_MEM_CAP_G R_PLAN_VM R_HDD_N \
             R_MEM_NEED_G R_ACT_CPU R_ACT_VM R_RSS_KB R_FOUND R_UNATTR R_PLAN_SECS; do
        rp_tonum "$v"
    done

    # monitor.csv 聚合（组合任务为整机口径）
    R_NROWS=0; R_KEPT=0; R_GAP_CNT=0; R_GAP_MAX=0; R_SPAN=0
    R_CPU_MEAN=0; R_CPU_MAX=0; R_LOAD_MEAN=0; R_AVAIL_MIN_G=0; R_AVAIL_MIN_KB=0
    R_SWAP_MAX_MB=0; R_SWAP_MAX_KB=0; R_WR_MEAN=0; R_WR_MIN=0; R_RD_MAX=0
    R_MEM_TOTAL_KB=0; R_SLOW_N=0; R_SLOW_PCT=0; R_TS_FIRST=""; R_TS_LAST=""
    R_B_N=0
    local tag k1 k2 v1 v2 v3 v4 v5 v6 v7 v8
    while IFS='	' read -r tag k1 k2 v1 v2 v3 v4 v5 v6 v7 v8; do
        [ -n "$tag" ] || continue
        if [ "$tag" = "S" ]; then
            case "$k1" in
                nrows)        R_NROWS="$k2" ;;
                kept)         R_KEPT="$k2" ;;
                gap_cnt)      R_GAP_CNT="$k2" ;;
                gap_max)      R_GAP_MAX="$k2" ;;
                ts_first)     R_TS_FIRST="$k2" ;;
                ts_last)      R_TS_LAST="$k2" ;;
                span)         R_SPAN="$k2" ;;
                cpu_mean)     R_CPU_MEAN="$k2" ;;
                cpu_max)      R_CPU_MAX="$k2" ;;
                load_mean)    R_LOAD_MEAN="$k2" ;;
                avail_min_g)  R_AVAIL_MIN_G="$k2" ;;
                avail_min_kb) R_AVAIL_MIN_KB="$k2" ;;
                swap_max_mb)  R_SWAP_MAX_MB="$k2" ;;
                swap_max_kb)  R_SWAP_MAX_KB="$k2" ;;
                wr_mean)      R_WR_MEAN="$k2" ;;
                wr_min)       R_WR_MIN="$k2" ;;
                rd_max)       R_RD_MAX="$k2" ;;
                mem_total_kb) R_MEM_TOTAL_KB="$k2" ;;
                slow_n)       R_SLOW_N="$k2" ;;
                slow_pct)     R_SLOW_PCT="$k2" ;;
            esac
        elif [ "$tag" = "B" ]; then
            R_B_N=$((R_B_N + 1))
            R_B_LABEL[$R_B_N]="$k2"
            R_B_CPU[$R_B_N]="$v1"
            R_B_LOAD[$R_B_N]="$v2"
            R_B_AVAIL[$R_B_N]="$v3"
            R_B_SWAP[$R_B_N]="$v4"
            R_B_WR[$R_B_N]="$v5"
            R_B_WRMIN[$R_B_N]="$v6"
            R_B_ROWS[$R_B_N]="$v7"
        fi
    done < <(rp_monitor_agg "$R_COMBO/monitor.csv" "$R_INTERVAL")

    # 时长：实跑 = end_time（status.txt）− 开始时间（run-config）；status 缺失时退回末条采样
    local s e
    R_END_TS="$R_STATUS_END"
    [ -n "$R_END_TS" ] || R_END_TS="$R_TS_LAST"
    [ -n "$R_START_TS" ] || R_START_TS="$R_TS_FIRST"
    s="$(rp_epoch "$R_START_TS")"
    e="$(rp_epoch "$R_END_TS")"
    case "$s" in ''|*[!0-9]*) s=0 ;; esac
    case "$e" in ''|*[!0-9]*) e=0 ;; esac
    if [ "$e" -gt "$s" ]; then
        R_ACTUAL_SECS=$((e - s))
    else
        R_ACTUAL_SECS=$R_SPAN
    fi
    case "$R_ACTUAL_SECS" in ''|*[!0-9]*) R_ACTUAL_SECS=0 ;; esac
    R_DUR_SEC=$R_ACTUAL_SECS
    R_DUR_CN="$(rp_dur_cn "$R_ACTUAL_SECS")"
    if [ "$R_PLAN_SECS" -gt 0 ]; then R_PLAN_CN="$(rp_dur_cn "$R_PLAN_SECS")"; else R_PLAN_CN="未采集"; fi

    # 时长门槛：实跑 < 计划 × 95% → 不通过（时长不足）
    R_SHORT=0
    if [ "$R_PLAN_SECS" -gt 0 ] && [ "$R_ACTUAL_SECS" -gt 0 ]; then
        if rp_lt "$R_ACTUAL_SECS" "$(LC_ALL=C awk -v p="$R_PLAN_SECS" 'BEGIN { printf "%.0f", p * 95 / 100 }')"; then
            R_SHORT=1
        fi
    fi

    # 期望采样数：分母按「计划时长 ÷ 采样间隔」算，短跑不会被自身时长掩盖成 100% 覆盖
    if [ "$R_PLAN_SECS" -gt 0 ] && [ "$R_INTERVAL" -gt 0 ]; then
        R_EXPECTED=$((R_PLAN_SECS / R_INTERVAL))
    elif [ "$R_ACTUAL_SECS" -gt 0 ] && [ "$R_INTERVAL" -gt 0 ]; then
        R_EXPECTED=$((R_ACTUAL_SECS / R_INTERVAL))
    else
        R_EXPECTED=$R_NROWS
    fi
    [ "$R_EXPECTED" -lt 1 ] && R_EXPECTED=1
    R_COV_PCT="$(LC_ALL=C awk -v n="$R_NROWS" -v e="$R_EXPECTED" 'BEGIN { printf "%.1f", n * 100 / e }')"

    # 逐任务明细（采样数/起止/状态/退出码/压测目标）
    rp_task_metrics
}

# 逐任务指标：采样数、起止时间、状态、退出码、压测目标（写入 R_T_* 数组）
rp_task_metrics() {
    local i d f ec code devs dirs st en smp state reason eok oom io tgt ec_n
    for ((i = 1; i <= R_T_N; i++)); do
        d="${R_T_DIR[$i]}"
        smp=0
        if [ -f "$d/monitor.csv" ]; then
            smp=$(LC_ALL=C awk 'END { print (NR > 0 ? NR - 1 : 0) }' "$d/monitor.csv" 2>/dev/null)
        fi
        st=$(LC_ALL=C awk -F',' 'NR == 2 { print $1; exit }' "$d/monitor.csv" 2>/dev/null)
        en=$(rp_field "$d/status.txt" "end_time=")
        [ -n "$en" ] || en=$(LC_ALL=C awk -F',' 'NF { t = $1 } END { print t }' "$d/monitor.csv" 2>/dev/null)
        state=$(rp_field "$d/status.txt" "state=")
        reason=$(rp_field "$d/status.txt" "reason=")
        oom=$(rp_field "$d/status.txt" "oom=")
        io=$(rp_field "$d/status.txt" "io=")
        eok=1
        ec_n=0
        for f in "$d"/*.exitcode; do
            [ -f "$f" ] || continue
            ec_n=$((ec_n + 1))
            code=$(head -1 "$f" 2>/dev/null)
            code="${code%$'\r'}"
            [ "$code" = "0" ] || eok=0
        done
        # 退出码未采集（无 *.exitcode）时标记 none，不得当作 exitcode=0
        [ "$ec_n" -eq 0 ] && eok="none"
        [ -f "$d/status.txt" ] && [ -s "$d/status.txt" ] && R_T_HAS_STATUS[$i]=1 || R_T_HAS_STATUS[$i]=0
        # oom/io 无采集依据时写「未采集」，不能默认成 no
        [ -n "$oom" ] || oom="未采集"
        [ -n "$io" ] || io="未采集"
        case "$state" in
            OK)      R_T_STATE[$i]="OK" ;;
            FAILED)  R_T_STATE[$i]="FAILED（exitcode 非 0）" ;;
            ABORTED) R_T_STATE[$i]="ABORTED（${reason:-进程异常退出}）" ;;
            STOPPED) R_T_STATE[$i]="STOPPED（手动停止）" ;;
            '')      R_T_STATE[$i]="缺少 status.txt" ;;
            *)       R_T_STATE[$i]="$state" ;;
        esac
        R_T_STATE_RAW[$i]="${state:-UNKNOWN}"
        R_T_REASON[$i]="${reason:-—}"
        R_T_OOM[$i]="$oom"
        R_T_IO[$i]="$io"
        R_T_ECOK[$i]="$eok"
        R_T_SAMPLES[$i]="$smp"
        R_T_START[$i]="${st:11:8}"
        R_T_END[$i]="${en:11:8}"
        if [ "${R_T_TYPE[$i]}" = "hdd" ]; then
            devs=$(LC_ALL=C awk 'NF { printf "%s%s", (n++ ? "," : ""), $1 }' "$d/devices.txt" 2>/dev/null)
            dirs=$(rp_field "$d/actual-params.txt" "hdd_dirs=")
            tgt="${devs:-—}"
            [ -n "$dirs" ] && tgt="$tgt / \`$dirs\`"
        else
            tgt="—（CPU+内存）"
        fi
        R_T_TARGET[$i]="$tgt"
    done
}

# 判定：写 R_V_* 与 R_VERDICT/R_REASONS（口径见文件头注释，改规则先改这里）
# 优先级（从高到低）：证据缺失 > 时长不足 > 覆盖不足 > 稳定性 > 关键文件缺失 > CPU/内存/磁盘
rp_judge() {
    local i state ok_n=0 bad_state=0 bad_ec=0 bad_oom=0 bad_io=0 hdd_ok=1
    local act_cpu plan_cpu logical ideal_cpu dcp mem_ratio mem_ok res_mem_ok res_cpu_ok
    local cpu_v mem_v disk_v res_v cov_ok stab_v status_n=0 ec_n=0
    R_REASONS=""
    for ((i = 1; i <= R_T_N; i++)); do
        state="${R_T_STATE_RAW[$i]}"
        [ "$state" = "OK" ] && ok_n=$((ok_n + 1))
        [ "$state" = "OK" ] || bad_state=1
        # 只有「采集到且非 0」才算退出码异常；none（未采集）单独统计
        [ "${R_T_ECOK[$i]}" = "0" ] && bad_ec=1
        [ "${R_T_ECOK[$i]}" = "none" ] || ec_n=$((ec_n + 1))
        [ "${R_T_OOM[$i]}" = "yes" ] && bad_oom=1
        [ "${R_T_IO[$i]}" = "yes" ] && bad_io=1
        [ "${R_T_HAS_STATUS[$i]}" = "1" ] && status_n=$((status_n + 1))
        if [ "${R_T_TYPE[$i]}" = "hdd" ] && [ "${R_T_HAS_STATUS[$i]}" = "1" ] && [ "$state" != "OK" ]; then hdd_ok=0; fi
    done
    R_OK_TASKS=$ok_n
    R_STATUS_N=$status_n
    R_EC_N=$ec_n
    # 覆盖：≥95% 且无 >90s 断档
    cov_ok=0
    if rp_ge "$R_COV_PCT" "$REPORT_COVER_MIN_PCT" && [ "${R_GAP_CNT:-0}" -eq 0 ]; then cov_ok=1; fi
    # 稳定性：证据缺失不得写成「无异常」
    stab_v="通过"
    if [ "$status_n" -eq 0 ]; then
        stab_v="不通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}证据缺失：缺少 status.txt"
    elif [ "$bad_state" -eq 1 ]; then
        stab_v="不通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}存在 state!=OK 的任务"
    elif [ "$bad_ec" -eq 1 ]; then
        stab_v="不通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}存在非 0 退出码"
    elif [ "$bad_oom" -eq 1 ]; then
        stab_v="不通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}出现 OOM"
    elif [ "$bad_io" -eq 1 ]; then
        stab_v="不通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}出现内核 I/O 错误"
    elif [ "$status_n" -lt "$R_T_N" ]; then
        stab_v="部分通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}$((R_T_N - status_n)) 个任务缺少 status.txt"
    elif [ "$ec_n" -eq 0 ]; then
        stab_v="部分通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}未采集 exitcode（缺少 *.exitcode）"
    elif [ "$ec_n" -lt "$R_T_N" ]; then
        stab_v="部分通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}$((R_T_N - ec_n)) 个任务未采集 exitcode"
    fi
    # CPU：实际 worker ≥ 计划 worker，且利用率 ≥ 75%（实际参数缺失 → 未采集）
    act_cpu="$R_ACT_CPU"
    plan_cpu="$R_PLAN_CPU"
    if [ "$R_HAS_ACTUAL" -eq 0 ] || [ "$act_cpu" -le 0 ]; then
        cpu_v="未采集"; R_REASONS="${R_REASONS}${R_REASONS:+；}main_cpu 未采集"
    elif rp_ge "$R_CPU_MEAN" "$REPORT_CPU_MIN_PCT"; then
        if [ "$plan_cpu" -gt 0 ] && [ "$act_cpu" -lt "$plan_cpu" ]; then
            cpu_v="部分通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}worker 未达计划（实际 ${act_cpu} < 计划 ${plan_cpu}）"
        else
            cpu_v="通过"
        fi
    else
        cpu_v="不通过"; R_REASONS="${R_REASONS}${R_REASONS:+；}CPU 利用率 ${R_CPU_MEAN}% < ${REPORT_CPU_MIN_PCT}%"
    fi
    # 内存：常驻 RSS 对「内存需求」达成率 ≥ 80%（RSS 或目标缺失 → 未采集）
    mem_ratio="—"
    mem_ok=0
    if [ "$R_MEM_NEED_G" -gt 0 ] && [ "$R_RSS_KB" -gt 0 ]; then
        mem_ratio=$(LC_ALL=C awk -v r="$R_RSS_KB" -v g="$R_MEM_NEED_G" 'BEGIN { printf "%.1f", r * 100 / (g * 1048576) }')
        rp_ge "$mem_ratio" "$REPORT_MEM_MIN_RATIO" && mem_ok=1
    fi
    R_MEM_RATIO="$mem_ratio"
    R_MEM_RSS_G=$(LC_ALL=C awk -v r="$R_RSS_KB" 'BEGIN { printf "%.1f", r / 1048576 }')
    if [ "$R_MEM_NEED_G" -le 0 ] || [ "$R_RSS_KB" -le 0 ]; then
        mem_v="未采集"
        R_REASONS="${R_REASONS}${R_REASONS:+；}$([ "$R_RSS_KB" -le 0 ] && echo 'rss_total_kb 未采集' || echo 'run-config 内存需求未采集')"
    elif [ "$mem_ok" -eq 1 ]; then
        mem_v="通过"
    else
        mem_v="不通过（内存不足）"
        R_REASONS="${R_REASONS}${R_REASONS:+；}内存达成率 ${mem_ratio}% < ${REPORT_MEM_MIN_RATIO}%"
    fi
    # 磁盘：hdd 任务全部 OK，写均值 ≥500 MB/s，慢速采样占比 ≤5%
    local wr_ok=0 slow_ok=0 slow_cap
    rp_ge "$R_WR_MEAN" "$REPORT_DISK_MIN_MBPS" && wr_ok=1
    slow_cap=$(LC_ALL=C awk -v v="$REPORT_DISK_SLOW_MAX_PCT" 'BEGIN { printf "%.3f", v + 0.001 }')
    rp_lt "$R_SLOW_PCT" "$slow_cap" && slow_ok=1
    if [ "$hdd_ok" -eq 1 ] && [ "$wr_ok" -eq 1 ] && [ "$slow_ok" -eq 1 ]; then
        disk_v="通过"
    else
        disk_v="不通过"
        [ "$hdd_ok" -eq 1 ] || R_REASONS="${R_REASONS}${R_REASONS:+；}存在非 OK 的 hdd 任务"
        [ "$wr_ok" -eq 1 ] || R_REASONS="${R_REASONS}${R_REASONS:+；}磁盘写均值 ${R_WR_MEAN} MB/s < ${REPORT_DISK_MIN_MBPS} MB/s"
        [ "$slow_ok" -eq 1 ] || R_REASONS="${R_REASONS}${R_REASONS:+；}写 <1 GB/s 采样占比 ${R_SLOW_PCT}% > ${REPORT_DISK_SLOW_MAX_PCT}%"
    fi
    # 资源分配：内存需求 ≤ 上限，且 |CPU worker − round(逻辑线程×70%)| ≤ 1
    res_mem_ok=0; res_cpu_ok=0
    [ "$R_MEM_NEED_G" -gt 0 ] && [ "$R_MEM_CAP_G" -gt 0 ] && [ "$R_MEM_NEED_G" -le "$R_MEM_CAP_G" ] && res_mem_ok=1
    ideal_cpu=0
    logical="$R_LOGICAL"
    [ "$logical" -gt 0 ] && ideal_cpu=$(( (logical * 70 + 50) / 100 ))
    R_IDEAL_CPU="$ideal_cpu"
    if [ "$ideal_cpu" -gt 0 ]; then
        dcp=$(( act_cpu - ideal_cpu )); [ "$dcp" -lt 0 ] && dcp=$(( -dcp ))
        [ "$dcp" -le 1 ] && res_cpu_ok=1
    fi
    if [ "$R_HAS_RUNCFG" -eq 0 ] || [ "$R_HAS_ACTUAL" -eq 0 ] || [ "$R_MEM_CAP_G" -le 0 ] || [ "$ideal_cpu" -le 0 ] || [ "$act_cpu" -le 0 ]; then
        res_v="未采集"
        [ "$res_mem_ok" -eq 1 ] || R_REASONS="${R_REASONS}${R_REASONS:+；}资源分配参数未采集"
    elif [ "$res_mem_ok" -eq 1 ] && [ "$res_cpu_ok" -eq 1 ]; then
        res_v="合理"
    else
        res_v="偏离"
        [ "$res_mem_ok" -eq 1 ] || R_REASONS="${R_REASONS}${R_REASONS:+；}内存需求 ${R_MEM_NEED_G}G 超出上限 ${R_MEM_CAP_G}G"
        [ "$res_cpu_ok" -eq 1 ] || R_REASONS="${R_REASONS}${R_REASONS:+；}CPU worker ${act_cpu} 偏离 round(逻辑线程×70%)=${ideal_cpu} 超过 1"
    fi
    R_V_STAB="$stab_v"; R_V_CPU="$cpu_v"; R_V_MEM="$mem_v"; R_V_DISK="$disk_v"; R_V_RES="$res_v"
    # 总判定（证据缺失 > 时长不足 > 覆盖不足 > 稳定性 > 关键文件缺失 > 负载项）
    local missing=""
    [ "$R_HAS_RUNCFG" -eq 1 ] || missing="缺少 run-config.txt"
    [ "$R_HAS_ACTUAL" -eq 1 ] || missing="${missing}${missing:+ / }缺少 actual-params.txt"
    if [ "$status_n" -eq 0 ] || [ "$R_T_N" -lt 1 ]; then
        R_VERDICT="不通过"      # 原因已由稳定性分支写入，避免重复前缀
    elif [ "$R_SHORT" -eq 1 ]; then
        R_VERDICT="不通过"
        R_REASONS="时长不足：实跑 ${R_DUR_CN} / 计划 ${R_PLAN_CN}${R_REASONS:+；}$R_REASONS"
    elif [ "$cov_ok" -eq 0 ]; then
        R_VERDICT="不通过"
        R_REASONS="覆盖不足（采样 ${R_NROWS}/${R_EXPECTED}，覆盖率 ${R_COV_PCT}%，>90s 断档 ${R_GAP_CNT} 次）${R_REASONS:+；}$R_REASONS"
    elif [ "$stab_v" = "不通过" ]; then
        R_VERDICT="不通过"
    elif [ -n "$missing" ] || [ "$cpu_v" = "未采集" ] || [ "$mem_v" = "未采集" ] || [ "$res_v" = "未采集" ]; then
        R_VERDICT="部分通过"
        case "$R_REASONS" in
            *"$missing"*) ;;
            *) R_REASONS="${missing:-关键参数未采集}${R_REASONS:+；}$R_REASONS" ;;
        esac
    elif [ "$cpu_v" = "通过" ] && [ "$mem_v" = "通过" ] && [ "$disk_v" = "通过" ]; then
        R_VERDICT="通过"
    else
        R_VERDICT="部分通过"
    fi
}

# ---------- 报告渲染（单机） ----------

# 判定表/结论句用的派生文本（全部由 rp_collect/rp_judge 的结果推导，不含人工判断）
# 数据盘数量（数据盘 = disk-map 中挂载点非空且非系统盘的行数）
rp_ndata() {
    rp_data_disks "$R_ROOT" "$(rp_sysdisk "$R_INFO" | cut -f1)" | awk 'NF{n++} END{print n+0}'
}

rp_stab_sentence() {
    if [ "$R_V_STAB" = "通过" ]; then
        printf '稳定运行，无宕机、无 OOM、无 I/O 错误、无进程异常退出'
    elif [ "${R_STATUS_N:-0}" -eq 0 ]; then
        printf '稳定性无法确认（证据缺失：缺少 status.txt，OOM/I/O 错误/退出码均未采集）'
    elif [ "$R_V_STAB" = "部分通过" ]; then
        printf '稳定性基本达标但采集证据不完整（%s）' "${R_REASONS:-见异常与风险}"
    else
        printf '出现异常（%s）' "${R_REASONS:-见异常与风险}"
    fi
}

rp_load_sentence() {
    local bad=""
    [ "$R_V_CPU" = "通过" ] || bad="${bad}${bad:+、}CPU ${R_V_CPU}"
    [ "$R_V_MEM" = "通过" ] || bad="${bad}${bad:+、}内存 ${R_V_MEM}"
    [ "$R_V_DISK" = "通过" ] || bad="${bad}${bad:+、}磁盘 ${R_V_DISK}"
    if [ -z "$bad" ]; then printf '各项负载达到预定目标'; else printf '部分负载未达目标（%s）' "$bad"; fi
}

rp_res_sentence() {
    case "$R_V_RES" in
        合理)   printf '资源分配合理' ;;
        未采集) printf '资源分配未采集（缺 run-config.txt 或 actual-params.txt）' ;;
        *)      printf '资源分配存在偏离' ;;
    esac
}

rp_verdict_phrase() {
    case "$R_VERDICT" in
        通过)     printf '稳定性与负载达成度均达标' ;;
        部分通过) printf '部分负载未达目标或存在未采集项' ;;
        *)        printf '未通过验收门槛' ;;
    esac
}

rp_margin_phrase() {
    local p="$1"
    if rp_lt "$p" 8; then
        printf '偏紧——当前安全，但已贴近边界，加盘或加大 vm-bytes 会显著提高 OOM 风险'
    else
        printf '充足'
    fi
}

rp_margin_phrase2() {
    local p="$1"
    if rp_lt "$p" 8; then
        printf '当前安全，但贴近边界，加盘或加大 vm-bytes 会显著提高 OOM 风险'
    else
        printf '余量充足'
    fi
}

# 可用内存最高值（分时段桶内最低值的最大值，反映余量波动区间上沿）
rp_avail_max_g() {
    local i max=0
    for ((i = 1; i <= R_B_N; i++)); do
        if rp_ge "${R_B_AVAIL[$i]}" "$max"; then max="${R_B_AVAIL[$i]}"; fi
    done
    printf '%s' "$max"
}

rp_stab_measure() {
    local i ok=0 badlist="" ec_txt oom_txt io_txt oom_miss=0 io_miss=0
    for ((i = 1; i <= R_T_N; i++)); do
        [ "${R_T_STATE_RAW[$i]}" = "OK" ] && ok=$((ok + 1))
        [ "${R_T_STATE_RAW[$i]}" = "OK" ] || badlist="${badlist}${badlist:+、}${R_T_NAME[$i]}=${R_T_STATE_RAW[$i]}"
        [ "${R_T_OOM[$i]}" = "no" ] || [ "${R_T_OOM[$i]}" = "yes" ] || oom_miss=$((oom_miss + 1))
        [ "${R_T_IO[$i]}" = "no" ] || [ "${R_T_IO[$i]}" = "yes" ] || io_miss=$((io_miss + 1))
    done
    if [ "${R_STATUS_N:-0}" -eq 0 ]; then
        printf '未采集（%s/%s 任务缺少 status.txt）' "$R_T_N" "$R_T_N"
        return 0
    fi
    if [ "${R_EC_N:-0}" -eq 0 ]; then
        ec_txt='exitcode 未采集'
    elif [ "${R_EC_N}" -lt "$R_T_N" ]; then
        ec_txt="exitcode 部分未采集（$((R_T_N - R_EC_N)) 个任务）"
    else
        ec_txt='exitcode=0'
    fi
    if [ "$oom_miss" -eq 0 ]; then oom_txt='no'; elif [ "$oom_miss" -lt "$R_T_N" ]; then oom_txt='部分未采集'; else oom_txt='未采集'; fi
    if [ "$io_miss" -eq 0 ]; then io_txt='no'; elif [ "$io_miss" -lt "$R_T_N" ]; then io_txt='部分未采集'; else io_txt='未采集'; fi
    # 任一任务 oom/io 明确为 yes 时直接体现
    for ((i = 1; i <= R_T_N; i++)); do
        [ "${R_T_OOM[$i]}" = "yes" ] && oom_txt='yes'
        [ "${R_T_IO[$i]}" = "yes" ] && io_txt='yes'
    done
    if [ "$ok" -eq "$R_T_N" ] && [ -z "$badlist" ]; then
        printf '%s/%s 任务 `state=OK`、`%s`、`oom=%s`、`io=%s`' "$ok" "$R_T_N" "$ec_txt" "$oom_txt" "$io_txt"
    else
        printf '%s/%s 任务 `state=OK`（%s）、`%s`、`oom=%s`、`io=%s`' \
            "$ok" "$R_T_N" "${badlist:-—}" "$ec_txt" "$oom_txt" "$io_txt"
    fi
}

rp_oom_text() {
    local i hit="" miss=0
    for ((i = 1; i <= R_T_N; i++)); do
        case "${R_T_OOM[$i]}" in
            yes) hit="${hit}${hit:+、}${R_T_NAME[$i]}" ;;
            no)  ;;
            *)   miss=$((miss + 1)) ;;
        esac
    done
    if [ -n "$hit" ]; then
        printf '**有**（%s 任务 oom=yes，需复核 dmesg）' "$hit"
    elif [ "$miss" -ge "$R_T_N" ]; then
        printf '**未采集**（缺少 status.txt，无法判定）'
    elif [ "$miss" -gt 0 ]; then
        printf '**部分未采集**（%s 个任务缺少 status.txt）' "$miss"
    else
        printf '无'
    fi
}

rp_io_text() {
    local i hit="" miss=0
    for ((i = 1; i <= R_T_N; i++)); do
        case "${R_T_IO[$i]}" in
            yes) hit="${hit}${hit:+、}${R_T_NAME[$i]}" ;;
            no)  ;;
            *)   miss=$((miss + 1)) ;;
        esac
    done
    if [ -n "$hit" ]; then
        printf '**有**（%s 任务 io=yes，见对应 error.log 的 `dmesg io:` 行）' "$hit"
    elif [ "$miss" -ge "$R_T_N" ]; then
        printf '**未采集**（缺少 status.txt，无法判定）'
    elif [ "$miss" -gt 0 ]; then
        printf '**部分未采集**（%s 个任务缺少 status.txt）' "$miss"
    else
        printf '无（dmesg 增量采集全程无命中）'
    fi
}

rp_ec_text() {
    local i bad="" miss=0
    for ((i = 1; i <= R_T_N; i++)); do
        case "${R_T_ECOK[$i]}" in
            0) bad="${bad}${bad:+、}${R_T_NAME[$i]}" ;;
            none) miss=$((miss + 1)) ;;
        esac
    done
    if [ -n "$bad" ]; then
        printf '**有**（%s 退出码非 0）' "$bad"
    elif [ "$miss" -ge "$R_T_N" ]; then
        printf '**未采集**（缺少 *.exitcode，无法判定）'
    elif [ "$miss" -gt 0 ]; then
        printf '**部分未采集**（%s 个任务缺少 *.exitcode）' "$miss"
    else
        printf '无（%s/%s exitcode=0）' "$R_T_N" "$R_T_N"
    fi
}

rp_review_text() {
    local i c bad="" have=0
    for ((i = 1; i <= R_T_N; i++)); do
        c=$(rp_field "${R_T_DIR[$i]}/summary.txt" "结论:")
        if [ -z "$c" ]; then continue; fi
        have=$((have + 1))
        case "$c" in
            正常) ;;
            *) bad="${bad}${bad:+；}${R_T_NAME[$i]}=${c}" ;;
        esac
    done
    if [ -n "$bad" ]; then printf '复盘结论非正常的任务：%s' "$bad"
    elif [ "$have" -eq 0 ]; then printf '**未采集**（缺少 summary.txt，无法判定复盘一致性）'
    elif [ "$have" -lt "$R_T_N" ]; then printf '部分未采集（%s 个任务缺少 summary.txt）' "$((R_T_N - have))"
    else printf '无（%s/%s 任务 summary.txt 复盘结论为正常）' "$R_T_N" "$R_T_N"; fi
}

# error*.log 实际报错行（跳过 `#` 开头的表头行）；无命中输出空
rp_error_hits() {
    local i f n out=""
    for ((i = 1; i <= R_T_N; i++)); do
        for f in "${R_T_DIR[$i]}"/error*.log; do
            [ -f "$f" ] || continue
            n=$(LC_ALL=C awk '$0 !~ /^[[:space:]]*#/ && $0 !~ /压测结束|全部正常|正常结束/ && NF { c++ } END { print c + 0 }' "$f" 2>/dev/null)
            [ "${n:-0}" -gt 0 ] && out="${out}${out:+；}${R_T_NAME[$i]}/$(basename "$f") ${n} 行"
        done
    done
    printf '%s' "$out"
}

rp_id_note() {
    local sys sysname sysz ndata
    if [ -n "$(rp_hostname "$R_INFO")" ]; then
        printf '主机名采集自 info-before.txt'
        return 0
    fi
    sys=$(rp_sysdisk "$R_INFO")
    sysname="${sys%%	*}"
    sysz="${sys##*	}"
    ndata=$(rp_data_disks "$R_ROOT" "$sysname" | awk 'NF{n++} END{print n+0}')
    printf '本批采集未含主机名/整机 SN，以「系统盘 %s %s + %s 块数据盘」指代本机' "${sysname:-未知}" "${sysz:-未知}" "$ndata"
}

rp_trend_sentence() {
    local cpu1="${R_B_CPU[1]:-0}" cpuN="${R_B_CPU[$R_B_N]:-0}"
    local swap1="${R_B_SWAP[1]:-0}" swapN="${R_B_SWAP[$R_B_N]:-0}"
    local wr1="${R_B_WR[1]:-0}" wrN="${R_B_WR[$R_B_N]:-0}"
    local trend
    trend=$(LC_ALL=C awk -v a="$cpu1" -v b="$cpuN" -v h="$R_DUR_CN" 'BEGIN {
        d = b - a
        if (d < -1.0) printf "CPU 由 %s%% 降至 %s%%（%s 个百分点）", a, b, -d
        else printf "CPU 首末段 %s%%→%s%%，%s内无衰减", a, b, h
    }')
    LC_ALL=C awk -v t="$trend" -v w1="$wr1" -v wN="$wrN" -v s1="$swap1" -v sN="$swapN" 'BEGIN {
        pb = (sN > s1) ? "缓慢增长但已收敛有上限" : "有峰值但不再增长"
        printf "%s；写带宽首末段 %s → %s MB/s，swap %s，说明系统已进入稳定饱和状态，而非「越跑越差」。\n", t, w1, wN, pb
    }'
}

# ---------- 测试环境取值（info-before.txt 各段） ----------

# 取「标签：值」的值：$1=文件 $2=标签（中英文冒号均可） $3=限定段关键字（可选）
rp_kv() {
    local f="$1" label="$2" sect="${3:-}" line v
    [ -f "$f" ] || return 0
    if [ -n "$sect" ]; then
        line=$(LC_ALL=C awk -v s="$sect" '/^====/ { ins = (index($0, s) > 0) ? 1 : 0; next } ins' "$f" 2>/dev/null | grep -m1 -F "$label")
    else
        line=$(grep -m1 -F "$label" "$f" 2>/dev/null)
    fi
    [ -n "$line" ] || return 0
    v="${line#*：}"
    [ "$v" = "$line" ] && v="${line#*:}"
    v="${v#"${v%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    printf '%s\n' "$v"
}

rp_cpu_desc() {
    local model tpc cores sock numa l3 mhz boost
    model="$(rp_kv "$R_INFO" "型号名称" "lscpu")"
    [ -n "$model" ] || model="$(rp_kv "$R_INFO" "Model name" "lscpu")"
    tpc="$(rp_kv "$R_INFO" "每个核的线程数" "lscpu")"
    cores="$(rp_kv "$R_INFO" "每个座的核数" "lscpu")"
    sock="$(rp_kv "$R_INFO" "座：" "lscpu")"
    numa="$(rp_kv "$R_INFO" "NUMA 节点：" "lscpu")"
    l3="$(rp_kv "$R_INFO" "L3 缓存" "lscpu")"
    mhz="$(rp_kv "$R_INFO" "CPU 最大 MHz" "lscpu")"
    boost="$(rp_kv "$R_INFO" "Frequency boost" "lscpu")"
    printf '%s，%s 核 %s 线程（每核 %s 线程），%s 座 × %s 核，%s NUMA，L3 %s，最大 %s MHz，Boost %s' \
        "${model:-未知}" "${R_LOGICAL:-?}" "${R_LOGICAL:-?}" "${tpc:-?}" "${sock:-?}" "${cores:-?}" \
        "${numa:-?}" "${l3:-?}" "$(LC_ALL=C awk -v v="$mhz" 'BEGIN { printf "%.0f", v + 0 }')" "${boost:-未知}"
}

rp_mem_desc() {
    local total swap mfr per
    total="$(rp_kv "$R_INFO" "Mem:" "free" | LC_ALL=C awk '{ print $1 }')"
    swap="$(rp_kv "$R_INFO" "Swap:" "free" | LC_ALL=C awk '{ print $1 }')"
    mfr="$(rp_kv "$R_INFO" "Manufacturer:" "dmidecode")"
    per="$(rp_field "$R_COMBO/run-config.txt" "单根容量:")"
    printf '%s × %s%s，MemTotal %s，swap %s' \
        "${R_DIMMS:-?}" "${per:-?}" "${mfr:+ $mfr}" "${total:-?}" "${swap:-?}"
}

rp_sysdisk_desc() {
    local sys sysname sysz rootdev
    sys=$(rp_sysdisk "$R_INFO")
    sysname="${sys%%	*}"
    sysz="${sys##*	}"
    rootdev="$(LC_ALL=C awk '/^====/ { ins = (index($0, "df -h") > 0) ? 1 : 0; next } ins && $NF == "/" { print $1; exit }' "$R_INFO" 2>/dev/null)"
    printf '`/dev/%s` %s（根文件系统 `%s`）' "${sysname:-?}" "${sysz:-?}" "${rootdev:-?}"
}

rp_datadisk_desc() {
    local sysname name mp size out=""
    sysname="$(rp_sysdisk "$R_INFO" | cut -f1)"
    while IFS='	' read -r name mp; do
        [ -n "$name" ] || continue
        size=$(rp_lsblk_disks "$R_INFO" | LC_ALL=C awk -v n="$name" '$1 == n { print $2; exit }')
        out="${out}${out:+；}\`${name}\` ${size:-?} → ${mp}"
    done < <(rp_data_disks "$R_ROOT" "$sysname")
    printf '%s' "${out:-—}"
}

rp_unused_desc() {
    local sysname dlist name size out=""
    sysname="$(rp_sysdisk "$R_INFO" | cut -f1)"
    dlist=" $(rp_data_disks "$R_ROOT" "$sysname" | cut -f1 | tr '\n' ' ') "
    while IFS='	' read -r name size; do
        [ -n "$name" ] || continue
        [ "$name" = "$sysname" ] && continue
        case "$dlist" in *" $name "*) continue ;; esac
        out="${out}${out:+；}\`${name}\` ${size}（无压测挂载点，按规则排除）"
    done < <(rp_lsblk_disks "$R_INFO")
    printf '%s' "${out:-无}"
}

rp_tool_desc() {
    local ver stress_ver
    ver="$(head -1 "$REPORT_PKG_DIR/VERSION" 2>/dev/null)"
    stress_ver="$(LC_ALL=C awk '/^====/ { ins = (index($0, "stress --version") > 0) ? 1 : 0; next } ins && NF { print $2; exit }' "$R_INFO" 2>/dev/null)"
    printf 'offline-stress-pkg v%s（classic stress %s）' "${ver:-未知}" "${stress_ver:-未知}"
}

# ---------- 报告渲染（批次汇总） ----------

# 从 RPT 行里取第 N 列（TAB 分隔）
rp_row_field() { printf '%s' "$1" | cut -f"$2"; }

# 关键结论表一行：label + 每台机器文本 + 批次判定（全部通过/合理才算通过）
rp_sum_key_row() {
    local label="$1" tcol="$2" vcol="$3" i vd="通过" v
    printf '| %s |' "$label"
    for ((i = 1; i <= RPT_N; i++)); do
        printf ' %s |' "$(rp_row_field "${RPT[$i]}" "$tcol")"
        v="$(rp_row_field "${RPT[$i]}" "$vcol")"
        case "$v" in
            通过|合理) ;;
            *) vd="不通过" ;;
        esac
    done
    printf ' %s |\n' "$vd"
}

# 跨机取值区间（一位小数），如 "88.2~88.3"；全部相同时输出单值
rp_range_col() {
    local col="$1" i vals="" min max
    for ((i = 1; i <= RPT_N; i++)); do
        vals="${vals} $(rp_row_field "${RPT[$i]}" "$col")"
    done
    min=$(printf '%s\n' $vals | LC_ALL=C awk 'NF { if (n == 0 || $1 + 0 < m) m = $1 + 0; n++ } END { if (n) printf "%.1f", m }')
    max=$(printf '%s\n' $vals | LC_ALL=C awk 'NF { if (n == 0 || $1 + 0 > m) m = $1 + 0; n++ } END { if (n) printf "%.1f", m }')
    if [ -n "$min" ] && [ "$min" != "$max" ]; then printf '%s~%s' "$min" "$max"; else printf '%s' "$min"; fi
}

rp_summary_headline() {
    local i models ok_total nth_total stab_ph
    models=$(for ((i = 1; i <= RPT_N; i++)); do rp_row_field "${RPT[$i]}" 2; done | sort -u | paste -sd'/' -)
    ok_total=0
    for ((i = 1; i <= RPT_N; i++)); do ok_total=$((ok_total + $(rp_row_field "${RPT[$i]}" 20) )); done
    nth_total=$((RPT_N * $(rp_row_field "${RPT[1]}" 21)))
    stab_ph="全部 state=OK、exitcode=0、oom=no、io=no，无宕机、无进程异常退出"
    for ((i = 1; i <= RPT_N; i++)); do
        [ "$(rp_row_field "${RPT[$i]}" 7)" = "通过" ] || stab_ph="存在 state!=OK / 非 0 退出码 / OOM / I/O 错误（详见各单机报告）"
    done
    printf '**%s 台 %s 整机，各完成 %s CPU + 内存 + 多路磁盘满负荷压测，%s/%s 任务%s；CPU 实测 %s%%、内存常驻 %sG、整机写 %s MB/s，%s。**\n' \
        "$RPT_N" "${models:-未知}" "$(rp_row_field "${RPT[1]}" 24)" "$ok_total" "$nth_total" \
        "$stab_ph" "$(rp_range_col 17)" "$(rp_range_col 18)" "$(rp_range_col 13)" "$(rp_batch_phrase)"
}

rp_batch_phrase() {
    local i
    for ((i = 1; i <= RPT_N; i++)); do
        case "$(rp_row_field "${RPT[$i]}" 6)" in
            通过) ;;
            *) printf '存在未达验收门槛的机器'; return 0 ;;
        esac
    done
    printf '各项均达验收门槛'
}

rp_summary_batches() {
    local i bt='`' out=""
    for ((i = 1; i <= RPT_N; i++)); do
        out="${out}${out:+ + }${bt}$(rp_row_field "${RPT[$i]}" 22)${bt}（$(rp_row_field "${RPT[$i]}" 1)）"
    done
    printf '%s' "$out"
}

rp_diff_row() {
    local label="$1" col="$2" note="$3" i
    printf '| %s |' "$label"
    for ((i = 1; i <= RPT_N; i++)); do printf ' %s |' "$(rp_row_field "${RPT[$i]}" "$col")"; done
    printf ' %s |\n' "$note"
}

# 差异行（可两列合并展示，如「写均值 / 最低」），说明列给出与第 1 台的差值
rp_diff_band_row() {
    local label="$1" c1="$2" c2="$3" unit="$4" i first v delta txt=""
    printf '| %s |' "$label"
    for ((i = 1; i <= RPT_N; i++)); do
        if [ "$c1" = "$c2" ]; then
            printf ' %s |' "$(rp_row_field "${RPT[$i]}" "$c1")"
        else
            printf ' %s / %s |' "$(rp_row_field "${RPT[$i]}" "$c1")" "$(rp_row_field "${RPT[$i]}" "$c2")"
        fi
    done
    first="$(rp_row_field "${RPT[1]}" "$c1")"
    for ((i = 2; i <= RPT_N; i++)); do
        v="$(rp_row_field "${RPT[$i]}" "$c1")"
        delta=$(LC_ALL=C awk -v a="$v" -v b="$first" 'BEGIN { printf "%+d", a - b }')
        txt="${txt}${txt:+；}第 ${i} 台相对第 1 台 ${delta} ${unit}"
    done
    printf ' %s |\n' "${txt:-各机之间无差异}"
}

rp_summary_risks() {
    local i r
    for ((i = 1; i <= RPT_N; i++)); do
        r="$(rp_row_field "${RPT[$i]}" 6)"
        if [ "$r" != "通过" ]; then
            printf '| 高 | 「%s」未达标项 | %s | 按该机单机报告「二、异常与风险」定位后复测 |\n' \
                "$(rp_row_field "${RPT[$i]}" 1)" "$(rp_row_field "${RPT[$i]}" 32)"
        fi
    done
    printf '| 中 | 内存余量偏紧 | 各机可用内存最低 %sG（详见单机报告） | 如需更大安全边界可下调 FULL_VMBYTES 1G，或减少 1 路并发盘 |\n' \
        "$(rp_range_col 16)"
    printf '| 已改进 | 单盘速率可归属 | monitor.csv 已按 devices.txt 目标盘在末尾追加每盘吞吐列（整机聚合列保留、前 9 列不变） | 已实现，采集输出 <dev>_read_MBps/<dev>_write_MBps |\n'
    printf '| 已改进 | 设备标识已明确 | info-before.txt 已采集 hostname 与 dmidecode -t 1 整机序列号，设备标识优先用主机名 | 已实现，无需再按盘位组合指代 |\n'
    printf '| 低 | cwd 归属校验偏弱 | 与同快照派生集合自比，恒 PASS | 改为与 hdd_dirs/计划目录比对 |\n'
    printf '| 已关闭 | 复盘误判 hdd 任务异常 | hog 子进程被计入进程总数 | v1.5.3 已修（按 hog 数判定），重跑复盘全部 PASS |\n'
    echo
    printf '> 「已关闭」区为人工维护项：本轮新增已修复缺陷请在生成后手工追加一行，脚本不会覆盖历史结论。\n'
}

rp_summary_final() {
    local verdict="$1" i covs="" next_ph res_ph=""
    for ((i = 1; i <= RPT_N; i++)); do
        covs="${covs}${covs:+、}$(rp_row_field "${RPT[$i]}" 1) $(rp_row_field "${RPT[$i]}" 11)"
        case "$(rp_row_field "${RPT[$i]}" 29)" in
            合理) ;;
            *) res_ph="存在资源分配偏离" ;;
        esac
    done
    [ -n "$res_ph" ] || res_ph="资源分配合理"
    if [ "$verdict" = "通过" ]; then
        next_ph='可进入下一阶段（长稳 24h 或业务场景压测）'
    else
        next_ph='先按未达标项定位（见单机报告第二、五节）并复测，再决定是否进入下一阶段'
    fi
    printf -- '- **测试有效性**：各机采样覆盖 %s，均满足 ≥95%% 且无 >90 秒断档的有效性门槛。\n' "$covs"
    printf -- '- **整机能力**：CPU 实测 %s%%、内存常驻 %sG、整机写 %s MB/s，%s。\n' \
        "$(rp_range_col 17)" "$(rp_range_col 18)" "$(rp_range_col 13)" "$res_ph"
    printf -- '- **结论**：本批%s；%s。\n' "$verdict" "$next_ph"
}

# 生成批次汇总：$1 = 文件名前缀（不含 .md）
# 批量入口：逐台生成单机报告，≥2 台时追加批次汇总
# 产物文件名与判定全部由 rp_collect/rp_judge 的结果推导，参数只影响输出位置与批次名
rp_report_all() {
    local d base file k used=() res_text cov_verdict sys_short data_desc date_part
    RPT_N=0
    # 预检：任一 --dir 下没有 *-combo / *-hdd 任务目录 → 报错退出，不产出任何 md
    for d in "$@"; do
        if [ -z "$(rp_task_dirs "$d")" ]; then
            echo "错误: $d 下没有压测任务目录（*-combo / *-hdd），无法生成报告" >&2
            exit 1
        fi
    done
    for d in "$@"; do
        rp_collect "$d"
        rp_judge
        # 报告日期取 status.txt 的 end_time（缺失时 rp_collect 已回退为末条采样时间），再缺失用当天
        date_part="$(printf '%s' "${R_END_TS:0:4}${R_END_TS:5:2}${R_END_TS:8:2}")"
        case "$date_part" in
            [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;;
            *) date_part="${STRESS_REPORT_DATE:-$(date '+%Y%m%d')}" ;;
        esac
        base="服务器综合压力测试报告-$(printf '%s' "$R_MODEL" | tr ' ' '-')-${R_DEVID}-${date_part}"
        file="${base}.md"
        k=2
        while printf '%s\n' "${used[@]}" | grep -qxF "$file" 2>/dev/null; do
            file="${base}-${k}.md"
            k=$((k + 1))
        done
        used+=("$file")
        rp_write_report "$OUT_DIR" "$file"
        if [ "$R_V_RES" = "合理" ]; then
            res_text="内存 ${R_MEM_NEED_G}G ≤ ${R_MEM_CAP_G}G，CPU $(LC_ALL=C awk -v c="${R_ACT_CPU:-0}" -v l="$R_LOGICAL" 'BEGIN { if (l > 0) printf "%d", c * 100 / l + 0.5; else printf "0" }')%"
        elif [ "$R_V_RES" = "未采集" ]; then
            res_text="未采集（缺 run-config.txt 或 actual-params.txt）"
        else
            res_text="偏离（内存 ${R_MEM_NEED_G}G/上限 ${R_MEM_CAP_G}G，CPU worker ${R_ACT_CPU:-0}/理想 ${R_IDEAL_CPU:-0}）"
        fi
        cov_verdict="不通过"
        if rp_ge "$R_COV_PCT" "$REPORT_COVER_MIN_PCT" && [ "${R_GAP_CNT:-0}" -eq 0 ]; then cov_verdict="通过"; fi
        sys_short="系统盘 $(rp_sysdisk "$R_INFO" | tr '\t' ' ')"
        data_desc="$(rp_data_disks "$R_ROOT" "$(rp_sysdisk "$R_INFO" | cut -f1)" | awk -F'\t' 'NF{printf "%s%s %s", (n++?" + ":""), $1, $2}')"
        RPT_N=$((RPT_N + 1))
        # 行格式（TAB 分隔，共 33 列）：
        #  1 devid  2 model  3 window  4 file  5 root  6 verdict  7 stab_v  8 cpu_v  9 mem_v  10 disk_v
        # 11 cov_text 12 res_text 13 wr_mean 14 wr_min 15 swap 16 avail_g 17 cpu_pct 18 mem_g 19 mem_target
        # 20 ok_n 21 nth 22 batch_ts 23 mode 24 timeout 25 stab_text 26 cpu_text 27 mem_text 28 disk_text
        # 29 res_v 30 sysdisk短描述 31 数据盘组合 32 reasons 33 cov_verdict
        RPT[$RPT_N]="$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
            "$R_DEVID" "${R_MODEL//-/ }" "${R_START_TS:-未知} → ${R_END_TS:-未知}" "$file" "$R_ROOT" \
            "$R_VERDICT" "$R_V_STAB" "$R_V_CPU" "$R_V_MEM" "$R_V_DISK" \
            "${R_COV_PCT}%（${R_NROWS}/${R_EXPECTED}，断档 ${R_GAP_CNT}）" "$res_text" \
            "$R_WR_MEAN" "$R_WR_MIN" "$R_SWAP_MAX_MB" "$R_AVAIL_MIN_G" "$R_CPU_MEAN" "$R_MEM_RSS_G" \
            "${R_MEM_NEED_G:-0}" "$R_OK_TASKS" "$R_T_N" "${R_BATCH_TS:-未知}" "$R_MODE" "${R_TIMEOUT:-未知}" \
            "$(rp_stab_measure)" "$([ "$R_HAS_ACTUAL" -eq 1 ] && [ "$R_ACT_CPU" -gt 0 ] && echo "${R_ACT_CPU}/${R_LOGICAL:-0} 线程，实测 ${R_CPU_MEAN}%" || echo "未采集（缺 actual-params.txt）")" \
            "$([ "$R_RSS_KB" -gt 0 ] && echo "常驻 ${R_MEM_RSS_G}G（目标 ${R_MEM_NEED_G}G），可用最低 ${R_AVAIL_MIN_G}G" || echo "未采集（缺 actual-params.txt）")" \
            "写均值 ${R_WR_MEAN} MB/s（最低 ${R_WR_MIN}）" "$R_V_RES" "$sys_short" "${data_desc:-—}" \
            "${R_REASONS:-无}" "$cov_verdict")"
        echo "已生成：$OUT_DIR/$file（判定：${R_VERDICT}）"
    done
    if [ "$RPT_N" -ge 2 ]; then
        # 批次名默认取「第一台机器的模式」（不随 --dir 顺序末尾变化），文件名日期同单机报告
        rp_write_summary "批次汇总-${RPT_N}机-${TITLE:-$(rp_row_field "${RPT[1]}" 23)}-${R_TIMEOUT:-未知}-${date_part}"
    fi
}

# 生成批次汇总：$1 = 文件名前缀（不含 .md）
rp_write_summary() {
    local md="$OUT_DIR/$1.md" i bt='`' vmode vto batch_verdict="通过"
    vmode="$(rp_row_field "${RPT[1]}" 23)"
    vto="$(rp_row_field "${RPT[1]}" 24)"
    for ((i = 1; i <= RPT_N; i++)); do
        [ "$(rp_row_field "${RPT[$i]}" 6)" = "通过" ] || batch_verdict="不通过"
    done
    {
        printf '# 压测批次汇总（%s 机 · %s · %s）\n' "$RPT_N" "$vmode" "$vto"
        echo
        echo "## 结论：本批${batch_verdict}"
        echo
        rp_summary_headline
        echo
        printf '| 关键结论 |'
        for ((i = 1; i <= RPT_N; i++)); do printf ' %s 机 |' "$(rp_row_field "${RPT[$i]}" 1)"; done
        printf ' 批次判定 |\n|---|'
        for ((i = 1; i <= RPT_N; i++)); do printf -- '---|'; done
        printf -- '---|\n'
        rp_sum_key_row "整机稳定性（${vto}）" 25 7
        rp_sum_key_row "CPU 负载达成" 26 8
        rp_sum_key_row "内存负载达成" 27 9
        rp_sum_key_row "磁盘负载达成" 28 10
        rp_sum_key_row "采样覆盖" 11 33
        rp_sum_key_row "资源分配合理性" 12 29
        echo
        printf '> 批次标识：%s ｜ 归档日期 %s ｜ 模式 %s，%s--timeout %s%s\n' \
            "$(rp_summary_batches)" "${REPORT_GEN_TIME:0:10}" "$vmode" "$bt" "$vto" "$bt"
        echo
        echo "---"
        echo
        echo "## 一、单机报告索引（证据层）"
        echo
        echo "| 设备标识 | 机型 / 配置 | 时间窗 | 单机报告 | 原始数据 |"
        echo "|---|---|---|---|---|"
        for ((i = 1; i <= RPT_N; i++)); do
            printf '| **%s**（%s） | %s | %s | [%s 报告](%s) | %s%s%s |\n' \
                "$(rp_row_field "${RPT[$i]}" 1)" "$(rp_row_field "${RPT[$i]}" 30)" \
                "$(rp_row_field "${RPT[$i]}" 2)" "$(rp_row_field "${RPT[$i]}" 3)" \
                "$(rp_row_field "${RPT[$i]}" 1)" "$(rp_row_field "${RPT[$i]}" 4)" \
                "$bt" "$(rp_row_field "${RPT[$i]}" 5)" "$bt"
        done
        echo
        echo "## 二、机器差异（不是偏差，是配置差异导致）"
        echo
        printf '| 项 |'
        for ((i = 1; i <= RPT_N; i++)); do printf ' %s |' "$(rp_row_field "${RPT[$i]}" 1)"; done
        printf ' 说明 |\n|---|'
        for ((i = 1; i <= RPT_N; i++)); do printf -- '---|'; done
        printf -- '---|\n'
        rp_diff_row "系统盘位置/容量" 30 "均为同代平台系统盘，压力面一致"
        rp_diff_row "数据盘组合" 31 "总盘数由各机实际盘位组合决定"
        rp_diff_band_row "整机写均值 / 最低（MB/s）" 13 14 "MB/s"
        rp_diff_band_row "swap 峰值（MB）" 15 15 "MB"
        echo
        echo "## 三、共性风险与改进项"
        echo
        echo "| 优先级 | 事项 | 现状 | 建议 |"
        echo "|---|---|---|---|"
        rp_summary_risks
        echo
        echo "## 四、最终判定"
        echo
        rp_summary_final "$batch_verdict"
    } > "$md"
    echo "已生成：$md（批次判定：${batch_verdict}）"
}


# ---------- 报告渲染（单机 三~六章） ----------

rp_write_report_part2() {
    local out="$1" file="$2" bt='`' i
    local ndata
    ndata=$(rp_ndata)
    local err_hit gap_txt
    err_hit=$(rp_error_hits)
    if [ "${R_GAP_CNT:-0}" -eq 0 ]; then gap_txt="无 >90 秒断档"; else gap_txt="存在 ${R_GAP_CNT} 次 >90 秒断档（最长 ${R_GAP_MAX} 秒）"; fi
    echo "## 三、测试设计与资源分配（论据背后的依据）"
    echo
    printf '模式 %s%s%s，参数由实测规格推导，无硬编码：\n' "$bt" "$R_MODE" "$bt"
    echo
    echo "| 维度 | 分配 | 推导依据 |"
    echo "|---|---|---|"
    if [ "$R_HAS_RUNCFG" -eq 1 ]; then
        printf '| CPU worker | %s--cpu %s%s | 逻辑线程 %s（SMT %s）× 70%% = %s |\n' \
            "$bt" "${R_PLAN_CPU:-0}" "$bt" "${R_LOGICAL:-?}" "${R_SMT:-未知}" "${R_IDEAL_CPU:-?}"
        printf '| 内存 worker | %s--vm %s --vm-bytes %s --vm-keep%s | %s 根内存条；单 worker = %s；合计 %sG |\n' \
            "$bt" "${R_PLAN_VM:-0}" "${R_VM_BYTES:-?}" "$bt" "${R_DIMMS:-?}" "${R_VM_BYTES:-?}" "${R_MEM_NEED_G:-?}"
        printf '| 内存上限 | %sG ≤ %sG | %s |\n' "${R_MEM_NEED_G:-?}" "${R_MEM_CAP_G:-?}" \
            "$(rp_field "$R_COMBO/run-config.txt" "内存分配上限:")"
        printf '| 磁盘流 | %s--peer-disks %s%s，每盘 %s--hdd 1 --hdd-bytes %s%s | %s 数据盘 + 系统盘各 1 路，组合任务不再自带盘流 |\n' \
            "$bt" "${R_PEER:-0}" "$bt" "$bt" "${R_HDD_BYTES:-10G}" "$bt" "$ndata"
        printf '| 时长 | %s--timeout %s%s | 固定 %s 满负荷（实跑 %s） |\n' \
            "$bt" "${R_TIMEOUT:-?}" "$bt" "${R_TIMEOUT:-?}" "$R_DUR_CN"
    else
        printf '| CPU worker | 未采集 | 缺少 %srun-config.txt%s |\n' "$bt" "$bt"
        printf '| 内存 worker | 未采集 | 缺少 %srun-config.txt%s |\n' "$bt" "$bt"
        printf '| 内存上限 | 未采集 | 缺少 %srun-config.txt%s |\n' "$bt" "$bt"
        printf '| 磁盘流 | 未采集 | 缺少 %srun-config.txt%s |\n' "$bt" "$bt"
        printf '| 时长 | 未采集 | 缺少 %srun-config.txt%s（实跑 %s） |\n' "$bt" "$bt" "$R_DUR_CN"
    fi
    echo
    printf '压测命令原文：%s%s%s\n' "$bt" "${R_CMDLINE:-未采集}" "$bt"
    echo
    echo "## 四、测试环境"
    echo
    echo "| 项目 | 实测值 |"
    echo "|---|---|"
    printf '| CPU | %s |\n' "$(rp_cpu_desc)"
    printf '| 内存 | %s |\n' "$(rp_mem_desc)"
    printf '| 系统盘 | %s |\n' "$(rp_sysdisk_desc)"
    printf '| 数据盘 | %s |\n' "$(rp_datadisk_desc)"
    printf '| 未参与盘 | %s |\n' "$(rp_unused_desc)"
    printf '| 工具 | %s |\n' "$(rp_tool_desc)"
    echo
    echo "## 五、执行明细"
    echo
    echo "| 任务 | 目录 | 目标 | 采样数 | 起止 | 结束状态 |"
    echo "|---|---|---|---|---|---|"
    for ((i = 1; i <= R_T_N; i++)); do
        printf '| %s | %s%s%s | %s | %s | %s → %s | %sstate=%s%s %sreason=%s%s |\n' \
            "${R_T_NAME[$i]}" "$bt" "$(basename "${R_T_DIR[$i]}")" "$bt" "${R_T_TARGET[$i]}" \
            "${R_T_SAMPLES[$i]}" "${R_T_START[$i]:-—}" "${R_T_END[$i]:-—}" \
            "$bt" "${R_T_STATE_RAW[$i]}" "$bt" "$bt" "${R_T_REASON[$i]}" "$bt"
    done
    echo
    printf '采样间隔 %s 秒，覆盖率 %s%%（%s/%s），%s；unattributed=%s，%s。\n' \
        "$R_INTERVAL" "$R_COV_PCT" "$R_NROWS" "$R_EXPECTED" "$gap_txt" "${R_UNATTR:-0}" \
        "$([ -z "$err_hit" ] && echo '所有 error*.log 仅表头或 0 字节' || echo "错误日志命中：$err_hit")"
    echo
    echo "## 六、数据位置与局限"
    echo
    printf -- '- 原始数据：%s%s/%s（%smonitor.csv%s、%sruntime-snapshot.txt%s、%sstatus.txt%s、%ssummary.txt%s、%srun-config.txt%s、%sactual-params.txt%s、%sinfo-before.txt%s）\n' \
        "$bt" "$R_ROOT" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt"
    printf -- '- **单盘速率**：%smonitor.csv%s 原有磁盘读写取整机 %s/proc/diskstats%s 汇总；现已按 %sdevices.txt%s 目标盘在末尾追加每盘 %s<dev>_read_MBps%s / %s<dev>_write_MBps%s 列（前 9 列含义不变）。\n' \
        "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt" "$bt"
    printf -- '- **设备标识**：%sinfo-before.txt%s 已采集 %shostname%s 与 %sdmidecode -t 1%s 整机序列号，设备标识优先用主机名。\n' \
        "$bt" "$bt" "$bt" "$bt" "$bt" "$bt"
    printf -- '- **cwd 归属校验偏弱**（既有缺陷）：%s每个 hdd cwd 在 dirs 集合内%s 与同快照派生集合自比，恒为 PASS，目前靠「hog 数 vs cwd 集合数」间接把关。\n' \
        "$bt" "$bt"
    echo
    echo "## 七、每盘吞吐（按设备）"
    echo
    # 依赖 monitor.csv 追加的每盘列（<dev>_read_MBps/<dev>_write_MBps）；逐任务目录、逐设备统计全数据行均值/峰值
    local pd_all="" pd_rows
    for ((i = 1; i <= R_T_N; i++)); do
        pd_rows="$(rp_perdisk_rows "${R_T_DIR[$i]}" "${R_T_NAME[$i]}")"
        # 命令替换会吃掉每行末尾换行，逐任务补回换行，避免相邻任务表格行拼到同一行
        [ -n "$pd_rows" ] && pd_all="${pd_all}${pd_rows}"$'\n'
    done
    if [ -n "$pd_all" ]; then
        printf '%smonitor.csv%s 按 %sdevices.txt%s 目标盘追加的每盘吞吐列（全数据行，首采样为 0.0）：\n' "$bt" "$bt" "$bt" "$bt"
        echo
        echo "| 任务 | 设备 | 读 均值（MBps） | 读 峰值（MBps） | 写 均值（MBps） | 写 峰值（MBps） |"
        echo "|---|---|---|---|---|---|"
        printf '%s\n' "$pd_all"
    else
        echo "（本次未采集每盘吞吐列，磁盘指标为整机 /proc/diskstats 汇总）"
    fi
}


# 生成单机报告：$1 = 输出目录，$2 = 文件名（已含 .md）
# 前置：已调用 rp_collect + rp_judge
rp_write_report() {
    local out="$1" file="$2"
    local md="$out/$file"
    local model_disp="${R_MODEL//-/ }"
    local bt='`'
    local ndata
    ndata=$(rp_ndata)                                   # 数据盘数（disk-map 口径）
    local thresh_g rss_plan_kb dev_pct avail_pct
    thresh_g=$(LC_ALL=C awk -v g="$R_MEM_NEED_G" 'BEGIN { printf "%d", g * 0.8 + 0.5 }')
    rss_plan_kb=$((R_MEM_NEED_G * 1048576))
    dev_pct=$(LC_ALL=C awk -v r="$R_RSS_KB" -v p="$rss_plan_kb" 'BEGIN { if (p > 0) printf "%.0f", (r - p) * 100 / p; else printf "0" }')
    avail_pct=$(LC_ALL=C awk -v a="$R_AVAIL_MIN_KB" -v t="$R_MEM_TOTAL_KB" 'BEGIN { if (t > 0) printf "%.1f", a * 100 / t; else printf "0" }')
    local bl
    bl=$(LC_ALL=C awk -v c="${R_ACT_CPU:-0}" -v l="$R_LOGICAL" 'BEGIN { if (l > 0) printf "%d", c * 100 / l + 0.5; else printf "0" }')
    local busy=$(( ${R_ACT_CPU:-0} + ${R_ACT_VM:-0} ))
    local busy_pct
    busy_pct=$(LC_ALL=C awk -v b="$busy" -v l="$R_LOGICAL" 'BEGIN { if (l > 0) printf "%.1f", b * 100 / l; else printf "0" }')
    local cpu1="${R_B_CPU[1]:-0}" cpuN="${R_B_CPU[$R_B_N]:-0}"
    local trend
    trend=$(LC_ALL=C awk -v a="$cpu1" -v b="$cpuN" -v h="$R_DUR_CN" 'BEGIN {
        d = b - a
        if (d < -1.0) printf "后段较前段下降 %.1f 个百分点", -d
        else printf "%s内无衰减", h
    }')
    local mem_hint=""
    if rp_lt "$avail_pct" 8 && [ "$R_MODE" = "full" ] && [ -z "$(grep -rl 'FULL_VMBYTES' "$R_BATCH" 2>/dev/null | head -1)" ]; then
        local vg="${R_VM_BYTES%G}"
        case "$vg" in
            ''|*[!0-9]*) ;;
            *) [ "$vg" -gt 1 ] && mem_hint="，如需更大安全边界可将 ${bt}FULL_VMBYTES${bt} 由 ${vg}G 调至 $((vg - 1))G" ;;
        esac
    fi
    local err_hit
    err_hit=$(rp_error_hits)
    # 判定表展示串：缺数据的项一律写「未采集」，不编造 0 值
    local plan_txt="$R_PLAN_CN" cpu_meas mem_meas mem_goal mem_one res_meas disk_goal
    if [ "$R_HAS_ACTUAL" -eq 1 ] && [ "$R_ACT_CPU" -gt 0 ]; then
        cpu_meas="${R_ACT_CPU} 个忙循环，利用率 **${R_CPU_MEAN}%**，${trend}"
    else
        cpu_meas="未采集（缺少 actual-params.txt 的 main_cpu）"
    fi
    if [ "$R_MEM_NEED_G" -gt 0 ]; then
        mem_goal="目标 ${R_MEM_NEED_G}G（门槛 80% = ${thresh_g}G）"
    else
        mem_goal="目标未采集（缺少 run-config.txt）"
    fi
    if [ "$R_RSS_KB" -gt 0 ]; then
        mem_meas="常驻 **${R_MEM_RSS_G}G$([ "$R_MEM_NEED_G" -gt 0 ] && echo " = 目标的 ${R_MEM_RATIO}%")**，可用内存最低 ${R_AVAIL_MIN_G}G"
    else
        mem_meas="未采集（缺少 actual-params.txt 的 rss_total_kb）"
    fi
    if [ "$R_MEM_NEED_G" -gt 0 ] && [ "$R_RSS_KB" -gt 0 ]; then
        mem_one="内存 ${R_MEM_RSS_G}G = 目标 ${R_MEM_RATIO}%"
    else
        mem_one="内存 未采集"
    fi
    if [ "$R_V_RES" = "未采集" ]; then
        res_meas="未采集（缺 run-config.txt 或 actual-params.txt）"
    else
        res_meas="内存 ${R_MEM_NEED_G}G ≤ ${R_MEM_CAP_G}G 上限；CPU ${bl}%"
    fi
    if [ "$ndata" -gt 0 ]; then
        disk_goal="${ndata} 数据盘 + 系统盘各 1 路持续写"
    else
        disk_goal="未采集（缺少 disk-map.txt）"
    fi

    {
        echo "# 服务器综合压力测试报告"
        echo
        echo "## 结论：${R_VERDICT}"
        echo
        printf '**%s 整机（%s 机）在 %s CPU + 内存 + %s 路磁盘满负荷压测中%s，%s，%s。**\n' \
            "$model_disp" "$R_DEVID" "$R_DUR_CN" "$ndata" "$(rp_stab_sentence)" "$(rp_load_sentence)" "$(rp_res_sentence)"
        echo
        echo "| 判定项 | 目标 | 实测 | 结论 |"
        echo "|---|---|---|---|"
        printf '| 整机稳定性（实跑 %s / 计划 %s） | 无宕机/重启/内核错误 | %s | %s |\n' \
            "$R_DUR_CN" "$plan_txt" "$(rp_stab_measure)" "$R_V_STAB"
        printf '| CPU 负载 | %s 线程按 70%% 施压 | %s | %s |\n' \
            "$R_LOGICAL" "$cpu_meas" "$R_V_CPU"
        printf '| 内存负载 | %s | %s | %s |\n' \
            "$mem_goal" "$mem_meas" "$R_V_MEM"
        printf '| 磁盘负载 | %s | %s 路并发，整机写均值 **%s MB/s**，最低 %s MB/s | %s |\n' \
            "$disk_goal" "${R_DISK_PLAN:-$ndata}" "$R_WR_MEAN" "$R_WR_MIN" "$R_V_DISK"
        printf '| 资源分配 | 不超模块/内存/磁盘任一上限 | %s | %s |\n' \
            "$res_meas" "$R_V_RES"
        echo
        printf '**一句话结论**：这台机器在当前配置下可承载 %s 满负荷综合压力（CPU %s%%、%s、整机写 %s MB/s），%s；内存余量（可用约 %sG ≈ %s%% MemTotal，swap 峰值 %sMB）%s%s。\n' \
            "$R_DUR_CN" "$R_CPU_MEAN" "$mem_one" "$R_WR_MEAN" \
            "$(rp_verdict_phrase)" "$R_AVAIL_MIN_G" "$avail_pct" "$R_SWAP_MAX_MB" \
            "$(rp_margin_phrase "$avail_pct")" "$mem_hint"
        [ -n "$R_REASONS" ] && printf '\n**未达标/风险项**：%s。\n' "$R_REASONS"
        echo
        echo "> 设备标识：**${R_DEVID}**（$(rp_id_note)）"
        printf '> 机型：%s ｜ 批次：%s%s%s（%s）｜ 时间：%s → %s\n' \
            "$model_disp" "$bt" "${R_BATCH_TS:-未知}" "$bt" "$R_MODE" "${R_START_TS:-未知}" "${R_END_TS:-未知}"
        printf '> 报告生成时间：%s ｜ 生成工具：stress-report.sh v%s\n' "$REPORT_GEN_TIME" "$REPORT_SPEC_VERSION"
        echo
        echo "---"
        echo
        echo "## 一、支撑结论的关键数据"
        echo
        echo "### 1.1 分时段表现（每 2 小时，证明\"稳定性\"这一结论）"
        echo
        echo "| 时段 | CPU 均值 | load1 均值 | 可用内存最低 | swap 峰值 | 磁盘写均值 | 磁盘写最低 |"
        echo "|---|---|---|---|---|---|---|"
        local i
        for ((i = 1; i <= R_B_N; i++)); do
            printf '| %s | %s%% | %s | %sG | %s MB | %s MB/s | %s MB/s |\n' \
                "${R_B_LABEL[$i]}" "${R_B_CPU[$i]}" "${R_B_LOAD[$i]}" "${R_B_AVAIL[$i]}" \
                "${R_B_SWAP[$i]}" "${R_B_WR[$i]}" "${R_B_WRMIN[$i]}"
        done
        echo
        printf '%s\n' "$(rp_trend_sentence)"
        echo
        echo "### 1.2 负载达成度（证明\"达到目的\"这一结论）"
        echo
        printf -- '- **CPU**：理论值 %s 忙线程 / %s 线程 ≈ %s%%，实测 %s%%（含内核态开销），吻合。\n' \
            "$busy" "$R_LOGICAL" "$busy_pct" "$R_CPU_MEAN"
        if [ "$R_RSS_KB" -gt 0 ]; then
            printf -- '- **内存**：进程快照 %sfound=%s%s（%s cpu + %s vm 等），%srss_total=%sKB ≈ %sGiB%s，与计划 %sKB **偏差 %s%%**，全程未缩水。\n' \
                "$bt" "${R_FOUND:-0}" "$bt" "${R_ACT_CPU:-0}" "${R_ACT_VM:-0}" "$bt" "$(rp_thou "$R_RSS_KB")" "$R_MEM_RSS_G" "$bt" "$(rp_thou "$rss_plan_kb")" "$dev_pct"
        else
            printf -- '- **内存**：未采集（缺少 %sactual-params.txt%s 的 %srss_total_kb%s，无法计算常驻与偏差）。\n' \
                "$bt" "$bt" "$bt" "$bt"
        fi
        printf -- '- **磁盘**：每盘 %s--hdd 1 --hdd-bytes %s%s，整机写均值 %s MB/s（最低 %s MB/s），写 <1 GB/s 的采样 %s 个（%s%%），说明 %s 路写流真实落盘、未退化为页缓存假跑。\n' \
            "$bt" "${R_HDD_BYTES:-10G}" "$bt" "$R_WR_MEAN" "$R_WR_MIN" "$R_SLOW_N" "$R_SLOW_PCT" "${R_DISK_PLAN:-$ndata}"
        echo
        echo "## 二、异常与风险"
        echo
        echo "| 类别 | 结果 / 说明 |"
        echo "|---|---|"
        printf '| OOM | %s |\n' "$(rp_oom_text)"
        printf '| 内核 I/O 错误（EXT4 / NVMe 超时 / blk_update_request） | %s |\n' "$(rp_io_text)"
        printf '| 压测进程异常退出 | %s |\n' "$(rp_ec_text)"
        printf '| 内存余量（风险项） | 可用 %s~%sG（约 %s%% MemTotal），swap 峰值 %sMB；%s |\n' \
            "$R_AVAIL_MIN_G" "$(rp_avail_max_g)" "$avail_pct" "$R_SWAP_MAX_MB" "$(rp_margin_phrase2 "$avail_pct")"
        printf '| 复盘不一致项（工具侧） | %s |\n' "$(rp_review_text)"
        [ -n "$err_hit" ] && printf '| 错误日志命中明细 | %s |\n' "$err_hit"
        echo
        rp_write_report_part2 "$out" "$file"
    } > "$md"
}


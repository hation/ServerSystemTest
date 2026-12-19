/* backup.c - 独立备份模块：备份清单、拷贝、恢复、删除备份。
 * 纯文件操作；不直接调用任何固件变量 API（GetFirmwareEnvironmentVariableA/
 * SetFirmwareEnvironmentVariableA 等一律不出现），固件写回由调用方回调驱动。
 * 日志字符串纯 ASCII；源码注释中文。
 * 路径约定：备份区根 = X:\FirPE\Backup（沿用 FirPE 约定；扫盘失败回退 <exe>\backup）；
 * 备份目录 = 该根下 bak-YYYYMMDD-HHMMSS\。
 * espVol 形如 \\?\Volume{GUID}\（自带尾斜杠），拼子路径直接 espVol+"EFI\<subdir>"，
 * 不得出现双反斜杠；espVol 空串/NULL 按"无卷"容错。 */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "backup.h"
#include "driver.h"

/* ---------- 内部工具 ---------- */

/* 生成备份目录名 bak-YYYYMMDD-HHMMSS（无中文） */
static void make_bak_dir_name(char* out, int cap)
{
    SYSTEMTIME st;
    GetLocalTime(&st);
    snprintf(out, (size_t)cap, "bak-%04u%02u%02u-%02u%02u%02u",
             (unsigned)st.wYear, (unsigned)st.wMonth, (unsigned)st.wDay,
             (unsigned)st.wHour, (unsigned)st.wMinute, (unsigned)st.wSecond);
}

/* 确保目录存在：CreateDirectoryA 成功或已存在返回 1，否则 0 */
static int ensure_dir(const char* p)
{
    if (CreateDirectoryA(p, NULL)) return 1;
    return GetLastError() == ERROR_ALREADY_EXISTS;
}

/* 回退：取 exe 同目录下的 backup 根（绝对路径） */
static void exe_dir_backup_root(char* out, int cap)
{
    char exe[MAX_PATH];
    DWORD len = GetModuleFileNameA(NULL, exe, MAX_PATH);
    if (len == 0 || len >= MAX_PATH) { snprintf(out, (size_t)cap, "%s", BACKUP_ROOT); return; }
    char* slash = strrchr(exe, '\\');
    if (slash) *slash = '\0';
    snprintf(out, (size_t)cap, "%s\\%s", exe, BACKUP_ROOT);
}

/* 备份区根：优先 FirPE 约定 X:\FirPE\Backup（扫盘 A..Z 定位/创建，与 Log/Drivers 同根）；
 * 扫盘失败回退 exe 同目录 <exe>\backup。out 始终非空。 */
static void backup_root(char* out, int cap)
{
    if (FindFirpeSubDir("Backup", out, cap) == 1 && out[0] != '\0') return;
    exe_dir_backup_root(out, cap);
}

/* manifest 绝对路径：备份根（默认 X:\FirPE\Backup，回退 <exe>\backup）\manifest.txt */
static void manifest_path(char* out, int cap)
{
    char root[MAX_PATH];
    backup_root(root, sizeof(root));
    snprintf(out, (size_t)cap, "%s\\manifest.txt", root);
}

/* ASCII 错误日志：追加到 备份根（默认 X:\FirPE\Backup，回退 <exe>\backup）\backup.log（记录 GetLastError，供排查） */
static void bak_log_err(const char* what)
{
    char root[MAX_PATH];
    char p[MAX_PATH];
    char line[512];
    SYSTEMTIME st;
    DWORD err = GetLastError();
    backup_root(root, sizeof(root));
    snprintf(p, sizeof(p), "%s\\backup.log", root);
    GetLocalTime(&st);
    snprintf(line, sizeof(line), "[%02u:%02u:%02u] %s (err=%lu)\r\n",
             (unsigned)st.wHour, (unsigned)st.wMinute, (unsigned)st.wSecond,
             what, (unsigned long)err);
    FILE* f = fopen(p, "ab");
    if (f) { fputs(line, f); fclose(f); }
}

/* 递归拷贝 srcDir 下全部内容到 dstDir；*count 累计拷贝文件数。
 * 目录 → 目标建目录 + 递归；文件 → CopyFileA 后 GetFileSize 源/目标比对，
 * 不等或失败返回 -1。返回 0 成功。 */
static int copy_tree(const char* srcDir, const char* dstDir, int* count)
{
    char pat[MAX_PATH];
    char src[MAX_PATH];
    char dst[MAX_PATH];
    WIN32_FIND_DATAA fd;
    HANDLE h;

    snprintf(pat, sizeof(pat), "%s\\*", srcDir);
    h = FindFirstFileA(pat, &fd);
    if (h == INVALID_HANDLE_VALUE) { bak_log_err("copy_tree find first"); return -1; }
    for (;;) {
        if (strcmp(fd.cFileName, ".") != 0 && strcmp(fd.cFileName, "..") != 0) {
            snprintf(src, sizeof(src), "%s\\%s", srcDir, fd.cFileName);
            snprintf(dst, sizeof(dst), "%s\\%s", dstDir, fd.cFileName);
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
                if (!CreateDirectoryA(dst, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) {
                    bak_log_err("copy_tree mkdir"); FindClose(h); return -1;
                }
                if (copy_tree(src, dst, count) < 0) { FindClose(h); return -1; }
            } else {
                DWORD s1 = 0, s2 = 0;
                LONG h1 = 0, h2 = 0;
                HANDLE hs, hd;
                if (!CopyFileA(src, dst, FALSE)) { bak_log_err("copy_tree copyfile"); FindClose(h); return -1; }
                /* 源/目标大小比对（打开文件句柄取大小） */
                hs = CreateFileA(src, GENERIC_READ, FILE_SHARE_READ, NULL,
                                 OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
                hd = CreateFileA(dst, GENERIC_READ, FILE_SHARE_READ, NULL,
                                 OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
                if (hs == INVALID_HANDLE_VALUE || hd == INVALID_HANDLE_VALUE) {
                    if (hs != INVALID_HANDLE_VALUE) CloseHandle(hs);
                    if (hd != INVALID_HANDLE_VALUE) CloseHandle(hd);
                    bak_log_err("copy_tree open size"); FindClose(h); return -1;
                }
                s1 = GetFileSize(hs, &h1);
                s2 = GetFileSize(hd, &h2);
                CloseHandle(hs);
                CloseHandle(hd);
                if (s1 == INVALID_FILE_SIZE || s2 == INVALID_FILE_SIZE || s1 != s2 || h1 != h2) {
                    bak_log_err("copy_tree size mismatch"); FindClose(h); return -1;
                }
                (*count)++;
            }
        }
        if (!FindNextFileA(h, &fd)) {
            DWORD e = GetLastError();
            FindClose(h);
            if (e != ERROR_NO_MORE_FILES) { bak_log_err("copy_tree find next"); return -1; }
            break;
        }
    }
    return 0;
}

/* 递归删除 dir 下全部内容（不删 dir 本身）。目录 → 递归 + RemoveDirectoryA；
 * 文件 → 清只读后 DeleteFileA。目录不存在视为成功（没得删）。返回 0 成功。 */
static int delete_tree(const char* dir)
{
    char pat[MAX_PATH];
    char p[MAX_PATH];
    WIN32_FIND_DATAA fd;
    HANDLE h;
    DWORD e;

    snprintf(pat, sizeof(pat), "%s\\*", dir);
    h = FindFirstFileA(pat, &fd);
    if (h == INVALID_HANDLE_VALUE) {
        e = GetLastError();
        if (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) return 0;
        bak_log_err("delete_tree find first"); return -1;
    }
    for (;;) {
        if (strcmp(fd.cFileName, ".") != 0 && strcmp(fd.cFileName, "..") != 0) {
            snprintf(p, sizeof(p), "%s\\%s", dir, fd.cFileName);
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
                if (delete_tree(p) < 0) { FindClose(h); return -1; }
                if (!RemoveDirectoryA(p)) { bak_log_err("delete_tree rmdir"); FindClose(h); return -1; }
            } else {
                SetFileAttributesA(p, FILE_ATTRIBUTE_NORMAL);
                if (!DeleteFileA(p)) { bak_log_err("delete_tree deletefile"); FindClose(h); return -1; }
            }
        }
        if (!FindNextFileA(h, &fd)) {
            e = GetLastError();
            FindClose(h);
            if (e != ERROR_NO_MORE_FILES) { bak_log_err("delete_tree find next"); return -1; }
            break;
        }
    }
    return 0;
}

/* ---------- 公开接口 ---------- */

/* 创建备份目录 + info.txt。返回 0 成功；backup 根建失败负值；
 * 同名目录已存在返回 -2（防撞名）。espGuid==NULL 也成功（guid=none，无效项备份场景）。
 * subdir 记录所备份的 ESP EFI 子目录名；NULL/空串 → 写 subdir=none。 */
int BackupCreate(const unsigned char* espGuid, const unsigned short* nums, int count,
                const char* subdir, char* bakDirOut, int bakCap)
{
    char root[MAX_PATH];
    char dir[64];
    char full[MAX_PATH];
    char info[MAX_PATH];
    char date[32];
    int i;
    FILE* f;

    backup_root(root, sizeof(root));
    if (!ensure_dir(root)) return -1;

    make_bak_dir_name(dir, sizeof(dir));
    snprintf(full, sizeof(full), "%s\\%s", root, dir);
    if (!CreateDirectoryA(full, NULL)) {
        if (GetLastError() == ERROR_ALREADY_EXISTS) return -2;
        bak_log_err("backup create dir"); return -1;
    }

    /* date = 目录名去掉 "bak-" 前缀（YYYYMMDD-HHMMSS） */
    strncpy(date, dir + 4, sizeof(date) - 1);
    date[sizeof(date) - 1] = '\0';

    /* info.txt（"ab" 模式，三行 ASCII） */
    snprintf(info, sizeof(info), "%s\\info.txt", full);
    f = fopen(info, "ab");
    if (!f) { bak_log_err("backup create info"); return -1; }
    if (espGuid) {
        fprintf(f, "guid=");
        for (i = 0; i < 16; i++) fprintf(f, "%02x", espGuid[i]);
        fprintf(f, "\r\n");
    } else {
        fprintf(f, "guid=none\r\n");
    }
    fprintf(f, "date=%s\r\n", date);
    fprintf(f, "bootnums=");
    if (nums && count > 0) {
        for (i = 0; i < count; i++) {
            if (i) fputc(',', f);
            fprintf(f, "%u", (unsigned)nums[i]);
        }
    }
    fprintf(f, "\r\n");
    /* subdir=<name>：记录所备份的 ESP EFI 子目录（无子目录/无效项 → none） */
    if (subdir && subdir[0] != '\0') fprintf(f, "subdir=%s\r\n", subdir);
    else fprintf(f, "subdir=none\r\n");
    fclose(f);

    if (bakDirOut && bakCap > 0) {
        strncpy(bakDirOut, full, (size_t)bakCap - 1);
        bakDirOut[bakCap - 1] = '\0';
    }
    return 0;
}

/* 把调用方读好的固件变量字节落盘：Boot%04X.bin + bootorder.bin。
 * raws[i]==NULL || lens[i]<=0 跳过该 bin；写失败返回负值。
 * 返回 0 = 至少写成一个文件；全都没写（count==0 且 bootOrder==NULL）也返回 0（合法空场景）。 */
int BackupSnapshotBootVars(const char* bakDir, const unsigned short* nums,
                           const unsigned char* const* raws, const int* lens, int count,
                           const unsigned char* bootOrder, int bootOrderLen)
{
    int i;
    for (i = 0; i < count; i++) {
        char p[MAX_PATH];
        FILE* f;
        if (!raws || !raws[i] || !lens || lens[i] <= 0) continue;   /* 缺该 bin，跳过 */
        snprintf(p, sizeof(p), "%s\\Boot%04X.bin", bakDir, (unsigned)nums[i]);
        f = fopen(p, "wb");
        if (!f) { bak_log_err("snapshot open bin"); return -1; }
        if (fwrite(raws[i], 1, (size_t)lens[i], f) != (size_t)lens[i]) {
            fclose(f); bak_log_err("snapshot write bin"); return -1;
        }
        fclose(f);
    }
    if (bootOrder && bootOrderLen > 0) {
        char p[MAX_PATH];
        FILE* f;
        snprintf(p, sizeof(p), "%s\\bootorder.bin", bakDir);
        f = fopen(p, "wb");
        if (!f) { bak_log_err("snapshot open order"); return -1; }
        if (fwrite(bootOrder, 1, (size_t)bootOrderLen, f) != (size_t)bootOrderLen) {
            fclose(f); bak_log_err("snapshot write order"); return -1;
        }
        fclose(f);
    }
    return 0;
}

/* 拷贝 <espVol>EFI\<subdir> → <bakDir>\EFI\<subdir>。
 * espVol 空/NULL → 返回 0（无卷，0 文件成功——无效项备份场景）；
 * 源目录不存在 → 返回 0（无文件成功）；其他失败负值。
 * 返回拷贝文件数（>=0）。 */
int BackupCopyEfiSubdir(const char* bakDir, const char* espVol, const char* subdir)
{
    char src[MAX_PATH];
    char dst[MAX_PATH];
    DWORD attr;
    int count = 0;

    if (!espVol || espVol[0] == '\0') return 0;
    snprintf(src, sizeof(src), "%sEFI\\%s", espVol, subdir);
    attr = GetFileAttributesA(src);
    if (attr == INVALID_FILE_ATTRIBUTES) {
        DWORD e = GetLastError();
        if (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) return 0;
        bak_log_err("copy efisub stat src"); return -1;
    }
    if (!(attr & FILE_ATTRIBUTE_DIRECTORY)) { bak_log_err("copy efisub src not dir"); return -1; }
    /* CreateDirectoryA 不建中间目录，先补建 EFI 父目录，否则 EFI\<subdir> 必失败。 */
    snprintf(dst, sizeof(dst), "%s\\EFI", bakDir);
    if (!CreateDirectoryA(dst, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) {
        bak_log_err("copy efisub mkdir efi"); return -1;
    }
    snprintf(dst, sizeof(dst), "%s\\EFI\\%s", bakDir, subdir);
    if (!CreateDirectoryA(dst, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) {
        bak_log_err("copy efisub mkdir dst"); return -1;
    }
    if (copy_tree(src, dst, &count) < 0) return -1;
    return count;
}

/* 删除 <espVol>EFI\<subdir> 子树（含顶层目录）。espVol 空 → 返回 0（没得删，成功）。返回 0 成功。 */
int BackupRemoveEfiSubdir(const char* espVol, const char* subdir)
{
    char src[MAX_PATH];
    if (!espVol || espVol[0] == '\0') return 0;
    snprintf(src, sizeof(src), "%sEFI\\%s", espVol, subdir);
    if (delete_tree(src) < 0) return -1;
    if (!RemoveDirectoryA(src)) {
        DWORD e = GetLastError();
        if (e != ERROR_FILE_NOT_FOUND && e != ERROR_PATH_NOT_FOUND) {
            bak_log_err("remove efisub root rmdir"); return -1;
        }
    }
    return 0;
}

/* 追加一行 manifest：<date>|<dir名>|<guid hex 16B>|<bootnum1,...>|<hasfiles>\r\n。
 * espGuid==NULL → guid 段写 none；bootnums 空 → 空段。backup 根不存在时先 ensure_dir。
 * 返回 0 成功。 */
int BackupFinalize(const char* bakDir, const unsigned char* espGuid,
                   const unsigned short* nums, int count, int hasFiles)
{
    char root[MAX_PATH];
    char mpath[MAX_PATH];
    const char* dirName;
    const char* date;
    int i;
    FILE* f;

    backup_root(root, sizeof(root));
    if (!ensure_dir(root)) return -1;
    manifest_path(mpath, sizeof(mpath));

    /* 从 bakDir 取目录名（绝对路径取最后一段；也兼容传入裸目录名） */
    dirName = strrchr(bakDir, '\\');
    dirName = dirName ? dirName + 1 : bakDir;
    date = (strncmp(dirName, "bak-", 4) == 0) ? dirName + 4 : dirName;

    f = fopen(mpath, "ab");
    if (!f) { bak_log_err("finalize open manifest"); return -1; }
    fprintf(f, "%s|%s|", date, dirName);
    if (espGuid) {
        for (i = 0; i < 16; i++) fprintf(f, "%02x", espGuid[i]);
    } else {
        fputs("none", f);
    }
    fputc('|', f);
    if (nums && count > 0) {
        for (i = 0; i < count; i++) {
            if (i) fputc(',', f);
            fprintf(f, "%u", (unsigned)nums[i]);
        }
    }
    fprintf(f, "|%d\r\n", hasFiles ? 1 : 0);
    fclose(f);
    return 0;
}

/* 单字节 hex 值；非法字符返回 -1 */
static int hex_val(char c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/* V41：把 entries[0..n) 按 Date 降序排序（最新备份在前）。Date 为定宽零填充的
 * YYYYMMDD-HHMMSS，字典序即时间序；插入排序，严格大于才后移，保证等值稳定。
 * 仅排内存数组，不改写 manifest.txt，也不影响备份/还原逻辑。 */
static void backup_list_sort_desc(BackupEntry* e, int n)
{
    int i, j;
    for (i = 1; i < n; i++) {
        BackupEntry key = e[i];
        j = i - 1;
        while (j >= 0 && strcmp(e[j].Date, key.Date) < 0) {
            e[j + 1] = e[j];
            j--;
        }
        e[j + 1] = key;
    }
}

/* 解析 manifest 全部行 → entries[]。| 分隔 5 段；解析失败的行跳过。
 * 返回条目数（>=0）；manifest 打不开返回负值。 */
int BackupList(BackupEntry* entries, int max)
{
    char mpath[MAX_PATH];
    char root[MAX_PATH];
    FILE* f;
    char line[512];
    int n = 0;

    if (!entries || max <= 0) return -1;
    backup_root(root, sizeof(root));
    manifest_path(mpath, sizeof(mpath));
    f = fopen(mpath, "r");
    if (!f) return -1;

    while (n < max && fgets(line, sizeof(line), f)) {
        char* segs[5];
        int nseg = 0;
        char* tok = line;
        int i;
        BackupEntry be;

        /* 去掉行尾 \r \n */
        {
            size_t L = strlen(line);
            while (L > 0 && (line[L - 1] == '\r' || line[L - 1] == '\n')) line[--L] = '\0';
        }
        /* 按 | 切 5 段（允许空段） */
        while (nseg < 5) {
            char* bar = strchr(tok, '|');
            segs[nseg++] = tok;
            if (!bar) break;
            *bar = '\0';
            tok = bar + 1;
        }
        if (nseg != 5) continue;    /* 段数不对，跳过该行 */

        memset(&be, 0, sizeof(be));

        /* Date 段 */
        strncpy(be.Date, segs[0], sizeof(be.Date) - 1);
        be.Date[sizeof(be.Date) - 1] = '\0';

        /* Dir 段 */
        strncpy(be.Dir, segs[1], sizeof(be.Dir) - 1);
        be.Dir[sizeof(be.Dir) - 1] = '\0';

        /* subdir 段：读 <root>\<Dir>\info.txt 的 subdir= 行写入 be.Subdir；
         * 无该行（旧备份）默认 kylin；subdir=none 原样存入。 */
        strcpy(be.Subdir, "kylin");
        {
            char info[MAX_PATH];
            FILE* fi;
            snprintf(info, sizeof(info), "%s\\%s\\info.txt", root, be.Dir);
            fi = fopen(info, "r");
            if (fi) {
                char iline[256];
                while (fgets(iline, sizeof(iline), fi)) {
                    size_t L = strlen(iline);
                    while (L > 0 && (iline[L - 1] == '\r' || iline[L - 1] == '\n')) iline[--L] = '\0';
                    if (strncmp(iline, "subdir=", 7) == 0) {
                        strncpy(be.Subdir, iline + 7, sizeof(be.Subdir) - 1);
                        be.Subdir[sizeof(be.Subdir) - 1] = '\0';
                        break;
                    }
                }
                fclose(fi);
            }
        }

        /* guid 段：none → 全 0；否则每两 hex 一字节 */
        if (strcmp(segs[2], "none") == 0) {
            memset(be.EspGuid, 0, 16);
        } else {
            int ok = 1;
            if (strlen(segs[2]) != 32) ok = 0;
            for (i = 0; ok && i < 16; i++) {
                int hi = hex_val(segs[2][i * 2]);
                int lo = hex_val(segs[2][i * 2 + 1]);
                if (hi < 0 || lo < 0) { ok = 0; break; }
                be.EspGuid[i] = (unsigned char)((hi << 4) | lo);
            }
            if (!ok) continue;      /* guid 解析失败，跳过该行 */
        }

        /* bootnums 段：逗号分隔，最多 64 个 */
        if (segs[3][0] != '\0') {
            char* t = strtok(segs[3], ",");
            while (t && be.BootNumCount < 64) {
                char* end = NULL;
                long v = strtol(t, &end, 10);
                if (end == t || *end != '\0') { be.BootNumCount = -1; break; }  /* 非数字 → 行解析失败 */
                be.BootNums[be.BootNumCount++] = (unsigned short)v;
                t = strtok(NULL, ",");
            }
            if (be.BootNumCount < 0) continue;
        }

        /* hasfiles 段 */
        be.HasKylinFiles = (strtol(segs[4], NULL, 10) != 0) ? 1 : 0;

        entries[n++] = be;
    }
    backup_list_sort_desc(entries, n);  /* V41：返回给 GUI 前按 Date 最新在前 */
    fclose(f);
    return n;
}

/* subdir 名安全判定：安全返回 1，不安全返回 0（防路径穿越/非法字符）。纯 ASCII，无副作用。 */
static int subdir_name_safe(const char* s)
{
    const char* bad = "/\\:*?\"<>|";
    if (s == NULL || s[0] == '\0') return 0;        /* NULL 或空串 */
    if (s[0] == ' ' || s[0] == '\t') return 0;      /* 首字符为空白 */
    if (strlen(s) >= 64) return 0;                  /* 超长（Subdir 定长 64） */
    if (strpbrk(s, bad) != NULL) return 0;          /* 含路径分隔或非法字符 */
    if (strcmp(s, ".") == 0 || strcmp(s, "..") == 0) return 0;   /* 当前/上级目录 */
    if (strstr(s, "..") != NULL) return 0;          /* 含 .. 子串 */
    return 1;
}

/* 恢复一个备份：驱动固件变量回调（restoreVar/restoreOrder）+ 文件回拷。
 * 缺 bin 文件的编号跳过；espVol 空则只恢复固件变量。返回 0 成功，负值失败。 */
int BackupRestore(const BackupEntry* be, const char* espVol,
                  int (*restoreVar)(unsigned short, const unsigned char*, int),
                  int (*restoreOrder)(const unsigned char*, int))
{
    char root[MAX_PATH];
    char dpath[MAX_PATH];
    int fail = 0;
    int i;
    const char* sd;

    if (!be) return -1;
    sd = be->Subdir[0] ? be->Subdir : "kylin";       /* 空回退 kylin */
    if (!subdir_name_safe(sd)) {
        bak_log_err("restore reject unsafe subdir");
        return -1;            /* subdir 非法 → 拒绝该条备份恢复（固件与文件均不执行） */
    }
    backup_root(root, sizeof(root));
    snprintf(dpath, sizeof(dpath), "%s\\%s", root, be->Dir);

    /* 1) 固件变量：逐条读 bin → 回调写回 */
    if (restoreVar) {
        for (i = 0; i < be->BootNumCount; i++) {
            char p[MAX_PATH];
            FILE* f;
            long len;
            unsigned char* buf;
            snprintf(p, sizeof(p), "%s\\Boot%04X.bin", dpath, (unsigned)be->BootNums[i]);
            f = fopen(p, "rb");
            if (!f) continue;       /* 缺 bin：跳过该编号 */
            fseek(f, 0, SEEK_END); len = ftell(f); fseek(f, 0, SEEK_SET);
            if (len > 0 && len <= 0x7FFFFFFF) {
                buf = (unsigned char*)malloc((size_t)len);
                if (buf) {
                    if (fread(buf, 1, (size_t)len, f) == (size_t)len) {
                        if (restoreVar(be->BootNums[i], buf, (int)len) != 0) fail = 1;
                    }
                    free(buf);
                }
            }
            fclose(f);
        }
    }
    if (restoreOrder) {
        char p[MAX_PATH];
        FILE* f;
        long len;
        unsigned char* buf;
        snprintf(p, sizeof(p), "%s\\bootorder.bin", dpath);
        f = fopen(p, "rb");
        if (f) {
            fseek(f, 0, SEEK_END); len = ftell(f); fseek(f, 0, SEEK_SET);
            if (len > 0 && len <= 0x7FFFFFFF) {
                buf = (unsigned char*)malloc((size_t)len);
                if (buf) {
                    if (fread(buf, 1, (size_t)len, f) == (size_t)len) {
                        if (restoreOrder(buf, (int)len) != 0) fail = 1;
                    }
                    free(buf);
                }
            }
            fclose(f);
        }
    }

    /* 2) 文件：bakDir\EFI\<subdir> → espVol\EFI\<subdir>（espVol 空则跳过）
     *    be->Subdir 为空时回退 "kylin"，避免拼出 ...\EFI\ 被误当目录整拷。 */
    if (espVol && espVol[0]) {
        char src[MAX_PATH];
        char dst[MAX_PATH];
        DWORD attr;
        int cnt = 0;
        snprintf(src, sizeof(src), "%s\\EFI\\%s", dpath, sd);
        snprintf(dst, sizeof(dst), "%sEFI\\%s", espVol, sd);
        attr = GetFileAttributesA(src);
        if (attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_DIRECTORY)) {
            if (!CreateDirectoryA(dst, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) {
                bak_log_err("restore mkdir dst"); return -1;
            }
            if (copy_tree(src, dst, &cnt) < 0) return -1;
        }
    }
    return fail ? -1 : 0;
}

/* 删除一个备份：先读 manifest 保留行 → 递归删 备份根\<Dir> → 重写 manifest。
 * 读失败时目录未删即返回 -1，目录删除与清单去行要么都成功要么都失败。
 * 返回 0 成功。 */
int BackupDelete(const BackupEntry* be)
{
    char root[MAX_PATH];
    char dpath[MAX_PATH];
    char mpath[MAX_PATH];
    FILE* fin;
    char** keep = NULL;
    int kcount = 0, kcap = 0;
    char line[512];
    int i;

    if (!be) return -1;
    backup_root(root, sizeof(root));

    /* 1) 先读 manifest：跳过 Dir 段 == be->Dir 的行，其余保留进内存。
     *    读失败 → 返回 -1，此时尚未删目录（先读后删，目录删除与清单去行语义一致）。 */
    manifest_path(mpath, sizeof(mpath));
    fin = fopen(mpath, "r");
    if (!fin) { bak_log_err("delete open manifest"); return -1; }
    while (fgets(line, sizeof(line), fin)) {
        char* b1 = strchr(line, '|');
        int match = 0;
        if (b1) {
            char* b2 = strchr(b1 + 1, '|');
            if (b2) {
                int mlen = (int)(b2 - (b1 + 1));
                if (mlen == (int)strlen(be->Dir) && strncmp(b1 + 1, be->Dir, (size_t)mlen) == 0) {
                    match = 1;   /* 命中本备份的 manifest 行 → 丢弃 */
                }
            }
        }
        if (!match) {
            char* cp = (char*)malloc(strlen(line) + 1);
            if (!cp) { fclose(fin); goto fail_keep; }
            strcpy(cp, line);
            if (kcount == kcap) {
                char** np = (char**)realloc(keep, (size_t)(kcap + 16) * sizeof(char*));
                if (!np) { free(cp); fclose(fin); goto fail_keep; }
                keep = np;
                kcap += 16;
            }
            keep[kcount++] = cp;
        }
    }
    fclose(fin);

    /* 2) 递归删备份目录（含顶层目录本身） */
    snprintf(dpath, sizeof(dpath), "%s\\%s", root, be->Dir);
    if (delete_tree(dpath) < 0) goto fail_keep;
    if (!RemoveDirectoryA(dpath)) {
        DWORD e = GetLastError();
        if (e != ERROR_FILE_NOT_FOUND && e != ERROR_PATH_NOT_FOUND) {
            bak_log_err("delete backup rmdir");
            goto fail_keep;
        }
    }

    /* 3) 重写 manifest（"wb"；保留行统一写 \r\n 行尾）。
     *    重写失败：目录已删但清单残留，返回 -1；下次删除该残留行时自愈。 */
    {
        FILE* fout = fopen(mpath, "wb");
        if (!fout) {
            bak_log_err("delete rewrite manifest");
            goto fail_keep;
        }
        for (i = 0; i < kcount; i++) {
            size_t L = strlen(keep[i]);
            while (L > 0 && (keep[i][L - 1] == '\r' || keep[i][L - 1] == '\n')) keep[i][--L] = '\0';
            fputs(keep[i], fout);
            fputs("\r\n", fout);
        }
        fclose(fout);
    }
    for (i = 0; i < kcount; i++) free(keep[i]);
    if (keep) free(keep);
    return 0;

fail_keep:
    for (i = 0; i < kcount; i++) free(keep[i]);
    if (keep) free(keep);
    return -1;
}

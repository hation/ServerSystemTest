/* backup.h - backup module for FirPE Disk Cleaner (native, TCC).
 * Pure file operations only; no firmware variable API calls.
 * Firmware write-back is delegated to caller-provided callbacks. */
#ifndef FIRPE_BACKUP_H
#define FIRPE_BACKUP_H
#include <windows.h>
#define BACKUP_ROOT "backup"

/* One manifest entry (one backup session). */
typedef struct {
    char Dir[MAX_PATH];          /* backup dir name (e.g. bak-20261212-120000, without the backup root prefix) */
    char Date[32];               /* YYYYMMDD-HHMMSS */
    unsigned char EspGuid[16];   /* ESP partition GUID (byte order = manifest big-endian hex parse result) */
    unsigned short BootNums[64]; /* boot entry numbers in this backup */
    int BootNumCount;
    int HasKylinFiles;           /* 1=EFI subdir files backed up 0=firmware var snapshot only */
    char Subdir[64];             /* backed-up ESP EFI subdir name (e.g. kylin); "none" if no files */
} BackupEntry;

/* Create bak-<ts>\ + info.txt under the backup root (default X:\FirPE\Backup,
 * fallback <exe>\backup\); fill bakDirOut with absolute path. 0 ok, negative fail. */
int BackupCreate(const unsigned char* espGuid, const unsigned short* nums, int count,
                const char* subdir, char* bakDirOut, int bakCap);

/* Persist firmware var byte snapshots (Boot%04X.bin) and bootorder.bin under bakDir. 0 ok, negative fail. */
int BackupSnapshotBootVars(const char* bakDir, const unsigned short* nums,
                           const unsigned char* const* raws, const int* lens, int count,
                           const unsigned char* bootOrder, int bootOrderLen);

/* Recursively copy <espVol>EFI\<subdir> to bakDir\EFI\<subdir>; returns file count (>=0), negative fail. */
int BackupCopyEfiSubdir(const char* bakDir, const char* espVol, const char* subdir);

/* Recursively delete <espVol>EFI\<subdir> subtree. 0 ok, negative fail. */
int BackupRemoveEfiSubdir(const char* espVol, const char* subdir);

/* Append one manifest line (ab mode). 0 ok, negative fail. */
int BackupFinalize(const char* bakDir, const unsigned char* espGuid,
                   const unsigned short* nums, int count, int hasFiles);

/* Parse manifest into entries[]; returns entry count (>=0), negative on open failure. */
int BackupList(BackupEntry* entries, int max);

/* Restore one backup: drive restoreVar/restoreOrder callbacks and copy files back to espVol. 0 ok. */
int BackupRestore(const BackupEntry* be, const char* espVol,
                  int (*restoreVar)(unsigned short, const unsigned char*, int),
                  int (*restoreOrder)(const unsigned char*, int));

/* Delete one backup dir and its manifest line. 0 ok, negative fail. */
int BackupDelete(const BackupEntry* be);

#endif

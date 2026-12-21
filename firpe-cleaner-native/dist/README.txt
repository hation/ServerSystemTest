FirPE Disk Cleaner (Native x86/x64) v43
=======================================

IMPORTANT USAGE:
  - Put this whole folder on the USB drive (NOT the FirPE desktop).
    The FirPE desktop is a RAM disk (X:) - it is wiped on reboot,
    so the tool and its drivers would disappear after a reboot.
  - Run FirpeCleaner64.exe from the USB drive inside FirPE.
    (64-bit WinPE usually has no Wow64, so if the 64-bit exe does not
    start, use FirpeCleaner32.exe instead. Keep both.)

Use:
- Copy the whole package (both exe files, README.txt and the drivers\
  folder) to a folder on the USB drive FirPE can access.
- In FirPE, run FirpeCleaner64.exe (64-bit PE) or FirpeCleaner32.exe
  (32-bit PE).
- Do NOT delete the drivers\ folder next to the exe - it is the driver
  source for the auto-install flow.
- NOTE: there is no fonts\ folder anymore. The app no longer depends
  on any on-disk font file (see the v15 changes below), so nothing can
  be missing that would make the text render garbled.

v38 changes (generic orphan ESP boot directory cleanup):

- The v36 Kylin-only "clean Kylin boot files" button is replaced by a
  generic "clean orphan ESP boot directory" cleanup. Instead of only
  looking at \EFI\kylin\, it can find any orphan boot directory on the
  ESP whose owning system is gone.
- Broad system identification. Each first-level \EFI\<name> directory is
  identified by a name table that covers many Linux distributions,
  including the Chinese domestic ones (kylin, neokylin, openkylin, uos,
  deepin, openeuler, euleros, fangde, redflag, hongqi and others), plus a
  .efi filename content fallback: a directory holding bootmgfw.efi is
  treated as Windows, and one holding grubx64.efi / shimx64.efi is
  treated as Linux. A directory whose identity cannot be recognized is
  never enumerated and never touched.
- Decision rule: a directory is a candidate for cleanup only when ALL of
  these hold - its identity is recognized, no boot entry references it,
  and its owning system is confirmed absent. Candidates are unchecked by
  default in the list; the user decides. Backup first, delete only
  afterwards, and a full restore is possible.
- \EFI\Microsoft has NO special protection: it is equally deletable when
  the Windows system is confirmed absent. Nothing is deleted on a guess -
  if the Windows system cannot be confirmed absent, the directory is
  kept.
- Backup info.txt now records a "subdir=" line, and restore copies the
  saved files back to the original \EFI\<name> directory. Legacy backups
  written before this change have no "subdir=" line; they are restored
  to the default \EFI\kylin\.
- This flow never writes firmware: it only backs up and deletes files
  under \EFI\<name>\ on the ESP. It prefers to skip rather than delete
  anything uncertain ("rather miss than delete").

v37 changes (fix the reported Kylin file count display):

- Fixed the reported Kylin file count: the "files=N" value shown by the
  scan and in the confirmation dialog was always 0. The counting routine
  needs a directory path that ends with "\"; the scan passed a path
  without the trailing backslash, so it counted the \EFI\kylin\ directory
  entry itself instead of its contents. The path now ends with "\", so the
  real file count is shown. Diagnostic display only - the backup and
  delete behaviour is unchanged.

v36 changes (clean the Kylin boot files on the ESP when no boot entry is left):

- New Chinese button (control ID 106) that cleans the Kylin boot files
  on the ESP. It covers the case where the Kylin boot entries have already
  been removed from NVRAM but the firmware still lists "Kylin" in its
  boot menu: with no Boot#### variable left, the firmware enumerates
  \EFI\kylin\ from the ESP itself, so the files have to be removed too.
  The existing delete flow only moved the ESP files when a Kylin boot
  entry was checked, which can no longer happen once the entries are gone.
- The button first runs a read-only scan and lists every ESP volume that
  still contains an \EFI\kylin\ directory together with its file count.
  A confirmation dialog (default button "No") then explains that the files
  are backed up to the U-disk backup area first, that only the Kylin boot
  files are deleted, that Windows is not affected, and that the files can
  be fully restored with "Restore Backup...".
- Backup first, delete only afterwards, per ESP volume: the Kylin boot
  files are copied into a new backup folder under U-disk\FirPE\Backup\
  (same location as the other backups) and a manifest is written. Only if
  the copy and the manifest both succeed are the ESP files removed; if
  anything fails, nothing is deleted. If no Kylin boot files are found the
  tool says so and does nothing.
- This flow never writes firmware: it only backs up and deletes files
  under \EFI\kylin\ on the ESP. Windows boot files (\EFI\Microsoft\) and
  any Windows volume are never touched.

v35 changes (keep the backup when a delete was attempted; read-only ESP dump):

- Deletion-path hardening: if a firmware delete was attempted but none of
  the selected entries could be confirmed deleted, the backup folder is now
  KEPT (with a manifest) instead of being discarded. In this state an entry
  may in fact have been removed even though the read-back could not confirm
  it, so keeping the backup keeps it restorable. The half-made backup is
  only cleaned up when no firmware write was attempted at all - in that case
  nothing could have been deleted, so there is nothing to restore.
- -uefitest (read-only self test) now also dumps the EFI boot files that
  are present on the ESP ("== ESP EFI files (read-only) ==" section): for
  every ESP partition it walks \EFI\ and lists the .efi boot programs it
  finds, so you can see which boot programs still exist on the ESP even
  when no NVRAM boot entry points to them. Purely read-only - it never
  writes a firmware variable.

v34 changes (recognize ERROR_ENVVAR_NOT_FOUND as "variable not present"):

- On real UEFI firmware, reading or deleting a firmware variable that does
  not exist returns Win32 error 203 (ERROR_ENVVAR_NOT_FOUND), which is the
  UEFI EFI_NOT_FOUND result ("the variable to update/delete does not
  exist"). The tool previously only treated ERROR_FILE_NOT_FOUND (2) and
  ERROR_INVALID_PARAMETER (87) as "already absent" and did not include 203.
  As a result a delete that had actually succeeded could still be reported
  as failed: the variable was already gone (the read-back returned 203), the
  code misread that as "still present", retried the delete on a variable
  that no longer existed (firmware returned 203 again) and finally logged a
  failure such as "(raw=203)". The entry was counted as "not deleted" even
  though it had been removed.
- With this fix, error 203 is recognized as "the variable does not exist" in
  every place that makes that decision (the initial read-back, the read-back
  after each delete method, the pre-read before a delete, and the backup
  snapshot of both Boot#### and BootOrder). A successful delete is now
  reported as success, and the log can print the readable name
  "ERROR_ENVVAR_NOT_FOUND".
- This also fixes a backup-retention bug caused by the same misreport: when
  the firmware entries had in fact been deleted but were counted as
  "none deleted", the tool could discard the just-made backup folder. With
  203 handled correctly the delete is seen as successful, so the backup is
  kept as intended (backup first, then delete, fully restorable).

v33 changes (raw error logging + alternate delete method):

- When deleting a UEFI boot entry fails, the tool now logs the raw
  Win32 error code (e.g. "(raw=19)" for ERROR_WRITE_PROTECT, "(raw=50)"
  for ERROR_NOT_SUPPORTED) instead of only "write/verify failed", so the
  real reject reason is visible in the log. The set of error names the
  log can print was also extended (write-protect / not-supported /
  out-of-memory / not-enough-memory / noaccess / disk-full /
  invalid-data).
- Before reporting failure, deletion now retries with an alternate
  method: SetFirmwareEnvironmentVariableExA using the entry's existing
  attributes (read from the variable data) is tried first, then the
  plain SetFirmwareEnvironmentVariableA(NULL,0) delete is still used as a
  fallback. Every attempt is read back and verified, the effective
  method is written to the log, and the tool never silently reports
  success. If a delete still fails with a privilege/access error it is
  still reported as degraded, exactly as before.

v32 changes (backup location follows the FirPE convention):

- Backups now go to the U-disk FirPE convention directory X:\FirPE\Backup
  (the same root as FirPE\Log and FirPE\Drivers), instead of a "backup\"
  folder next to the exe. If the U-disk FirPE root cannot be located or
  created, it falls back to <exe>\backup exactly as before, so backups
  are still written next to the exe on a machine where the scan fails.
- Backup layout is unchanged: each backup is a bak-YYYYMMDD-HHMMSS\
  folder and the manifest file is still manifest.txt. The restored /
  deleted content and the "Restore Backup..." / "Delete Selected
  Backup" flows are identical to the previous version.
- Backup integrity hardening: the Boot#### snapshot buffer now matches
  the deletion read-back size (2048 bytes), so every entry that can be
  deleted is guaranteed to have been snapshotted first. If a selected
  entry exists but cannot be read back, the run is aborted before any
  firmware variable is touched. If a delete only partially succeeds, or
  if the firmware entries were deleted but the ESP file copy fails, the
  backup is now KEPT (and a manifest is written) instead of being wiped,
  so the deleted entries can still be restored via "Restore Backup...".
  The BootOrder snapshot follows the same rule: if BootOrder cannot be
  read, the run is aborted before anything is deleted. If the manifest
  cannot be written, the backup folder is kept anyway and the dialog
  shows its path so it can be recovered manually (the backup will not
  appear in the "Restore Backup" list).

v31 changes (physical disk identity diagnostics + GUI force-delete):

Physical disk identity diagnostics:
- -uefitest now also prints one "DiskInfo[N]:" line per physical disk,
  tying every disk number to its model / serial / size / bus / removable
  flag / partition style (GPT|MBR|RAW) / partition count / MBR signature /
  Linux partition count, and appends " model=..." to every "GptPart[N]:"
  and "FsSig[N]:" line, so a Linux partition can be located on the exact
  physical disk it lives on. Purely read-only diagnostics - the verdict
  and the deletion logic are unchanged.

Force-delete switch (backup-then-delete, fully restorable):
- The checkbox dialog gained a "强制删除（忽略“检测到系统”保护）" checkbox
  (unchecked by default). When it is on, entries that were previously
  protected because the system was still detected (“检测到系统”) become
  checkable; the current boot entry (BootCurrent) stays hard-protected and
  can never be checked. Force-unlocked rows get the verdict column
  prefixed with "【强制】".
- Deletion still backs up first and deletes only afterwards: a Boot#### /
  BootOrder snapshot plus the Kylin ESP files go into the backup folder,
  and "Restore Backup..." fully restores them.
- If the selection contains a protected (force-unlocked) entry, one extra
  strong confirmation is shown (default button "No").
- This switch exists in the GUI only; there is no CLI force-delete switch.

v30 changes (reliable Kylin/Linux system detection):
- The "is the Kylin system still present?" verdict no longer trusts the
  GPT partition TYPE label alone. It now reads the RAW partition content
  and looks for real on-disk file system signatures at the partition start:
  ext2/3/4 magic 0xEF53 (offset 0x438), XFS "XFSB" (offset 0x0), btrfs
  "_BHRfS_M" (offset 0x10040) and LVM2 PV "LABELONE" (offset 0x200). All
  reads are read-only and 4096-byte aligned; nothing is ever written.
- A boot entry's own evidence wins: if its referenced partition no longer
  exists, or the boot executable it points to is confirmed missing, the
  entry is treated as having no system even if a Linux partition is present.
- Conservative by design: if a Linux partition cannot be read, or its content
  is non-zero but matches no known signature (e.g. f2fs/LUKS/bcachefs), the
  result is "unknown" and the entry is KEPT, never deleted. Only a partition
  that reads back as all-zero is treated as "no system".
- -uefitest now also prints one "FsSig[...]" line per Linux partition
  (read status, each signature hit, empty flag and the final probe verdict),
  so the target machine's log shows exactly which evidence produced the
  verdict. The deletion gate semantics are unchanged.

v29 changes (diagnostics + friendlier boot-entry picker):
- -uefitest (read-only self test) now also dumps real data: the type
  GUID and kind (esp / msr / basic / recovery / linuxfs / linuxlvm /
  linuxswap) of every existing GPT partition, the MBR disk signatures,
  a volume-level Linux system probe (matched volume / reason), the
  per-entry boot classification (family / file / sys / deletable /
  reason) and a friendly summary table. It is still purely read-only -
  it never writes a firmware variable.
- The checkbox dialog is friendlier: it now shows 5 columns
  (entry / description / ownership / boot file / verdict). An empty
  description shows "(UEFI built-in entry)"; firmware built-in entries
  have their description prefixed with "[固件]"; the verdict column uses
  plain Chinese; a hint line sits at the top and the footer shows
  "共 N 项，可删除 M 项". The deletion gate semantics are unchanged.
- Fix: the sub-column text was previously written using the wrong row
  index (always 0), so every row but the first showed mis-aligned or
  blank cell content. It is now written by row index (this covers both
  the boot and the restore dialogs). The deletion gate semantics are
  unchanged.

v28 changes (checkbox-based boot-entry deletion with backup + restore):
- The "Clean Stale Boot Entries" button now opens a CHECKBOX dialog that
  lists every UEFI boot entry with four columns: entry / description /
  system / verdict. Each entry is pre-judged for deletability:
  * Windows family entries whose boot file exists are ALWAYS protected
    ("Windows 有系统") - Windows is never deletable, even when the Windows
    volume cannot be found (BitLocker / encrypted volume shows "无法确认"
    and is still protected).
  * Kylin (Kylin Linux) family entries are deletable only when the scan
    confirms the Kylin system is no longer present; otherwise they are
    protected ("麒麟系统存在").
  * The current boot entry (BootCurrent) is never deletable.
  * Any entry whose ownership cannot be decided is protected
    ("无法确认").
- Only the entries the user checks are deleted (nothing is auto-deleted
  anymore). Protected entries show no checkbox and cannot be checked.
- Deleting the checked Kylin entries works in this fixed order:
  1) SNAPSHOT - the raw Boot#### / BootOrder bytes of every checked entry
     are read back from firmware and written to the backup folder
     "backup\" next to the exe (on the FirPE USB drive),
  2) DELETE - the checked boot entries are removed from firmware NVRAM
     (each deletion is read back and verified; on any failure the whole
     run stops, the backup folder is cleaned and the ESP is untouched),
  3) MOVE - only after ALL entries are deleted, the Kylin boot files are
     moved out of the ESP \EFI\kylin\ folder into the backup folder,
  4) a manifest is written into the backup folder.
- If the backup folder cannot be created or written, nothing is deleted.
  If the boot files cannot be moved, the run is aborted, the firmware
  entries are NOT rolled back and the original files remain on the ESP -
  you can re-run or use the restore button later.
- "Restore Backup..." button: lists every backup (name / time / source
  GUID / boot entries / contains files). Restoring writes the boot entries
  back to firmware and, when the ESP is reachable, copies the Kylin boot
  files back to \EFI\kylin\. If the ESP is not mounted, only the boot
  entries are restored (the dialog says so).
- "Delete Selected Backup" removes a backup folder permanently after
  confirmation. Backups are never deleted automatically - you clear them
  manually.
- Only these are ever touched: the firmware NVRAM variables (Boot#### /
  BootOrder), the ESP \EFI\kylin\ subtree, and the backup\ folder on the
  USB drive. Windows boot files (\EFI\Microsoft\) and any Windows volume
  are never touched. Windows is never deletable.

v27 changes (directly remove Kylin boot entries):
- The "Clean Stale Boot Entries" button now REMOVES the Kylin (Kylin
  Linux) boot entries directly. On the target machine these are Boot000B
  ("Kylin Linux Advanced Server") and Boot000C ("Kylin Grubx64...").
  Because Windows and Kylin share the same ESP, the old scan judged those
  entries valid (their .efi files still exist on the shared ESP) and
  never removed them - that is why v26 could not clean them.
- When the scan finishes, if any Kylin entry is found (description
  contains "Kylin"/"kylin" or the boot path contains "\EFI\kylin\"), the
  tool lists them and asks for confirmation (default button "No") before
  deleting. The confirmation warns that after deletion Kylin can no
  longer be started from UEFI while Windows is NOT affected. The current
  boot entry (BootCurrent) is never collected for deletion.
- If no Kylin entry is found, the previous "invalid entries" flow still
  applies; nothing changed there.
- Every deletion is read back and verified, and the entry number is
  removed from BootOrder. The same safety gates as before apply: the
  current boot entry is never deleted, and only firmware NVRAM variables
  are written - no partition and no file is ever touched.
- The per-entry selection (checkbox) feature is planned for a later
  version; this version removes all Kylin entries that are found.

v26 changes (fix: boot-file check always skipped on the target machine):
- ROOT CAUSE: the volume lookup used to verify a boot file never worked,
  so every entry with a Hard Drive node reported "filecheck=skip" and
  stale entries (like a deleted Kylin boot entry) were never classified.
  Two bugs were found and fixed:
  * A volume path returned by the volume enumeration ("\\?\Volume{GUID}\",
    with a trailing backslash) failed to open with CreateFileA on some
    systems (ERROR_PATH_NOT_FOUND). The lookup now retries once without
    the trailing backslash before giving up, so the volume can still be
    matched by (disk, byte offset) and the boot file checked.
  * The IOCTL constant used to query volume disk extents was audited and
    verified against a real machine (0x00560000 is correct for the
    volmgr driver on Windows 11 26100; the Function field is 0, not 3).
- The read-only self test now also prints "volfind_real: ..." which
  actually locates the mounted volume of the first real GPT partition on
  the machine, proving the volume-lookup path works end to end (verified
  on the dev machine: found the ESP volume at offset 1048576).
- No entry is ever deleted based on this new lookup unless the boot file
  is definitively not found (FILE_NOT_FOUND / PATH_NOT_FOUND); any other
  failure still results in "skip" (never delete on a guess).

v25 changes (safer boot-file existence check for stale UEFI entries):
- The .efi boot-file existence check now only marks an entry as "missing"
  when the file is definitely not found (ERROR_FILE_NOT_FOUND /
  ERROR_PATH_NOT_FOUND). Any other failure (access denied, media error,
  etc.) skips the check, so an entry is never deleted on a wrong verdict.
- Boot file paths that contain non-ASCII characters (decoded as "?" for
  diagnostics) are skipped from the file check - they can never be proven
  missing and are kept (never delete on a guess).
- Only a FilePath device-path node that directly follows the Hard Drive
  node is used for the boot-file check; multi-segment media paths are
  skipped so the wrong volume can never be checked.
- If the disk/partition enumeration hits its internal limit, the scan
  now logs it and refuses to classify ANY entry (all become "unknown"),
  instead of silently dropping real partitions that could then look
  missing.
- Right before deleting each entry, the tool re-judges it against a
  freshly re-enumerated partition set; only entries that are STILL
  confirmed invalid are deleted (never delete on stale scan data).
- The built-in read-only self test gained one more assertion: a path with
  non-ASCII bytes must end as "skip" (never "missing") and the entry must
  stay valid. All self-test assertions pass (verdict_synth_allok=1).

v24 changes (fix: stale UEFI boot entries were never detected):
- Fixed a bug where the stale-boot-entry scan always reported "no
  entries to clean" even when stale entries existed. The Hard Drive
  device-path node was matched with the wrong type (0x03/0x01); per the
  UEFI spec it is a Media node with Type=0x04 / SubType=0x01. Because of
  this, every real Boot#### was parsed as having no HD node and was left
  as "unknown" (never deletable). Both the parser and the built-in self
  test (which used the same wrong constant) are corrected.
- Fixed the DRIVE_LAYOUT_INFORMATION_EX layout used to enumerate existing
  partitions, so GPT partition signatures are now collected correctly
  (the previous wrong layout could mis-classify entries).
- Fixed a false "disk enumeration failed" (enumOk=0) on disks that report
  zero partitions (a 48-byte layout header is now accepted).
- -uefitest now also prints, per entry, the raw variable bytes (hex), the
  FilePathListLength, the device-path node trace (Type/SubType/Length)
  and the decoded .efi path, to verify the real firmware layout on a
  target machine (read-only, never writes a firmware variable).

v23 changes (clean up stale UEFI boot entries):
- New Chinese button (Clean Stale Boot Entries, control ID 105) that
  removes UEFI boot entries (Boot####) pointing to a partition which was
  just wiped or no longer exists. Valid entries, entries with no HD
  device-path node (network/PXE/UEFI Shell) and entries that cannot be
  classified (unknown, e.g. disk enumeration failed) are NEVER deleted;
  the current boot entry (BootCurrent) is never deleted.
- After a successful disk clean the tool automatically runs one read-only
  scan and, only if invalid entries are found, lists them and asks for
  confirmation (default button "No") before deleting them; the button
  can also be clicked on its own at any time. If none are found, no
  popup is shown.
- Every deletion is read back and verified. If a firmware variable cannot
  be read or written (degraded mode), only the full boot-entry list is
  printed and the tool tells you to delete the stale entry manually in
  the BIOS/UEFI setup instead.
- Only firmware NVRAM variables (Boot####/BootOrder) are written - no
  partition and no file is ever touched.
- New diagnostic switches: -uefitest (read-only self test, never writes
  a firmware variable) and -ueficlean (real cleanup, deletes only when an
  invalid entry is found).

v22 changes:
- The "Clean Disks" button is now the Chinese "清除" button.
- The status bar is now Chinese: "N 个磁盘就绪" (N disks ready),
  "未找到磁盘" (no disk found), "没有可清理的磁盘" (no cleanable disk),
  "未选择磁盘" (no disk selected), "清除中" (cleaning), "完成" (done),
  "失败" (failed), and the driver self-heal hints are Chinese too.
- The success popup is now Chinese "磁盘已清理，准备重装系统" and the
  failure popup is Chinese "磁盘清理失败，详见日志文件".
- The button, status bar, header and log box all use the SimSun font
  (system font, zero bundled files); all Chinese text is GBK-encoded
  byte strings because the ANSI controls (SetWindowTextA etc.) cannot
  take UTF-8 source literals directly.

v21 changes:
- ListView column titles are now Chinese (硬盘 / 型号 / 总线 / 总容量GB /
  剩余GB / 状态 / 盘状态). They are encoded as GBK byte strings because
  LVM_INSERTCOLUMNA is an ANSI message (UTF-8 source literals cannot be
  passed directly); the header control now uses the SimSun font (g_logFont)
  so the Chinese titles render correctly (the Fixedsys bitmap font has no
  CJK glyphs). Verified: the titles read back as the correct GBK text.

v20 changes:
- The on-screen log box now uses the system SimSun font when available, so
  Chinese (GBK) diskpart/pnputil output is displayed directly (no extra font
  files are bundled - FirPE Chinese builds already ship SimSun, same as the
  MessageBox which already showed Chinese). If SimSun is missing, the log
  box falls back to the Fixedsys bitmap font and the GBK->English
  translation table kicks in so the log stays readable. No language pack is
  bundled or downloaded.

v19 changes:
- Column widths: Disk column widened to 150 (shows "PhysicalDriveN" fully),
  Model column narrowed to 130, Status 160.
- The on-screen log box now renders ALL text in English. The GBK->English
  translation table was expanded to cover every common Chinese phrase from
  pnputil / diskpart output (adding driver package / driver package added
  successfully / published name / driver package installed on device /
  driver packages total / driver packages added / driver package on device
  is up to date / virtual disk service error / this disk is already online /
  is now the selected disk / exiting DiskPart / no object available /
  on computer / version / access denied / successfully cleaned / could not
  clean / cannot / failed / error / denied / invalid / parameter / not
  found / started / disk / online / offline / success / add / device /
  driver / package ...). Unknown Chinese bytes still become "?".
- The run log now goes to a PER-SESSION, timestamped file: each launch
  creates a new "cleanup-YYYYMMDD-HHMMSS.log" in U-disk\FirPE\Log\ (falls
  back to %TEMP%\FirpeCleaner\ then the exe folder). Old logs are kept, so
  you can tell which machine/session each file came from. The log file
  keeps the original bytes (GBK preserved); only the on-screen log box is
  English.

v18 changes (clean reported as failed although it succeeded + garbled log box):
- Chinese diskpart actually prints "DiskPart 成功地清除了磁盘。" ("successfully
  cleaned", WITHOUT the leading "已" that the old success keyword assumed).
  The success keyword matched only "已成功清除", so on a Chinese PE the
  success marker was never found, CleanedCount stayed 0 and every clean was
  reported as FAILED although the disk was really erased. Added the second
  GBK phrase "成功地清除" (B3C9 B9A6 B5D8 C7E5 B3FD, verified with .NET GBK
  936) to the success count and to the success-line skip, so a successful
  clean is now reported as success.
- The on-screen log box now translates known GBK phrases from diskpart /
  pnputil output into English instead of replacing all non-ASCII bytes with
  "?" (which made "DiskPart 成功地清除了磁盘" look like "DiskPart ??????" and
  added to the false "failed" impression). Known phrases (successfully
  cleaned / could not clean / cannot / failed / error / denied / invalid /
  parameter / not found / virtual disk service error / this disk is already
  online / disk / online / offline / success ...) are rendered in English;
  unknown Chinese bytes still become "?". The log FILE (cleanup.log) keeps
  the original GBK bytes.

v17 changes (THE real root cause of the garbled column header):
- LVM_INSERTCOLUMNA was defined as LVM_FIRST + 0x61 (= 0x1061), but 0x1061
  is the WIDE message LVM_INSERTCOLUMNW. Sending the W message with the
  ANSI LVCOLUMNA struct (whose pszText is char*) made comctl32 read our
  "Disk" as a wchar_t*: adjacent ASCII bytes were paired into CJK code
  points, so the header rendered garbled characters while the rows (which
  use the correct ANSI LVM_SETITEMTEXTA) stayed fine. Fixed
  LVM_INSERTCOLUMNA to LVM_FIRST + 0x1B (= 0x101B, the real ANSI message)
  and LVM_GETCOLUMNA to 0x1019 (it was the W variant 0x105F).
- This is a pure code bug, reproduced on normal desktop Windows as well -
  it had nothing to do with missing fonts on FirPE. The font / manifest
  changes from v15/v16 are orthogonal and harmless.

v16 changes (column header garbled while list rows were fine):
- The column header (SysHeader32) was still garbled even though the list
  rows rendered correctly. Root cause: WM_SETFONT was applied BEFORE the
  columns were inserted; LVM_INSERTCOLUMN re-laid-out the header and reset
  its font back to the system icon-title font (which is broken on a stripped
  FirPE), so the header fell back to a bad font while the rows kept the
  bitmap font. Fix: apply WM_SETFONT AFTER all columns are inserted, and
  set the header font explicitly again (belt and suspenders). The header now
  renders with the same built-in SYSTEM_FIXED_FONT bitmap font as the rows.

v15 changes (garbled text / broken UI on FirPE - ROOT CAUSE FIX):
- The comctl32 v6 visual-styles manifest is NO LONGER embedded. With
  comctl32 v6, the ListView column header (SysHeader32) and the
  MessageBox dialogs use the theme font (Segoe UI fallback) which a
  stripped Chinese WinPE lacks, so English text rendered as garbled
  characters. Removing the manifest puts comctl32 back to v5 behavior
  where those controls use the ordinary system fonts.
- The UI font is now the GDI built-in bitmap font SYSTEM_FIXED_FONT
  ("Fixedsys") obtained via GetStockObject. A bitmap font is built into
  the system (ROM / no .ttf file), is present on every WinPE build, and
  renders plain ASCII exactly - it cannot be missing or broken. The
  previous approach (CreateFontA with "Tahoma"/"Arial"/"SimSun" and a
  bundled simsun.ttc) still depended on TrueType font presence on the
  PE, which is exactly what was failing.
- The bundled-font loader and the fonts\ folder were removed entirely.
- Result: the log box, the ListView column titles (Disk/Model/Bus/Size
  GB/Free GB/Status/State), the status bar and the buttons all render
  with the built-in bitmap font; MessageBox dialogs use the v5 system
  font. On a stripped FirPE there is no font dependency left to fail.

Features:
- Lists disks in 8 columns: Disk / Model / Serial / Bus / Size GB / Free GB /
  Status / State. The Serial column shows the device serial number reported
  by the firmware (STORAGE_DEVICE_DESCRIPTOR SerialNumberOffset; "-" if the
  device reports none). The State column shows Online/Offline per disk
  (parsed from diskpart "list disk"; "-" if diskpart is not available).
  Cleanable ones are checked by default.
  USB / removable / CD-DVD / <1GB disks are auto-excluded (never
  cleaned). The system disk is also listed and cleanable.
- Disk enumeration merges registry disk\Enum entries with a direct
  probe of PhysicalDrive0..31 (the same interface diskpart uses), so
  RAID volumes hidden from disk\Enum are still found and listed once.
- Click "Clean Disks" -> confirm dialog lists selected disks ->
  diskpart clean (permanent erase, no recovery). VDS is pre-started, so
  offline disks are cleaned too; the script per disk is "select disk N"
  + "clean" (no "online disk", which Win11 PE treats as an error when
  the disk is already online).

RAID controller driver auto-install (Linkdata PS3Stor, PCI VEN_1ff2):
  - If no disk is found, the tool AUTO-CREATES "FirPE\Drivers" on the
    USB drive (works with Ventoy + FirPE ISO boot too) and copies
    ps3stor.inf/.sys/.cat into it. Reboot FirPE - on next boot FirPE
    auto-scans U-disk FirPE\Drivers and loads the driver, then the RAID
    disks become visible.
  - The tool picks the removable USB drive first, then fixed drives.
  - bcdedit testsigning is attempted as fallback but usually fails on
    Ventoy/ISO boot (BCD is not writable).
  - Do NOT remove the drivers\ folder next to the exe.

Logs:
- cleanup.log on the USB drive at U-disk\FirPE\Log\ (auto-created).
  Falls back to %TEMP%\FirpeCleaner\cleanup.log, then to
  FirpeCleaner.log in the exe folder. It records clean steps plus the
  driver self-heal log, each fallback level (pnputil -> /force ->
  inject to FirPE\Drivers -> bcdedit /store -> plain bcdedit) with its
  result. On clean failure the FULL raw diskpart output is appended
  (original bytes preserved), so the real failure reason is available.
- startup.log (boot markers) in the exe folder for troubleshooting.

Diagnostic modes (run with a command line argument):
- -list: dump the enumerated disks into disks.txt and exit (no window).
- -lvtest: dump what the ListView actually shows (rows/columns/cell
  texts/checkbox state) into lvtest.txt and exit - use it to verify the
  list renders correctly on a specific machine.
- -scripttest / -parsefake / -driverselftest / -statustest / -logtest:
  internal self-tests for the diskpart script generation, output
  parsing, driver folder probing, disk online-state parsing and log
  ASCII filtering. They do not touch any real disk.
- -uefitest: read-only self test of UEFI boot entries. It detects the
  UEFI environment, enumerates BootOrder/Boot#### and classifies each
  entry (valid/invalid/unknown), and also asserts the EFI_LOAD_OPTION
  parser on synthetic samples. Result is written to uefi-test.txt and the
  tool exits. It NEVER writes a firmware variable.
- -ueficlean: real cleanup of invalid UEFI boot entries. It enumerates
  first and deletes only if an invalid entry is found (BootCurrent is
  protected; valid and unclassified entries are kept). It writes only
  firmware variables, never any disk - but do not run it on a machine you
  do not intend to modify.

v39 changes (force delete also covers the current boot entry):
- When the "强制删除（忽略“检测到系统”保护）" switch is on, the current
  boot entry (BootCurrent) is now checkable and deletable too. Previously
  BootCurrent was a hard protection and stayed uncheckable even with the
  switch on.
- The strong confirmation and the backup-then-delete flow are unchanged:
  a protected/force-unlocked selection still shows one extra strong
  confirmation (default button "No"), and everything is backed up first
  and deleted only afterwards, fully restorable via "Restore Backup...".
- The "系统存在判定" (is the owning system still present?) logic is
  UNCHANGED - force delete still only unlocks the protection gate; it
  never changes the system-existence verdict.
- This switch exists in the GUI only; the CLI (-ueficlean) has no
  force-delete switch.

v40 changes (fix the misleading "BootCurrent protected" log line):
- Fixed the cleanup-start log line in the requested-boot-entry cleanup
  path (UefiCleanupBootNums): it used to always say "BootCurrent
  protected", even when the force-delete switch was on and the current
  boot entry was NOT protected. It now reflects the actual mode: with
  force delete on it says "...; current boot entry allowed", otherwise
  it keeps "...; BootCurrent protected".
- This is a wording-only fix - the deletion, protection and backup
  behaviour is otherwise unchanged.

v41 changes (sort the Restore Backup list newest-first):
- The "Restore Backup..." dialog now lists backups newest-first: the most
  recent backup appears on top, so the latest state is easier to find and
  restore. The list was previously shown in manifest (append) order, i.e.
  oldest first.
- Sorting is display-only and done in memory: the manifest.txt file on
  disk is not rewritten or reordered, and the entry numbers / backup
  directory names are unchanged. The backup, restore and delete behaviour
  is identical to v40.

v42 changes (Restore Backup dialog bottom margin):
- The "Restore Backup..." dialog now lays out its list and bottom buttons
  relative to the real client area, keeping a fixed bottom margin. The
  bottom buttons no longer sit flush against the window edge, so they look
  better and are easier to click.
- The dialog window is slightly taller to make room for the margin.
- Layout/geometry only - no functional change: the list contents,
  selection, restore and delete behaviour are identical to v41.

v43 changes (boot entry picker dialog bottom margin):
- The boot entry picker dialog now lays out its list and bottom controls
  relative to the real client area, keeping a fixed bottom margin. The
  bottom row of controls no longer sits flush against the window edge, so
  it looks better and is easier to click.
- The dialog window is slightly taller to make room for the margin.
- Layout/geometry only - no functional change: the list contents,
  checkbox selection, delete and restore behaviour are identical to v42.

版本唯一来源：../VERSION
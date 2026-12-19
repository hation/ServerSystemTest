/* FirPE Disk Cleaner - 原生 Win32 骨架（纯 C + TCC 编译，可在 WinPE 环境运行）
 * 本文件只搭 UI 骨架：主窗口、ListView、状态文本、按钮、日志框。
 * 业务逻辑（磁盘枚举、diskpart 清理）由后续任务接入。
 * 注意：全部界面字符串为 ASCII；注释用中文。
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "app.h"
#include "disks.h"
#include "diskpart.h"
#include "driver.h"
#include "uefi_clean.h"
#include "backup.h"

/* V28：TCC 无 commctrl.h，补勾选对话框所需通知码常量与 NMLISTVIEW 结构。
 * 数值以本机 comctl32 实测为准（临时验证程序 test_nm 输出）：状态（勾选框）
 * 变化时先发 LVN_ITEMCHANGING=-100(0xFFFFFF9C)，父窗口 WM_NOTIFY 返回 TRUE
 * 可否决该变化（实测：返回 TRUE 后状态保持不变、且不再发后续通知）；
 * 变化已生效后再发 LVN_ITEMCHANGED=-101；插入项时多发 LVN_INSERTITEM=-102。 */
#ifndef LVN_ITEMCHANGING
#define LVN_ITEMCHANGING ((UINT)0xFFFFFF9C)
#endif
#ifndef _tagNMLISTVIEW
#define _tagNMLISTVIEW
typedef struct tagNMLISTVIEW {
    NMHDR  hdr;
    int    iItem;
    int    iSubItem;
    UINT   uNewState;
    UINT   uOldState;
    UINT   uChanged;
    POINT  ptAction;
    LPARAM lParam;
} NMLISTVIEW;
#endif

/* TCC 缺的另两个 ListView 消息/标志（权威值，与 comctl32 全版本一致） */
#ifndef LVM_GETNEXTITEM
#define LVM_GETNEXTITEM (LVM_FIRST + 0x0C)   /* 0x100C：按标志找下一项 */
#endif
#ifndef LVNI_SELECTED
#define LVNI_SELECTED 0x0002
#endif
#ifndef LVM_DELETEITEM
#define LVM_DELETEITEM (LVM_FIRST + 0x08)    /* 0x1008：删除单项 */
#endif
#ifndef LVS_SINGLESEL
#define LVS_SINGLESEL 0x0004                 /* 单行高亮选择（不影响勾选框状态） */
#endif

/* V29：TCC 无 commctrl.h，补 ListView 自定义绘制（非候选行文字置灰）所需
 * 通知码/绘制阶段/返回值常量与 NMCUSTOMDRAW/NMLVCUSTOMDRAW 结构。
 * 数值取标准 commctrl.h（与 comctl32 各版本一致），布局与 comctl32 实测一致。 */
#ifndef NM_CUSTOMDRAW
#define NM_CUSTOMDRAW ((UINT)(0U - 12U))     /* NM_FIRST - 12 = 0xFFFFFFF4 */
#endif
#ifndef CDDS_PREPAINT
#define CDDS_PREPAINT     0x00000001
#endif
#ifndef CDDS_ITEM
#define CDDS_ITEM         0x00010000
#endif
#ifndef CDDS_ITEMPREPAINT
#define CDDS_ITEMPREPAINT (CDDS_ITEM | CDDS_PREPAINT)   /* 0x00010001 */
#endif
#ifndef CDRF_DODEFAULT
#define CDRF_DODEFAULT        0x00000000
#endif
#ifndef CDRF_NOTIFYITEMDRAW
#define CDRF_NOTIFYITEMDRAW   0x00000020
#endif
#ifndef _tagNMCUSTOMDRAW
#define _tagNMCUSTOMDRAW
typedef struct tagNMCUSTOMDRAW {
    NMHDR     hdr;
    DWORD     dwDrawStage;
    HDC       hdc;
    DWORD_PTR dwItemSpec;
    DWORD     uItemState;
    LPARAM    lParam;
} NMCUSTOMDRAW;
#endif
#ifndef _tagNMLVCUSTOMDRAW
#define _tagNMLVCUSTOMDRAW
typedef struct tagNMLVCUSTOMDRAW {
    NMCUSTOMDRAW nmcd;
    COLORREF     clrText;
    COLORREF     clrTextBk;
    int          iSubItem;
} NMLVCUSTOMDRAW;
#endif

/* 控件 ID */
#define IDC_LISTVIEW 101
#define IDC_STATUS   102
#define IDC_CLEAN    103
#define IDC_LOGBOX   104
#define IDC_CLEANBOOT 105   /* 「清理残留启动项」按钮 */
#define IDC_ESPORPHAN 106   /* 「清理残留引导目录」按钮（弱化档，通用孤儿 ESP 引导目录清理） */

/* 自定义消息：worker 线程清理完成，通知主线程更新结果 */
#define WM_APP_CLEAN_DONE (WM_APP + 1)
/* 自定义消息：驱动自愈 worker 线程完成，通知主线程更新状态 */
#define WM_APP_DRIVER_DONE (WM_APP + 2)
/* 自定义消息：UEFI 启动项只读枚举 worker 线程完成，通知主线程弹窗/更新 */
#define WM_APP_UEFI_DONE (WM_APP + 3)
/* 自定义消息：ESP 残留引导目录扫描 worker 线程完成，通知主线程确认/清理 */
#define WM_APP_ESPORPHAN_DONE (WM_APP + 4)

/* 窗口类与标题（ASCII） */
#define APP_TITLE   "FirPE Disk Cleaner"
#define APP_CLASS   "FirpeCleanerWndClass"
#define APP_WIDTH   900
#define APP_HEIGHT  580

/* 中文界面文案（GBK 字节转义——ANSI 控件 SetWindowTextA/CreateWindowExA
 * 不能直接用 UTF-8 源码字面量；字节值已用 .NET GBK 936 实测）。
 * 按钮/状态栏必须配宋体 g_logFont 渲染（Fixedsys 无中文字形）。 */
#define CN_CLEAR        "\xC7\xE5\xB3\xFD"                    /* 清除 */
#define CN_CLEANING     "\xC7\xE5\xB3\xFD\xD6\xD0"            /* 清除中 */
#define CN_DONE         "\xCD\xEA\xB3\xC9"                    /* 完成 */
#define CN_FAILED       "\xCA\xA7\xB0\xDC"                    /* 失败 */
#define CN_READY        "\xBE\xCD\xD0\xF7"                    /* 就绪 */
#define CN_SCANNING     "\xD5\xFD\xD4\xDA\xC9\xA8\xC3\xE8\xB4\xC5\xC5\xCC" /* 正在扫描磁盘 */
#define CN_NO_DISK      "\xCE\xB4\xD5\xD2\xB5\xBD\xB4\xC5\xC5\xCC" /* 未找到磁盘 */
#define CN_NO_CLEANABLE "\xC3\xBB\xD3\xD0\xBF\xC9\xC7\xE5\xC0\xED\xB5\xC4\xB4\xC5\xC5\xCC" /* 没有可清理的磁盘 */
#define CN_NO_SELECT    "\xCE\xB4\xD1\xA1\xD4\xF1\xB4\xC5\xC5\xCC" /* 未选择磁盘 */
#define CN_DRIVER_INST  "\xC7\xFD\xB6\xAF\xD2\xD1\xB0\xB2\xD7\xB0" /* 驱动已安装 */
#define CN_DRIVER_INJ   "\xC7\xFD\xB6\xAF\xD2\xD1\xD7\xA2\xC8\xEB" /* 驱动已注入 */
#define CN_REBOOT_RETRY "\xD6\xD8\xC6\xF4\x46\x69\x72\x50\x45\xBA\xF3\xD6\xD8\xCA\xD4" /* 重启FirPE后重试 */
#define CN_NO_DISK_HINT "\xCE\xB4\xD5\xD2\xB5\xBD\xB4\xC5\xC5\xCC\xA3\xAC\xB3\xA2\xCA\xD4\xBD\xAB\xC7\xFD\xB6\xAF\xB7\xC5\xC8\xEB\x64\x72\x69\x76\x65\x72\x73\xCE\xC4\xBC\xFE\xBC\xD0\xBB\xF2\xD6\xD8\xC6\xF4\x46\x69\x72\x50\x45" /* 未找到磁盘，尝试将驱动放入drivers文件夹或重启FirPE */

/* 清理残留 UEFI 启动项相关文案（GBK 字节转义，字节值已用 .NET GBK 936 实测核对） */
#define CN_CLEANBOOT     "\xC7\xE5\xC0\xED\xB2\xD0\xC1\xF4\xC6\xF4\xB6\xAF\xCF\xEE" /* 清理残留启动项 */
#define CN_UEFI_DETECTING "\xD5\xFD\xD4\xDA\xBC\xEC\xB2\xE2\xC6\xF4\xB6\xAF\xCF\xEE" /* 正在检测启动项 */
#define CN_UEFI_CLEANING "\xD5\xFD\xD4\xDA\xC7\xE5\xC0\xED\xC6\xF4\xB6\xAF\xCF\xEE" /* 正在清理启动项 */
#define CN_UEFI_NONE     "\xCE\xB4\xB7\xA2\xCF\xD6\xCE\xDE\xD0\xA7\xC6\xF4\xB6\xAF\xCF\xEE" /* 未发现无效启动项 */
#define CN_UEFI_FOUND    "\xBC\xEC\xB2\xE2\xB5\xBD" /* 检测到 */
#define CN_UEFI_FOUND2   "\xB8\xF6\xCE\xDE\xD0\xA7\xC6\xF4\xB6\xAF\xCF\xEE" /* 个无效启动项 */
#define CN_UEFI_CONFIRM  "\xCA\xC7\xB7\xF1\xC9\xBE\xB3\xFD\xD5\xE2\xD0\xA9\xCE\xDE\xD0\xA7\xC6\xF4\xB6\xAF\xCF\xEE\xA3\xBF" /* 是否删除这些无效启动项？ */
#define CN_UEFI_DELETED  "\xD2\xD1\xC7\xE5\xC0\xED" /* 已清理 */
#define CN_UEFI_GE       "\xB8\xF6" /* 个 */
#define CN_UEFI_DEGRADED "\xCE\xDE\xB7\xA8\xD4\xDA\xB1\xBE\xBB\xB7\xBE\xB3\xC9\xBE\xB3\xFD\xA3\xAC\xC7\xEB\xD6\xD8\xC6\xF4\xBD\xF8" "BIOS/UEFI" "\xC9\xE8\xD6\xC3\xC9\xBE\xB3\xFD" /* 无法在本环境删除，请重启进BIOS/UEFI设置删除 */
#define CN_UEFI_NOT_UEFI "\xB7\xC7" "UEFI" "\xBB\xB7\xBE\xB3\xCE\xDE\xD0\xE8\xC7\xE5\xC0\xED" /* 非UEFI环境无需清理 */

/* V27：麒麟(Kylin)系统引导项优先清理相关文案（GBK 字节转义，字节值已用 .NET GBK 936 实测核对） */
#define CN_KYLIN_COUNT   "\xB8\xF6\xF7\xE8\xF7\xEB\xCF\xB5\xCD\xB3\xD2\xFD\xB5\xBC\xCF\xEE" /* 个麒麟系统引导项 */
#define CN_KYLIN_CONFIRM "\xC9\xBE\xB3\xFD\xBA\xF3\xF7\xE8\xF7\xEB\xCF\xB5\xCD\xB3\xBD\xAB\xCE\xDE\xB7\xA8\xB4\xD3 UEFI \xC6\xF4\xB6\xAF\xA3\xACWindows \xB2\xBB\xCA\xDC\xD3\xB0\xCF\xEC\xA1\xA3\xCA\xC7\xB7\xF1\xC9\xBE\xB3\xFD\xA3\xBF" /* 删除后麒麟系统将无法从 UEFI 启动，Windows 不受影响。是否删除？ */
#define CN_KYLIN_CLEANING "\xD5\xFD\xD4\xDA\xC7\xE5\xC0\xED\xF7\xE8\xF7\xEB\xD2\xFD\xB5\xBC\xCF\xEE" /* 正在清理麒麟引导项 */

/* V28：勾选式删除 + 备份/恢复对话框文案（GBK 字节转义，字节值已用 .NET GBK 936 实测核对） */
#define CN_BOOT_ENTRY      "\xD2\xFD\xB5\xBC\xCF\xEE" /* 引导项 */
#define CN_DESC            "\xC3\xE8\xCA\xF6" /* 描述 */
#define CN_VERDICT         "\xC5\xD0\xB6\xA8" /* 判定 */
#define CN_VER_OK          "\xBF\xC9\xC9\xBE\xB3\xFD" /* 可删除 */
#define CN_VER_UNSURE      "\xCE\xDE\xB7\xA8\xC8\xB7\xC8\xCF" /* 无法确认 */
#define CN_VER_BOOTCURRENT "\xB5\xB1\xC7\xB0\xD2\xFD\xB5\xBC\xCF\xEE\xA3\xAC\xB1\xA3\xBB\xA4" /* 当前引导项，保护 */
#define CN_FAM_UNKNOWN     "\xCE\xB4\xD6\xAA" /* 未知 */
#define CN_FAM_WIN         "\x57\x69\x6E\x64\x6F\x77\x73" /* Windows */
#define CN_FAM_KYLIN       "\xF7\xE8\xF7\xEB" /* 麒麟 */
#define CN_PICKER_TITLE    "\xB9\xB4\xD1\xA1\xD2\xAA\xC9\xBE\xB3\xFD\xB5\xC4\xD2\xFD\xB5\xBC\xCF\xEE" /* 勾选要删除的引导项 */
#define CN_PICKER_HINT     "\xA3\xA8\xF7\xE8\xF7\xEB\xCF\xB5\xCD\xB3\xD2\xD1\xB2\xBB\xB4\xE6\xD4\xDA\xCA\xB1\xBF\xC9\xC9\xBE\xA3\xA9" /* （麒麟系统已不存在时可删） */
#define CN_RESTORE_BTN     "\xBB\xD6\xB8\xB4\xB1\xB8\xB7\xDD\xA1\xAD" /* 恢复备份… */
#define CN_DELETE_CHECKED  "\xC9\xBE\xB3\xFD\xB9\xB4\xD1\xA1" /* 删除勾选 */
#define CN_CANCEL          "\xC8\xA1\xCF\xFB" /* 取消 */
#define CN_BACKING         "\xB1\xB8\xB7\xDD\xD6\xD0\xA1\xAD" /* 备份中… */
#define CN_BACKED          "\xB1\xB8\xB7\xDD\xCD\xEA\xB3\xC9" /* 备份完成 */
#define CN_RESTORING       "\xBB\xD6\xB8\xB4\xD6\xD0\xA1\xAD" /* 恢复中… */
#define CN_RESTORED        "\xD2\xD1\xBB\xD6\xB8\xB4" /* 已恢复 */
#define CN_DELETE_BACKUP   "\xC9\xBE\xB3\xFD\xB1\xB8\xB7\xDD" /* 删除备份 */
#define CN_NO_BACKUP       "\xCE\xDE\xBF\xC9\xD3\xC3\xB1\xB8\xB7\xDD" /* 无可用备份 */
#define CN_BACKUP_DIR_UNWRITABLE "\xB1\xB8\xB7\xDD\xC4\xBF\xC2\xBC\xB2\xBB\xBF\xC9\xD0\xB4" /* 备份目录不可写 */
#define CN_BACKUP_INCOMPLETE "\xCE\xDE\xB7\xA8\xCD\xEA\xD5\xFB\xB1\xB8\xB7\xDD\xCB\xF9\xD1\xA1\xD2\xFD\xB5\xBC\xCF\xEE\xA3\xAC\xD2\xD1\xD6\xD0\xD6\xB9\xA3\xAC\xCE\xB4\xC9\xBE\xB3\xFD\xC8\xCE\xBA\xCE\xD2\xFD\xB5\xBC\xCF\xEE" /* 无法完整备份所选引导项，已中止，未删除任何引导项 */
#define CN_MANIFEST_FAILED "\xB1\xB8\xB7\xDD\xD2\xD1\xB1\xA3\xC1\xF4\xA3\xAC\xB5\xAB\xC7\xE5\xB5\xA5\xD0\xB4\xC8\xEB\xCA\xA7\xB0\xDC\xA3\xAC\xCE\xB4\xC4\xDC\xBC\xD3\xC8\xEB\xA1\xB0\xBB\xD6\xB8\xB4\xB1\xB8\xB7\xDD\xA1\xB1\xC1\xD0\xB1\xED\xA3\xBB\xC7\xEB\xB1\xA3\xC1\xF4\xB8\xC3\xC4\xBF\xC2\xBC\xB2\xA2\xC8\xCB\xB9\xA4\xBB\xD6\xB8\xB4\xA1\xA3" /* 备份已保留，但清单写入失败，未能加入“恢复备份”列表；请保留该目录并人工恢复。 */
#define CN_NO_RESTORABLE   "\xB1\xBE\xB4\xCE\xCE\xDE\xB1\xB8\xB7\xDD\xBF\xC9\xBB\xD6\xB8\xB4" /* 本次无备份可恢复 */
#define CN_CONFIRM_DELETE  "\xC8\xB7\xC8\xCF\xC9\xBE\xB3\xFD\xA3\xBF" /* 确认删除？ */
#define CN_ESP_MOVE_FAILED "\xD2\xFD\xB5\xBC\xCE\xC4\xBC\xFE\xCE\xB4\xC4\xDC\xD2\xC6\xB6\xAF\xB5\xBD\xB1\xB8\xB7\xDD\xC7\xF8\xA3\xAC\xBF\xC9\xC4\xDC\x20\x45\x53\x50\x20\xBE\xED\xB2\xBB\xBF\xC9\xB7\xC3\xCE\xCA" /* 引导文件未能移动到备份区，可能 ESP 卷不可访问 */
#define CN_ESP_INACCESSIBLE "\x45\x53\x50\x20\xBE\xED\xB2\xBB\xBF\xC9\xB7\xC3\xCE\xCA\xA3\xAC\xBD\xF6\xBB\xD6\xB8\xB4\xD2\xFD\xB5\xBC\xCF\xEE" /* ESP 卷不可访问，仅恢复引导项 */
#define CN_DELETE_BACKUP_CONFIRM "\xC9\xBE\xB3\xFD\xB1\xB8\xB7\xDD\xBA\xF3\xB2\xBB\xBF\xC9\xBB\xD6\xB8\xB4\xA3\xAC\xCA\xC7\xB7\xF1\xBC\xCC\xD0\xF8\xA3\xBF" /* 删除备份后不可恢复，是否继续？ */
#define CN_DELETE_NOT_ALL  "\xD2\xFD\xB5\xBC\xCF\xEE\xCE\xB4\xC8\xAB\xC9\xBE\xA3\xAC\x45\x53\x50\x20\xCE\xC4\xBC\xFE\xCE\xB4\xB4\xA5\xC5\xF6" /* 引导项未全删，ESP 文件未触碰 */
#define CN_FILES_STAY      "\xD4\xAD\xCE\xC4\xBC\xFE\xC8\xD4\xD4\xDA\x20\x45\x53\x50\xA3\xAC\xBF\xC9\xBA\xF3\xD0\xF8\xB4\xA6\xC0\xED\xBB\xF2\xBB\xD6\xB8\xB4" /* 原文件仍在 ESP，可后续处理或恢复 */
#define CN_WRITE_UNCONFIRMED "\xD2\xD1\xB3\xA2\xCA\xD4\xD0\xB4\xC8\xEB\xB9\xCC\xBC\xFE\xB5\xAB\xCE\xDE\xB7\xA8\xC8\xB7\xC8\xCF\xC9\xBE\xB3\xFD\xB3\xC9\xB9\xA6\xA3\xAC\xCE\xAA\xB0\xB2\xC8\xAB\xC6\xF0\xBC\xFB\xB1\xA3\xC1\xF4\xB1\xB8\xB7\xDD\xC4\xBF\xC2\xBC\xA3\xBB\xC7\xEB\xD6\xD8\xC6\xF4\xBA\xF3\xBA\xCB\xB6\xD4\xA3\xAC\xC8\xB7\xC8\xCF\xCE\xDE\xD0\xE8\xBB\xD6\xB8\xB4\xD4\xD9\xC9\xBE\xB3\xFD\xB8\xC3\xC4\xBF\xC2\xBC" /* 已尝试写入固件但无法确认删除成功，为安全起见保留备份目录；请重启后核对，确认无需恢复再删除该目录 */
#define CN_HAS_FILES       "\xBA\xAC\xCE\xC4\xBC\xFE" /* 含文件 */
#define CN_SNAPSHOT_ONLY   "\xBD\xF6\xBF\xEC\xD5\xD5" /* 仅快照 */
#define CN_WILL_BACKUP     "\xBD\xAB\xB0\xD1\xF7\xE8\xF7\xEB\xD2\xFD\xB5\xBC\xCE\xC4\xBC\xFE\xB1\xB8\xB7\xDD\xB5\xBD\x20\x55\x20\xC5\xCC\xB1\xB8\xB7\xDD\xC7\xF8\xA3\xAC\x57\x69\x6E\x64\x6F\x77\x73\x20\xB2\xBB\xCA\xDC\xD3\xB0\xCF\xEC" /* 将把麒麟引导文件备份到 U 盘备份区，Windows 不受影响 */
#define CN_BACKUP_NAME     "\xB1\xB8\xB7\xDD\xC3\xFB" /* 备份名 */
#define CN_TIME            "\xCA\xB1\xBC\xE4" /* 时间 */
#define CN_SRC_GUID        "\xC0\xB4\xD4\xB4\x20\x47\x55\x49\x44" /* 来源 GUID */
#define CN_RESTORE         "\xBB\xD6\xB8\xB4" /* 恢复 */
#define CN_DELETE_SELECTED "\xC9\xBE\xB3\xFD\xCB\xF9\xD1\xA1\xB1\xB8\xB7\xDD" /* 删除所选备份 */
#define CN_DELETE_HEAD     "\xBC\xB4\xBD\xAB\xC9\xBE\xB3\xFD\xD2\xD4\xCF\xC2\xD2\xFD\xB5\xBC\xCF\xEE\xA3\xBA" /* 即将删除以下引导项： */

/* V29：勾选对话框展示友好化文案（GBK 字节转义，字节值已用 .NET GBK 936 实测核对） */
#define CN_DESC_BUILTIN    "\xA3\xA8\x55\x45\x46\x49\x20\xC4\xDA\xD6\xC3\xCF\xEE\xA3\xA9" /* （UEFI 内置项） */
#define CN_FAM_OTHER       "\xC6\xE4\xCB\xFC" /* 其它 */
#define CN_FILE_EXISTS     "\xB4\xE6\xD4\xDA" /* 存在 */
#define CN_FILE_MISSING    "\xC8\xB1\xCA\xA7" /* 缺失 */
#define CN_FILE_UNKNOWN    "\xCE\xB4\xD6\xAA" /* 未知 */
#define CN_VER_CANNOT      "\xCE\xDE\xB7\xA8\xC8\xB7\xC8\xCF\xA3\xAC\xBD\xFB\xD6\xB9\xC9\xBE\xB3\xFD" /* 无法确认，禁止删除 */
#define CN_VER_KYLIN_SYS2  "\xBC\xEC\xB2\xE2\xB5\xBD\xF7\xE8\xF7\xEB\xCF\xB5\xCD\xB3\xA3\xAC\xBD\xFB\xD6\xB9\xC9\xBE\xB3\xFD" /* 检测到麒麟系统，禁止删除 */
#define CN_VER_WIN_SYS2    "\x57\x69\x6E\x64\x6F\x77\x73\x20\xD3\xD0\xCF\xB5\xCD\xB3\xA3\xAC\xBD\xFB\xD6\xB9\xC9\xBE\xB3\xFD" /* Windows 有系统，禁止删除 */
#define CN_VER_FW_BUILTIN  "\xB9\xCC\xBC\xFE\xC4\xDA\xD6\xC3\xCF\xEE\xA3\xAC\xCE\xDE\xD0\xE8\xC7\xE5\xC0\xED" /* 固件内置项，无需清理 */
#define CN_TAG_FW          "\x5B\xB9\xCC\xBC\xFE\x5D" /* [固件] */
#define CN_PICKER_HINT2    "\xB9\xB4\xD1\xA1\xD2\xAA\xC9\xBE\xB3\xFD\xB5\xC4\xCC\xF5\xC4\xBF\xA3\xBB\xBB\xD2\xC9\xAB\xB2\xBB\xBF\xC9\xB9\xB4\xD1\xA1\xA3\xAC\xD3\xD2\xB2\xE0\xA1\xB8\xC5\xD0\xB6\xA8\xA1\xB9\xB8\xF8\xB3\xF6\xD4\xAD\xD2\xF2\xA1\xA3" /* 勾选要删除的条目；灰色不可勾选，右侧「判定」给出原因。 */
#define CN_SUM_PRE         "\xB9\xB2\x20" /* 共 （含尾空格） */
#define CN_SUM_MID         "\x20\xCF\xEE\xA3\xAC\xBF\xC9\xC9\xBE\xB3\xFD\x20" /* 项，可删除 （含首尾空格） */
#define CN_SUM_SUF         "\x20\xCF\xEE" /* 项（含首空格） */
#define CN_HDR_NUM         "\xB1\xE0\xBA\xC5" /* 编号 */
#define CN_HDR_FAMILY      "\xB9\xE9\xCA\xF4" /* 归属 */
#define CN_HDR_BOOTFILE    "\xD2\xFD\xB5\xBC\xCE\xC4\xBC\xFE" /* 引导文件 */

/* V31：勾选对话框「强制删除」开关文案（GBK 字节转义，字节值已用 .NET GBK 936 实测回读核对） */
#define CN_FORCE_CHK       "\xC7\xBF\xD6\xC6\xC9\xBE\xB3\xFD\xA3\xA8\xBA\xF6\xC2\xD4\xA1\xB0\xBC\xEC\xB2\xE2\xB5\xBD\xCF\xB5\xCD\xB3\xA1\xB1\xB1\xA3\xBB\xA4\xA3\xA9" /* 强制删除（忽略“检测到系统”保护） */
#define CN_FORCE_PREFIX    "\xA1\xBE\xC7\xBF\xD6\xC6\xA1\xBF" /* 【强制】 */
#define CN_FORCE_CONFIRM_HEAD "\xC7\xBF\xD6\xC6\xC9\xBE\xB3\xFD\xA3\xBA\xCB\xF9\xD1\xA1\xB0\xFC\xBA\xAC\xB1\xBB\xCF\xB5\xCD\xB3\xB1\xA3\xBB\xA4\xB5\xC4\xCF\xEE\xC4\xBF\xA3\xAC\xC9\xBE\xB3\xFD\xBA\xF3\xB6\xD4\xD3\xA6\xB2\xD9\xD7\xF7\xCF\xB5\xCD\xB3\xBF\xC9\xC4\xDC\xCE\xDE\xB7\xA8\xC6\xF4\xB6\xAF\xA3\xBB\xB1\xBE\xB2\xD9\xD7\xF7\xD2\xD1\xCF\xC8\xB1\xB8\xB7\xDD\xA3\xAC\xBF\xC9\xD3\xC3\xA1\xB0\xBB\xD6\xB8\xB4\xB1\xB8\xB7\xDD\xA1\xB1\xCD\xEA\xC8\xAB\xBB\xB9\xD4\xAD\xA1\xA3\xC8\xB7\xC8\xCF\xC7\xBF\xD6\xC6\xC9\xBE\xB3\xFD\xA3\xBF" /* 强制删除：所选包含被系统保护的项目，删除后对应操作系统可能无法启动；本操作已先备份，可用“恢复备份”完全还原。确认强制删除？ */

/* V38：通用「孤儿 ESP 引导目录」清理（独立按钮，替代 v36 麒麟专用）相关文案
 * （GBK 字节转义，字节值已用 .NET GBK 936 实测回读核对） */
#define CN_ESPORPHAN_CLEAN "\xC7\xE5\xC0\xED\xB2\xD0\xC1\xF4\xD2\xFD\xB5\xBC\xC4\xBF\xC2\xBC\xA1\xAD" /* 清理残留引导目录… */
#define CN_ESP_NOORPHAN "\xCE\xB4\xB7\xA2\xCF\xD6\xBF\xC9\xC7\xE5\xC0\xED\xB5\xC4\xB2\xD0\xC1\xF4\xD2\xFD\xB5\xBC\xC4\xBF\xC2\xBC" /* 未发现可清理的残留引导目录 */
#define CN_ESPORPHAN_TITLE "\xD1\xA1\xD4\xF1\xD2\xAA\xC7\xE5\xC0\xED\xB5\xC4\xB2\xD0\xC1\xF4\xD2\xFD\xB5\xBC\xC4\xBF\xC2\xBC" /* 选择要清理的残留引导目录 */
#define CN_ESPORPHAN_HINT "\xB9\xB4\xD1\xA1\xD2\xAA\xC7\xE5\xC0\xED\xB5\xC4\xC4\xBF\xC2\xBC\xA3\xBB\xBB\xD2\xC9\xAB\xB2\xBB\xBF\xC9\xB9\xB4\xD1\xA1\xA3\xAC\xD3\xD2\xB2\xE0\xA1\xB8\xC5\xD0\xB6\xA8\xA1\xB9\xB8\xF8\xB3\xF6\xD4\xAD\xD2\xF2\xA1\xA3" /* 勾选要清理的目录；灰色不可勾选，右侧「判定」给出原因。 */
#define CN_HDR_VOL "\x45\x53\x50\x20\xBE\xED" /* ESP 卷 */
#define CN_HDR_DIR "\xC4\xBF\xC2\xBC\xC3\xFB" /* 目录名 */
#define CN_HDR_FILECNT "\xCE\xC4\xBC\xFE\xCA\xFD" /* 文件数 */
#define CN_VER_BOOTREF "\xB1\xBB\xC6\xF4\xB6\xAF\xCF\xEE\xD2\xFD\xD3\xC3\xA3\xAC\xBD\xFB\xD6\xB9\xC7\xE5\xC0\xED" /* 被启动项引用，禁止清理 */
#define CN_VER_REFUNKNOWN "\xD2\xFD\xD3\xC3\xCE\xDE\xB7\xA8\xC8\xB7\xC8\xCF\xA3\xAC\xBD\xFB\xD6\xB9\xC7\xE5\xC0\xED" /* 引用无法确认，禁止清理 */
#define CN_VER_SYSPRESENT "\xCF\xB5\xCD\xB3\xC8\xD4\xB4\xE6\xD4\xDA\xA3\xAC\xBD\xFB\xD6\xB9\xC7\xE5\xC0\xED" /* 系统仍存在，禁止清理 */
#define CN_VER_FWUNREAD "\xB9\xCC\xBC\xFE\xB2\xBB\xBF\xC9\xB6\xC1\xA3\xAC\xBD\xFB\xD6\xB9\xC7\xE5\xC0\xED" /* 固件不可读，禁止清理 */
#define CN_FAM_LINUX "Linux" /* Linux */
#define CN_ORPHAN_CLEAN "\xC7\xE5\xC0\xED\xB9\xB4\xD1\xA1" /* 清理勾选 */
#define CN_ESPORPHAN_DONE "\xB2\xD0\xC1\xF4\xD2\xFD\xB5\xBC\xC4\xBF\xC2\xBC\xD2\xD1\xB1\xB8\xB7\xDD\xB2\xA2\xC7\xE5\xC0\xED\xCD\xEA\xB3\xC9" /* 残留引导目录已备份并清理完成 */

/* 全局句柄 */
static HINSTANCE g_hInst;
static HWND      g_mainWnd;
HWND g_logBox;                    /* 公共：AppendLog 追加文本用 */
static HWND      g_listView;
static HWND      g_statusBar;
static HWND      g_cleanBtn;
static HWND      g_cleanBootBtn;   /* 「清理残留启动项」按钮 */
static HWND      g_espOrphanBtn;   /* 「清理残留引导目录」按钮（弱化档） */
static HFONT     g_uiFont;
static HFONT     g_logFont;   /* 日志框字体：优先 SimSun（中文），回退 Fixedsys */
static int       g_lvtest;        /* -lvtest 模式：窗口建好后 dump ListView 文本到 lvtest.txt 并退出 */

/* 全局数据：磁盘列表与清理状态（worker 线程与主线程共享）
 * 线程间约定：g_cleanResult/g_cleanRun 由 worker 线程写完后再
 * PostMessage 通知主线程读取，主线程读取时不存在竞态 */
static DiskInfo   g_disks[32];
static int        g_diskCount;
static int        g_cleaning;         /* 1=清理进行中，锁定 UI */
static int        g_cleanRun;         /* RunClean 返回值：<0 启动失败 */
static CleanResult g_cleanResult;
static int        g_cleanNums[32];    /* 本次选中要清理的盘号 */
static int        g_cleanNumCount;

/* 驱动自愈状态：g_selfHealResult 由 worker 线程写完后再 PostMessage
 * 通知主线程读取，主线程读取时不存在竞态（同 g_cleanResult 约定） */
static int         g_selfHealActive;   /* 1=自愈线程运行中 */
static int         g_selfHealTried;    /* 1=本次会话已尝试过自愈（防 0 盘循环重试） */
static DriverSelfHealResult g_selfHealResult;

/* UEFI 启动项清理状态：g_uefiResult 由 WorkerUefi 线程只读枚举写完后再
 * PostMessage(WM_APP_UEFI_DONE) 通知主线程读取，主线程读取时无竞态；
 * UefiCleanupInvalid 在主线程同步执行（弹窗/删除均在主线程） */
static UefiCleanResult g_uefiResult;    /* WorkerUefi 填充的枚举/清理结果 */
static int            g_uefiBusy;       /* 1=UEFI 检测/清理进行中，防重入 */
static int            g_uefiAuto;       /* 本次是否为清盘后自动触发 */

/* U 盘日志目录缓存：首次探测成功即缓存，后续 AppendLog 直接用
 * （避免每次写日志都做盘符扫描+目录检查）；探测失败不缓存，
 * 每次重试（U 盘可能后插入） */
static char g_usbLogDir[MAX_PATH];
static int  g_usbLogDirValid;

/* 会话日志文件名缓存：本次启动的带时间戳日志文件名（如
 * cleanup-20261127-190000.log）。首次写日志时生成，本会话一直用；
 * 下次启动进程重新生成新文件名，天然按会话分文件、便于分辨机器。 */
static char g_sessLogName[64];

/* 取 exe 同目录下的文件名（避免 cwd 变化导致日志位置漂移） */
static void make_exe_dir_path(char* buf, const char* name)
{
    char exe[MAX_PATH];
    DWORD len = GetModuleFileNameA(NULL, exe, MAX_PATH);
    if (len == 0 || len >= MAX_PATH) { strcpy(buf, name); return; }
    char* slash = strrchr(exe, '\\');
    if (slash) *slash = '\0';
    sprintf(buf, "%s\\%s", exe, name);
}

/* 追加一行带时间戳的日志到指定文件 */
static void write_log(const char* path, const char* msg)
{
    SYSTEMTIME st;
    GetLocalTime(&st);
    char line[1024];
    sprintf(line, "[%04lu-%02lu-%02lu %02lu:%02lu:%02lu] %s\r\n",
            (unsigned long)st.wYear, (unsigned long)st.wMonth,
            (unsigned long)st.wDay, (unsigned long)st.wHour,
            (unsigned long)st.wMinute, (unsigned long)st.wSecond, msg);
    /* 二进制追加："a" 文本模式会把行尾 \n 再转成 \r\n，导致每行 \r\r\n
     * 双回车（实测 cleanup.log 尾部 0D 0D 0A）；"ab" 保持 \r\n 原样 */
    FILE* f = fopen(path, "ab");
    if (f) { fputs(line, f); fclose(f); }
}

/* 启动打点：写 exe 同目录 startup.log */
void BootLog(const char* msg)
{
    char path[MAX_PATH];
    make_exe_dir_path(path, "startup.log");
    write_log(path, msg);
}



/* 生成 ASCII 过滤副本：>0x7F 的字节替换为 '?'。
 * FirPE 无中文字体，UI 日志框直接显示 GBK 中文会乱码；
 * 日志文件保留原始字节（cleanup.log 写原文，便于排查命令真实输出）。 */
static void ascii_filter(const char* in, char* out, size_t cap)
{
    size_t i, j = 0;
    if (cap == 0) return;
    for (i = 0; in[i] && j + 1 < cap; i++) {
        unsigned char c = (unsigned char)in[i];
        out[j++] = (c > 0x7F) ? '?' : (char)c;
    }
    out[j] = '\0';
}

/* 中文 diskpart/pnputil 输出的 GBK 字节序列 → 英文译文。
 * （字节值已用 .NET GBK 936 实测核对，见各注释。）
 * 这些短语是日志框里最常见的乱码来源；命中则整体替换为英文，
 * 未知中文保留为 '?'（由 ascii_filter 兜底），保证日志框全英文可读。 */
static const struct { const char* gbk; const char* en; } GBK_TRANSLATE[] = {
    /* pnputil / diskpart 输出短语（字节值已用 .NET GBK 936 实测核对）。
     * 注意表内按字节长度从长到短排列（gbk_translate 依次尝试，先命中长的）。 */
    { "\xD2\xD1\xB3\xC9\xB9\xA6\xCC\xED\xBC\xD3\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB3\xCC\xD0\xF2\xB0\xFC", "driver package added successfully" }, /* 已成功添加驱动程序程序包 */
    { "\xD0\xE9\xC4\xE2\xB4\xC5\xC5\xCC\xB7\xFE\xCE\xF1\xB4\xED\xCE\xF3", "virtual disk service error" }, /* 虚拟磁盘服务错误 */
    { "\xC9\xE8\xB1\xB8\xC9\xCF\xB5\xC4\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC\xCA\xC7\xD7\xEE\xD0\xC2\xB5\xC4", "driver package on device is up to date" }, /* 设备上的驱动程序包是最新的 */
    { "\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC\xD2\xD1\xB0\xB2\xD7\xB0\xD4\xDA\xC9\xE8\xB1\xB8\xC9\xCF", "driver package installed on device" }, /* 驱动程序包已安装在设备上 */
    { "\xD5\xFD\xD4\xDA\xCC\xED\xBC\xD3\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC", "adding driver package" }, /* 正在添加驱动程序包 */
    { "\xD2\xD1\xCC\xED\xBC\xD3\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC\xCA\xFD", "driver packages added" }, /* 已添加驱动程序包数 */
    { "\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC\xD7\xDC\xCA\xFD", "driver packages total" }, /* 驱动程序包总数 */
    { "\xB8\xC3\xB4\xC5\xC5\xCC\xD2\xD1\xC1\xAA\xBB\xFA", "this disk is already online" }, /* 该磁盘已联机 */
    { "\xCF\xD6\xD4\xDA\xCA\xC7\xCB\xF9\xD1\xA1\xB4\xC5\xC5\xCC", "is now the selected disk" }, /* 现在是所选磁盘 */
    { "\xCD\xCB\xB3\xF6\x20\x44\x69\x73\x6B\x50\x61\x72\x74", "exiting DiskPart" }, /* 退出 DiskPart */
    { "\xC3\xBB\xD3\xD0\xBF\xC9\xD3\xC3\xB5\xC4\xB6\xD4\xCF\xF3", "no object available" }, /* 没有可用的对象 */
    { "\xD4\xDA\xBC\xC6\xCB\xE3\xBB\xFA\xC9\xCF", "on computer" }, /* 在计算机上 */
    { "\xB7\xA2\xB2\xBC\xC3\xFB\xB3\xC6", "published name" }, /* 发布名称 */
    { "\xBE\xDC\xBE\xF8\xB7\xC3\xCE\xCA", "access denied" }, /* 拒绝访问 */
    { "\xD2\xD1\xB3\xC9\xB9\xA6\xB0\xB2\xD7\xB0", "installed successfully" }, /* 已成功安装 */
    { "\xD2\xD1\xB3\xC9\xB9\xA6\xCC\xED\xBC\xD3", "added successfully" }, /* 已成功添加 */
    { "\xB3\xC9\xB9\xA6\xB5\xD8\xC7\xE5\xB3\xFD", "successfully cleaned" }, /* 成功地清除 */
    { "\xD2\xD1\xB3\xC9\xB9\xA6\xC7\xE5\xB3\xFD", "successfully cleaned" }, /* 已成功清除 */
    { "\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC", "driver package" }, /* 驱动程序包 */
    { "\xCE\xB4\xC4\xDC\xC7\xE5\xB3\xFD", "could not clean" }, /* 未能清除 */
    { "\xCA\xC7\xD7\xEE\xD0\xC2\xB5\xC4", "is up to date" }, /* 是最新的 */
    { "\xCE\xB4\xC4\xDC", "cannot" }, /* 未能 */
    { "\xCA\xA7\xB0\xDC", "failed" }, /* 失败 */
    { "\xB4\xED\xCE\xF3", "error" }, /* 错误 */
    { "\xBE\xDC\xBE\xF8", "denied" }, /* 拒绝 */
    { "\xCE\xDE\xD0\xA7", "invalid" }, /* 无效 */
    { "\xB2\xCE\xCA\xFD", "parameter" }, /* 参数 */
    { "\xC3\xBB\xD3\xD0\xD5\xD2\xB5\xBD", "not found" }, /* 没有找到 */
    { "\xC6\xF4\xB6\xAF", "started" }, /* 启动 */
    { "\xB0\xE6\xB1\xBE", "version" }, /* 版本 */
    { "\xB4\xC5\xC5\xCC", "disk" }, /* 磁盘 */
    { "\xC1\xAA\xBB\xFA", "online" }, /* 联机 */
    { "\xCD\xD0\xBB\xFA", "offline" }, /* 脱机 */
    { "\xD4\xDA\xCF\xDF", "online" }, /* 在线 */
    { "\xB3\xC9\xB9\xA6", "success" }, /* 成功 */
    { "\xCC\xED\xBC\xD3", "add" }, /* 添加 */
    { "\xC9\xE8\xB1\xB8", "device" }, /* 设备 */
    { "\xC7\xFD\xB6\xAF", "driver" }, /* 驱动 */
    { "\xB0\xFC", "package" }, /* 包 */
    { "\xC5\xCC", "disk" }, /* 盘 */
};

/* 把 GBK 中文短语翻译成英文（未知中文→'?'）。输出始终纯 ASCII。
 * 逐短语从输入首字节起做最长匹配（GBK 两字节对齐，避免把半个汉字
 * 翻译错）；翻译表按字节长度降序排列保证最长优先。 */
static void gbk_translate(const char* in, char* out, size_t cap)
{
    size_t i = 0, j = 0;
    size_t n = sizeof(GBK_TRANSLATE) / sizeof(GBK_TRANSLATE[0]);
    while (in[i] && j + 1 < cap) {
        int matched = 0;
        unsigned int k;
        /* 尝试匹配一个中文短语（含 ASCII 前缀如 "DiskPart "） */
        for (k = 0; k < n; k++) {
            const char* p = in + i;
            const char* q = GBK_TRANSLATE[k].gbk;
            size_t ql = 0;
            while (*q && *p) {
                if (*p != *q) break;
                p++; q++; ql++;
            }
            if (*q == '\0') {   /* 短语完整匹配 */
                size_t el = 0;
                while (GBK_TRANSLATE[k].en[el]) el++;
                if (j + el + 1 >= cap) { j = cap - 1; break; }
                for (el = 0; GBK_TRANSLATE[k].en[el]; el++)
                    out[j++] = GBK_TRANSLATE[k].en[el];
                i += ql;
                matched = 1;
                break;
            }
        }
        if (matched) continue;
        /* 未命中：ASCII 原样保留，GBK 首字节（>=0x80）→ '?' */
        if (j + 2 >= cap) break;
        {
            unsigned char c = (unsigned char)in[i];
            if (c >= 0x80) out[j++] = '?';
            else out[j++] = (char)c;
            i++;
        }
    }
    out[j] = '\0';
}

/* 探测 U 盘上的 FirPE\Log 目录；不存在则自动创建（复用 driver.c FindFirpeSubDir
 * 的盘符扫描模式：先 REMOVABLE 后 FIXED，跳过 RAMDISK/CDROM 等）。
 * 返回 1 成功（out 收目录完整路径），0 失败（无可写盘）。 */
static int FindFirpeLogDir(char* out, int outLen)
{
    return FindFirpeSubDir("Log", out, outLen);
}

/* 运行日志：UI 日志框 + 日志文件
 * 日志文件优先级（文件名带本次启动时间戳，按会话分文件）：
 *   1) U盘\FirPE\Log\cleanup-YYYYMMDD-HHMMSS.log（FirPE\Log 不存在则
 *      自动创建；成功路径缓存，首次探测失败则每次重试，U 盘可能后插入）
 *   2) 回退 %TEMP%\FirpeCleaner\cleanup-YYYYMMDD-HHMMSS.log
 *   3) 再回退 exe 同目录 cleanup-YYYYMMDD-HHMMSS.log
 * 每次启动生成新时间戳文件名（进程内缓存），旧文件保留，便于分辨机器。 */
void AppendLog(const char* line)
{
    char path[MAX_PATH], tmp[MAX_PATH];

    /* 本次会话的日志文件名（首次调用时按当前时间生成） */
    if (!g_sessLogName[0]) {
        SYSTEMTIME st;
        GetLocalTime(&st);
        sprintf(g_sessLogName,
                "cleanup-%04lu%02lu%02lu-%02lu%02lu%02lu.log",
                (unsigned long)st.wYear, (unsigned long)st.wMonth,
                (unsigned long)st.wDay, (unsigned long)st.wHour,
                (unsigned long)st.wMinute, (unsigned long)st.wSecond);
    }

    if (g_usbLogDirValid) {
        sprintf(path, "%s\\%s", g_usbLogDir, g_sessLogName);
    } else if (FindFirpeLogDir(g_usbLogDir, sizeof(g_usbLogDir))) {
        g_usbLogDirValid = 1;
        sprintf(path, "%s\\%s", g_usbLogDir, g_sessLogName);
    } else if (GetTempPathA(MAX_PATH, tmp) && tmp[0]) {
        char dir[MAX_PATH];
        sprintf(dir, "%sFirpeCleaner", tmp);      /* GetTempPathA 末尾带反斜杠 */
        CreateDirectoryA(dir, NULL);              /* 目录已存在则忽略错误 */
        sprintf(path, "%s\\%s", dir, g_sessLogName);
        FILE* f = fopen(path, "a");
        if (f) { fclose(f); }
        else { make_exe_dir_path(path, g_sessLogName); }
    } else {
        make_exe_dir_path(path, g_sessLogName);
    }
    write_log(path, line);                        /* 文件保留原文（含 GBK 中文） */

    /* UI：日志框优先用宋体 SimSun（见 CreateControls），直接显示原文——
     * diskpart/pnputil 的中文（GBK）输出正常渲染，与弹窗一致（FirPE 中文
     * 版必有宋体，零体积不打包字体文件）。若 SimSun 不可用（g_logFont 回退
     * 为 Fixedsys 位图字体、无中文字形），此时才用 gbk_translate 把已知
     * 中文短语翻译成英文兜底，保证日志框仍可读。 */
    if (g_logBox) {
        char buf[1024];
        if (g_logFont == (HFONT)GetStockObject(SYSTEM_FIXED_FONT))
            gbk_translate(line, buf, sizeof(buf));
        else {
            size_t n = strlen(line);
            if (n > sizeof(buf) - 3) n = sizeof(buf) - 3;
            memcpy(buf, line, n);
            buf[n] = '\0';
        }
        buf[sizeof(buf) - 3] = '\0';              /* 保证 \r\n 与 NUL 容得下 */
        strcat(buf, "\r\n");
        SendMessageA(g_logBox, EM_SETSEL, (WPARAM)-1, (LPARAM)-1);
        SendMessageA(g_logBox, EM_REPLACESEL, TRUE, (LPARAM)buf);
    }
}

/* 大小写不敏感的 "already online" 子串检测（-parsefake 验证用；
 * find_sub 是 diskpart.c 的 static 函数，main.c 不可见，故本地实现） */
static int line_has_already_online(const char* line)
{
    static const char needle[] = "already online";
    const char* p;
    for (p = line; *p; p++) {
        const char* q = needle;
        const char* s = p;
        while (*q) {
            char a = *s, b = *q;
            if (!a) return 0;
            if (a >= 'A' && a <= 'Z') a = (char)(a + ('a' - 'A'));
            if (b >= 'A' && b <= 'Z') b = (char)(b + ('a' - 'A'));
            if (a != b) break;
            s++; q++;
        }
        if (!*q) return 1;
    }
    return 0;
}

/* 分块参数：AppendRawOutput 每块 ≤900 字节（日志行缓冲 1024，留时间戳余量） */
#define RAW_CHUNK_MAX 900

/* 统计分块数/最长块（-parsefake 验证用；与 AppendRawOutput 同一切块逻辑） */
static void raw_chunk_stats(const char* raw, int* chunks, int* maxLen)
{
    int n = 0, mx = 0;
    if (!raw) { *chunks = 0; *maxLen = 0; return; }
    while (*raw) {
        int len = 0;
        while (*raw && len < RAW_CHUNK_MAX) { raw++; len++; }
        n++;
        if (len > mx) mx = len;
    }
    *chunks = n;
    *maxLen = mx;
}

/* 把 diskpart 原始输出分块追加日志：每块 ≤900 字节，防日志行缓冲溢出。
 * 原文写日志文件（GBK 保留），UI 框经 ascii_filter 过滤成 '?'。 */
static void AppendRawOutput(const char* raw)
{
    char chunk[RAW_CHUNK_MAX + 1];
    int n;
    if (!raw || !raw[0]) return;
    while (*raw) {
        n = 0;
        while (*raw && n < RAW_CHUNK_MAX) chunk[n++] = *raw++;
        chunk[n] = '\0';
        AppendLog(chunk);
    }
}

/* 统一布局：WM_CREATE 与 WM_SIZE 共用
 * 客户区 900x580 时的参考值：
 *   ListView (10,10)-(890,400)、状态行 (10,410)-(780,440)、
 *   按钮 (800,410)-(890,440)、日志框 (10,450)-(890,570) */
static void LayoutControls(HWND hwnd)
{
    RECT rc;
    GetClientRect(hwnd, &rc);
    int W = rc.right - rc.left;
    int H = rc.bottom - rc.top;

    /* 日志框：底部 10px 边距，固定高 120 */
    int y_log = H - 130;
    /* 按钮 + 状态文本行：日志框上方 10px，高 30 */
    int y_mid = y_log - 40;

    MoveWindow(g_listView,  10, 10, W - 20, y_mid - 20, TRUE);
    /* 状态文本右端让位给右侧三个按钮（清除 / 清理残留启动项 / 清理残留引导目录），
     * 留 10px 间隔：最左按钮左端 = W-500，故状态栏宽收窄为 W-520。 */
    MoveWindow(g_statusBar, 10, y_mid, W - 520, 30, TRUE);
    MoveWindow(g_cleanBtn,  W - 100, y_mid, 90, 30, TRUE);
    /* 「清理残留启动项」按钮放在「清除」按钮左侧（宽度 190，右端留 10px 间隔） */
    MoveWindow(g_cleanBootBtn, W - 300, y_mid, 190, 30, TRUE);
    /* 「清理残留引导目录」为弱化档按钮：放在「清理残留启动项」左侧，尺寸明显更小
     * （宽 150、高 24 且下移 3px，与上方 h=30 的主按钮拉开档级），右端留 10px 间隔。 */
    MoveWindow(g_espOrphanBtn, W - 500, y_mid + 3, 150, 24, TRUE);
    MoveWindow(g_logBox,    10, y_log, W - 20, 120, TRUE);
}

/* 创建子控件并完成 ListView 列定义 */
static void CreateControls(HWND hwnd)
{
    g_listView = CreateWindowExA(0, WC_LISTVIEWA, "Disks",
        WS_CHILD | WS_VISIBLE | LVS_REPORT,
        0, 0, 0, 0, hwnd, (HMENU)IDC_LISTVIEW, g_hInst, NULL);
    if (!g_listView) BootLog("M2F ListView failed");
    g_statusBar = CreateWindowExA(0, "STATIC", "Ready",
        WS_CHILD | WS_VISIBLE | SS_LEFT,
        0, 0, 0, 0, hwnd, (HMENU)IDC_STATUS, g_hInst, NULL);
    if (!g_statusBar) BootLog("M2F StatusText failed");
    g_cleanBtn = CreateWindowExA(0, "BUTTON", CN_CLEAR,
        WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
        0, 0, 0, 0, hwnd, (HMENU)IDC_CLEAN, g_hInst, NULL);
    if (!g_cleanBtn) BootLog("M2F CleanBtn failed");
    g_cleanBootBtn = CreateWindowExA(0, "BUTTON", CN_CLEANBOOT,
        WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
        0, 0, 0, 0, hwnd, (HMENU)IDC_CLEANBOOT, g_hInst, NULL);
    if (!g_cleanBootBtn) BootLog("M2F CleanBootBtn failed");
    g_espOrphanBtn = CreateWindowExA(0, "BUTTON", CN_ESPORPHAN_CLEAN,
        WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
        0, 0, 0, 0, hwnd, (HMENU)IDC_ESPORPHAN, g_hInst, NULL);
    if (!g_espOrphanBtn) BootLog("M2F EspOrphanBtn failed");
    g_logBox = CreateWindowExA(0, "EDIT", "",
        WS_CHILD | WS_VISIBLE | ES_MULTILINE | ES_READONLY | ES_AUTOVSCROLL
        | WS_VSCROLL | WS_HSCROLL,
        0, 0, 0, 0, hwnd, (HMENU)IDC_LOGBOX, g_hInst, NULL);
    if (!g_logBox) BootLog("M2F LogBox failed");

    /* 控件字体：分两套。
     * 1) 列表主体（行内容为 ASCII PhysicalDriveN 等）：Fixedsys 等宽位图
     *    字体，ROM 内置、英文渲染 100% 不乱码。
     * 2) 列头/按钮/状态栏/日志框：中文文案，必须用宋体 g_logFont
     *    （CreateFontA 逻辑字体，FirPE 中文版必有，零体积不打包字体文件）；
     *    SimSun 不可用才回退 Fixedsys（此时中文显示为乱码的风险由
     *    gbk_translate 翻译表兜底日志框为英文）。 */
    g_uiFont = (HFONT)GetStockObject(SYSTEM_FIXED_FONT);
    g_logFont = CreateFontA(14, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                            DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                            CLIP_DEFAULT_PRECIS, DEFAULT_QUALITY,
                            DEFAULT_PITCH | FF_DONTCARE, "SimSun");
    if (!g_logFont)
        g_logFont = (HFONT)GetStockObject(SYSTEM_FIXED_FONT);

    /* ListView 扩展风格：网格线 + 复选框 + 整行选中 */
    SendMessageA(g_listView, LVM_SETEXTENDEDLISTVIEWSTYLE, 0,
        (LPARAM)(LVS_EX_GRIDLINES | LVS_EX_CHECKBOXES | LVS_EX_FULLROWSELECT));

    /* 8 列标题（中文，GBK 字节转义——LVM_INSERTCOLUMNA 是 ANSI 消息，
     * 源码 UTF-8 的中文不能直接传，必须用 GBK 字节串，与 diskpart.c
     * 的 CN_* 常量同风格；字节值已用 .NET GBK 936 实测）：
     *   硬盘=D3B2C5CC 型号=D0CDBAC5 序列号=D0F2C1D0BAC5 总线=D7DCCFDF
     *   总容量GB=D7DCC8DDC1BF 4742 剩余GB=CA53D3E04742
     *   状态=D7B4CCAC 盘状态=C5CC D7B4CCAC
     * 列宽：硬盘列 150（容纳 "PhysicalDrive10" 完整显示），型号 130，序列号 140。 */
    static const char* const colTitles[8] = {
        "\xD3\xB2\xC5\xCC",                        /* 硬盘 */
        "\xD0\xCD\xBA\xC5",                        /* 型号 */
        "\xD0\xF2\xC1\xD0\xBA\xC5",                /* 序列号 */
        "\xD7\xDC\xCF\xDF",                        /* 总线 */
        "\xD7\xDC\xC8\xDD\xC1\xBF\x47\x42",        /* 总容量GB */
        "\xCA\xA3\xD3\xE0\x47\x42",                /* 剩余GB */
        "\xD7\xB4\xCC\xAC",                        /* 状态 */
        "\xC5\xCC\xD7\xB4\xCC\xAC",                /* 盘状态 */
    };
    static const int colWidths[8] = { 150, 130, 140, 70, 80, 80, 150, 70 };
    LVCOLUMNA lc;
    int i;
    for (i = 0; i < 8; i++) {
        memset(&lc, 0, sizeof(lc));
        lc.mask     = LVCF_TEXT | LVCF_WIDTH | LVCF_SUBITEM;
        lc.fmt      = LVCFMT_LEFT;
        lc.cx       = colWidths[i];
        lc.pszText  = colTitles[i];
        lc.iSubItem = i;
        SendMessageA(g_listView, LVM_INSERTCOLUMNA, (WPARAM)i, (LPARAM)&lc);
    }

    /* 字体设置在插列完成之后（关键）：列已存在时给 ListView 发 WM_SETFONT
     * 会把字体正确传播给内部列头（SysHeader32）。列头/按钮/状态栏标题是
     * 中文，必须用宋体 g_logFont 渲染（Fixedsys 位图字体无中文字形）；
     * 行内容为 ASCII（PhysicalDriveN 等），ListView 主体用 Fixedsys g_uiFont
     * 保持等宽整齐。早期版本在插列之前设置字体、且单独给列头发
     * WM_SETFONT，列头字体反而被 LVM_INSERTCOLUMN 的重排重置，回落到系统
     * 的 icon-title 字体，于是行内容正常而列头乱码。这里在插列后统一设置，
     * 再对列头显式再设一次（双保险）。 */
    SendMessageA(g_listView,  WM_SETFONT, (WPARAM)g_uiFont, TRUE);
    SendMessageA(g_statusBar, WM_SETFONT, (WPARAM)g_logFont, TRUE);
    SendMessageA(g_cleanBtn,  WM_SETFONT, (WPARAM)g_logFont, TRUE);
    SendMessageA(g_cleanBootBtn, WM_SETFONT, (WPARAM)g_logFont, TRUE);
    SendMessageA(g_espOrphanBtn, WM_SETFONT, (WPARAM)g_logFont, TRUE);
    SendMessageA(g_logBox,    WM_SETFONT, (WPARAM)g_logFont, TRUE);
    {
        HWND hdr = (HWND)SendMessageA(g_listView, LVM_GETHEADER, 0, 0);
        if (hdr)
            SendMessageA(hdr, WM_SETFONT, (WPARAM)g_logFont, TRUE);
    }

    /* 显式颜色：FirPE 无视觉样式时 ListView 文字/背景可能渲染异常，
     * 强制 ListView 黑字白底（LVM_SETTEXTCOLOR=0x1024、LVM_SETBKCOLOR=0x1001
     * 为官方值，本机实测可读回，见 patches.h）。
     * 列头颜色：HDM_SETTEXTCOLOR 实测（本机 comctl32 5.82 无 manifest，与
     * FirPE 一致）仅 0x1208 可存储/读回文本色，但对默认列头渲染无可见效果
     * （像素级验证设红后无红像素），列头文字默认即系统黑——发送黑字仅为
     * 兜底、无害。不存在可用的背景色消息（0x120A/0x120B/0x120C 传 COLORREF
     * 实测崩溃——它们是 HDM_INSERTITEMW/GETITEMW/SETITEMW 指针消息），
     * 列头背景保持系统默认，黑字在系统背景上可见。 */
    SendMessageA(g_listView, LVM_SETTEXTCOLOR, 0, (LPARAM)RGB(0, 0, 0));
    SendMessageA(g_listView, LVM_SETBKCOLOR,   0, (LPARAM)RGB(255, 255, 255));
    {
        HWND hdr = (HWND)SendMessageA(g_listView, LVM_GETHEADER, 0, 0);
        if (hdr) {
            SendMessageA(hdr, HDM_SETTEXTCOLOR, 0, (LPARAM)RGB(0, 0, 0));
        }
    }

    LayoutControls(hwnd);
    AppendLog("UI initialized");
}

/* ============ 磁盘列表填充与清理流程 ============ */

/* 设置 ListView 某行某列的子列文本 */
static void set_subitem(int row, int col, const char* text)
{
    LVITEMA item;
    memset(&item, 0, sizeof(item));
    item.mask     = LVIF_TEXT;
    item.iItem    = row;
    item.iSubItem = col;
    item.pszText  = (char*)text;
    SendMessageA(g_listView, LVM_SETITEMTEXTA, (WPARAM)row, (LPARAM)&item);
}

/* 行 i 是否勾选（checkbox 状态图索引 == 2 为勾选） */
static int IsItemChecked(int i)
{
    LRESULT state = SendMessageA(g_listView, LVM_GETITEMSTATE,
                                 (WPARAM)i, (LPARAM)LVIS_STATEIMAGEMASK);
    return (int)((state >> 12) == 2);
}

/* 统计可清理盘数（未排除） */
static int count_cleanable(void)
{
    int i, n = 0;
    for (i = 0; i < g_diskCount; i++)
        if (!g_disks[i].IsExcluded) n++;
    return n;
}

/* ============ 驱动自愈（0 盘/0 可清时自动尝试注入 RAID 卡驱动） ============ */

/* worker 线程：执行驱动自愈，完成后通知主线程（g_selfHealResult 供主线程读取）。
 * 用 FindWindowA 兜底取窗口句柄：自愈可能在 WM_CREATE 期间启动，
 * 此时 g_mainWnd 尚未赋值（CreateWindowExA 尚未返回） */
static DWORD WINAPI WorkerSelfHeal(LPVOID p)
{
    HWND hw;
    (void)p;
    g_selfHealResult = SelfHealDriver();
    hw = g_mainWnd;
    if (!hw) hw = FindWindowA(APP_CLASS, NULL);
    if (hw) PostMessage(hw, WM_APP_DRIVER_DONE, 0, 0);
    return 0;
}

/* 0 盘/0 可清时启动自愈后台线程（pnputil/sc 可能耗时几十秒，不能阻塞 UI；
 * 已尝试过则不再启动，防自愈后仍 0 盘导致循环重试） */
static void StartDriverSelfHeal(void)
{
    HANDLE h;
    if (g_selfHealActive || g_selfHealTried) return;
    AppendLog("0 cleanable. Checking for RAID controller driver...");
    BootLog("D0 self-heal thread start");
    if (!HasLinkdataDevice()) {
        /* 只匹配 Linkdata（VEN_1ff2）硬件：非目标硬件绝不注入，本会话不再重试 */
        AppendLog("No Linkdata (VEN_1ff2) device found. Driver injection skipped.");
        BootLog("D0 skip: no Linkdata device");
        g_selfHealTried = 1;
        return;
    }
    g_selfHealActive = 1;
    h = CreateThread(NULL, 0, WorkerSelfHeal, NULL, 0, NULL);
    if (!h) {
        g_selfHealActive = 0;
        g_selfHealTried = 1;
        AppendLog("Failed to start driver self-heal thread.");
        BootLog("D0F thread create failed");
        return;
    }
    CloseHandle(h);   /* 线程句柄不等待，直接释放 */
}

/* 枚举磁盘并填充 ListView：可清盘默认勾选，排除盘不勾选。
 * 空状态（无盘/全排除）：状态文本提示 + Clean 按钮禁用 */
static void PopulateDiskList(void)
{
    char buf[64];
    int i, cleanable = 0;

    SendMessageA(g_listView, LVM_DELETEALLITEMS, 0, 0);
    g_diskCount = EnumerateDisks(g_disks, 32);
    if (g_diskCount < 0) g_diskCount = 0;   /* 失败/无盘一律按 0 处理 */

    /* 状态填充：diskpart list disk 解析每块盘 online/offline（diskpart 不可用
     * 时保持 -1 unknown，State 列显示 "-"） */
    {
        int omap[32];
        int oi;
        for (oi = 0; oi < g_diskCount; oi++) g_disks[oi].Online = -1;  /* 默认 unknown */
        if (GetDiskOnlineMap(omap, 32) == 0) {
            char db[512];
            int off = 0;
            for (oi = 0; oi < g_diskCount; oi++) {
                int num = g_disks[oi].Number;
                if (num >= 0 && num < 32) g_disks[oi].Online = omap[num];
            }
            off += sprintf(db + off, "[D] online map:");
            for (oi = 0; oi < 32 && off < (int)sizeof(db) - 16; oi++) {
                if (omap[oi] < 0) continue;
                off += sprintf(db + off, " disk%d=%d", oi, omap[oi]);
            }
            BootLog(db);
        }
    }

    if (g_diskCount == 0) {
        SetWindowTextA(g_statusBar, CN_NO_DISK);
        EnableWindow(g_cleanBtn, FALSE);
        BootLog("W0 enumerate done, 0 cleanable");
        StartDriverSelfHeal();   /* 0 盘 → 后台尝试注入 RAID 卡驱动 */
        return;
    }

    for (i = 0; i < g_diskCount; i++) {
        LVITEMA item;

        /* 插入行：主列文本 PhysicalDriveN，lParam=行索引 */
        memset(&item, 0, sizeof(item));
        item.mask     = LVIF_TEXT | LVIF_PARAM;
        item.iItem    = i;
        item.iSubItem = 0;
        item.lParam   = (LPARAM)i;
        sprintf(buf, "PhysicalDrive%d", g_disks[i].Number);
        item.pszText  = buf;
        SendMessageA(g_listView, LVM_INSERTITEMA, (WPARAM)i, (LPARAM)&item);

        /* 子列：Model / Serial / Bus / Size GB / Free GB / Status */
        set_subitem(i, 1, g_disks[i].Model);
        if (g_disks[i].Serial[0]) set_subitem(i, 2, g_disks[i].Serial);
        else                      set_subitem(i, 2, "-");
        set_subitem(i, 3, g_disks[i].Bus);
        sprintf(buf, "%d", (int)g_disks[i].SizeGB);
        set_subitem(i, 4, buf);
        if (g_disks[i].FreeGB < 0) {
            set_subitem(i, 5, "-");
        } else {
            sprintf(buf, "%d", (int)g_disks[i].FreeGB);
            set_subitem(i, 5, buf);
        }
        set_subitem(i, 6, g_disks[i].Status);
        /* State 列：Online / Offline / -（unknown） */
        if (g_disks[i].Online == 1)      set_subitem(i, 7, "Online");
        else if (g_disks[i].Online == 0) set_subitem(i, 7, "Offline");
        else                             set_subitem(i, 7, "-");

        /* 默认全选：仅可清盘勾选（排除盘不勾；安全兜底见 OnCleanClicked） */
        if (!g_disks[i].IsExcluded) {
            LVITEMA st;
            memset(&st, 0, sizeof(st));
            st.mask      = LVIF_STATE;
            st.stateMask = LVIS_STATEIMAGEMASK;
            st.state     = INDEXTOSTATEIMAGEMASK(2);
            SendMessageA(g_listView, LVM_SETITEMSTATE, (WPARAM)i, (LPARAM)&st);
            cleanable++;
        }
    }

    if (cleanable == 0) {
        SetWindowTextA(g_statusBar, CN_NO_CLEANABLE);
        EnableWindow(g_cleanBtn, FALSE);
        StartDriverSelfHeal();   /* 0 可清 → 后台尝试注入 RAID 卡驱动 */
    } else {
        /* "N 个磁盘就绪"（GBK：N 数字 ASCII + 个磁盘就绪） */
        sprintf(buf, "%d \xB8\xF6\xB4\xC5\xC5\xCC\xBE\xCD\xD0\xF7", cleanable);
        SetWindowTextA(g_statusBar, buf);
        EnableWindow(g_cleanBtn, TRUE);
    }
    sprintf(buf, "W0 enumerate done, %d cleanable", cleanable);
    BootLog(buf);
}

/* worker 线程：执行 RunClean，完成后通知主线程（g_cleanResult 供主线程读取） */
static DWORD WINAPI WorkerClean(LPVOID p)
{
    (void)p;
    g_cleanRun = RunClean(g_cleanNums, g_cleanNumCount, &g_cleanResult);
    PostMessage(g_mainWnd, WM_APP_CLEAN_DONE, 0, 0);
    return 0;
}

/* Clean 按钮：收集选中盘 → 二次确认弹窗 → 锁 UI → 启动 worker 线程 */
static void OnCleanClicked(void)
{
    char buf[512];
    int i;

    /* 1) 收集：仅 !IsExcluded 且勾选的行（即使 UI 勾了排除盘也不会被清理） */
    g_cleanNumCount = 0;
    for (i = 0; i < g_diskCount; i++) {
        if (!g_disks[i].IsExcluded && IsItemChecked(i))
            g_cleanNums[g_cleanNumCount++] = g_disks[i].Number;
    }
    if (g_cleanNumCount == 0) {
        SetWindowTextA(g_statusBar, CN_NO_SELECT);
        AppendLog("No disk selected.");
        return;
    }

    /* 2) 二次确认：逐盘列出（PhysicalDriveN (Model, N GB)），警告 + Yes/No */
    {
        char msg[2048];
        int off = 0;
        off += sprintf(msg + off,
            "WARNING: this will permanently erase ALL data on the following disk(s):\n\n");
        for (i = 0; i < g_cleanNumCount; i++) {
            int j;
            for (j = 0; j < g_diskCount; j++)
                if (g_disks[j].Number == g_cleanNums[i]) break;
            if (j == g_diskCount) continue;          /* 理论上不会发生，兜底跳过 */
            if (off < 1800) {                        /* 防 2048 缓冲溢出（单条最长约 160 字节） */
                if (g_disks[j].Model[0])
                    off += sprintf(msg + off, "PhysicalDrive%d (%s, %d GB)\n",
                                   g_cleanNums[i], g_disks[j].Model,
                                   (int)g_disks[j].SizeGB);
                else
                    off += sprintf(msg + off, "PhysicalDrive%d (%d GB)\n",
                                   g_cleanNums[i], (int)g_disks[j].SizeGB);
            }
        }
        off += sprintf(msg + off, "\nContinue?");
        if (MessageBoxA(g_mainWnd, msg, "FirPE Disk Cleaner - Confirm",
                        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
            AppendLog("Clean cancelled by user.");
            return;
        }
    }

    /* 3) 打点 + 锁 UI + 启动 worker 线程 */
    sprintf(buf, "C1 confirmed, %d disks", g_cleanNumCount);
    BootLog(buf);
    g_cleaning = 1;
    EnableWindow(g_cleanBtn, FALSE);
    EnableWindow(g_listView, FALSE);
    SetWindowTextA(g_statusBar, CN_CLEANING);
    sprintf(buf, "Clean start:");
    for (i = 0; i < g_cleanNumCount; i++) {
        size_t used = strlen(buf);
        if (used < sizeof(buf) - 20)   /* 防 512 缓冲溢出（单条最长约 18 字节） */
            sprintf(buf + used, " PhysicalDrive%d", g_cleanNums[i]);
    }
    AppendLog(buf);

    BootLog("C2 clean thread start");
    {
        HANDLE h = CreateThread(NULL, 0, WorkerClean, NULL, 0, NULL);
        if (!h) {
            g_cleaning = 0;
            EnableWindow(g_cleanBtn, TRUE);
            EnableWindow(g_listView, TRUE);
            SetWindowTextA(g_statusBar, CN_FAILED);
            AppendLog("Failed to start worker thread.");
            BootLog("C2F thread create failed");
            return;
        }
        CloseHandle(h);   /* 线程句柄不等待，直接释放 */
    }
}

/* ===== 清理残留 UEFI 启动项（Task 5）===== */

/* UEFI 检测 worker 线程：只读枚举 + 判定，绝不在此删除；
 * 完成后 PostMessage(WM_APP_UEFI_DONE) 通知主线程（弹窗全在主线程） */
static DWORD WINAPI WorkerUefi(LPVOID p)
{
    (void)p;
    UefiScanEntries(&g_uefiResult);              /* 只读：枚举 + 判定 */
    PostMessage(g_mainWnd, WM_APP_UEFI_DONE, (WPARAM)g_uefiAuto, 0);
    return 0;
}

/* 启动一次 UEFI 启动项检测（autoMode=1 表示清盘成功后自动触发）。
 * 仅做只读枚举；删除动作在 OnUefiDone 主线程内经用户确认后执行。 */
static void StartUefiCleanup(int autoMode)
{
    char buf[256];
    HANDLE h;

    if (g_uefiBusy) return;                      /* 防重入：进行中忽略重复点击 */
    if (g_cleaning) return;                      /* 清盘进行中让位，避免并发固件操作 */
    g_uefiBusy = 1;
    g_uefiAuto = autoMode;
    EnableWindow(g_cleanBootBtn, FALSE);
    SetWindowTextA(g_statusBar, CN_UEFI_DETECTING);

    if (autoMode)
        AppendLog("UEFI auto scan after clean: detecting invalid boot entries");
    else
        AppendLog("UEFI scan boot entries by user request");
    sprintf(buf, "U UefiScanEntries start (auto=%d)", autoMode);
    BootLog(buf);

    h = CreateThread(NULL, 0, WorkerUefi, NULL, 0, NULL);
    if (!h) {
        g_uefiBusy = 0;
        EnableWindow(g_cleanBootBtn, TRUE);
        SetWindowTextA(g_statusBar, CN_FAILED);
        AppendLog("Failed to start uefi worker thread.");
        BootLog("U7F thread create failed");
        return;
    }
    CloseHandle(h);                              /* 线程句柄不等待，直接释放 */
}

/* ===== V28：勾选式删除 + 备份/恢复对话框（Task 3）===== */

/* 勾选/恢复对话框窗口类与控件 ID（独立窗口，ID 空间与主窗口不冲突） */
#define PICKER_CLASS  "FirpeBootPickerClass"
#define RESTORE_CLASS "FirpeBackupRestoreClass"
#define IDD_PICKER_LIST    201
#define IDD_PICKER_RESTORE 202
#define IDD_PICKER_DELETE  203
#define IDD_PICKER_FORCE   204
#define IDD_RESTORE_LIST   211
#define IDD_RESTORE_DO     212
#define IDD_RESTORE_DEL    213

/* 勾选对话框上下文：结果与勾选集合（对话框销毁后由 BootPicker 继续消费） */
typedef struct {
    UefiBootEntry* sel[64];    /* 勾选行指针（指向 g_uefiResult.Entries） */
    unsigned short nums[64];   /* 勾选行 BootNumber */
    int nsel;
    int result;                /* 0=取消/关闭 1=删除勾选 2=恢复备份… */
    HWND lv;                   /* 对话框内 ListView 句柄 */
    HWND forceChk;             /* 「强制删除」复选框句柄（V31） */
    HWND sumText;              /* 底部汇总 STATIC 句柄（V31，供刷新） */
} BootPickerCtx;
static BootPickerCtx g_pickerCtx;

/* V31：勾选对话框「强制删除」开关状态；对话框 WM_CREATE 置 0。
 * g_pickerRefreshing 为重入保护：picker_refresh 程序性改动勾选态时置 1，
 * 令 LVN_ITEMCHANGING 放行（尤其勾选态 2→0 隐藏，正常路径会被否决）。 */
static int g_pickerForce;
static int g_pickerRefreshing;

/* 恢复对话框列表数据（对话框打开期间有效） */
static BackupEntry g_restoreEntries[64];
static int g_restoreCount;

/* 递归删除目录树（清理半成品备份目录：manifest 未写时直接删目录） */
static void delete_dir_tree(const char* dir)
{
    char pat[MAX_PATH], p[MAX_PATH];
    WIN32_FIND_DATAA fd;
    HANDLE h;

    sprintf(pat, "%s\\*", dir);
    h = FindFirstFileA(pat, &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        if (strcmp(fd.cFileName, ".") != 0 && strcmp(fd.cFileName, "..") != 0) {
            sprintf(p, "%s\\%s", dir, fd.cFileName);
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
                delete_dir_tree(p);
                RemoveDirectoryA(p);
            } else {
                SetFileAttributesA(p, FILE_ATTRIBUTE_NORMAL);
                DeleteFileA(p);
            }
        }
    } while (FindNextFileA(h, &fd));
    FindClose(h);
    RemoveDirectoryA(dir);
}

/* 判定列文本（按 BlockReason 映射，ASCII 值见 uefi_clean.h） */
static const char* verdict_text(const UefiBootEntry* e)
{
    if (e->Deletable) return CN_VER_OK;
    if (strcmp(e->BlockReason, "bootcurrent") == 0)        return CN_VER_BOOTCURRENT;
    if (strcmp(e->BlockReason, "cannot_confirm") == 0)     return CN_VER_CANNOT;
    if (strcmp(e->BlockReason, "kylin_has_system") == 0)   return CN_VER_KYLIN_SYS2;
    if (strcmp(e->BlockReason, "windows_has_system") == 0) return CN_VER_WIN_SYS2;
    if (strcmp(e->BlockReason, "unknown_system") == 0)     return CN_VER_FW_BUILTIN;
    return CN_VER_UNSURE;   /* 其它未知原因兜底 */
}

/* 系统列文本（Family：0=Other 1=Windows 2=Kylin） */
static const char* family_text(int fam)
{
    if (fam == 0) return CN_FAM_OTHER;
    if (fam == 1) return CN_FAM_WIN;
    if (fam == 2) return CN_FAM_KYLIN;
    return CN_FAM_UNKNOWN;
}

/* 模态循环：禁用父窗口，循环取消息；对话框窗口销毁即退出并恢复父窗口 */
static void RunModalLoop(HWND hDlg, HWND parent)
{
    MSG msg;

    EnableWindow(parent, FALSE);
    while (GetMessageA(&msg, NULL, 0, 0) > 0) {
        if (!IsWindow(hDlg)) break;
        if (!IsDialogMessageA(hDlg, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageA(&msg);
        }
    }
    EnableWindow(parent, TRUE);
    SetActiveWindow(parent);
}

/* 创建对话框窗口：以父窗口为基准居中（自建窗口类，无 .rc 资源） */
static HWND CreateDlgFrame(HWND parent, int w, int h,
                           const char* cls, const char* title)
{
    HWND hw;
    RECT pr, dr;

    GetWindowRect(parent, &pr);
    dr.left = pr.left + (pr.right - pr.left - w) / 2;
    dr.top  = pr.top + (pr.bottom - pr.top - h) / 3;
    hw = CreateWindowExA(WS_EX_DLGMODALFRAME, cls, title,
                         WS_POPUP | WS_CAPTION | WS_SYSMENU | WS_VISIBLE,
                         dr.left, dr.top, w, h, parent, NULL, g_hInst, NULL);
    return hw;
}

/* 对话框通用：给控件设字体 */
static void dlg_font(HWND ctl)
{
    SendMessageA(ctl, WM_SETFONT, (WPARAM)g_logFont, TRUE);
}

/* V31：行是否可勾选——越界→0；Deletable→1；否则仅当开启「强制删除」→1。
 * V39：开启强制删除后放开所有受保护项（含当前引导项 BootCurrent）。 */
static int picker_row_selectable(int row)
{
    UefiBootEntry* e;
    if (row < 0 || row >= g_uefiResult.EntryCount) return 0;
    e = &g_uefiResult.Entries[row];
    if (e->Deletable) return 1;
    /* V39：开启强制删除后放开所有受保护项（含当前引导项） */
    return g_pickerForce ? 1 : 0;
}

/* V31：按「强制删除」开关状态刷新勾选框可见性/勾选态、判定列文本与汇总。
 * 不重建列表；程序性状态变更用 g_pickerRefreshing 保护（见其注释）。 */
static void picker_refresh(HWND hwnd)
{
    LVITEMA sit;
    LVITEMA it;
    int i, selectableCount = 0;
    char sumbuf[64];

    (void)hwnd;
    g_pickerRefreshing = 1;

    for (i = 0; i < g_uefiResult.EntryCount; i++) {
        UefiBootEntry* e = &g_uefiResult.Entries[i];
        int selrow = picker_row_selectable(i);
        char vstr[96];

        if (selrow) selectableCount++;

        if (selrow) {
            LRESULT st = SendMessageA(g_pickerCtx.lv, LVM_GETITEMSTATE,
                                      (WPARAM)i, (LPARAM)LVIS_STATEIMAGEMASK);
            int img = (int)((st >> 12) & 0xF);
            if (img == 0) {   /* 当前隐藏 → 显示为未勾选（state image 1） */
                memset(&sit, 0, sizeof(sit));
                sit.mask = LVIF_STATE;
                sit.state = 1 << 12;
                sit.stateMask = LVIS_STATEIMAGEMASK;
                SendMessageA(g_pickerCtx.lv, LVM_SETITEMSTATE, (WPARAM)i, (LPARAM)&sit);
            }
            /* 已是 1/2 → 保留其勾选态，勿清掉用户已勾的 Deletable 行 */
        } else {
            memset(&sit, 0, sizeof(sit));
            sit.mask = LVIF_STATE;
            sit.state = 0;    /* 隐藏勾选框 */
            sit.stateMask = LVIS_STATEIMAGEMASK;
            SendMessageA(g_pickerCtx.lv, LVM_SETITEMSTATE, (WPARAM)i, (LPARAM)&sit);
        }

        /* 判定列：强制解锁行（非 Deletable 但可勾）加【强制】前缀 */
        if (selrow && !e->Deletable) {
            sprintf(vstr, "%s%s", CN_FORCE_PREFIX, verdict_text(e));
        } else {
            size_t n = strlen(verdict_text(e));
            if (n > sizeof(vstr) - 1) n = sizeof(vstr) - 1;
            memcpy(vstr, verdict_text(e), n);
            vstr[n] = '\0';
        }
        memset(&it, 0, sizeof(it));
        it.mask = LVIF_TEXT;
        it.iItem = i;
        it.iSubItem = 4;
        it.pszText = vstr;
        SendMessageA(g_pickerCtx.lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
    }

    /* 汇总：共 N 项，可删除 M 项（M=当前可勾选行数，随开关重算） */
    sprintf(sumbuf, "%s%d%s%d%s", CN_SUM_PRE, g_uefiResult.EntryCount,
            CN_SUM_MID, selectableCount, CN_SUM_SUF);
    if (g_pickerCtx.sumText) SetWindowTextA(g_pickerCtx.sumText, sumbuf);

    g_pickerRefreshing = 0;
}

/* V43：勾选对话框自适应布局——底部按钮保留固定下边距，不再贴底 */
static void picker_layout(HWND hwnd)
{
    RECT rc;
    int W, H, margin = 10, gap = 6, btnH = 30, bottomMargin = 16;
    int btnY, sumY, lvTop = 32, lvH, delX;
    HWND lv = g_pickerCtx.lv;
    HWND sum = g_pickerCtx.sumText;
    HWND chk = g_pickerCtx.forceChk;
    HWND b1, b2, b3;

    GetClientRect(hwnd, &rc);
    W = rc.right - rc.left;
    H = rc.bottom - rc.top;

    btnY = H - bottomMargin - btnH;
    sumY = btnY - 8 - 18;
    lvH  = sumY - gap - lvTop;
    if (lvH < 60) lvH = 60;   /* 极小窗口兜底，避免负高度 */

    b1 = GetDlgItem(hwnd, IDD_PICKER_RESTORE);
    b2 = GetDlgItem(hwnd, IDD_PICKER_DELETE);
    b3 = GetDlgItem(hwnd, IDCANCEL);
    delX = W - margin - 85 - 15 - 130;   /* 取消右对齐，删除按钮在其左 15px */

    if (lv)  MoveWindow(lv, margin, lvTop, W - margin * 2, lvH, TRUE);
    if (sum) MoveWindow(sum, margin, sumY, W - margin * 2, 18, TRUE);
    if (chk) MoveWindow(chk, margin + 120, btnY + 2, 340, 26, TRUE);
    if (b1)  MoveWindow(b1, margin, btnY, 110, btnH, TRUE);
    if (b2)  MoveWindow(b2, delX, btnY, 130, btnH, TRUE);
    if (b3)  MoveWindow(b3, W - margin - 85, btnY, 85, btnH, TRUE);
}

/* 勾选对话框窗口过程 */
static LRESULT CALLBACK BootPickerProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg) {
    case WM_CREATE: {
        HWND lv, btn, hint, sum, chk;
        LVCOLUMNA col;
        LVITEMA it;
        int i, deleteCount = 0;
        char sumbuf[64];

        g_pickerForce = 0;       /* 每次打开勾选对话框默认关闭「强制删除」 */
        g_pickerRefreshing = 0;

        /* 顶部提示行（宋体渲染，置 ListView 上方） */
        hint = CreateWindowExA(0, "STATIC", CN_PICKER_HINT2,
            WS_CHILD | WS_VISIBLE,
            10, 10, 700, 18, hwnd, NULL, g_hInst, NULL);
        dlg_font(hint);

        lv = CreateWindowExA(0, WC_LISTVIEWA, "",
            WS_CHILD | WS_VISIBLE | LVS_REPORT | LVS_SINGLESEL | WS_VSCROLL,
            10, 32, 700, 258, hwnd, (HMENU)(INT_PTR)IDD_PICKER_LIST, g_hInst, NULL);
        if (!lv) break;
        g_pickerCtx.lv = lv;
        dlg_font(lv);
        SendMessageA(lv, LVM_SETEXTENDEDLISTVIEWSTYLE, 0,
            (LPARAM)(LVS_EX_GRIDLINES | LVS_EX_CHECKBOXES | LVS_EX_FULLROWSELECT));
        memset(&col, 0, sizeof(col));
        col.mask = LVCF_TEXT | LVCF_WIDTH | LVCF_SUBITEM;
        col.cx = 70;  col.pszText = (LPSTR)CN_HDR_NUM;      col.iSubItem = 0;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 0, (LPARAM)&col);
        col.cx = 240; col.pszText = (LPSTR)CN_DESC;         col.iSubItem = 1;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 1, (LPARAM)&col);
        col.cx = 80;  col.pszText = (LPSTR)CN_HDR_FAMILY;   col.iSubItem = 2;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 2, (LPARAM)&col);
        col.cx = 80;  col.pszText = (LPSTR)CN_HDR_BOOTFILE; col.iSubItem = 3;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 3, (LPARAM)&col);
        col.cx = 200; col.pszText = (LPSTR)CN_VERDICT;      col.iSubItem = 4;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 4, (LPARAM)&col);

        for (i = 0; i < g_uefiResult.EntryCount; i++) {
            UefiBootEntry* e = &g_uefiResult.Entries[i];
            char num[16], desc[320], vstr[80];
            const char* descp;
            const char* filetext;
            const char* v;
            size_t n;

            memset(&it, 0, sizeof(it));
            it.mask = LVIF_TEXT;
            it.iItem = i;

            /* 列0：编号 */
            sprintf(num, "Boot%04X", (unsigned)e->BootNumber);
            it.iSubItem = 0; it.pszText = num;
            SendMessageA(lv, LVM_INSERTITEMA, 0, (LPARAM)&it);

            /* 列1：描述（空描述回退「（UEFI 内置项）」；
             * 固件内置项[Family==0 且文件缺失/未知]加 [固件] 前缀） */
            descp = e->Description[0] ? e->Description : CN_DESC_BUILTIN;
            if (e->Family == 0 && e->FileExists != 1) {
                sprintf(desc, "%s%s", CN_TAG_FW, descp);
                descp = desc;
            }
            it.iSubItem = 1; it.pszText = (LPSTR)descp;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);

            /* 列2：归属 */
            it.iSubItem = 2; it.pszText = (LPSTR)family_text(e->Family);
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);

            /* 列3：引导文件（1=存在 0=缺失 其它=未知） */
            if (e->FileExists == 1)      filetext = CN_FILE_EXISTS;
            else if (e->FileExists == 0) filetext = CN_FILE_MISSING;
            else                         filetext = CN_FILE_UNKNOWN;
            it.iSubItem = 3; it.pszText = (LPSTR)filetext;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);

            /* 列4：判定文本先拷到本地缓冲（GBK 字符串与 it.pszText 生命周期解耦） */
            v = verdict_text(e);
            n = strlen(v);
            if (n > sizeof(vstr) - 1) n = sizeof(vstr) - 1;
            memcpy(vstr, v, n);
            vstr[n] = '\0';
            it.iSubItem = 4; it.pszText = vstr;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);

            if (picker_row_selectable(i)) deleteCount++;

            /* 不可勾选行：清勾选态（显示无勾选框）——TCC 无 ListView_SetItemState
             * 宏，直接发 LVM_SETITEMSTATE */
            if (!picker_row_selectable(i)) {
                LVITEMA sit;
                memset(&sit, 0, sizeof(sit));
                sit.mask = LVIF_STATE;
                sit.state = 0;
                sit.stateMask = LVIS_STATEIMAGEMASK;
                SendMessageA(lv, LVM_SETITEMSTATE, (WPARAM)i, (LPARAM)&sit);
            }
        }

        /* 底部统计：共 N 项，可删除 M 项（M=当前可勾选行数） */
        sprintf(sumbuf, "%s%d%s%d%s", CN_SUM_PRE, g_uefiResult.EntryCount,
                CN_SUM_MID, deleteCount, CN_SUM_SUF);
        sum = CreateWindowExA(0, "STATIC", sumbuf,
            WS_CHILD | WS_VISIBLE,
            10, 296, 700, 18, hwnd, NULL, g_hInst, NULL);
        dlg_font(sum);
        g_pickerCtx.sumText = sum;

        /* 中段「强制删除」复选框（置于两侧按钮间空位，默认未勾选） */
        chk = CreateWindowExA(0, "BUTTON", CN_FORCE_CHK,
            WS_CHILD | WS_VISIBLE | BS_AUTOCHECKBOX,
            130, 320, 340, 26, hwnd, (HMENU)(INT_PTR)IDD_PICKER_FORCE, g_hInst, NULL);
        dlg_font(chk);
        g_pickerCtx.forceChk = chk;

        btn = CreateWindowExA(0, "BUTTON", CN_RESTORE_BTN,
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
            10, 320, 110, 30, hwnd, (HMENU)(INT_PTR)IDD_PICKER_RESTORE, g_hInst, NULL);
        dlg_font(btn);
        btn = CreateWindowExA(0, "BUTTON", CN_DELETE_CHECKED,
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
            480, 320, 130, 30, hwnd, (HMENU)(INT_PTR)IDD_PICKER_DELETE, g_hInst, NULL);
        dlg_font(btn);
        btn = CreateWindowExA(0, "BUTTON", CN_CANCEL,
            WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON,
            625, 320, 85, 30, hwnd, (HMENU)(INT_PTR)IDCANCEL, g_hInst, NULL);
        dlg_font(btn);
        /* 默认按钮=取消（回车/聚焦先落取消，宁漏不删）；「删除勾选」为普通按钮 */
        picker_layout(hwnd);
        break;
    }

    case WM_SIZE:
        picker_layout(hwnd);
        break;

    case WM_COMMAND:
        if (LOWORD(wp) == IDD_PICKER_DELETE) {
            int i, n = 0;
            for (i = 0; i < g_uefiResult.EntryCount && n < 64; i++) {
                LRESULT st = SendMessageA(g_pickerCtx.lv, LVM_GETITEMSTATE,
                                          (WPARAM)i, (LPARAM)LVIS_STATEIMAGEMASK);
                if (((st >> 12) & 0xF) == 2) {   /* 勾选态（state image 2） */
                    g_pickerCtx.sel[n] = &g_uefiResult.Entries[i];
                    g_pickerCtx.nums[n] = g_uefiResult.Entries[i].BootNumber;
                    n++;
                }
            }
            g_pickerCtx.nsel = n;
            g_pickerCtx.result = (n > 0) ? 1 : 0;   /* 未勾选视为取消（宁漏不删） */
            DestroyWindow(hwnd);
            return 0;
        }
        if (LOWORD(wp) == IDD_PICKER_FORCE &&
            (HIWORD(wp) == BN_CLICKED || HIWORD(wp) == BN_DOUBLECLICKED)) {
            HWND chk = lp ? (HWND)lp : g_pickerCtx.forceChk;
            g_pickerForce =
                (SendMessageA(chk, BM_GETCHECK, 0, 0) == BST_CHECKED) ? 1 : 0;
            picker_refresh(hwnd);
            return 0;
        }
        if (LOWORD(wp) == IDD_PICKER_RESTORE) {
            g_pickerCtx.result = 2;
            DestroyWindow(hwnd);
            return 0;
        }
        if (LOWORD(wp) == IDCANCEL) {
            g_pickerCtx.result = 0;
            DestroyWindow(hwnd);
            return 0;
        }
        break;

    case WM_NOTIFY:
        if (((NMHDR*)lp)->code == LVN_ITEMCHANGING) {
            NMLISTVIEW* nm = (NMLISTVIEW*)lp;
            if (g_pickerRefreshing) break;   /* 刷新期程序性状态变更：一律放行 */
            if (nm->uOldState & LVIS_STATEIMAGEMASK ||
                nm->uNewState & LVIS_STATEIMAGEMASK) {
                int oldImg = (int)((nm->uOldState >> 12) & 0xF);
                int newImg = (int)((nm->uNewState >> 12) & 0xF);
                int row = nm->iItem;
                int ok = 0;
                if (oldImg != newImg) {
                    if (oldImg == 0) {
                        ok = (newImg == 1); /* 仅放行行插入/初始化置未勾选；
                                              * 隐藏(0)直跳勾选(2)一律拒绝 */
                    } else if (oldImg == 1 && newImg == 0) {
                        ok = 1;   /* 程序初始化隐藏勾选框（不可勾行置灰） */
                    } else if (picker_row_selectable(row) &&
                               (newImg == 1 || newImg == 2)) {
                        ok = 1;   /* 可勾行：仅允许 未勾选↔勾选 */
                    }
                }
                if (!ok) {
                    SetWindowLongPtrA(hwnd, DWLP_MSGRESULT, TRUE);
                    return TRUE;   /* 拒绝：不可勾行不可勾选，也拒绝其他非法状态变化 */
                }
            }
        }
        break;

    case WM_CLOSE:
        g_pickerCtx.result = 0;
        DestroyWindow(hwnd);
        return 0;
    }
    return DefWindowProcA(hwnd, msg, wp, lp);
}

/* V42：恢复对话框自适应布局——底部按钮保留固定下边距，不再贴底 */
static void restore_layout(HWND hwnd)
{
    RECT rc;
    int W, H, margin = 10, gap = 12, btnH = 30, bottomMargin = 16, btnY, lvH;
    HWND lv, b1, b2, b3;

    GetClientRect(hwnd, &rc);
    W = rc.right - rc.left;
    H = rc.bottom - rc.top;
    btnY = H - bottomMargin - btnH;
    lvH  = btnY - margin - gap;
    if (lvH < 60) lvH = 60;   /* 极小窗口兜底，避免负高度 */

    lv = GetDlgItem(hwnd, IDD_RESTORE_LIST);
    b1 = GetDlgItem(hwnd, IDD_RESTORE_DO);
    b2 = GetDlgItem(hwnd, IDD_RESTORE_DEL);
    b3 = GetDlgItem(hwnd, IDCANCEL);

    if (lv) MoveWindow(lv, margin, margin, W - margin * 2, lvH, TRUE);
    if (b1) MoveWindow(b1, margin,   btnY, 100, btnH, TRUE);
    if (b2) MoveWindow(b2, margin+110, btnY, 130, btnH, TRUE);
    if (b3) MoveWindow(b3, W - margin - 85, btnY, 85, btnH, TRUE);
}

/* 恢复对话框窗口过程 */
static LRESULT CALLBACK RestorePickerProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg) {
    case WM_CREATE: {
        HWND lv, btn;
        LVCOLUMNA col;
        LVITEMA it;
        int n, i;

        lv = CreateWindowExA(0, WC_LISTVIEWA, "",
            WS_CHILD | WS_VISIBLE | LVS_REPORT | LVS_SINGLESEL | WS_VSCROLL,
            10, 10, 700, 290, hwnd, (HMENU)(INT_PTR)IDD_RESTORE_LIST, g_hInst, NULL);
        if (!lv) break;
        dlg_font(lv);
        SetWindowLongPtrA(hwnd, GWLP_USERDATA, (LONG_PTR)lv);
        SendMessageA(lv, LVM_SETEXTENDEDLISTVIEWSTYLE, 0,
            (LPARAM)(LVS_EX_GRIDLINES | LVS_EX_FULLROWSELECT));
        memset(&col, 0, sizeof(col));
        col.mask = LVCF_TEXT | LVCF_WIDTH | LVCF_SUBITEM;
        col.cx = 130; col.pszText = (LPSTR)CN_BACKUP_NAME; col.iSubItem = 0;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 0, (LPARAM)&col);
        col.cx = 150; col.pszText = (LPSTR)CN_TIME;        col.iSubItem = 1;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 1, (LPARAM)&col);
        col.cx = 180; col.pszText = (LPSTR)CN_SRC_GUID;    col.iSubItem = 2;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 2, (LPARAM)&col);
        col.cx = 120; col.pszText = (LPSTR)CN_BOOT_ENTRY;  col.iSubItem = 3;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 3, (LPARAM)&col);
        col.cx = 70;  col.pszText = (LPSTR)CN_HAS_FILES;   col.iSubItem = 4;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 4, (LPARAM)&col);

        n = BackupList(g_restoreEntries, 64);
        if (n < 0) n = 0;
        g_restoreCount = n;
        for (i = 0; i < n; i++) {
            char guid[64], nums[128];
            int j, off;

            memset(&it, 0, sizeof(it));
            it.mask = LVIF_TEXT;
            it.iItem = i; it.iSubItem = 0; it.pszText = g_restoreEntries[i].Dir;
            SendMessageA(lv, LVM_INSERTITEMA, 0, (LPARAM)&it);
            it.iSubItem = 1; it.pszText = g_restoreEntries[i].Date;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            off = 0;
            for (j = 0; j < 16 && off < (int)sizeof(guid) - 3; j++)
                off += sprintf(guid + off, "%02x",
                               (unsigned)g_restoreEntries[i].EspGuid[j]);
            guid[off] = '\0';
            it.iSubItem = 2; it.pszText = guid;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            off = 0;
            for (j = 0; j < g_restoreEntries[i].BootNumCount &&
                        off < (int)sizeof(nums) - 16; j++) {
                off += sprintf(nums + off, "Boot%04X%s",
                               (unsigned)g_restoreEntries[i].BootNums[j],
                               (j + 1 < g_restoreEntries[i].BootNumCount) ? "," : "");
            }
            nums[off] = '\0';
            it.iSubItem = 3; it.pszText = nums;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            it.iSubItem = 4;
            it.pszText = (LPSTR)(g_restoreEntries[i].HasKylinFiles
                                     ? CN_HAS_FILES : CN_SNAPSHOT_ONLY);
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
        }

        btn = CreateWindowExA(0, "BUTTON", CN_RESTORE,
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
            10, 312, 100, 30, hwnd, (HMENU)(INT_PTR)IDD_RESTORE_DO, g_hInst, NULL);
        dlg_font(btn);
        btn = CreateWindowExA(0, "BUTTON", CN_DELETE_SELECTED,
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
            120, 312, 130, 30, hwnd, (HMENU)(INT_PTR)IDD_RESTORE_DEL, g_hInst, NULL);
        dlg_font(btn);
        btn = CreateWindowExA(0, "BUTTON", CN_CANCEL,
            WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON,
            625, 312, 85, 30, hwnd, (HMENU)(INT_PTR)IDCANCEL, g_hInst, NULL);
        dlg_font(btn);

        if (n <= 0) {
            /* 无可用备份：保留窗口（仅可取消），禁用恢复/删除 */
            EnableWindow(GetDlgItem(hwnd, IDD_RESTORE_DO), FALSE);
            EnableWindow(GetDlgItem(hwnd, IDD_RESTORE_DEL), FALSE);
            MessageBoxA(hwnd, CN_NO_BACKUP, CN_CLEANBOOT, MB_OK | MB_ICONINFORMATION);
        }
        restore_layout(hwnd);
        break;
    }

    case WM_SIZE:
        restore_layout(hwnd);
        break;

    case WM_COMMAND:
        if (LOWORD(wp) == IDD_RESTORE_DO) {
            HWND lv = (HWND)GetWindowLongPtrA(hwnd, GWLP_USERDATA);
            char volPath[MAX_PATH];
            BackupEntry* be;
            int row, rc;

            row = (int)SendMessageA(lv, LVM_GETNEXTITEM,
                                    (WPARAM)-1, (LPARAM)LVNI_SELECTED);
            if (row < 0 || row >= g_restoreCount) break;
            be = &g_restoreEntries[row];
            volPath[0] = '\0';
            /* ESP 卷定位失败 → 空串，仅恢复引导项（文件部分不触碰） */
            if (FindPartitionVolByGuid(be->EspGuid, volPath,
                                       (int)sizeof(volPath)) != 1)
                volPath[0] = '\0';
            SetWindowTextA(g_statusBar, CN_RESTORING);
            rc = BackupRestore(be, volPath, UefiRestoreBootVar, UefiRestoreBootOrder);
            if (rc == 0) {
                SetWindowTextA(g_statusBar, CN_RESTORED);
                if (volPath[0]) {
                    MessageBoxA(hwnd, CN_RESTORED, CN_CLEANBOOT,
                                MB_OK | MB_ICONINFORMATION);
                } else {
                    MessageBoxA(hwnd, CN_RESTORED "\n" CN_ESP_INACCESSIBLE,
                                CN_CLEANBOOT, MB_OK | MB_ICONINFORMATION);
                }
                AppendLog("B3 restore ok.");
            } else {
                SetWindowTextA(g_statusBar, CN_FAILED);
                MessageBoxA(hwnd, CN_FAILED, CN_CLEANBOOT, MB_OK | MB_ICONERROR);
                AppendLog("B3 restore failed (firmware var or file).");
            }
            return 0;
        }
        if (LOWORD(wp) == IDD_RESTORE_DEL) {
            HWND lv = (HWND)GetWindowLongPtrA(hwnd, GWLP_USERDATA);
            int row, j;

            row = (int)SendMessageA(lv, LVM_GETNEXTITEM,
                                    (WPARAM)-1, (LPARAM)LVNI_SELECTED);
            if (row < 0 || row >= g_restoreCount) break;
            if (MessageBoxA(hwnd, CN_DELETE_BACKUP_CONFIRM, CN_CLEANBOOT,
                            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES)
                break;
            if (BackupDelete(&g_restoreEntries[row]) == 0) {
                SendMessageA(lv, LVM_DELETEITEM, (WPARAM)row, 0);
                for (j = row; j < g_restoreCount - 1; j++)
                    g_restoreEntries[j] = g_restoreEntries[j + 1];
                g_restoreCount--;
                AppendLog("B3 backup deleted.");
            } else {
                MessageBoxA(hwnd, CN_FAILED, CN_CLEANBOOT, MB_OK | MB_ICONERROR);
                AppendLog("B3 backup delete failed.");
            }
            return 0;
        }
        if (LOWORD(wp) == IDCANCEL) {
            DestroyWindow(hwnd);
            return 0;
        }
        break;

    case WM_CLOSE:
        DestroyWindow(hwnd);
        return 0;
    }
    return DefWindowProcA(hwnd, msg, wp, lp);
}

/* 执行勾选删除编排：快照 → 删引导项 → 全删成功才移 ESP 文件 → 写清单。
 * 固件删除非全成功时：有实删(DeletedCount>0)则保留备份并写清单，无实删才清 bakDir（宁漏不删）。全部在主线程同步执行。 */
static void ExecuteBootDeletion(HWND parent, UefiBootEntry* sel[], int nsel)
{
    char buf[512];
    char bakDir[MAX_PATH];
    char volPath[MAX_PATH];
    unsigned short nums[64];
    unsigned char raws[64][2048];
    int lens[64];
    const unsigned char* ptrs[64];
    unsigned char bo[1024];
    const unsigned char* bootOrder = NULL;
    int bootOrderLen = 0;
    int i, hasKylin = 0, hasFiles = 0, anyProtected = 0, snapFailed = 0, manFailed = 0;
    const unsigned char* espGuid = NULL;

    if (nsel <= 0 || nsel > 64) return;

    /* 0) 二次确认：列出将删项 + 备份提示（宁漏不删：默认按钮=否） */
    {
        char msg[4096];
        int off = 0;
        off += sprintf(msg + off, CN_DELETE_HEAD "\n\n");
        for (i = 0; i < nsel && off < 3600; i++) {
            off += sprintf(msg + off, "Boot%04X  %s\n",
                           (unsigned)sel[i]->BootNumber,
                           sel[i]->Description[0] ? sel[i]->Description : "-");
        }
        off += sprintf(msg + off, "\n" CN_WILL_BACKUP "\n\n" CN_CONFIRM_DELETE);
        if (MessageBoxA(parent, msg, CN_CLEANBOOT,
                        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
            SetWindowTextA(g_statusBar, CN_READY);
            AppendLog("V28 delete cancelled at confirm.");
            return;
        }
    }

    /* 0b) 强制删除增强确认（V31）：所选含被系统保护项（Deletable==0）时再弹一次
     *     更强警告（默认否）；未确认则中止，不备份不删除。 */
    for (i = 0; i < nsel; i++) {
        if (!sel[i]->Deletable) { anyProtected = 1; break; }
    }
    if (anyProtected) {
        if (MessageBoxA(parent, CN_FORCE_CONFIRM_HEAD, CN_CLEANBOOT,
                        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
            SetWindowTextA(g_statusBar, CN_READY);
            AppendLog("V31 force delete cancelled at force confirm.");
            return;   /* 不备份不删除 */
        }
    }

    /* 1) 收集编号 + 取麒麟族 ESP 分区 GUID（多个不同 GUID 以第一个为准） */
    for (i = 0; i < nsel; i++) {
        nums[i] = sel[i]->BootNumber;
        if (sel[i]->Family == 2) {
            hasKylin = 1;
            if (!espGuid) {
                espGuid = sel[i]->Signature;
            } else if (memcmp(espGuid, sel[i]->Signature, 16) != 0) {
                AppendLog("B1 multiple kylin ESP GUIDs differ, using first.");
            }
        }
    }

    /* 2) BackupCreate：建备份目录（含 info.txt）。失败即中止 */
    if (BackupCreate(espGuid, nums, nsel, "kylin", bakDir, (int)sizeof(bakDir)) != 0) {
        MessageBoxA(parent, CN_BACKUP_DIR_UNWRITABLE, CN_CLEANBOOT,
                    MB_OK | MB_ICONWARNING);
        SetWindowTextA(g_statusBar, CN_FAILED);
        AppendLog("B1 backup dir create failed, abort.");
        return;
    }
    sprintf(buf, "B1 backup dir: %s", bakDir);
    AppendLog(buf);

    /* 3) 快照固件变量：逐条读回 Boot#### 原始字节（变量不存在→跳过；
     *    存在却读不出→置 snapFailed，动固件前中止）；
     *    BootOrder 同规则（不存在→跳过；存在却读不出→snapFailed）。
     *    只读固件，绝不写。 */
    SetWindowTextA(g_statusBar, CN_BACKING);
    for (i = 0; i < nsel; i++) {
        char name[16];
        int rv;
        lens[i] = 0;
        ptrs[i] = raws[i];
        sprintf(name, "Boot%04X", (unsigned)sel[i]->BootNumber);
        rv = UefiReadFwVar(name, raws[i], (int)sizeof(raws[i]), &lens[i]);
        if (rv == 0 && lens[i] > 0) continue;   /* 读成功 */
        lens[i] = 0;
        if (UefiVarAbsent(rv)) {
            /* 该变量本就不存在：删除阶段同样会跳过，不属于备份失败 */
            sprintf(buf, "B1 snapshot skip %s (already absent)", name);
            AppendLog(buf);
        } else {
            snapFailed = 1;   /* 存在但读不出来（缓冲/IO/API 不可用）→ 无法完整备份 */
            sprintf(buf, "B1 snapshot read failed %s (rv=%d)", name, rv);
            AppendLog(buf);
        }
    }
    {
        int rv = UefiReadFwVar("BootOrder", bo, (int)sizeof(bo), &bootOrderLen);
        if (rv == 0 && bootOrderLen > 0) {
            bootOrder = bo;   /* 读成功：随备份落盘，恢复时写回 */
        } else {
            bootOrderLen = 0;
            if (UefiVarAbsent(rv)) {
                /* BootOrder 本就不存在：无顺序可恢复，不算备份失败 */
                AppendLog("B1 snapshot skip BootOrder (already absent).");
            } else {
                snapFailed = 1;   /* 存在却读不出：无法完整备份 BootOrder */
                sprintf(buf, "B1 snapshot read failed BootOrder (rv=%d)", rv);
                AppendLog(buf);
            }
        }
    }
    /* 有选中项存在却读不出（缓冲/IO 错误）→ 无法保证「删前已备份」：立即中止，固件未动 */
    if (snapFailed) {
        delete_dir_tree(bakDir);
        SetWindowTextA(g_statusBar, CN_FAILED);
        MessageBoxA(parent, CN_BACKUP_INCOMPLETE, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
        AppendLog("B1 snapshot incomplete, abort before firmware delete, backup dir removed.");
        return;
    }
    /* 快照落盘失败（U 盘满/只读/介质拔出等）→ 在删固件之前中止：
     * 清半成品备份目录（manifest 未写）、提示失败，固件变量未动 */
    if (BackupSnapshotBootVars(bakDir, nums, ptrs, lens, nsel,
                               bootOrder, bootOrderLen) != 0) {
        delete_dir_tree(bakDir);
        SetWindowTextA(g_statusBar, CN_FAILED);
        MessageBoxA(parent, CN_BACKUP_DIR_UNWRITABLE, CN_CLEANBOOT,
                    MB_OK | MB_ICONWARNING);
        AppendLog("B1 snapshot write failed, abort before firmware delete, backup dir removed.");
        return;   /* 固件变量未动，引导项未删 */
    }

    /* 4) 删引导项（主线程同步，含回读校验与 BootOrder 维护） */
    BootLog("V28 UefiCleanupBootNums start");
    UefiCleanupBootNums(&g_uefiResult, nums, nsel, g_pickerForce);
    BootLog("V28 UefiCleanupBootNums done");

    /* 5) 全删成功才继续；固件删失败 → 按 DeletedCount 分流（有实删则保留备份） */
    if (g_uefiResult.Degraded || g_uefiResult.FailedCount > 0) {
        char msg[1024];
        if (g_uefiResult.DeletedCount > 0) {
            /* 已有实删（不可逆）：备份不可丢——写清单，使其可经“恢复备份”还原已删项 */
            if (BackupFinalize(bakDir, espGuid, nums, nsel, 0) != 0) {
                manFailed = 1;
                AppendLog("B1 partial abort: manifest write failed, backup kept at bakdir.");
            }
            if (manFailed)
                sprintf(msg, CN_UEFI_DELETED "%d" CN_UEFI_GE " / " CN_FAILED "%d"
                             "\n\n" CN_DELETE_NOT_ALL "\n\n" CN_MANIFEST_FAILED
                             "\n\nBackup kept: %s",
                        g_uefiResult.DeletedCount, g_uefiResult.FailedCount, bakDir);
            else
                sprintf(msg, CN_UEFI_DELETED "%d" CN_UEFI_GE " / " CN_FAILED "%d"
                             "\n\n" CN_DELETE_NOT_ALL "\n\nBackup kept: %s",
                        g_uefiResult.DeletedCount, g_uefiResult.FailedCount, bakDir);
            AppendLog("B1 abort: firmware delete partial, backup kept (restorable).");
        } else if (!g_uefiResult.WriteAttempted) {
            /* 一条都没删成功且本次未对固件发起过写尝试：清半成品备份 */
            delete_dir_tree(bakDir);
            sprintf(msg, CN_UEFI_DELETED "%d" CN_UEFI_GE " / " CN_FAILED "%d"
                         "\n\n" CN_DELETE_NOT_ALL,
                    g_uefiResult.DeletedCount, g_uefiResult.FailedCount);
            AppendLog("B1 abort: none deleted, no write attempted, backup dir removed.");
        } else {
            /* 曾对固件发起过写尝试但一条都未确认：为安全起见保留备份
             * （可能存在“其实已删但未确认”的情形），使其可经“恢复备份”还原 */
            if (BackupFinalize(bakDir, espGuid, nums, nsel, 0) != 0) {
                manFailed = 1;
                AppendLog("B1 write-attempted abort: manifest write failed, backup kept at bakdir.");
            }
            sprintf(msg, CN_UEFI_DELETED "%d" CN_UEFI_GE " / " CN_FAILED "%d"
                         "\n\n" CN_DELETE_NOT_ALL "\n\n" CN_WRITE_UNCONFIRMED
                         "\n\nBackup kept: %s",
                    g_uefiResult.DeletedCount, g_uefiResult.FailedCount, bakDir);
            AppendLog("B1 abort: write attempted but none confirmed, backup kept (restorable).");
        }
        MessageBoxA(parent, msg, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
        SetWindowTextA(g_statusBar, CN_FAILED);
        return;
    }

    /* 6) 移 ESP 文件（仅当勾选项含麒麟族；GUID 定位失败 → 跳过移文件步骤） */
    if (hasKylin) {
        if (FindPartitionVolByGuid(espGuid, volPath, (int)sizeof(volPath))) {
            int cnt = BackupCopyEfiSubdir(bakDir, volPath, "kylin");
            if (cnt < 0) {
                /* 固件已删成功（不可逆）：备份不可丢——写清单使其可恢复；原文件仍在 ESP */
                if (BackupFinalize(bakDir, espGuid, nums, nsel, 0) != 0) {
                    manFailed = 1;
                    AppendLog("B1 copy fail: manifest write failed, backup kept at bakdir.");
                }
                if (manFailed)
                    sprintf(buf, "%s\n\n" CN_MANIFEST_FAILED "\n\nBackup kept: %s",
                            CN_FILES_STAY, bakDir);
                else
                    sprintf(buf, "%s\n\nBackup kept: %s", CN_FILES_STAY, bakDir);
                MessageBoxA(parent, buf, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
                SetWindowTextA(g_statusBar, CN_FAILED);
                AppendLog("B1 copy kylin files failed, backup kept (restorable), files remain in ESP.");
                return;
            }
            hasFiles = (cnt > 0) ? 1 : 0;
            if (BackupRemoveEfiSubdir(volPath, "kylin") != 0) {
                /* 删除原文件失败不阻断：原文件仍在 ESP 可后续处理 */
                AppendLog("B1 remove kylin files failed, files remain in ESP (not fatal).");
            }
        } else {
            AppendLog("B1 esp guid partition not found, ESP file move skipped.");
        }
    }

    /* 7) 写清单（manifest）收尾。失败：不删 bakDir（ESP 文件已移入其中）、
     * 不回滚固件，仅记日志并中文提示备份目录位置以便人工恢复 */
    if (BackupFinalize(bakDir, espGuid, nums, nsel, hasFiles) != 0) {
        char note[512];
        AppendLog("B1 manifest write failed, backup kept at bakdir.");
        sprintf(note, CN_MANIFEST_FAILED "\n\nBackup kept: %s", bakDir);
        MessageBoxA(parent, note, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
    }

    /* 8) 结果弹窗（hasfiles==0 时追加 ESP 不可访问说明） */
    SetWindowTextA(g_statusBar, CN_DONE);
    if (g_uefiResult.FailedCount == 0) {
        sprintf(buf, CN_UEFI_DELETED "%d" CN_UEFI_GE, g_uefiResult.DeletedCount);
        if (!hasFiles && hasKylin) {   /* 仅勾选过麒麟族才可能移过文件 */
            strcat(buf, "\n");
            strcat(buf, CN_ESP_MOVE_FAILED);
        }
        MessageBoxA(parent, buf, CN_CLEANBOOT, MB_OK | MB_ICONINFORMATION);
    } else {
        sprintf(buf, CN_UEFI_DELETED "%d" CN_UEFI_GE " / " CN_FAILED "%d",
                g_uefiResult.DeletedCount, g_uefiResult.FailedCount);
        MessageBoxA(parent, buf, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
    }
    AppendLog("B1 execute boot deletion done.");
}

/* 打开恢复备份对话框（模态）：列出全部备份，恢复/删除所选 */
static void RestorePicker(HWND parent)
{
    HWND hDlg;

    hDlg = CreateDlgFrame(parent, 720, 392, RESTORE_CLASS, CN_RESTORE_BTN);
    if (!hDlg) {
        AppendLog("V28 restore picker create failed.");
        return;
    }
    RunModalLoop(hDlg, parent);
}

/* 打开勾选对话框（模态）。按用户动作分派：删除勾选 → ExecuteBootDeletion；
 * 恢复备份… → RestorePicker；取消 → 状态就绪。 */
static void BootPicker(HWND parent)
{
    HWND hDlg;

    memset(&g_pickerCtx, 0, sizeof(g_pickerCtx));
    hDlg = CreateDlgFrame(parent, 720, 420, PICKER_CLASS,
                          CN_PICKER_TITLE CN_PICKER_HINT);
    if (!hDlg) {
        AppendLog("V28 boot picker create failed.");
        return;
    }
    RunModalLoop(hDlg, parent);
    if (g_pickerCtx.result == 1) {
        ExecuteBootDeletion(parent, g_pickerCtx.sel, g_pickerCtx.nsel);
    } else if (g_pickerCtx.result == 2) {
        RestorePicker(parent);
    } else {
        SetWindowTextA(g_statusBar, CN_READY);
        AppendLog("V28 boot picker cancelled.");
    }
}

/* ===== V38：清理 ESP 残留引导目录（通用孤儿目录，替代 v36 麒麟专用按钮）===== */

/* 孤儿目录扫描对话框窗口类与控件 ID（独立窗口，ID 空间与主窗口不冲突） */
#define ESPORPHAN_CLASS  "FirpeEspOrphanPickerClass"
#define IDD_ORPHAN_LIST  221
#define IDD_ORPHAN_DO    222

/* 孤儿目录对话框上下文（对话框销毁后由调用方继续消费） */
static struct {
    EspSubdirInfo items[64];   /* EspFindEfiSubdirs 输出：候选/非候选目录 */
    int count;                 /* 有效条目数 */
    int checked[64];           /* 1=该项已在对话框中被勾选 */
    int nsel;                  /* 勾选数 */
    HWND lv;                   /* 对话框内 ListView 句柄 */
    int result;                /* 0=取消/关闭 1=清理勾选 */
} g_orphanCtx;

/* 判定列文本：由 OrphanDecide 的 ASCII reason 映射为展示文案 */
static const char* OrphanReasonText(const char* reason)
{
    if (!reason) return CN_VER_CANNOT;
    if (strcmp(reason, "ok") == 0)                  return CN_VER_OK;
    if (strcmp(reason, "boot_ref") == 0)            return CN_VER_BOOTREF;
    if (strcmp(reason, "boot_ref_unknown") == 0)    return CN_VER_REFUNKNOWN;
    if (strcmp(reason, "system_present") == 0)      return CN_VER_SYSPRESENT;
    if (strcmp(reason, "cannot_confirm") == 0)      return CN_VER_CANNOT;
    if (strcmp(reason, "firmware_unreadable") == 0) return CN_VER_FWUNREAD;
    return reason;   /* 其它未知原因：显示原文 */
}

/* 归属列文本（Family：1=Windows 2=Linux 其它=其它） */
static const char* OrphanFamilyText(int fam)
{
    if (fam == 1) return CN_FAM_WIN;
    if (fam == 2) return CN_FAM_LINUX;
    return CN_FAM_OTHER;
}

/* 行是否可勾选：仅候选行（candidate==1）可勾；越界/非候选→0 */
static int orphan_row_selectable(int row)
{
    if (row < 0 || row >= g_orphanCtx.count) return 0;
    return g_orphanCtx.items[row].candidate ? 1 : 0;
}

/* 残留引导目录列表对话框窗口过程（模板 = BootPickerProc） */
static LRESULT CALLBACK EspOrphanProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg) {
    case WM_CREATE: {
        HWND lv, btn, hint;
        LVCOLUMNA col;
        LVITEMA it;
        int i;

        hint = CreateWindowExA(0, "STATIC", CN_ESPORPHAN_HINT,
            WS_CHILD | WS_VISIBLE,
            10, 10, 700, 18, hwnd, NULL, g_hInst, NULL);
        dlg_font(hint);

        lv = CreateWindowExA(0, WC_LISTVIEWA, "",
            WS_CHILD | WS_VISIBLE | LVS_REPORT | LVS_SINGLESEL | WS_VSCROLL,
            10, 32, 700, 258, hwnd, (HMENU)(INT_PTR)IDD_ORPHAN_LIST, g_hInst, NULL);
        if (!lv) break;
        g_orphanCtx.lv = lv;
        dlg_font(lv);
        SendMessageA(lv, LVM_SETEXTENDEDLISTVIEWSTYLE, 0,
            (LPARAM)(LVS_EX_GRIDLINES | LVS_EX_CHECKBOXES | LVS_EX_FULLROWSELECT));
        memset(&col, 0, sizeof(col));
        col.mask = LVCF_TEXT | LVCF_WIDTH | LVCF_SUBITEM;
        col.cx = 200; col.pszText = (LPSTR)CN_HDR_VOL;      col.iSubItem = 0;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 0, (LPARAM)&col);
        col.cx = 160; col.pszText = (LPSTR)CN_HDR_DIR;      col.iSubItem = 1;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 1, (LPARAM)&col);
        col.cx = 80;  col.pszText = (LPSTR)CN_HDR_FAMILY;   col.iSubItem = 2;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 2, (LPARAM)&col);
        col.cx = 70;  col.pszText = (LPSTR)CN_HDR_FILECNT;  col.iSubItem = 3;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 3, (LPARAM)&col);
        col.cx = 180; col.pszText = (LPSTR)CN_VERDICT;      col.iSubItem = 4;
        SendMessageA(lv, LVM_INSERTCOLUMNA, 4, (LPARAM)&col);

        for (i = 0; i < g_orphanCtx.count; i++) {
            EspSubdirInfo* o = &g_orphanCtx.items[i];
            char cnt[16];

            memset(&it, 0, sizeof(it));
            it.mask = LVIF_TEXT;
            it.iItem = i;

            /* 列0：ESP 卷 */
            it.iSubItem = 0; it.pszText = o->vol;
            SendMessageA(lv, LVM_INSERTITEMA, 0, (LPARAM)&it);
            /* 列1：目录名 */
            it.iSubItem = 1; it.pszText = o->name;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            /* 列2：归属 */
            it.iSubItem = 2; it.pszText = (LPSTR)OrphanFamilyText(o->family);
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            /* 列3：文件数 */
            sprintf(cnt, "%d", o->fileCount);
            it.iSubItem = 3; it.pszText = cnt;
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            /* 列4：判定 */
            it.iSubItem = 4; it.pszText = (LPSTR)OrphanReasonText(o->reason);
            SendMessageA(lv, LVM_SETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
        }

        btn = CreateWindowExA(0, "BUTTON", CN_ORPHAN_CLEAN,
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
            480, 320, 130, 30, hwnd, (HMENU)(INT_PTR)IDD_ORPHAN_DO, g_hInst, NULL);
        dlg_font(btn);
        btn = CreateWindowExA(0, "BUTTON", CN_CANCEL,
            WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON,
            625, 320, 85, 30, hwnd, (HMENU)(INT_PTR)IDCANCEL, g_hInst, NULL);
        dlg_font(btn);
        /* 默认按钮=取消（回车先落取消，宁漏不删） */
        break;
    }

    case WM_COMMAND:
        if (LOWORD(wp) == IDD_ORPHAN_DO) {
            int i, n = 0;
            for (i = 0; i < g_orphanCtx.count; i++) g_orphanCtx.checked[i] = 0;
            for (i = 0; i < g_orphanCtx.count && i < 64; i++) {
                LRESULT st;
                if (!g_orphanCtx.items[i].candidate) continue;
                st = SendMessageA(g_orphanCtx.lv, LVM_GETITEMSTATE,
                                  (WPARAM)i, (LPARAM)LVIS_STATEIMAGEMASK);
                if (((st >> 12) & 0xF) == 2) {   /* 勾选态（state image 2） */
                    g_orphanCtx.checked[i] = 1;
                    n++;
                }
            }
            g_orphanCtx.nsel = n;
            g_orphanCtx.result = (n > 0) ? 1 : 0;   /* 未勾选视为取消（宁漏不删） */
            DestroyWindow(hwnd);
            return 0;
        }
        if (LOWORD(wp) == IDCANCEL) {
            g_orphanCtx.result = 0;
            DestroyWindow(hwnd);
            return 0;
        }
        break;

    case WM_NOTIFY:
        if (((NMHDR*)lp)->code == NM_CUSTOMDRAW) {
            NMLVCUSTOMDRAW* cd = (NMLVCUSTOMDRAW*)lp;
            /* 普通 WndProc 须直接 return CDRF_*（DWLP_MSGRESULT 仅对 DialogProc 生效） */
            if (cd->nmcd.dwDrawStage == CDDS_PREPAINT) {
                return CDRF_NOTIFYITEMDRAW;
            }
            if (cd->nmcd.dwDrawStage == CDDS_ITEMPREPAINT) {
                int row = (int)cd->nmcd.dwItemSpec;
                if (!orphan_row_selectable(row)) {
                    cd->clrText   = RGB(128, 128, 128);            /* 灰字 */
                    cd->clrTextBk = GetSysColor(COLOR_WINDOW);     /* 保持窗口背景 */
                }
                return CDRF_DODEFAULT;
            }
            return CDRF_DODEFAULT;
        }
        if (((NMHDR*)lp)->code == LVN_ITEMCHANGING) {
            NMLISTVIEW* nm = (NMLISTVIEW*)lp;
            if (nm->uOldState & LVIS_STATEIMAGEMASK ||
                nm->uNewState & LVIS_STATEIMAGEMASK) {
                int oldImg = (int)((nm->uOldState >> 12) & 0xF);
                int newImg = (int)((nm->uNewState >> 12) & 0xF);
                int row = nm->iItem;
                int ok = 0;
                if (oldImg != newImg) {
                    if (oldImg == 0) {
                        ok = (newImg == 1); /* 仅放行行插入/初始化置未勾选；
                                              * 隐藏(0)直跳勾选(2)一律拒绝 */
                    } else if (oldImg == 1 && newImg == 0) {
                        ok = 1;   /* 放行程序性的 未勾选(1)↔隐藏(0) 状态表示变更 */
                    } else if (orphan_row_selectable(row) &&
                               (newImg == 1 || newImg == 2)) {
                        ok = 1;   /* 候选行：仅允许 未勾选↔勾选 */
                    }
                }
                if (!ok) {
                    SetWindowLongPtrA(hwnd, DWLP_MSGRESULT, TRUE);
                    return TRUE;
                }
            }
        }
        break;

    case WM_CLOSE:
        g_orphanCtx.result = 0;
        DestroyWindow(hwnd);
        return 0;
    }
    return DefWindowProcA(hwnd, msg, wp, lp);
}

/* 打开孤儿目录选择对话框（g_orphanCtx.items/count 须已填充）；返回结果 */
static int EspOrphanPicker(HWND parent)
{
    HWND hDlg;

    g_orphanCtx.result = 0;
    g_orphanCtx.nsel = 0;
    hDlg = CreateDlgFrame(parent, 720, 360, ESPORPHAN_CLASS, CN_ESPORPHAN_TITLE);
    if (!hDlg) {
        AppendLog("V38 orphan: picker create failed.");
        return 0;
    }
    RunModalLoop(hDlg, parent);
    return g_orphanCtx.result;
}

/* 只读扫描 worker：UefiScanEntries 填充 g_uefiResult，完成后通知主线程 */
static DWORD WINAPI WorkerEspOrphan(LPVOID p)
{
    (void)p;
    UefiScanEntries(&g_uefiResult);
    PostMessage(g_mainWnd, WM_APP_ESPORPHAN_DONE, 0, 0);
    return 0;
}

static void StartEspOrphanClean(void)
{
    HANDLE h;
    if (g_uefiBusy) return;              /* 防重入 */
    if (g_cleaning) return;              /* 清盘进行中让位 */
    g_uefiBusy = 1;
    EnableWindow(g_cleanBootBtn, FALSE);
    EnableWindow(g_espOrphanBtn, FALSE);
    SetWindowTextA(g_statusBar, CN_UEFI_DETECTING);   /* 正在检测启动项 */
    AppendLog("V38 orphan: scan ESP subdirs by user request");
    h = CreateThread(NULL, 0, WorkerEspOrphan, NULL, 0, NULL);
    if (!h) {
        g_uefiBusy = 0;
        EnableWindow(g_cleanBootBtn, TRUE);
        EnableWindow(g_espOrphanBtn, TRUE);
        SetWindowTextA(g_statusBar, CN_FAILED);
        AppendLog("Failed to start orphan worker thread.");
        return;
    }
    CloseHandle(h);
}

/* 主线程同步执行：对每个勾选的孤儿目录「先备份后删除」。
 * 任一步失败 → 跳过该项，绝不删 ESP 原文件（宁漏不删）；
 * 全程 nums=NULL,count=0：只处理 ESP 上的 EFI 子目录，绝不写固件。 */
static void ExecuteGenericOrphanClean(HWND parent)
{
    int i, cleaned = 0, skipped = 0;

    for (i = 0; i < g_orphanCtx.count; i++) {
        EspSubdirInfo* it = &g_orphanCtx.items[i];
        char bakDir[MAX_PATH];
        int nf;

        if (!g_orphanCtx.checked[i]) continue;
        if (!it->candidate) continue;    /* 兜底：非候选绝不处理 */

        /* 1) 建备份目录 */
        if (BackupCreate(it->guid, NULL, 0, it->name, bakDir, (int)sizeof(bakDir)) != 0) {
            AppendLog("V38 orphan: backup create failed, skip (no delete)");
            skipped++; continue;
        }
        /* 2) 拷贝 EFI 子目录到备份区；失败或空 → 删半成品备份目录，不删 ESP 文件 */
        nf = BackupCopyEfiSubdir(bakDir, it->vol, it->name);
        if (nf <= 0) {
            delete_dir_tree(bakDir);
            AppendLog("V38 orphan: backup copy failed or empty, skip (no delete)");
            skipped++; continue;
        }
        /* 3) 写 manifest（hasFiles=1）；失败 → 保留备份目录、不删文件 */
        if (BackupFinalize(bakDir, it->guid, NULL, 0, 1) != 0) {
            AppendLog("V38 orphan: manifest write failed, keep backup, skip (no delete)");
            skipped++; continue;
        }
        /* 4) 删 ESP 上的 EFI 子目录（仅此项） */
        if (BackupRemoveEfiSubdir(it->vol, it->name) != 0) {
            AppendLog("V38 orphan: remove failed, original files stay on ESP");
            skipped++; continue;
        }
        cleaned++;
    }
    {
        char buf[96];
        snprintf(buf, sizeof(buf), "V38 orphan clean done: cleaned=%d skipped=%d", cleaned, skipped);
        AppendLog(buf);
    }
    if (cleaned > 0)
        MessageBoxA(parent, CN_ESPORPHAN_DONE, CN_ESPORPHAN_CLEAN, MB_OK | MB_ICONINFORMATION);
    SetWindowTextA(g_statusBar, CN_DONE);
}

/* 孤儿目录扫描完成（WM_APP_ESPORPHAN_DONE）：复位按钮 → 枚举候选；
 * 无候选 → 只记日志/状态、不弹窗；有候选 → 弹选择框，确认后清理。 */
static void OnEspOrphanDone(void)
{
    int i, hasCand = 0;

    g_uefiBusy = 0;
    EnableWindow(g_cleanBootBtn, TRUE);
    EnableWindow(g_espOrphanBtn, TRUE);

    g_orphanCtx.count = EspFindEfiSubdirs(g_uefiResult.Entries, g_uefiResult.EntryCount,
                                          g_orphanCtx.items, 64);
    if (g_orphanCtx.count < 0) g_orphanCtx.count = 0;
    for (i = 0; i < g_orphanCtx.count; i++)
        if (g_orphanCtx.items[i].candidate) { hasCand = 1; break; }

    if (!hasCand) {
        SetWindowTextA(g_statusBar, CN_ESP_NOORPHAN);
        AppendLog("V38 orphan: none candidate");
        return;
    }
    SetWindowTextA(g_statusBar, CN_READY);
    if (EspOrphanPicker(g_mainWnd) == 1 && g_orphanCtx.nsel > 0)
        ExecuteGenericOrphanClean(g_mainWnd);
}

/* UEFI 检测完成（WM_APP_UEFI_DONE）：恢复按钮，按结果弹窗。
 * 无无效项→只记日志/状态；有无效项→列清单确认后删除；降级→列清单+指引进 BIOS。 */
static void OnUefiDone(void)
{
    char buf[512];
    int i;

    g_uefiBusy = 0;
    EnableWindow(g_cleanBootBtn, TRUE);

    if (!g_uefiResult.IsUefi) {
        SetWindowTextA(g_statusBar, CN_UEFI_NOT_UEFI);
        AppendLog("Not UEFI environment; no firmware boot entries to clean.");
        return;
    }

    /* 降级态：固件只读/不可写，只能列清单 + 指引进 BIOS，绝不删除 */
    if (g_uefiResult.Degraded) {
        char msg[8192];
        int off = 0;
        SetWindowTextA(g_statusBar, CN_UEFI_DEGRADED);
        off += sprintf(msg + off, CN_UEFI_DEGRADED ":\n\n");
        for (i = 0; i < g_uefiResult.EntryCount && off < 7000; i++) {
            UefiBootEntry* e = &g_uefiResult.Entries[i];
            off += sprintf(msg + off, "Boot%04X  %s%s\n",
                           (unsigned)e->BootNumber,
                           e->Description[0] ? e->Description : "-",
                           e->IsBootCurrent ? "  (BootCurrent)" : "");
        }
        MessageBoxA(g_mainWnd, msg, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
        AppendLog("UEFI degraded: listed boot entries, deleted nothing.");
        return;
    }

    /* V28：勾选式删除——打开勾选对话框（数据已在 g_uefiResult，分类由
     * UefiClassifyEntries 在扫描中完成）。麒麟无系统可删 / Windows 有系统
     * 禁删（禁删行置灰无勾选框）；勾选结果走「备份→删引导项→移 ESP 文件→
     * 写清单」编排。用户结果统一 return；无任何条目时自然落到下方
     * InvalidCount==0 分支（只记日志不弹框）。 */
    if (g_uefiResult.EntryCount > 0) {
        BootPicker(g_mainWnd);
        return;
    }

    /* 无无效项：只记日志/状态栏，不弹框 */
    if (g_uefiResult.InvalidCount == 0) {
        SetWindowTextA(g_statusBar, CN_UEFI_NONE);
        AppendLog("No invalid boot entries found.");
        return;
    }

    /* 有无效项：逐条列出 + 二次确认，确认后在主线程同步删除 */
    {
        char msg[8192];
        int off = 0;
        off += sprintf(msg + off, CN_UEFI_FOUND "%d" CN_UEFI_FOUND2 ":\n\n",
                       g_uefiResult.InvalidCount);
        for (i = 0; i < g_uefiResult.EntryCount && off < 7000; i++) {
            UefiBootEntry* e = &g_uefiResult.Entries[i];
            if (e->Verdict != 2) continue;       /* 仅列无效项 */
            off += sprintf(msg + off, "Boot%04X  %s\n",
                           (unsigned)e->BootNumber,
                           e->Description[0] ? e->Description : "-");
        }
        off += sprintf(msg + off, "\n" CN_UEFI_CONFIRM);

        if (MessageBoxA(g_mainWnd, msg, CN_CLEANBOOT,
                        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
            SetWindowTextA(g_statusBar, CN_READY);
            AppendLog("UEFI clean cancelled by user.");
            return;
        }

        AppendLog("UEFI user confirmed; deleting invalid boot entries.");
        BootLog("U7 UefiCleanupInvalid start");
        SetWindowTextA(g_statusBar, CN_UEFI_CLEANING);
        UefiCleanupInvalid(&g_uefiResult);       /* 主线程同步：删除 + 回读校验 */
        BootLog("U7 UefiCleanupInvalid done");

        if (g_uefiResult.Degraded) {
            SetWindowTextA(g_statusBar, CN_UEFI_DEGRADED);
            MessageBoxA(g_mainWnd, CN_UEFI_DEGRADED, CN_CLEANBOOT,
                        MB_OK | MB_ICONWARNING);
        } else if (g_uefiResult.FailedCount == 0) {
            SetWindowTextA(g_statusBar, CN_DONE);
            sprintf(buf, CN_UEFI_DELETED "%d" CN_UEFI_GE,
                    g_uefiResult.DeletedCount);
            MessageBoxA(g_mainWnd, buf, CN_CLEANBOOT, MB_OK | MB_ICONINFORMATION);
        } else {
            SetWindowTextA(g_statusBar, CN_FAILED);
            sprintf(buf, CN_UEFI_DELETED "%d" CN_UEFI_GE " / " CN_FAILED "%d",
                    g_uefiResult.DeletedCount, g_uefiResult.FailedCount);
            MessageBoxA(g_mainWnd, buf, CN_CLEANBOOT, MB_OK | MB_ICONWARNING);
        }
    }
}

/* 清理完成（WM_APP_CLEAN_DONE）：恢复 UI 并按结果更新状态/日志/弹窗 */
static void OnCleanDone(void)
{
    char buf[512];
    int i;

    g_cleaning = 0;
    EnableWindow(g_listView, TRUE);
    EnableWindow(g_cleanBtn, count_cleanable() > 0 ? TRUE : FALSE);

    if (g_cleanRun < 0) {
        SetWindowTextA(g_statusBar, CN_FAILED);
        AppendLog("Failed to start diskpart.");
    } else if (g_cleanResult.Success) {
        SetWindowTextA(g_statusBar, CN_DONE);
        sprintf(buf, "Clean finished: %d disk(s) cleaned.", g_cleanResult.CleanedCount);
        AppendLog(buf);
        /* 成功弹窗（中文：磁盘已清理，准备重装系统——GBK 字节） */
        MessageBoxA(g_mainWnd,
            "\xB4\xC5\xC5\xCC\xD2\xD1\xC7\xE5\xC0\xED\xA3\xAC\xD7\xBC\xB1\xB8\xD6\xD8\xD7\xB0\xCF\xB5\xCD\xB3",
            "FirPE Disk Cleaner", MB_OK | MB_ICONINFORMATION);
        /* 清盘成功后自动「检测并列出」无效 UEFI 启动项（只读枚举；删除仍需用户确认） */
        StartUefiCleanup(1);
    } else {
        SetWindowTextA(g_statusBar, CN_FAILED);
        for (i = 0; i < g_cleanResult.FailureCount; i++) {
            sprintf(buf, "  %s", g_cleanResult.Failures[i]);
            AppendLog(buf);   /* 日志文件写原文，保留 diskpart 真实输出供排查 */
        }
        /* 无条件附上 diskpart 原始输出，排查完整失败原因（历史 bug：v11 仅
         * FailureCount==0 时写 RawOutput，导致 FailureCount>0（如抓到"虚拟
         * 磁盘服务错误"）时，其后续关键错误行（如"没有可用的对象/请确认
         * 磁盘在线"）全部丢失）。原文写日志文件（GBK 保留），UI 框经
         * ascii_filter 过滤成 '?'；分块 ≤900 字节防日志行缓冲溢出。 */
        if (g_cleanResult.RawOutput[0]) {
            AppendLog("--- diskpart raw output ---");
            AppendRawOutput(g_cleanResult.RawOutput);
        }
        /* 弹窗不拼接 Failures：中文输出经翻译后仍可能有 '?'，无排查价值。
         * 改为固定提示 + 指引日志文件位置（带本次启动时间戳）。
         * 中文：磁盘清理失败，详见带时间戳的日志文件 */
        MessageBoxA(g_mainWnd,
            "\xB4\xC5\xC5\xCC\xC7\xE5\xC0\xED\xCA\xA7\xB0\xDC\xA3\xAC\xCF\xEA\xBC\xE4\xC7\xE9\xBF\xB4\xC8\xD5\xD6\xBE\xCE\xC4\xBC\xFE\xA1\xA3\n"
            "\xC8\xD5\xD6\xBE\xCE\xC4\xBC\xFE\xCE\xBB\xD6\xC3\xA3\xBA\xC4\xFA\xC5\xCC\x46\x69\x72\x50\x45\x5C\x4C\x6F\x67\x5C\x63\x6C\x65\x61\x6E\x75\x70\x2D\x59\x59\x59\x59\x4D\x4D\x44\x44\x2D\x48\x48\x4D\x4D\x53\x53\x2E\x6C\x6F\x67",
            "Clean failed", MB_OK | MB_ICONERROR);
    }
    BootLog("C3 clean done");
}

/* 驱动自愈完成（WM_APP_DRIVER_DONE）：
 * 自愈完成后无条件重新枚举（驱动可能已加载成功，列表应刷新），
 * 再根据枚举结果与自愈状态决定状态栏提示。g_selfHealTried 已置 1，
 * 即使仍 0 盘也不会重入 StartDriverSelfHeal 造成循环。 */
static void OnDriverDone(void)
{
    char buf[512];
    int cleanable;
    g_selfHealActive = 0;
    g_selfHealTried = 1;
    sprintf(buf, "D1 self-heal done, loaded=%d injected=%d testsigning=%d",
            g_selfHealResult.Loaded, g_selfHealResult.InjectedToFirpe,
            g_selfHealResult.TestsigningSet);
    BootLog(buf);
    AppendLog(g_selfHealResult.Detail);
    /* 无条件重新枚举：驱动可能已加载成功，列表应刷新（g_selfHealTried=1 防循环） */
    PopulateDiskList();
    cleanable = count_cleanable();
    if (cleanable > 0) {
        /* 已看到盘，正常状态（PopulateDiskList 已设置状态文本） */
        return;
    }
    /* 仍 0 可清：按自愈结果给提示 */
    if (g_selfHealResult.InjectedToFirpe) {
        /* Detail 形如 "driver injected to X:\FirPE\Drivers, reboot FirPE then rerun"，
         * 直接展示（含具体盘符路径），比笼统提示更有用 */
        SetWindowTextA(g_statusBar, g_selfHealResult.Detail);
    } else if (g_selfHealResult.TestsigningSet) {
        SetWindowTextA(g_statusBar,
            CN_DRIVER_INJ " " CN_REBOOT_RETRY);
    } else {
        SetWindowTextA(g_statusBar, CN_NO_DISK_HINT);
    }
    EnableWindow(g_cleanBtn, FALSE);
}

/* -lvtest 附加验证：comctl32 v6 视觉样式激活检测（uxtheme.dll IsAppThemed）。
 * 有 comctl32 v6 manifest 且系统主题可用时返回 1；无 manifest（v5 行为）返回 0；
 * uxtheme 不可用返回 -1。运行期证据：列头渲染走 v6 视觉样式路径。 */
static int IsAppThemedEx(void)
{
    typedef BOOL (WINAPI* IsAppThemedFn)(void);
    HMODULE h = LoadLibraryA("uxtheme.dll");
    IsAppThemedFn fn;
    int r;
    if (!h) return -1;
    fn = (IsAppThemedFn)(void*)GetProcAddress(h, "IsAppThemed");
    if (!fn) { FreeLibrary(h); return -1; }
    r = fn() ? 1 : 0;
    FreeLibrary(h);
    return r;
}

/* -lvtest：本机 GUI 数据链路验证。窗口创建（WM_CREATE 已同步填充 ListView）后，
 * 在程序自身进程内用 LVM_GETITEMTEXTA 逐格读回文本写入 exe 同目录 lvtest.txt，
 * 然后退出。跨进程读 ListView 文本会因缓冲区跨进程写失败而读到空，
 * 故必须在程序自身进程内 dump（这是本模式存在的原因）。 */
static void DumpListViewToFile(void)
{
    char path[MAX_PATH];
    char buf[256];
    FILE* f;
    HWND hdr;
    int rows, cols, i, j;
    LVITEMA it;

    if (!g_listView) return;
    make_exe_dir_path(path, "lvtest.txt");
    f = fopen(path, "w");
    if (!f) { BootLog("M0F -lvtest cannot open lvtest.txt"); return; }

    rows = (int)SendMessageA(g_listView, LVM_GETITEMCOUNT, 0, 0);
    hdr = (HWND)SendMessageA(g_listView, LVM_GETHEADER, 0, 0);
    cols = hdr ? (int)SendMessageA(hdr, HDM_GETITEMCOUNT, 0, 0) : 0;
    fprintf(f, "rows=%d cols=%d\n", rows, cols);
    /* comctl32 v6 激活证据（manifest 嵌入后 IsAppThemed 应为 1；-1=uxtheme 不可用） */
    fprintf(f, "IsAppThemed=%d\n", IsAppThemedEx());

    /* 列头文字 dump：用 LVM_GETCOLUMNA 读回（实测可靠读回 "Disk" 等列文字）。
     * 不用 HDM_GETITEMW(0x120B)：本机 comctl32 下该消息超量复制相邻内存，
     * 读回全是乱码，仅适合取列数（HDM_GETITEMCOUNT），不适合读文字。
     * 验证 LVCF_TEXT 修复后列标题确实写入（FirPE 看不到列头的回归检查） */
    if (hdr) {
        LVCOLUMNA lca;
        for (j = 0; j < cols; j++) {
            memset(&lca, 0, sizeof(lca));
            lca.mask       = LVCF_TEXT;
            lca.pszText    = buf;
            lca.cchTextMax = sizeof(buf);
            SendMessageA(g_listView, LVM_GETCOLUMNA, (WPARAM)j, (LPARAM)&lca);
            buf[sizeof(buf) - 1] = '\0';
            fprintf(f, "header col %d: \"%s\"\n", j, buf);
        }
    }

    for (i = 0; i < rows; i++) {
        LRESULT st = SendMessageA(g_listView, LVM_GETITEMSTATE,
                                  (WPARAM)i, (LPARAM)LVIS_STATEIMAGEMASK);
        fprintf(f, "row %d checked=%d:", i, (int)((st >> 12) == 2));
        for (j = 0; j < cols; j++) {
            memset(&it, 0, sizeof(it));
            it.mask     = LVIF_TEXT;
            it.iItem    = i;
            it.iSubItem = j;
            it.pszText  = buf;
            it.cchTextMax = sizeof(buf);
            SendMessageA(g_listView, LVM_GETITEMTEXTA, (WPARAM)i, (LPARAM)&it);
            buf[sizeof(buf) - 1] = '\0';
            fprintf(f, " [%d]\"%s\"", j, buf);
        }
        fprintf(f, "\n");
    }
    fclose(f);
    BootLog("M0 lvtest dump done");
}

/* 窗口过程 */
static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
    switch (msg)
    {
    case WM_CREATE:
        CreateControls(hwnd);
        BootLog("M2 controls created");
        BootLog("W0 enumerate start");
        PopulateDiskList();
        return 0;
    case WM_SIZE:
        LayoutControls(hwnd);
        return 0;
    case WM_COMMAND:
        if (LOWORD(wParam) == IDC_CLEAN) {
            if (g_cleaning) return 0;   /* 清理中忽略重复点击 */
            OnCleanClicked();
        } else if (LOWORD(wParam) == IDC_CLEANBOOT) {
            if (g_uefiBusy || g_cleaning) return 0;   /* UEFI 检测/清理中或清盘中忽略 */
            StartUefiCleanup(0);
        } else if (LOWORD(wParam) == IDC_ESPORPHAN) {
            if (g_uefiBusy || g_cleaning) return 0;   /* UEFI 检测/清理中或清盘中忽略 */
            StartEspOrphanClean();
        }
        return 0;
    case WM_APP_CLEAN_DONE:
        OnCleanDone();
        return 0;
    case WM_APP_UEFI_DONE:
        OnUefiDone();
        return 0;
    case WM_APP_ESPORPHAN_DONE:
        OnEspOrphanDone();
        return 0;
    case WM_APP_DRIVER_DONE:
        OnDriverDone();
        return 0;
    case WM_CLOSE:
        /* 清理进行中关闭可能留下不一致的磁盘状态，需用户二次确认（与 C# 旧版一致） */
        if (g_cleaning) {
            if (MessageBoxA(g_mainWnd,
                            "Cleaning is still in progress. Exiting now may leave disks in an inconsistent state. Exit anyway?",
                            "FirPE Disk Cleaner",
                            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES)
                return 0;   /* 用户取消：忽略关闭请求 */
        }
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        /* g_uiFont 为 stock 位图字体（GetStockObject），无需 DeleteObject；
         * g_logFont 若创建了 SimSun（非 stock）则释放 */
        if (g_logFont && g_logFont != (HFONT)GetStockObject(SYSTEM_FIXED_FONT))
            DeleteObject(g_logFont);
        g_uiFont = NULL;
        g_logFont = NULL;
        PostQuitMessage(0);
        return 0;
    default:
        return DefWindowProcA(hwnd, msg, wParam, lParam);
    }
}

int WINAPI WinMain(HINSTANCE hInstance, HINSTANCE hPrevInstance, LPSTR lpCmdLine, int nCmdShow)
{
    (void)hPrevInstance;
    g_hInst = hInstance;
    BootLog("M0 enter WinMain");

    /* -auto：自动化验证模式，不建窗口直接退出 */
    if (lpCmdLine && strstr(lpCmdLine, "-auto")) {
        BootLog("M0 auto mode, skip UI");
        return 0;
    }

    /* -list：磁盘枚举验证模式，结果写入 exe 同目录 disks.txt，不建窗口 */
    if (lpCmdLine && strstr(lpCmdLine, "-list")) {
        char path[MAX_PATH];
        DiskInfo disks[64];
        int n, i;
        DWORD err;
        FILE* f;

        make_exe_dir_path(path, "disks.txt");
        n = EnumerateDisks(disks, 64);
        err = GetLastError();   /* 失败时反映最后一次失败 API 的错误码 */
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -list cannot open disks.txt");
            return 1;
        }
        if (n < 0) {
            fprintf(f, "ENUM_FAIL: GetLastError=%lu\n", (unsigned long)err);
        } else {
            for (i = 0; i < n; i++) {
                fprintf(f, "%d|%s|%s|%lld|%lld|%s\n",
                        disks[i].Number, disks[i].Model, disks[i].Bus,
                        (long long)disks[i].SizeGB, (long long)disks[i].FreeGB,
                        disks[i].Status);
            }
        }
        fclose(f);
        BootLog("M0 list mode done");
        return 0;
    }

    /* -scripttest：脚本生成与输出解析验证模式（绝不执行真实 diskpart），
     * 结果写入 exe 同目录 script-test.txt / parse-test.txt */
    if (lpCmdLine && strstr(lpCmdLine, "-scripttest")) {
        char path[MAX_PATH];
        FILE* f;
        int disks[2] = { 0, 1 };
        char* script;

        /* 1) BuildScript → script-test.txt */
        make_exe_dir_path(path, "script-test.txt");
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -scripttest cannot open script-test.txt");
            return 1;
        }
        script = BuildScript(disks, 2);
        if (script) { fputs(script, f); free(script); }
        fclose(f);

        /* 2) 内置英文示例输出 → ParseOutput → parse-test.txt
         * 示例：盘 0 成功、盘 1 被拒绝，用于验证解析 */
        make_exe_dir_path(path, "parse-test.txt");
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -scripttest cannot open parse-test.txt");
            return 1;
        }
        {
            static const char sample[] =
                "Microsoft DiskPart version 10.0.19041.1\n"
                "\n"
                "Disk 0 is now the selected disk.\n"
                "\n"
                "DiskPart successfully cleaned the disk.\n"
                "\n"
                "Disk 1 is now the selected disk.\n"
                "\n"
                "Access is denied.\n"
                "\n"
                "DiskPart has encountered an error: Access is denied. "
                "See the System Event Log for more information.\n";
            CleanResult cr;
            int i;
            ParseOutput(sample, disks, 2, &cr);
            fprintf(f, "CleanedCount=%d\n", cr.CleanedCount);
            fprintf(f, "FailureCount=%d\n", cr.FailureCount);
            fprintf(f, "Success=%d\n", cr.Success);
            for (i = 0; i < cr.FailureCount; i++)
                fprintf(f, "Failure[%d]=%s\n", i, cr.Failures[i]);
        }
        fclose(f);
        BootLog("M0 scripttest mode done");
        return 0;
    }

    /* -parsefake：ParseOutput 中文（GBK）合成输出解析验证模式（修复 3/2，
     * 绝不执行真实 diskpart），结果写 exe 同目录 parse-fake-test.txt。
     * 合成输出含：
     *   1) "已成功添加"（pnputil 中文成功短语，GBK 字节）——不应记为失败
     *   2) "DiskPart 未能清除磁盘。"（中文 clean 失败输出，GBK 字节）——应记为失败
     *   3) "虚拟磁盘服务错误:" + "没有可用的对象."（VDS 失败行 + 后续行，
     *      GBK 字节，对应真实 cleanup.log 的 offline 盘 clean 失败场景）
     *      ——首行含"错误"应记为失败，后续行不应重复计
     *   4) 英文 "successfully cleaned" 成功行——成功计数 +1
     *   5) v13 新增："该磁盘已联机。"（GBK 字节）+ 英文
     *      "Disk 2 is already online."——状态提示，不得计为失败
     * 验证：①成功短语不误报失败；②"未能清除磁盘"被记为失败；
     *   ③VDS 错误行被记为失败且后续行不重复计；
     *   ④"该磁盘已联机"/"already online" 行不被记为失败；
     *   ⑤RawOutput 字段保留全文（RunClean 在 ParseOutput 之后补写，这里用
     *   同一语句序列验证字段容量与截断行为，并确认 ParseOutput 会先清空
     *   整个 out——证明必须在 ParseOutput 之后补写）；
     *   ⑥AppendRawOutput 分块写不越界（每块 ≤900 字节，raw_chunk_stats 验证）。 */
    if (lpCmdLine && strstr(lpCmdLine, "-parsefake")) {
        char path[MAX_PATH];
        FILE* f;
        /* GBK 字节（.NET 936 实测）：已成功添加 = D2D1 B3C9 B9A6 CCED BCD3；
         * 未能清除磁盘 = CEB4 C4DC C7E5 B3FD B4C5 C5CC；
         * 虚拟磁盘服务错误 = D0E9 C4E2 B4C5 C5CC B7FE CEF1 B4ED CEF3；
         * 没有可用的对象 = C3BB D3D0 BFC9 D3C3 B5C4 B6D4 CFF3；
         * 该磁盘已联机 = B8C3 B4C5 C5CC D2D1 C1AA BBFA（注意"该"=B8 C3） */
        static const char sample[] =
            "Microsoft DiskPart version 10.0.19041.1\n"
            "\n"
            "Disk 0 is now the selected disk.\n"
            "\n"
            "DiskPart successfully cleaned the disk.\n"
            "\n"
            "\xD2\xD1\xB3\xC9\xB9\xA6\xCC\xED\xBC\xD3 driver package.\n"   /* 已成功添加 */
            "\n"
            "Disk 1 is now the selected disk.\n"
            "\n"
            "DiskPart \xCE\xB4\xC4\xDC\xC7\xE5\xB3\xFD\xB4\xC5\xC5\xCC.\n"  /* 未能清除磁盘 */
            "\n"
            "\xD0\xE9\xC4\xE2\xB4\xC5\xC5\xCC\xB7\xFE\xCE\xF1\xB4\xED\xCE\xF3:\n"  /* 虚拟磁盘服务错误: */
            "\xC3\xBB\xD3\xD0\xBF\xC9\xD3\xC3\xB5\xC4\xB6\xD4\xCF\xF3.\n"          /* 没有可用的对象. */
            "\n"
            "Disk 2 is already online.\n"
            "\n"
            "\xB8\xC3\xB4\xC5\xC5\xCC\xD2\xD1\xC1\xAA\xBB\xFA.\n"   /* 该磁盘已联机. */
            "\n"
            "DiskPart has encountered an error.\n";
        CleanResult cr;
        int disks[2] = { 0, 1 };
        int i;

        make_exe_dir_path(path, "parse-fake-test.txt");
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -parsefake cannot open parse-fake-test.txt");
            return 1;
        }
        ParseOutput(sample, disks, 2, &cr);
        fprintf(f, "CleanedCount=%d\n", cr.CleanedCount);
        fprintf(f, "FailureCount=%d\n", cr.FailureCount);
        fprintf(f, "Success=%d\n", cr.Success);
        for (i = 0; i < cr.FailureCount; i++)
            fprintf(f, "Failure[%d]=%s\n", i, cr.Failures[i]);
        {
            int vdsCaught = 0, j;
            for (j = 0; j < cr.FailureCount; j++)
                if (strstr(cr.Failures[j], "\xB4\xED\xCE\xF3") != NULL) {  /* 含"错误" */
                    vdsCaught = 1;
                    break;
                }
            fprintf(f, "Vds_line_caught=%d\n", vdsCaught);
        }
        /* v13：合成输出含 "该磁盘已联机。"（GBK）与 "Disk 2 is already online."
         * 两行，均不得被记入 Failures */
        {
            int j, caught = 0;
            for (j = 0; j < cr.FailureCount; j++)
                if (strstr(cr.Failures[j], "\xB8\xC3\xB4\xC5\xC5\xCC\xD2\xD1\xC1\xAA\xBB\xFA") != NULL
                    || line_has_already_online(cr.Failures[j])) {
                    caught = 1;
                    break;
                }
            fprintf(f, "Already_online_not_caught=%d\n", caught ? 0 : 1);
        }
        fprintf(f, "RawOutput_after_parse_empty=%d\n", cr.RawOutput[0] == '\0');
        /* 与 RunClean 相同的捕获语句序列（ParseOutput 之后补写全文） */
        strncpy(cr.RawOutput, sample, sizeof(cr.RawOutput) - 1);
        cr.RawOutput[sizeof(cr.RawOutput) - 1] = '\0';
        fprintf(f, "RawOutput_len=%d\n", (int)strlen(cr.RawOutput));
        fprintf(f, "RawOutput_keeps_gbk=%d\n",
                strstr(cr.RawOutput, "\xCE\xB4\xC4\xDC\xC7\xE5\xB3\xFD\xB4\xC5\xC5\xCC") != NULL);
        /* 分块写验证（与 OnCleanDone 的 AppendRawOutput 同一逻辑） */
        {
            int chunks = 0, maxLen = 0;
            raw_chunk_stats(cr.RawOutput, &chunks, &maxLen);
            fprintf(f, "Chunks=%d MaxChunkLen=%d\n", chunks, maxLen);
            fprintf(f, "Chunk_max_ok=%d\n", maxLen <= RAW_CHUNK_MAX);
        }
        fprintf(f, "--- RawOutput full text ---\n%s\n", cr.RawOutput);
        fclose(f);
        BootLog("M0 parsefake mode done");
        return 0;
    }

    /* -logtest：日志框 GBK→英文翻译验证模式（不建窗口）。
     * 构造含真实中文 diskpart 输出的字符串：
     *   1) gbk_translate 输出应全 ASCII 且关键短语翻译为英文
     *      （如 "成功地清除"→"successfully cleaned"）；
     *   2) AppendLog(原文) 后 U盘\FirPE\Log\cleanup.log 应保留 GBK
     *      原文字节（文件写原文，方便排查命令真实输出）。
     * 结果写 exe 同目录 log-test.txt */
    if (lpCmdLine && strstr(lpCmdLine, "-logtest")) {
        char path[MAX_PATH];
        char filt[512];
        /* 真实中文 diskpart + pnputil 输出的 GBK 字节（.NET GBK 936 实测）：
         * "DiskPart 成功地清除了磁盘。 正在添加驱动程序包: ps3stor.inf
         * 已成功添加驱动程序程序包。 发布名称: oem0.inf" */
        static const char raw[] =
            "DiskPart \xB3\xC9\xB9\xA6\xB5\xD8\xC7\xE5\xB3\xFD\xC1\xCB\xB4\xC5\xC5\xCC\xA1\xA3"
            " \xD5\xFD\xD4\xDA\xCC\xED\xBC\xD3\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC: ps3stor.inf"
            " \xD2\xD1\xB3\xC9\xB9\xA6\xCC\xED\xBC\xD3\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB3\xCC\xD0\xF2\xB0\xFC\xA1\xA3"
            " \xB7\xA2\xB2\xBC\xC3\xFB\xB3\xC6: oem0.inf"
            " \xD0\xE9\xC4\xE2\xB4\xC5\xC5\xCC\xB7\xFE\xCE\xF1\xB4\xED\xCE\xF3:"
            " \xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC\xD7\xDC\xCA\xFD: 1"
            " \xD2\xD1\xCC\xED\xBC\xD3\xC7\xFD\xB6\xAF\xB3\xCC\xD0\xF2\xB0\xFC\xCA\xFD: 1";
        FILE* f;

        make_exe_dir_path(path, "log-test.txt");
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -logtest cannot open log-test.txt");
            return 1;
        }
        gbk_translate(raw, filt, sizeof(filt));
        fprintf(f, "raw=%s\n", raw);
        fprintf(f, "translated=%s\n", filt);
        {
            int i, allAscii = 1;
            for (i = 0; filt[i]; i++)
                if ((unsigned char)filt[i] > 0x7F) { allAscii = 0; break; }
            fprintf(f, "translated_all_ascii=%d\n", allAscii);
        }
        /* 关键短语应被翻译 */
        fprintf(f, "has_successfully_cleaned=%d\n",
            strstr(filt, "successfully cleaned") != NULL ? 1 : 0);
        fprintf(f, "has_adding_driver_pkg=%d\n",
            strstr(filt, "adding driver package") != NULL ? 1 : 0);
        fprintf(f, "has_added_successfully=%d\n",
            strstr(filt, "driver package added successfully") != NULL ? 1 : 0);
        fprintf(f, "has_published_name=%d\n",
            strstr(filt, "published name") != NULL ? 1 : 0);
        fprintf(f, "has_vds_error=%d\n",
            strstr(filt, "virtual disk service error") != NULL ? 1 : 0);
        fprintf(f, "has_driver_pkgs_total=%d\n",
            strstr(filt, "driver packages total") != NULL ? 1 : 0);
        fprintf(f, "has_driver_pkgs_added=%d\n",
            strstr(filt, "driver packages added") != NULL ? 1 : 0);
        /* AppendLog 写文件：日志文件应保留 GBK 原文字节（文件名带本次
         * 启动时间戳 g_sessLogName；主路径 U盘\FirPE\Log\，其次
         * %TEMP%\FirpeCleaner\） */
        AppendLog(raw);
        {
            char tmp[MAX_PATH], logp[MAX_PATH];
            int keepsGbk = 0;
            char firpeLog[MAX_PATH];
            if (FindFirpeLogDir(firpeLog, sizeof(firpeLog))) {
                sprintf(logp, "%s\\%s", firpeLog, g_sessLogName);
                FILE* lf = fopen(logp, "rb");
                if (lf) {
                    char big[8192];
                    size_t n = fread(big, 1, sizeof(big) - 1, lf);
                    big[n] = '\0';
                    fclose(lf);
                    keepsGbk = (n > 0 && strstr(big, "\xD6\xD0\xCE\xC4\xC2\xD2\xC2\xEB") != NULL);
                }
            }
            if (!keepsGbk && GetTempPathA(MAX_PATH, tmp) && tmp[0]) {
                sprintf(logp, "%sFirpeCleaner\\%s", tmp, g_sessLogName);
                FILE* lf = fopen(logp, "rb");
                if (lf) {
                    char big[8192];
                    size_t n = fread(big, 1, sizeof(big) - 1, lf);
                    big[n] = '\0';
                    fclose(lf);
                    keepsGbk = (n > 0 && strstr(big, "\xD6\xD0\xCE\xC4\xC2\xD2\xC2\xEB") != NULL);
                }
            }
            fprintf(f, "cleanup_log_keeps_gbk=%d\n", keepsGbk);
        }
        fclose(f);
        BootLog("M0 logtest mode done");
        return 0;
    }

    /* -driverselftest：驱动模块验证模式（测 FindPs3StorInf + HasLinkdataDevice +
     * FindFirpeDriversDir + FindFirpeBcd，绝不执行 pnputil/sc/bcdedit 真实注入），
     * 结果写 exe 同目录 driver-test.txt */
    if (lpCmdLine && strstr(lpCmdLine, "-driverselftest")) {
        char path[MAX_PATH];
        char buf[MAX_PATH];
        const char* inf;
        FILE* f;

        make_exe_dir_path(path, "driver-test.txt");
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -driverselftest cannot open driver-test.txt");
            return 1;
        }
        inf = FindPs3StorInf(NULL);
        fprintf(f, "FindPs3StorInf(NULL)=%s\n", inf ? inf : "NULL");
        fprintf(f, "HasLinkdataDevice=%d\n", HasLinkdataDevice());
        {
            int fd = FindFirpeDriversDir(buf, sizeof(buf));
            fprintf(f, "FindFirpeDriversDir=%d (%s)\n", fd, buf[0] ? buf : "none");
        }
        {
            int fb = FindFirpeBcd(buf, sizeof(buf));
            fprintf(f, "FindFirpeBcd=%d (%s)\n", fb, buf[0] ? buf : "none");
        }
        /* 盘符扫描 dry-run：打印每个存在盘符的 GetDriveTypeA 类型，
         * 验证 FindFirpeDriversDir 跳过 RAMDISK、优先 REMOVABLE 的判定依据 */
        fprintf(f, "--- drive type scan (dry-run) ---\n");
        {
            DWORD d = GetLogicalDrives();
            int i;
            for (i = 0; i < 26; i++) {
                char root[8];
                UINT dt;
                if (!(d & (1u << i))) continue;
                sprintf(root, "%c:\\", 'A' + i);
                dt = GetDriveTypeA(root);
                fprintf(f, "%c: type=%u", 'A' + i, (unsigned)dt);
                switch (dt) {
                case DRIVE_REMOVABLE: fprintf(f, " (REMOVABLE)"); break;
                case DRIVE_FIXED:     fprintf(f, " (FIXED)"); break;
                case DRIVE_RAMDISK:   fprintf(f, " (RAMDISK)"); break;
                case DRIVE_CDROM:     fprintf(f, " (CDROM)"); break;
                case DRIVE_REMOTE:    fprintf(f, " (REMOTE)"); break;
                case DRIVE_NO_ROOT_DIR: fprintf(f, " (NO_ROOT_DIR)"); break;
                default:              fprintf(f, " (UNKNOWN)"); break;
                }
                fprintf(f, "\n");
            }
        }
        fclose(f);
        BootLog("M0 driverselftest mode done");
        return 0;
    }

    /* -statustest：磁盘 online/offline 状态检测验证模式。先跑真实 diskpart
     * list disk（本机非管理员会因 diskpart 需提权而失败，如实记录），再用
     * 英文/中文（GBK）合成样例验证 ParseListDiskOutput 解析。
     * 结果写 exe 同目录 statustest.txt，不建窗口 */
    if (lpCmdLine && strstr(lpCmdLine, "-statustest")) {
        char path[MAX_PATH];
        int map[32];
        int i;
        FILE* f;

        make_exe_dir_path(path, "statustest.txt");
        f = fopen(path, "w");
        if (!f) {
            BootLog("M0F -statustest cannot open statustest.txt");
            return 1;
        }
        /* 1) 真实 diskpart（本机非提权预期失败；FirPE 内无 UAC 可正常运行） */
        if (GetDiskOnlineMap(map, 32) != 0) {
            fprintf(f, "GET_DISK_ONLINE_MAP_FAIL (diskpart not runnable here, "
                    "likely requires elevation; FirPE has no UAC)\n");
        } else {
            for (i = 0; i < 32; i++) {
                if (map[i] < 0) continue;
                fprintf(f, "disk%d=%s\n", i,
                        map[i] == 1 ? "online" : (map[i] == 0 ? "offline" : "unknown"));
            }
        }
        /* 2) 合成样例验证解析（英文 + 中文 GBK 字节转义：源码为 UTF-8，
         * 字面中文编译后是 UTF-8 字节，必须用 \x 转义构造 GBK 字节串） */
        fprintf(f, "--- synthetic parse ---\n");
        {
            static const char enSample[] =
                "Microsoft DiskPart version 10.0.19041.1\n"
                "\n"
                "  Disk ###  Status         Size     Free     Dyn  Gpt\n"
                "  --------  --------------  -------  -------  ---  ---\n"
                "  Disk 0    Online          476 GB   0 B      *   *\n"
                "  Disk 1    Offline         120 GB   0 B\n"
                "  Disk 2    Foreign         500 GB   0 B\n";
            /* 中文样例 GBK 字节：磁盘=B4C5 C5CC、状态=D7B4 CCAC、
             * 联机=C1AA BBFA、脱机=CDD1 BBFA、外部=CDE2 B2BF、
             * 大小=B4F3 D0A1、可用=BFC9 D3C3、动态=B6AF CCAC */
            static const char cnSample[] =
                "Microsoft DiskPart \xB0\xE6\xB1\xBE 10.0.19041.1\n"
                "\n"
                "  \xB4\xC5\xC5\xCC ###  \xD7\xB4\xCC\xAC         "
                "\xB4\xF3\xD0\xA1      \xBF\xC9\xD3\xC3     \xB6\xAF\xCC\xAC  Gpt\n"
                "  --------  ------------  --------  --------  ---  ---\n"
                "  \xB4\xC5\xC5\xCC 0    \xC1\xAA\xBB\xFA          476 GB    0 B      *   *\n"
                "  \xB4\xC5\xC5\xCC 1    \xCD\xD1\xBB\xFA          120 GB    0 B\n"
                "  \xB4\xC5\xC5\xCC 2    \xCD\xE2\xB2\xBF          500 GB    0 B\n";
            fprintf(f, "en parse rc=%d:\n", ParseListDiskOutput(enSample, map, 32));
            for (i = 0; i < 32; i++) {
                /* 全部打印（含 -1=unknown），确保样例 disk2=Foreign 的
                 * unknown 结果可从输出文件验证 */
                fprintf(f, "  en disk%d=%s\n", i,
                        map[i] == 1 ? "online" : (map[i] == 0 ? "offline" : "unknown"));
            }
            fprintf(f, "cn parse rc=%d:\n", ParseListDiskOutput(cnSample, map, 32));
            for (i = 0; i < 32; i++) {
                fprintf(f, "  cn disk%d=%s\n", i,
                        map[i] == 1 ? "online" : (map[i] == 0 ? "offline" : "unknown"));
            }
        }
        fclose(f);
        BootLog("M0 statustest mode done");
        return 0;
    }

    /* -uefitest：UEFI 固件探测只读自检（绝不写固件变量） */
    if (lpCmdLine && strstr(lpCmdLine, "-uefitest")) {
        char path[MAX_PATH];
        make_exe_dir_path(path, "uefi-test.txt");
        RunUefiSelfTest(path);
        BootLog("M0 uefitest mode done");
        return 0;
    }

    /* -ueficlean：真实清理无效 UEFI 启动项（会删除固件启动项，切勿在本机运行！）。
     * 只读枚举 → 仅当确有无效项才删除 → 汇总结果写日志。 */
    if (lpCmdLine && strstr(lpCmdLine, "-ueficlean")) {
        UefiCleanResult r;
        char buf[512];
        UefiScanEntries(&r);
        if (r.InvalidCount > 0)
            UefiCleanupInvalid(&r);
        sprintf(buf, "invalid=%d deleted=%d failed=%d degraded=%d",
                r.InvalidCount, r.DeletedCount, r.FailedCount, r.Degraded);
        AppendLog(buf);
        BootLog("M0 uficlean mode done");
        return 0;
    }

    /* -lvtest：GUI 数据链路验证模式（见 DumpListViewToFile） */
    if (lpCmdLine && strstr(lpCmdLine, "-lvtest"))
        g_lvtest = 1;

    /* 注册公共控件：程序已嵌入 comctl32 v6 manifest（见 build.ps1 的
     * embedman 步骤），但 v6 下 SysListView32 类同样需要显式注册，
     * 仍调用 InitCommonControlsEx，否则 CreateWindowExA 创建 ListView
     * 会返回 NULL */
    INITCOMMONCONTROLSEX icc;
    memset(&icc, 0, sizeof(icc));
    icc.dwSize = sizeof(icc);
    icc.dwICC  = ICC_LISTVIEW_CLASSES;
    if (!InitCommonControlsEx(&icc)) {
        BootLog("M0F InitCommonControlsEx failed");
        return 1;
    }

    /* 注册窗口类 */
    WNDCLASSA wc;
    memset(&wc, 0, sizeof(wc));
    wc.lpfnWndProc   = WndProc;
    wc.hInstance     = hInstance;
    wc.hCursor       = LoadCursorA(NULL, IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = APP_CLASS;
    if (!RegisterClassA(&wc)) {
        BootLog("M0F RegisterClass failed");
        return 1;
    }

    /* 注册勾选/恢复对话框窗口类（V28，无 .rc 资源，自建窗口 + 模态循环） */
    wc.lpfnWndProc   = BootPickerProc;
    wc.lpszClassName = PICKER_CLASS;
    RegisterClassA(&wc);
    wc.lpfnWndProc   = RestorePickerProc;
    wc.lpszClassName = RESTORE_CLASS;
    RegisterClassA(&wc);
    /* 注册孤儿引导目录清理对话框窗口类（V38，无 .rc 资源，自建窗口 + 模态循环） */
    wc.lpfnWndProc   = EspOrphanProc;
    wc.lpszClassName = ESPORPHAN_CLASS;
    RegisterClassA(&wc);

    /* 创建主窗口：客户区正好 900x580 */
    RECT rc = { 0, 0, APP_WIDTH, APP_HEIGHT };
    AdjustWindowRect(&rc, WS_OVERLAPPEDWINDOW, FALSE);
    g_mainWnd = CreateWindowExA(0, APP_CLASS, APP_TITLE,
        WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT, CW_USEDEFAULT,
        rc.right - rc.left, rc.bottom - rc.top,
        NULL, NULL, hInstance, NULL);
    if (!g_mainWnd) {
        BootLog("M0F CreateWindow failed");
        return 1;
    }
    BootLog("M1 window created");

    ShowWindow(g_mainWnd, nCmdShow);
    UpdateWindow(g_mainWnd);
    BootLog("M3 window shown, message loop started");

    /* -lvtest：dump 后立即退出（PostQuitMessage 后消息循环自然结束） */
    if (g_lvtest) {
        DumpListViewToFile();
        PostQuitMessage(0);
    }

    /* 消息循环 */
    MSG msg;
    while (GetMessageA(&msg, NULL, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageA(&msg);
    }
    return (int)msg.wParam;
}

@echo off
chcp 65001 >nul
rem ============================================================================
rem server-health WinPE 引导（设计 §8.3）
rem
rem 为什么需要它：WinPE 里没有 bash/lspci/dmidecode，PowerShell 还可能只是可选组件，
rem 现场最常见的现象是"双击没反应"。本脚本只做四件事：
rem   1) 判定是不是 WinPE：系统盘 X: / System32\winpe.jpg / winpe.ini；
rem   2) 分支①（PowerShell 转调）：有 PowerShell 就转调 windows\Collect-Bmc.ps1（只做带外 BMC 采集，不做任何写操作）；
rem   3) 分支②（ipmitool 只读）：没有 PowerShell 但有 ipmitool.exe 就只用只读命令把结果落盘
rem      （mc info / fru print / sel elist / sensor list / sdr type）；
rem   4) 分支③（手工清单）：两者都没有就打印中文手工清单（要抄的只读命令 + 记录表），退出 0，
rem      绝不因为环境不全就中断重装/清盘现场流程。
rem   分支编号全包统一为 ①/②/③，与 docs\win-usage.md 的表格一一对应；
rem   退出码：分支① 与 Collect-Bmc.ps1 一致（0/1/2），分支②/③ 恒 0（环境不全不中断现场流程）。
rem
rem 编码红线：本文件是 UTF-8（无 BOM）+ CRLF，正文第一行就 chcp 65001，
rem           这样控制台默认 936 或被设成 65001 时中文都不乱码；改完请保持该编码。
rem
rem 输入（全部走环境变量，口令不进命令行、不落盘）：
rem   SH_BMC_ADDR / SH_BMC_USER / SH_BMC_PASS   BMC 管理口地址、只读账号与口令（分支② 用）
rem   SH_WINPE_OUT                               分支② 的输出目录，默认 <本目录>\server-health-winpe-out
rem 仅测试用的开关（现场不要设）：
rem   SH_WINPE_FORCE=1 强制按 WinPE 处理；SH_WINPE_NO_PS=1 视为没有 PowerShell；
rem   SH_WINPE_IPMITOOL=<路径> 指定 ipmitool.exe
rem ============================================================================
setlocal enableextensions
set "PKG_DIR=%~dp0"

set "IS_PE=0"
set "PE_REASON=未发现 WinPE 标记，按普通 Windows 处理"
if /i "%SystemDrive%"=="X:" set "IS_PE=1"
if /i "%SystemDrive%"=="X:" set "PE_REASON=系统盘为 X:，即 WinPE 的 X 盘"
if exist "%SystemRoot%\System32\winpe.jpg" set "IS_PE=1"
if exist "%SystemRoot%\System32\winpe.jpg" set "PE_REASON=存在 System32\winpe.jpg"
if exist "%SystemRoot%\System32\winpe.ini" set "IS_PE=1"
if exist "%SystemRoot%\System32\winpe.ini" set "PE_REASON=存在 System32\winpe.ini"
if defined SH_WINPE_FORCE set "IS_PE=1"
if defined SH_WINPE_FORCE set "PE_REASON=调用方强制 SH_WINPE_FORCE=%SH_WINPE_FORCE%"

echo ================ 服务器健康巡检 · WinPE 引导 ================
if "%IS_PE%"=="1" echo 环境判定：WinPE 是。%PE_REASON%
if "%IS_PE%"=="0" echo 环境判定：WinPE 否。%PE_REASON%
echo 说明：本脚本只采集信息，不改任何配置、不写目标系统盘、不联网安装。

rem ---- 分支①（PowerShell 转调）：有 PowerShell → 转调 Collect-Bmc.ps1（只带外）----
if defined SH_WINPE_NO_PS goto :no_powershell
where powershell.exe >nul 2>nul
if errorlevel 1 goto :no_powershell

echo [动作] 检测到 PowerShell：转调 windows\Collect-Bmc.ps1 做带外采集（只读）。
if not exist "%PKG_DIR%Collect-Bmc.ps1" goto :missing_ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PKG_DIR%Collect-Bmc.ps1" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [提示] 带外采集返回 %RC%：1 表示存在 FAIL，2 表示参数或运行错误。
if "%RC%"=="0" echo [完成] 带外采集结束，产物在 -Out 指定目录下的 phase-oob。
exit /b %RC%

:missing_ps1
echo [ERR] 找不到 "%PKG_DIR%Collect-Bmc.ps1"：请把整个 server-health 包一起拷到本机再运行。
exit /b 2

rem ---- 分支②（ipmitool 只读）：没有 PowerShell → 有 ipmitool.exe 就只跑只读命令 ----
:no_powershell
echo [WARN] 本机没有可用的 PowerShell。WinPE 的 PowerShell 是可选组件，这属于正常情况。
set "IPMI="
if defined SH_WINPE_IPMITOOL if exist "%SH_WINPE_IPMITOOL%" set "IPMI=%SH_WINPE_IPMITOOL%"
if not defined IPMI if exist "%PKG_DIR%tools\ipmitool.exe" set "IPMI=%PKG_DIR%tools\ipmitool.exe"
if not defined IPMI for %%i in (ipmitool.exe) do set "IPMI=%%~$PATH:i"
if not defined IPMI goto :manual
if not defined SH_BMC_ADDR goto :manual_no_addr
call :run_ipmi
exit /b 0

:manual_no_addr
echo [WARN] 没有 BMC 地址：请先 set SH_BMC_ADDR 与 SH_BMC_USER 再运行，或按下面清单手工记录。
goto :manual

rem ---- 分支③（手工清单）：两者都没有 → 打印中文手工清单，退出 0 ----
:manual
echo.
echo ================ 手工记录清单（只读，不改任何配置） ================
echo 一、如果手上有 ipmitool.exe，逐条执行下面这些只读命令，把输出抄下来或存成 txt：
echo     ipmitool -I lanplus -H BMC地址 -U 只读账号 -E mc info
echo     ipmitool -I lanplus -H BMC地址 -U 只读账号 -E fru print
echo     ipmitool -I lanplus -H BMC地址 -U 只读账号 -E sel elist
echo     ipmitool -I lanplus -H BMC地址 -U 只读账号 -E sensor list
echo     ipmitool -I lanplus -H BMC地址 -U 只读账号 -E sdr type "Power Supply"
echo     注意：-E 表示从环境变量 IPMI_PASSWORD 读口令，口令不要写在命令行上。
echo 二、没有 ipmitool.exe 时，在 BMC Web 里做只读导出或截图：
echo     1. 系统信息：机器型号、序列号、BMC 固件版本
echo     2. 事件日志 SEL：导出或截图最近 200 条
echo     3. 传感器：温度、风扇转速、电源状态
echo     4. 电源：PSU 数量与在位状态
echo 三、记录表（抄进工单）：
echo     机器型号：__________      序列号：__________
echo     BMC 地址：__________      BMC 固件：__________
echo     采集时间：__________      采集人：__________
echo     SEL 关键事件条数：______  异常传感器：__________________
echo     PSU 数量：______          是否单电源运行：是/否
echo ================================================================
echo 提示：以上全部是只读操作。本脚本不会改任何配置，也不会因为环境不全中断现场流程。
exit /b 0

rem ---- 子过程：跑只读 IPMI 命令并把输出落盘 ----
:run_ipmi
set "OUT_DIR=%PKG_DIR%server-health-winpe-out"
if defined SH_WINPE_OUT set "OUT_DIR=%SH_WINPE_OUT%"
if not exist "%OUT_DIR%\raw" mkdir "%OUT_DIR%\raw" >nul 2>nul
if not exist "%OUT_DIR%\raw" goto :manual
set "IPMI_ARGS=-I lanplus -H %SH_BMC_ADDR% -N 1 -R 1"
if defined SH_BMC_USER set "IPMI_ARGS=%IPMI_ARGS% -U %SH_BMC_USER%"
if defined SH_BMC_PASS set "IPMI_PASSWORD=%SH_BMC_PASS%"
if defined SH_BMC_PASS set "IPMI_ARGS=%IPMI_ARGS% -E"
echo [动作] 只用只读 IPMI 命令采集 BMC 信息，不改任何配置。
echo         输出目录：%OUT_DIR%\raw
call :do_ipmi "mc info" "ipmi-mc-info.txt"
call :do_ipmi "fru print" "ipmi-fru-print.txt"
call :do_ipmi "sel elist" "ipmi-sel-elist.txt"
call :do_ipmi "sensor list" "ipmi-sensor-list.txt"
call :do_ipmi_sdr "Power Supply" "ipmi-sdr-psu.txt"
set "IPMI_PASSWORD="
echo.
echo [完成] 带外只读采集结束，产物在：%OUT_DIR%\raw
echo         注意：分支②只产原始证据，不产 findings.tsv，无法直接交给合并脚本（会报"带外目录里找不到 findings.tsv"）。
echo               raw 目录里的 txt 可人工查阅，也可以直接附在报告后面。
echo         要并入正式报告，请在 Windows 上重新采集一次带外（会产出 phase-oob\findings.tsv）：
echo           powershell -NoProfile -ExecutionPolicy Bypass -File windows\Collect-Bmc.ps1 -Protocol Ipmi -Out "D:\oob"
echo         再用合并脚本（-RunDir 给 Linux 侧运行目录，-OobDir 给上面同一个 -Out 目录）：
echo           powershell -NoProfile -ExecutionPolicy Bypass -File windows\Merge-Health.ps1 -RunDir "D:\run\server-health-xxx" -OobDir "D:\oob" -Out ".\report"
echo         以上两条都在包目录下执行；本目录已有的 raw 只作人工查阅，未被任何脚本引用。
exit /b 0

:do_ipmi
echo         - ipmitool %~1
"%IPMI%" %IPMI_ARGS% %~1 > "%OUT_DIR%\raw\%~2" 2>&1
if errorlevel 1 echo [WARN] 只读命令失败：%~1。原因已写入 %~2
exit /b 0

rem sdr type 需要带引号的传感器类型参数，单独一个子过程，避免嵌套引号在 cmd 里被吃掉
:do_ipmi_sdr
echo         - ipmitool sdr type "%~1"
"%IPMI%" %IPMI_ARGS% sdr type "%~1" > "%OUT_DIR%\raw\%~2" 2>&1
if errorlevel 1 echo [WARN] 只读命令失败：sdr type %~1。原因已写入 %~2
exit /b 0

@echo off
rem Googlebook OS (Xiaomi Pad 5): charging log for bug reports - Windows.
rem Put this file next to gbos-charge-log.sh (and adb.exe, if adb is not installed) and double-click it.
setlocal
cd /d "%~dp0"
set PATH=%~dp0;%PATH%
echo.
echo  Googlebook OS - charging log
echo  ----------------------------
echo  1. On the tablet: Settings ^> System ^> Developer options ^> USB debugging ON.
echo  2. Connect the tablet to this PC with a USB-C cable and allow USB debugging on the tablet.
echo  3. Ideally the battery should be below 80%%.
echo.
where adb >nul 2>&1 || (
  echo  ERROR: adb.exe not found. Download "SDK Platform Tools" for Windows from
  echo  https://developer.android.com/tools/releases/platform-tools and put adb.exe, AdbWinApi.dll and
  echo  AdbWinUsbApi.dll in this folder.
  goto end
)
if not exist "gbos-charge-log.sh" ( echo  ERROR: gbos-charge-log.sh must be in this folder. & goto end )
echo  Waiting for the tablet...
adb wait-for-device || goto end
adb push gbos-charge-log.sh /data/local/tmp/gbos-charge-log.sh >nul || goto end
echo.
echo  Recording starts in 15 seconds and lasts 1 minute.
echo  To test a wall charger: unplug the PC cable NOW and plug in the charger,
echo  then plug the PC cable back in when this window says "Waiting to copy the log".
echo  (With a hub or a charger that has data, just keep everything connected.)
echo.
adb shell sh /data/local/tmp/gbos-charge-log.sh
echo.
echo  Waiting to copy the log (plug the tablet back into the PC if you unplugged it)...
adb wait-for-device
for /f "delims=" %%f in ('adb shell "ls -t /sdcard/Download/gbos-charge-log-*.txt 2>/dev/null | head -1"') do set LOG=%%f
if "%LOG%"=="" ( echo  The log was not found on the tablet: check Download in the Files app. & goto end )
adb pull "%LOG%" . >nul && echo  Saved here: %~dp0%LOG:/sdcard/Download/=%
echo  Send that file (or the one in the tablet's Download folder) to the developer.
:end
echo.
pause

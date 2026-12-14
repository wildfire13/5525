@echo off
setlocal DisableDelayedExpansion
if not defined LOCALAPPDATA goto :failed
set "NATIVE5525_USER_DATA_DIR=%LOCALAPPDATA%\5525-Playtest\419-261214"
if not exist "%NATIVE5525_USER_DATA_DIR%\" mkdir "%NATIVE5525_USER_DATA_DIR%"
if not exist "%NATIVE5525_USER_DATA_DIR%\" goto :failed
echo Playtest data: "%NATIVE5525_USER_DATA_DIR%"
call "%~dp0Start-5525.cmd" %*
exit /b %errorlevel%

:failed
echo Cannot prepare the separate P2 playtest folder. Game not started.
pause
exit /b 1

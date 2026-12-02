@echo off
rem Double click: checks this PC, keeps settings/logs/caches/saves on the drive you choose, then starts darner.exe
rem (scripts\play-mypc.ps1). Asks once for game_scarlett_master.exe and a data folder. ASCII only.
rem   Play-MyPC.cmd -Check     only the checks and the command, nothing started
rem   Play-MyPC.cmd -Setup     ask for the two folders again
setlocal
set "PS1=%~dp0scripts\play-mypc.ps1"
if not exist "%PS1%" (
  echo Not found: %PS1%
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
echo.
pause

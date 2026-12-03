@echo off
REM ============================================================
REM  Xhark - TWO-CLICK launcher
REM  Double-click this file. It launches the PowerShell bootstrap.
REM  The bootstrap self-elevates and handles its own window.
REM
REM  NOTE: the bootstrap spawns an elevated PowerShell window with
REM  -NoExit + a final Read-Host pause, so that window stays open
REM  until you press Enter. This .bat just kicks it off.
REM ============================================================
setlocal
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0xhark-bootstrap.ps1" %*
set "EXITCODE=%ERRORLEVEL%"

REM If the bootstrap exited immediately (e.g. it just re-launched itself
REM elevated and returned), hold this window open briefly so the user
REM sees what happened. If it ran to completion in THIS window (already
REM admin), pause so the summary stays on screen.
if "%~1"=="" (
    echo.
    if %EXITCODE% NEQ 0 echo [bootstrap exited with code %EXITCODE%]
    echo This window can be closed. The elevated window is where the action is.
    pause
)
endlocal

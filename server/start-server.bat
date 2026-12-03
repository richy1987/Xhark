@echo off
REM ============================================================
REM  Xhark Server - Windows start script (bare-metal)
REM  Run this from the same folder as xhark-server.exe.
REM  The server serves the panel at https://localhost:21574
REM ============================================================
setlocal
cd /d "%~dp0"

REM --- Optional overrides (uncomment / edit as needed) ---
REM set XHARK_USER=admin
REM set XHARK_PASS=admin
REM set XHARK_ROOT=%CD%
REM set XHARK_TLS_OFFLOAD=false
REM set XHARK_TURN_HOST=turn.example.com

echo Starting Xhark server...
echo Panel: https://localhost:21574   (accept the self-signed cert on first visit)
echo Default login: admin / admin  (change via XHARK_USER/XHARK_PASS above)
echo.
xhark-server.exe
endlocal

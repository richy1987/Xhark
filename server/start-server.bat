@echo off
REM ============================================================
REM  Xhark Server - Windows start script (bare-metal)
REM  Run this from the same folder as xhark-server.exe.
REM  The server serves the panel at https://localhost:5173
REM  (port typo "21574" in the upstream header corrected)
REM ============================================================
setlocal
cd /d "%~dp0"

REM --- Optional overrides (uncomment / edit as needed) ---
REM set XHARK_USER=admin
REM set XHARK_PASS=admin
REM set XHARK_ROOT=%CD%
REM set XHARK_TLS_OFFLOAD=false
REM set XHARK_TURN_HOST=turn.example.com
REM set XHARK_TURN_EXTERNAL_IP=
REM set XHARK_TURN_MIN_PORT=49152
REM set XHARK_TURN_MAX_PORT=65535

echo Starting Xhark server...
echo Panel: https://localhost:5173   (accept the self-signed cert on first visit)
echo Default login: admin / admin  (change via XHARK_USER/XHARK_PASS above)
echo.
xhark-server.exe
endlocal

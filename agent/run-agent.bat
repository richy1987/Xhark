@echo off
REM ============================================================
REM  Xhark Agent - Windows run script
REM  Point the agent at your server and run it.
REM ============================================================
setlocal

REM --- 1) REQUIRED: server URL (use wss:// - the server is always TLS) ---
set XHARK_SERVER=wss://177.3.192.48:5173

REM --- 2) REQUIRED: shared agent token (64 chars) ---
REM     Shown in the server panel (Enrollment / Settings), or read it from
REM     server\data\save.json -> auth.agentToken on the server host
set XHARK_AGENT_TOKEN=Ce$6wzhi4S@FvqV$TEtgRRNgIHMRGEeKl4d*TxIX7E1kHTgiaKlXni38kXEz!N9W

REM --- 3) REQUIRED for self-signed certs: trust the server cert ---
REM     The server prints this line on startup:
REM         [TLS] Active SPKI pin: sha256/xxxxxxxx=
REM     Copy that EXACT value (keep the sha256/ prefix) here:
set XHARK_TLS_SPKI_PINS=sha256/InyuLmw51QJAUnf5gz+yAGtl3NSm1CWaFhiZRAxJLvE=

REM     QUICK-TEST ALTERNATIVE (insecure, dev only): comment out the SPKI
REM     line above and uncomment this to skip cert verification instead:
REM set XHARK_TLS_INSECURE_SKIP_VERIFY=true

REM --- OPTIONAL behaviour ---
REM set XHARK_ENABLE_PERSISTENCE=true
REM set XHARK_CAPTURE_INTERVAL=2000

"%~dp0xhark-agent.exe"
endlocal

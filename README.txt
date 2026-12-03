================================================================
  XHARK  -  Windows production package
  Forked + rebranded from the "overlord" project (overlord -> xhark)
================================================================

CONTENTS
--------
  server\
    xhark-server.exe      The control-plane server (standalone, ~99 MB).
                          Bundles the Bun runtime + all server code.
    public\               Web panel assets the server serves (HTML/JS/CSS/vendor libs).
    start-server.bat      Double-click to start the server.
    data\                 Auto-created on first run: save.json (secrets), SQLite DB,
                          certs, client-build cache.  KEEP THIS PRIVATE. Back it up.

  agent\
    xhark-agent.exe       The Windows agent (x86-64, ~13 MB).
                          Built with WebRTC + WinRE support.
                          Configurable by env vars - no rebuild needed to retarget.
    run-agent.bat         Set XHARK_SERVER + XHARK_AGENT_TOKEN, then runs the agent.

  desktop\                The Tauri operator desktop app (a branded window onto
                          the server panel).  See desktop\README.txt for how to
                          build it natively on Windows.  OPTIONAL - operators can
                          also just open the panel in a browser.

QUICK START (operator machine)
------------------------------
1. Copy the server\ folder to the Windows host that will run the control plane
   (e.g. C:\Xhark\server\).  Keep xhark-server.exe and public\ in the SAME folder.
2. Double-click start-server.bat  (or open a terminal and run xhark-server.exe).
   The console prints two things you will need in step 5 - note them:
     [TLS] Active SPKI pin: sha256/xxxxxxxx=        <- the agent must trust this
     (agent token is written to data\save.json, shown in the panel)
3. On first start the server generates a self-signed TLS cert and writes
   data\save.json (secrets + agent token).  Open  https://localhost:5173  in a
   browser and accept the self-signed cert warning.
4. Log in with  admin / admin  (the default).  The FIRST login FORCES a password
   change - you cannot reach the clients/enrollment API until you set a new
   password.  (This is a security guard, not an error.)
5. After changing the password, go to the Purgatory / Enrollment page to see the
   AGENT TOKEN (also readable from server\data\save.json -> auth.agentToken).
   Copy the token AND the SPKI pin from step 2.

DEPLOY AN AGENT
---------------
1. Copy agent\xhark-agent.exe to the target Windows machine.
2. Edit agent\run-agent.bat (three required values):
     set XHARK_SERVER=wss://YOUR_SERVER_HOST:5173
     set XHARK_AGENT_TOKEN=<the token from step 5 above>
     set XHARK_TLS_SPKI_PINS=sha256/<the SPKI pin the server printed at startup>
   NOTE: the server URL MUST be wss:// (WebSocket over TLS), not https://.
   The SPKI pin is REQUIRED because the server uses a self-signed cert - without
   it (or XHARK_TLS_INSECURE_SKIP_VERIFY=true) the agent will fail TLS verification.
3. Run run-agent.bat.  The agent connects over an encrypted, cert-pinned WSS and
   appears in the panel's Purgatory page as PENDING.
4. In the panel, approve the pending agent (Enrollment page).  On its next retry
   (within ~30s) it becomes ONLINE and is fully manageable.

   The same xhark-agent.exe can be retargeted to any server by changing those
   three env vars - you do NOT need to rebuild it.

TLS / PUBLIC ACCESS
-------------------
- For LAN/public use, put a reverse proxy (nginx/Caddy/IIS) in front and set
  XHARK_TLS_OFFLOAD=true.  See deploy\reverse-proxy\ in the source repo for
  ready-to-copy configs.
- To pin the agent to your server cert, set XHARK_TLS_SPKI_PINS to the EXACT
  "sha256/<base64>=" string the server prints at startup (it accepts the value
  with or without the sha256/ prefix). The pin is stable across restarts (the
  cert is reused from data\certs\). This is the recommended trust mode.

WEBRTC REMOTE DESKTOP (optional)
--------------------------------
The included agent.exe has WebRTC compiled in.  For P2P/relayed streaming the
server needs a Coturn TURN server.  The simplest path on Windows is the native
install above plus a separate Coturn; see the source repo's README "WebRTC
Streaming" section for TURN env vars (XHARK_TURN_HOST, XHARK_TURN_EXTERNAL_IP,
XHARK_TURN_MIN_PORT/MAX_PORT).

BUILDING CUSTOM AGENTS (optional, advanced)
--------------------------------------------
The server can build custom agents on demand (different URL/token/tags baked in)
IF Go 1.26+ is installed on the server host.  Without Go, use the included
xhark-agent.exe configured by env vars - that covers the common case.
To enable server-side agent builds on Windows, install Go 1.26+ and run the
server; the Build page in the panel will then produce tailored agents.

LIMITATIONS OF THIS PACKAGE
---------------------------
- xhark-agent.exe was cross-compiled with CGO disabled.  It supports full
  capture (BitBlt/MediaFoundation/software H.264), WebRTC, keylogger, files,
  processes, persistence, plugins.  The OPTIONAL hardware H.264 encoders
  (NVENC/AMF/QSV) are NOT compiled in - those need MSVC + vendor SDKs and are
  built on a Windows host with Go+CGO.  Software H.264 is always available.
- xhark-server.exe is a self-contained Bun-compiled binary.  It does NOT include
  Go; server-side agent building requires Go on the host (see above).
- The desktop app is shipped as SOURCE + a Windows build script (desktop\),
  because Tauri Windows installers (.msi) must be produced on Windows with
  WebView2/WiX.  The web panel in a browser is fully functional without it.

SECURITY
--------
- Use only on systems you own or are explicitly authorized to administer.
- Change the default admin/admin password before any network exposure.
- Back up server\data\save.json - losing it loses access to existing agents.
- Default login cookie is Secure; for HTTP-only loopback testing the server
  still works on https://localhost:5173.

SOURCE
------
Full source, Dockerfiles, and docker-compose files are in the original fork at
the repository this package was built from.
================================================================

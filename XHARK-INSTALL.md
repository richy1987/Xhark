# Xhark — One-Click Install

Forked from the "overlord" project. Three components:

| Component | What it is | Source in this fork? |
|---|---|---|
| **server** (`server/xhark-server.exe`) | Bun-compiled control-plane server, ~99 MB | No — binary only; TS source lives upstream at `vxaboveground/Xhark`. The minified `server/dist/server/plugin-runtime/worker-host.js` plugin runtime IS shipped. |
| **agent** (`agent/xhark-agent.exe`) | Go-compiled Windows agent, ~13 MB, CGO off | No — binary only; retargeted by env vars, no rebuild needed. |
| **desktop** (`desktop/`) | Tauri 2 operator client (Rust + bun) | Yes — full source, builds on Windows/macOS/Linux. |

> **Server port note.** The upstream `start-server.bat` header says `https://localhost:21574` — that's a typo. The real port, confirmed from the README, `run-agent.bat`, `build.html`, and the Tauri desktop default, is **5173**. The `start-server.bat` shipped here corrects it.

---

## Two-click install (Windows)

1. Drop this whole folder on the Windows host that will run the server.
2. Double-click **`start-here.bat`**.

That launches `xhark-bootstrap.ps1`, which self-elevates and:

- installs runtimes (bun, rust, cloudflared, ngrok, Go, Caddy) — skips what's already there, falls back to direct downloads if `winget` is absent
- opens inbound **and** outbound firewall for `5173/tcp`, `3478/udp`, and the TURN relay range (`49152–65535/udp` by default)
- configures server env (admin creds, TLS offload, TURN external IP)
- launches the server, scrapes the **SPKI pin** it prints at boot, and reads the **agent token** from `server/data/save.json`
- rewrites `agent/run-agent.bat` for your chosen access mode
- (optionally) builds the Tauri desktop installer
- health-checks the panel and prints a summary with URLs + credentials

If you prefer flags over the prompt, call it directly:

```powershell
# Right-click the folder -> "Open in Terminal" (or PowerShell as admin), then:
.\xhark-bootstrap.ps1 -Yes                              # LAN, two-click
.\xhark-bootstrap.ps1 -Mode tunnel -Tunnel cloudflare -Yes
.\xhark-bootstrap.ps1 -Mode domain -Domain panel.example.com -Yes
```

---

## Access modes

| Mode | What it does | Agent trust | Use when |
|---|---|---|---|
| `local` (default) | Server runs self-signed TLS on `5173`, bound to your LAN IP. | Agent pins the SPKI the server prints at boot. | LAN / homelab; you control the box. |
| `tunnel` | Server runs plain HTTP (`XHARK_TLS_OFFLOAD=true`); a public tunnel (Cloudflare quick tunnel or ngrok) terminates TLS with a real cert. | No pin needed; agent uses `XHARK_TLS_INSECURE_SKIP_VERIFY=true` against the tunnel host. | Quick public access, no DNS, no port-forward. |
| `domain` | Server runs plain HTTP; Caddy reverse-proxies it with auto Let's Encrypt for your FQDN. | No pin needed; real cert from LE. | Production public deployment with a domain. |
| `dev` | `wss://127.0.0.1:5173`, self-signed, loopback only. | Agent pins SPKI. | Local testing on one machine. |

### Tunnel specifics

- **Cloudflare quick tunnel** (`-Tunnel cloudflare`, default): no account needed. URL looks like `https://<random>.trycloudflare.com`. Stable for the lifetime of the process.
- **ngrok** (`-Tunnel ngrok`): needs an authtoken from <https://dashboard.ngrok.com/get-started/your-authtoken>. Pass it with `-NgrokToken <token>`; the installer stores it via `ngrok config add-authtoken`.
- **Named Cloudflare tunnel** (production): if you have a `credentials.json` from a named tunnel, edit the bootstrap to pass `--cred-file` and a tunnel UUID instead of the quick-tunnel path.

### Domain mode specifics

`-Mode domain -Domain panel.example.com` requires:

- DNS A/AAAA record for `panel.example.com` pointing at the server's public IP.
- Ports `80/tcp` and `443/tcp` reachable from the internet (Caddy uses 80 for the ACME HTTP-01 challenge, 443 for the panel).
- The bootstrap starts Caddy in the background; on first request to `https://panel.example.com` it issues and stores a Let's Encrypt cert under `server/data/`.

---

## What gets installed

| Runtime | Purpose | Installed via |
|---|---|---|
| **Bun** | Desktop build + (if you ever pull upstream TS source) the server itself | `winget Oven-sh.Bun` → `bun.sh/install.ps1` |
| **Rust (rustup)** | Tauri desktop backend | `winget Rustlang.Rustup` → `rustup-init.exe` |
| **Go 1.26+** | Optional: enables server-side custom agent builds from the panel Build page | `winget GoLang.Go` |
| **Caddy** | Domain-mode reverse proxy + auto TLS | `winget caddyserver.caddy` → GitHub release zip |
| **cloudflared** | Tunnel mode (Cloudflare) | `winget Cloudflare.cloudflared` → GitHub release |
| **ngrok** | Tunnel mode (ngrok) | `winget ngrok.ngrok` → equinox release |

Every install is **idempotent** — present tools are skipped. The bootstrap also writes a `server/.env` and `agent/.env` so you can re-launch by hand without the script.

---

## Firewall rules applied (Windows)

Inbound **and** outbound, all profiles:

| Rule | Protocol | Port(s) |
|---|---|---|
| Xhark-Server | TCP | 5173 |
| Xhark-TURN-Signal | UDP | 3478 |
| Xhark-TURN-Relay | UDP | 49152–65535 (configurable) |

On Linux (`xhark-bootstrap.sh`) the same ports are opened with `ufw` or `firewalld`; on macOS a `pf` anchor snippet is printed for manual application (pf is off by default).

---

## Environment variables (the full contract)

Confirmed from the source. The bootstrap sets these for you; listed here so you can tune by hand.

### Server
| Var | Default | Meaning |
|---|---|---|
| `XHARK_USER` / `XHARK_PASS` | `admin` / `admin` | Initial admin login (first login forces a password change regardless). |
| `XHARK_ROOT` | server dir | Where `data/` (secrets, SQLite, certs) lives. |
| `XHARK_TLS_OFFLOAD` | unset (false) | `true` when behind a TLS-terminating proxy/tunnel — server serves plain HTTP. |
| `XHARK_TURN_HOST` | LAN IP | Hostname agents use to reach TURN. |
| `XHARK_TURN_EXTERNAL_IP` | auto-detected public IP | IP TURN advertises in relay candidates. |
| `XHARK_TURN_MIN_PORT` / `_MAX_PORT` | 49152 / 65535 | UDP relay port range. |

### Agent
| Var | Required? | Meaning |
|---|---|---|
| `XHARK_SERVER` | yes | `wss://<host>:<port>` — **must** be `wss://`, not `https://`. |
| `XHARK_AGENT_TOKEN` | yes | 64-char shared token from `server/data/save.json` → `auth.agentToken` (also shown in the panel). |
| `XHARK_TLS_SPKI_PINS` | yes (self-signed) | `sha256/<base64>=` — the exact string the server prints at boot as `[TLS] Active SPKI pin:`. Stable across restarts. |
| `XHARK_TLS_INSECURE_SKIP_VERIFY` | alt | `true` skips cert verification (dev only, or behind a real-cert proxy). |
| `XHARK_ENABLE_PERSISTENCE` | optional | `true` makes the agent survive reboots. |
| `XHARK_CAPTURE_INTERVAL` | optional | Screen capture interval in ms (default ~2000). |

---

## Deploying an agent

After the bootstrap finishes on the server host:

1. Copy `agent/xhark-agent.exe` **and** the rewritten `agent/run-agent.bat` to the target Windows machine.
2. Run `run-agent.bat`. The agent connects over the encrypted, cert-pinned WSS and shows up in the panel's **Purgatory / Enrollment** page as `PENDING`.
3. Approve it there. Within ~30 s it becomes `ONLINE` and is fully manageable.

The same `xhark-agent.exe` is retargeted to any server by changing the three env vars — **no rebuild needed**.

---

## Building the desktop client (cross-platform)

The Tauri desktop app is just a branded window onto the server panel. It's optional — a browser at the panel URL works fully.

**On Windows** (`xhark-bootstrap.ps1` builds it by default):
```powershell
.\xhark-bootstrap.ps1 -DesktopOnly -Yes
```

**On Linux / macOS** (`xhark-bootstrap.sh`):
```bash
./xhark-bootstrap.sh --desktop-only
# cross-build a Windows installer from Linux:
./xhark-bootstrap.sh --desktop-only --target x86_64-pc-windows-gnu
```

Output: `desktop/src-tauri/target/release/bundle/` (`.msi`/`.exe` on Windows, `.appimage`/`.deb` on Linux, `.dmg`/`.app` on macOS).

---

## Linux / macOS notes

The shipped `xhark-server.exe` and `xhark-agent.exe` are **Windows binaries**. `xhark-bootstrap.sh` therefore handles only what makes sense on \*nix: runtime install, desktop build, firewall, and (optionally) running the server under Wine for dev with a tunnel in front. For a production Windows deployment, run `xhark-bootstrap.ps1` on the Windows host itself.

```bash
# dev: run the Windows server under Wine + Cloudflare quick tunnel
./xhark-bootstrap.sh --mode tunnel --tunnel cloudflare --wine -y
```

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| `xhark-server.exe` prints nothing / exits immediately | Run it from a `cmd` window directly to see the stderr. Check `server/data/xhark-server.log`. |
| SPKI pin not found at boot | You're likely in `domain`/`tunnel` mode with `XHARK_TLS_OFFLOAD=true` — the server doesn't generate a cert then, so no pin is printed. The agent uses `XHARK_TLS_INSECURE_SKIP_VERIFY=true` against the proxy instead. |
| Agent shows "TLS verification failed" | Either set `XHARK_TLS_SPKI_PINS` to the exact `sha256/...` string, or set `XHARK_TLS_INSECURE_SKIP_VERIFY=true`. Don't use `https://` in `XHARK_SERVER` — it must be `wss://`. |
| Panel reachable but agent stays PENDING | Approve it on the Purgatory/Enrollment page; it retries within ~30 s. Check the agent's console for the connect attempt. |
| WebRTC remote desktop doesn't connect | TURN isn't reachable. Verify `XHARK_TURN_HOST`, `XHARK_TURN_EXTERNAL_IP`, and that the TURN UDP relay range is open on the firewall. |
| `cargo tauri build` fails on Linux | Install `libwebkit2gtk-4.1-dev`, `librsvg2-dev`, `libappindicator3-dev` (or `-devel`), `patchelf`. The `--desktop-only` path installs them for apt/dnf/pacman/apk. |
| Caddy can't get a Let's Encrypt cert | DNS for the domain must resolve to this host, and `80/tcp` must be reachable from the internet (ACME HTTP-01 challenge). Check `server/data/` for Caddy storage. |
| ngrok returns 404 / "tunnel session failed" | Authtoken missing or invalid. Re-run with `-NgrokToken <token>`. |

---

## Files delivered

| File | Purpose |
|---|---|
| `start-here.bat` | Two-click launcher (calls the PowerShell bootstrap). |
| `xhark-bootstrap.ps1` | Windows one-click installer — the centerpiece. |
| `xhark-bootstrap.sh` | Linux/macOS companion (desktop build + dev tunnel). |
| `start-server.bat` | Fixed-up bare-metal start script (port typo corrected to 5173). |
| `XHARK-INSTALL.md` | This document. |

Drop all four next to the existing `server/`, `agent/`, `desktop/` folders from the repo and double-click `start-here.bat`.

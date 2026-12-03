# Building Xhark from Source — What's Possible & What Isn't

## The situation

This package ships **pre-built Windows binaries**, not source code:

| Component | File | Built with | Source included? |
|---|---|---|---|
| Server | `server/xhark-server.exe` (142 MB) | **Bun** (`bun build --compile`) | ❌ No — TypeScript source is upstream-private |
| Agent | `agent/xhark-agent.exe` (13 MB) | **Go** (CGO disabled, cross-compiled) | ❌ No — Go source is upstream-private |
| Desktop | `desktop/` | **Tauri 2** (Rust + bun) | ✅ Yes — full source, builds on any OS |

The original fork (`github.com/richy1987/Xhark`) and its upstream (`github.com/vxaboveground/Xhark`, referenced in `desktop/PLEASE_READ.txt`) both contain only the compiled binaries plus the Tauri desktop source. The TypeScript server source and the Go agent source are **not published** — the upstream repo is private or removed.

## What this means for you

**Good news:** You do **not** need the source to run Xhark on Windows. The binaries are complete, self-contained, and work on Windows 10/11 as-is. That's what this package is for — double-click `start-here.bat` and go.

**The only things you can't do without source:**
- Modify the Server's TypeScript code (add panel features, change API behavior).
- Modify the Agent's Go code (add capture methods, change persistence logic).
- Rebuild the binaries for a different architecture (e.g., ARM64 Windows) — though the existing x64 binaries run fine on ARM64 Windows 11 via emulation.

## What you CAN build from source

### The Desktop client (Tauri) — fully buildable

The `desktop/` folder contains complete, buildable Tauri 2 source. From any OS:

**Windows:**
```powershell
cd desktop
bun install
bun run vendor          # copies Inter + Font Awesome into src/vendor/
cargo install tauri-cli --version "^2" --locked --force
cargo tauri build       # produces .msi + .exe installers
```
Output: `desktop/src-tauri/target/release/bundle/`

**Linux / macOS** (cross-build a Windows installer):
```bash
cd desktop
bun install
bun run vendor
rustup target add x86_64-pc-windows-gnu
cargo install tauri-cli --version "^2" --locked --force
cargo tauri build --target x86_64-pc-windows-gnu
```

The `xhark-bootstrap.ps1` (Windows) and `xhark-bootstrap.sh` (Linux/macOS) scripts automate this — see the `--DesktopOnly` / `-DesktopOnly` flag.

### The Server — NOT rebuildable from this package

The Server is a Bun-compiled standalone binary. To rebuild it you would need:
1. The original TypeScript source (not in this package, not in the public fork).
2. Bun installed (`bun.sh`).
3. The build command (typically `bun build --compile --target=bun-windows-x64 ./src/server.ts --outfile xhark-server.exe`).

If you have access to the upstream private source, drop the `.ts` files into a `server-src/` folder and run the build command above. The `server/dist/server/plugin-runtime/worker-host.js` shipped here IS readable (minified) and shows the plugin runtime contract — useful if you're writing plugins, not rebuilding the core.

### The Agent — NOT rebuildable from this package

The Agent is a Go binary cross-compiled with `CGO_ENABLED=0`. To rebuild you would need:
1. The original Go source (not in this package).
2. Go 1.26+ installed.
3. The build command (typically `GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -o xhark-agent.exe ./cmd/agent`).

The Agent is **retargetable by env vars** (`XHARK_SERVER`, `XHARK_AGENT_TOKEN`, `XHARK_TLS_SPKI_PINS`) — so you almost never need to rebuild it. The one exception is if you want hardware H.264 encoders (NVENC/AMF/QSV), which require CGO + vendor SDKs and a Windows host build. See `README-ORIGINAL.txt` "LIMITATIONS" section.

## If you want to try writing your own Server

If you're curious what a minimal Bun-compiled WebSocket server looks like (the same shape Xhark uses), here's a 30-line starting point you can compile with `bun build --compile --target=bun-windows-x64`:

```typescript
// minimal-server.ts — educational skeleton, NOT the real Xhark server
import { serve, upgradeWebSocket } from "bun";

const PORT = Number(process.env.XHARK_PORT ?? 5173);
const TOKEN = process.env.XHARK_AGENT_TOKEN ?? "dev-token";

serve({
  port: PORT,
  tls: {
    cert: "./server.crt",
    key: "./server.key",
  },
  fetch(req, server) {
    const url = new URL(req.url);
    if (url.pathname === "/ws" && req.headers.get("upgrade") === "websocket") {
      const { socket } = upgradeWebSocket(req, server);
      socket.onopen = () => {
        const authed = url.searchParams.get("token") === TOKEN;
        socket.send(JSON.stringify({ type: "hello", authed }));
        if (!authed) socket.close(1008, "bad token");
      };
      socket.onmessage = (e) => {
        // handle agent messages here
        socket.send(JSON.stringify({ type: "ack" }));
      };
      return;
    }
    return new Response("Xhark-like server running");
  },
});
console.log(`[TLS] listening on https://localhost:${PORT}`);
```

Compile for Windows from Linux:
```bash
bun build --compile --target=bun-windows-x64 ./minimal-server.ts --outfile minimal-server.exe
```

This is **not** Xhark — it's a 30-line teaching example showing the shape. The real Xhark server is ~99 MB of compiled code with a full web panel, SQLite, WebRTC, plugin runtime, agent build pipeline, and more.

## Bottom line

- **Want to run Xhark?** Use the binaries. Double-click `start-here.bat`. Done.
- **Want the Desktop app as a real installer?** Build it from `desktop/` — full source is there.
- **Want to modify the Server or Agent core?** You need upstream source access, which isn't public. Contact the original project maintainers.
- **Want to write plugins for the Server?** The plugin runtime contract is visible in `server/dist/server/plugin-runtime/worker-host.js` (minified but readable). Plugins are JS modules with `setup`, `onEvent`, `rpc`, `buildHooks`, and `teardown` exports.

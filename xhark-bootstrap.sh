#!/usr/bin/env bash
# ============================================================
# Xhark bootstrap — Linux / macOS companion
# ------------------------------------------------------------
# The Xhark server (xhark-server.exe) and agent (xhark-agent.exe)
# shipped in this repo are Windows binaries. On a *nix box you
# cannot run them natively. This script therefore handles the
# parts that DO make sense on Linux/macOS:
#
#   1. Install runtimes: bun, rust, cloudflared, ngrok
#   2. Build the Tauri desktop client (cross-targeted to Windows
#      when invoked with --target, or a native bundle otherwise)
#   3. (optional) Run the server under Wine + expose it via an
#      ngrok / cloudflare quick tunnel — for dev/testing only
#   4. Firewall: open inbound+outbound 5173 + TURN range
#      (ufw on Linux, pf on macOS — outbound left open by default
#       on both, this only tightens inbound)
#
# For a production Windows deployment use xhark-bootstrap.ps1 on
# the Windows host itself.
# ============================================================
set -euo pipefail

MODE="local"
TUNNEL="cloudflare"
PORT=5173
NGROK_TOKEN=""
SKIP_DESKTOP=0
DESKTOP_ONLY=0
TARGET=""
TURN_MIN=49152
TURN_MAX=65535
WINE_RUN=0

usage(){
  cat <<EOF
Usage: $0 [options]
  --mode local|tunnel|domain|dev   Access mode (default: local)
  --tunnel ngrok|cloudflare        Tunnel backend (default: cloudflare)
  --port N                         Server port (default: 5173)
  --ngrok-token TOKEN              ngrok authtoken
  --turn-min N                     TURN UDP min port (default: 49152)
  --turn-max N                     TURN UDP max port (default: 65535)
  --skip-desktop                   Don't build the Tauri desktop client
  --desktop-only                   Only build the desktop client
  --target TRIPLE                  Rust target for desktop cross-build (e.g. x86_64-pc-windows-gnu)
  --wine                           Run the Windows server under Wine (dev only)
  -y|--yes                         Assume yes
  -h|--help                        This help
EOF
  exit 0
}

YES=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="$2"; shift 2;;
    --tunnel) TUNNEL="$2"; shift 2;;
    --port) PORT="$2"; shift 2;;
    --ngrok-token) NGROK_TOKEN="$2"; shift 2;;
    --turn-min) TURN_MIN="$2"; shift 2;;
    --turn-max) TURN_MAX="$2"; shift 2;;
    --skip-desktop) SKIP_DESKTOP=1; shift;;
    --desktop-only) DESKTOP_ONLY=1; shift;;
    --target) TARGET="$2"; shift 2;;
    --wine) WINE_RUN=1; shift;;
    -y|--yes) YES=1; shift;;
    -h|--help) usage;;
    *) echo "unknown arg: $1"; exit 1;;
  esac
done

ROOT="$(cd "$(dirname "$0")" && pwd)"
SERVER_DIR="$ROOT/server"
AGENT_DIR="$ROOT/agent"
DESKTOP_DIR="$ROOT/desktop"
SERVER_EXE="$SERVER_DIR/xhark-server.exe"
AGENT_EXE="$AGENT_DIR/xhark-agent.exe"
SERVER_DATA="$SERVER_DIR/data"
mkdir -p "$SERVER_DATA"

say(){ printf '\n=== %s ===\n' "$1"; }
ok(){ printf '  [OK]   %s\n' "$1"; }
warn(){ printf '  [WARN] %s\n' "$1" >&2; }
err(){ printf '  [ERR]  %s\n' "$1" >&2; }
info(){ printf '  ..    %s\n' "$1"; }

have(){ command -v "$1" >/dev/null 2>&1; }

# ---------- OS detect ----------
OS="$(uname -s)"
ARCH="$(uname -m)"
case "$OS" in
  Linux*)  PKGMGR="";;
  Darwin*) PKGMGR="brew";;
  *)       err "unsupported OS: $OS"; exit 1;;
esac

if [[ "$OS" == "Linux" ]]; then
  if have apt-get; then PKGMGR="apt"
  elif have dnf; then PKGMGR="dnf"
  elif have yum; then PKGMGR="yum"
  elif have pacman; then PKGMGR="pacman"
  elif have apk; then PKGMGR="apk"
  fi
fi

# ---------- runtime install ----------
install_bun(){
  if have bun; then ok "bun present"; return; fi
  info "installing bun"
  curl -fsSL https://bun.sh/install | bash
  export BUN_INSTALL="$HOME/.bun"
  export PATH="$BUN_INSTALL/bin:$PATH"
  have bun && ok "bun ready" || err "bun install failed"
}

install_rust(){
  if have cargo; then ok "rust/cargo present"; return; fi
  info "installing rustup"
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  source "$HOME/.cargo/env"
  have cargo && ok "rust ready" || err "rust install failed"
}

install_cloudflared(){
  if have cloudflared; then ok "cloudflared present"; return; fi
  local suffix
  case "$OS/$ARCH" in
    Linux/x86_64)  suffix="cloudflared-linux-amd64";;
    Linux/aarch64) suffix="cloudflared-linux-arm64";;
    Darwin/x86_64) suffix="cloudflared-darwin-amd64.tgz";;
    Darwin/arm64)  suffix="cloudflared-darwin-arm64.tgz";;
    *) err "no cloudflared binary for $OS/$ARCH"; return;;
  esac
  local bin="$HOME/.local/bin/cloudflared"
  mkdir -p "$(dirname "$bin")"
  curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/$suffix" -o "$bin"
  chmod +x "$bin"
  [[ ":$PATH:" != *":$HOME/.local/bin:"* ]] && export PATH="$HOME/.local/bin:$PATH"
  have cloudflared && ok "cloudflared ready" || err "cloudflared install failed"
}

install_ngrok(){
  if have ngrok; then ok "ngrok present"; else
    case "$OS/$ARCH" in
      Linux/x86_64)  ng_url="https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-linux-amd64.tgz";;
      Linux/aarch64) ng_url="https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-linux-arm64.tgz";;
      Darwin/x86_64) ng_url="https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-darwin-amd64.zip";;
      Darwin/arm64)  ng_url="https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-darwin-arm64.zip";;
    esac
    local tmp="$(mktemp -d)"
    if [[ "$ng_url" == *.tgz ]]; then
      curl -fsSL "$ng_url" | tar -xz -C "$tmp"
    else
      curl -fsSL "$ng_url" -o "$tmp/ng.zip"; (cd "$tmp" && unzip -o ng.zip)
    fi
    mkdir -p "$HOME/.local/bin"; mv "$tmp/ngrok" "$HOME/.local/bin/"
    export PATH="$HOME/.local/bin:$PATH"
    have ngrok && ok "ngrok ready" || err "ngrok install failed"
  fi
  if [[ -n "$NGROK_TOKEN" ]]; then
    ngrok config add-authtoken "$NGROK_TOKEN"
    ok "ngrok authtoken set"
  fi
}

install_wine(){
  if have wine; then ok "wine present"; return; fi
  info "installing wine (for --wine dev server)"
  case "$PKGMGR" in
    apt) sudo apt-get update && sudo apt-get install -y wine64;;
    dnf|yum) sudo "$PKGMGR" install -y wine;;
    pacman) sudo pacman -S --noconfirm wine;;
    apk) sudo apk add wine;;
    brew) brew install --cask wine-stable;;
    *) warn "can't auto-install wine; install manually if you need --wine";;
  esac
}

say "Runtime install (bun, rust, cloudflared, ngrok)"
install_bun
[[ $SKIP_DESKTOP -eq 0 || $DESKTOP_ONLY -eq 1 ]] && install_rust
if [[ $MODE == "tunnel" && $TUNNEL == "cloudflare" ]]; then install_cloudflared; fi
if [[ $MODE == "tunnel" && $TUNNEL == "ngrok" ]]; then install_ngrok; fi
[[ $WINE_RUN -eq 1 ]] && install_wine

# ---------- firewall ----------
if [[ $DESKTOP_ONLY -eq 0 ]]; then
  say "Firewall (inbound 5173 + TURN)"
  if [[ "$OS" == "Linux" ]]; then
    if have ufw; then
      sudo ufw allow "$PORT"/tcp     comment "Xhark server" || true
      sudo ufw allow 3478/udp        comment "Xhark TURN signal" || true
      sudo ufw allow "$TURN_MIN:$TURN_MAX"/udp comment "Xhark TURN relay" || true
      ok "ufw rules added (inbound). outbound is default-allow; tighten manually if needed."
    elif have firewall-cmd; then
      sudo firewall-cmd --permanent --add-port="$PORT"/tcp
      sudo firewall-cmd --permanent --add-port=3478/udp
      sudo firewall-cmd --permanent --add-port="$TURN_MIN-$TURN_MAX"/udp
      sudo firewall-cmd --reload
      ok "firewalld rules added"
    else
      warn "no ufw/firewalld detected; open $PORT/tcp + 3478/udp + $TURN_MIN-$TURN_MAX/udp manually"
    fi
  elif [[ "$OS" == "Darwin" ]]; then
    # pf is complex + default-off on macOS; emit the anchor snippet instead of mutating
    info "macOS pf anchor snippet (apply manually if you use pf):"
    printf '  pass in on en0 proto tcp from any to any port %s\n  pass in on en0 proto udp from any to any port 3478\n  pass in on en0 proto udp from any to any port %s:%s\n' \
      "$PORT" "$TURN_MIN" "$TURN_MAX"
    ok "outbound is unrestricted by default on macOS"
  fi
fi

# ---------- desktop build ----------
if [[ $SKIP_DESKTOP -eq 0 ]]; then
  say "Desktop client (Tauri)"
  if [[ ! -d "$DESKTOP_DIR" ]]; then
    warn "desktop/ folder not present; skipping"
  else
    # native Tauri deps
    if [[ "$OS" == "Linux" ]]; then
      info "ensuring Tauri native deps (webkit2gtk etc.)"
      case "$PKGMGR" in
        apt) sudo apt-get install -y libwebkit2gtk-4.1-dev libappindicator3-dev librsvg2-dev patchelf libssl-dev;;
        dnf|yum) sudo "$PKGMGR" install -y webkit2gtk4.1-devel libappindicator-gtk3-devel librsvg2-devel patchelf openssl-devel;;
        pacman) sudo pacman -S --noconfirm webkit2gtk-4.1 libappindicator-gtk3 librsvg patchelf openssl;;
        apk) sudo apk add webkit2gtk-4.1-dev libappindicator-dev librsvg-dev patchelf openssl-dev;;
        *) warn "install webkit2gtk-4.1 + librsvg + libappindicator manually";;
      esac
    elif [[ "$OS" == "Darwin" ]]; then
      if ! have xcode-select; then xcode-select --install 2>/dev/null || true; fi
    fi
    (
      cd "$DESKTOP_DIR"
      bun install
      bun run vendor
      if [[ -n "$TARGET" ]]; then
        info "adding rust target $TARGET"
        rustup target add "$TARGET"
        cargo install tauri-cli --version "^2" --locked --force
        cargo tauri build --target "$TARGET"
      else
        cargo install tauri-cli --version "^2" --locked --force
        cargo tauri build
      fi
    )
    ok "desktop build finished; see desktop/src-tauri/target/release/bundle/"
  fi
fi

if [[ $DESKTOP_ONLY -eq 1 ]]; then
  say "Done (desktop-only)"
  exit 0
fi

# ---------- optional: server under wine + tunnel ----------
LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[[ -z "$LAN_IP" ]] && LAN_IP="127.0.0.1"

if [[ $WINE_RUN -eq 1 ]]; then
  if [[ ! -f "$SERVER_EXE" ]]; then
    err "xhark-server.exe not found at $SERVER_EXE"
  else
    say "Running server under Wine (dev only)"
    wine "$SERVER_EXE" >"$SERVER_DATA/xhark-server.log" 2>&1 &
    SERVER_PID=$!
    ok "server (wine) PID $SERVER_PID; log: $SERVER_DATA/xhark-server.log"
    info "waiting for save.json + SPKI pin..."
    SPKI=""
    TOKEN=""
    for _ in $(seq 1 40); do
      sleep 1
      if [[ -z "$SPKI" ]] && grep -q 'Active SPKI pin' "$SERVER_DATA/xhark-server.log" 2>/dev/null; then
        SPKI="$(grep -oE 'sha256/[A-Za-z0-9+/=]+' "$SERVER_DATA/xhark-server.log" | head -1)"
      fi
      if [[ -f "$SERVER_DATA/save.json" ]]; then
        TOKEN="$(python3 -c "import json,sys; d=json.load(open('$SERVER_DATA/save.json')); print(d.get('auth',{}).get('agentToken','') or d.get('authToken',''))" 2>/dev/null || true)"
        [[ -n "$TOKEN" ]] && break
      fi
    done
    [[ -n "$SPKI" ]]  && ok "SPKI pin: $SPKI"  || warn "SPKI pin not found"
    [[ -n "$TOKEN" ]] && ok "agent token: ${TOKEN:0:8}...${TOKEN: -4}" || err "agent token not found"

    if [[ "$MODE" == "tunnel" ]]; then
      say "Tunnel ($TUNNEL)"
      if [[ "$TUNNEL" == "cloudflare" ]]; then
        cloudflared tunnel --url "http://localhost:$PORT" --no-autoupdate >"$SERVER_DATA/tunnel.log" 2>&1 &
        TUN_PID=$!
        info "cloudflared PID $TUN_PID; scraping URL..."
        PUB=""
        for _ in $(seq 1 25); do
          sleep 1
          PUB="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$SERVER_DATA/tunnel.log" 2>/dev/null | head -1)"
          [[ -n "$PUB" ]] && break
        done
        [[ -n "$PUB" ]] && ok "public URL: $PUB" || err "tunnel URL not found"
      else
        ngrok http "$PORT" --log=stdout >"$SERVER_DATA/tunnel.log" 2>&1 &
        TUN_PID=$!
        info "ngrok PID $TUN_PID; scraping URL..."
        PUB=""
        for _ in $(seq 1 20); do
          sleep 1
          PUB="$(curl -s http://localhost:4040/api/tunnels 2>/dev/null | python3 -c "import json,sys; d=json.load(sys.stdin); t=[x for x in d.get('tunnels',[]) if x.get('proto')=='https']; print(t[0]['public_url'] if t else '')" 2>/dev/null || true)"
          [[ -n "$PUB" ]] && break
        done
        [[ -n "$PUB" ]] && ok "public URL: $PUB" || err "tunnel URL not found"
      fi
    fi

    # write agent env
    AGENT_SERVER="wss://${LAN_IP}:${PORT}"
    [[ "$MODE" == "tunnel" && -n "$PUB" ]] && AGENT_SERVER="${PUB/https/wss}"
    cat > "$AGENT_DIR/.env" <<EOF
XHARK_SERVER=$AGENT_SERVER
XHARK_AGENT_TOKEN=$TOKEN
$([[ -n "$SPKI" ]] && echo "XHARK_TLS_SPKI_PINS=$SPKI" || ([[ "$MODE" == "tunnel" ]] && echo "XHARK_TLS_INSECURE_SKIP_VERIFY=true"))
EOF
    ok "agent .env written -> $AGENT_DIR/.env"
  fi
fi

say "XHARK READY (Linux/macOS)"
echo "  Mode         : $MODE"
echo "  LAN IP       : $LAN_IP"
echo "  Server port  : $PORT"
[[ -n "${SPKI:-}" ]]  && echo "  SPKI pin     : $SPKI"
[[ -n "${TOKEN:-}" ]] && echo "  Agent token  : $TOKEN"
[[ -n "${PUB:-}" ]]   && echo "  Public URL   : $PUB"
echo ""
echo "  Next: copy agent/xhark-agent.exe + agent/.env to a Windows box, set vars, run."
echo "  For a real Windows server install use xhark-bootstrap.ps1 on the Windows host."

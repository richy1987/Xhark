# Xhark Desktop (Tauri) - Windows build

This folder is the SOURCE of the Xhark operator desktop app: a Tauri 2 shell
that opens a branded window onto the Xhark server panel. It is OPTIONAL -
operators can also just open the server panel (https://localhost:5173) in any
browser. The desktop app only adds a native branded window.

## Two ways to get a Windows desktop binary

### A) Pre-built binary (if included)

If `xhark-desktop.exe` is present in this folder, it was cross-compiled from
Linux and is ready to run on Windows 10/11 (requires the WebView2 Runtime,
which ships with Windows 11 and modern Windows 10). Copy it anywhere and run it.

### B) Build it natively on Windows (recommended - produces a real .msi installer)

Tauri Windows installers must be produced on Windows. On a Windows machine:

1. Install prerequisites (one time):
   - Microsoft Visual Studio C++ Build Tools (MSVC + Windows 10/11 SDK)
   - WebView2 Runtime (usually already present on Win10/11)
   - Rust:  https://rustup.rs  (then:  rustup default stable)
   - Bun:   https://bun.sh     (only if you want to rebuild the JS renderer)

2. Open a Developer PowerShell for VS (or run vcvars64.bat), then:

       cd <this folder>
       cargo install tauri-cli --version "^2" --locked
       cargo tauri build

   Output:  src-tauri\target\release\bundle\
            - msi\Xhark_1.0.2_x64_en-US.msi      (installer)
            - nsis\Xhark_1.0.2_x64-setup.exe     (NSIS installer, if NSIS installed)

3. Install the .msi (or run the setup.exe). Launch "Xhark" from the Start menu.

## Using the desktop app

- On first launch it shows a connect screen. Enter your Xhark server host/port
  (e.g. localhost / 5173, with TLS on) and click Connect.
- The window then loads the server panel. Pop-out windows (console, audio,
  backstage) open as native child windows that inherit your session.

## Notes

- The app trusts the server's certificate when you connect (it is a thin
  viewer); secure your server with a real cert or a reverse proxy for any
  non-loopback use.
- Rebuilding the JS renderer is optional: `frontendDist` points at the `src`
  folder directly, so no web build step is required.

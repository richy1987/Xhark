# 🎮 Xhark — Windows Ready Package

Your one-stop folder for running Xhark on Windows. Everything you need is in here.

---

## 👉 Start here

**Double-click `start-here.bat`** and follow the on-screen prompts. That's it.

If you've never used Xhark before, read **[INSTALL-FOR-KIDS.md](./INSTALL-FOR-KIDS.md)** first — it explains every step with pictures and plain words. No experience needed.

---

## 📂 What's in this folder

| File | Read this if... |
|---|---|
| **[INSTALL-FOR-KIDS.md](./INSTALL-FOR-KIDS.md)** | ← **Start here.** Plain-English, step-by-step, beginner-friendly. |
| **[XHARK-INSTALL.md](./XHARK-INSTALL.md)** | You want the technical details, all flags, env vars, modes, troubleshooting. |
| **[BUILD-FROM-SOURCE.md](./BUILD-FROM-SOURCE.md)** | You're wondering why there's no TypeScript/Go source and whether you can rebuild. |
| **[README-ORIGINAL.txt](./README-ORIGINAL.txt)** | You want to read the original maker's notes. |
| `start-here.bat` | ← **The magic button.** Double-click to install + launch. |
| `xhark-bootstrap.ps1` | The installer script (runs automatically from `start-here.bat`). |
| `xhark-bootstrap.sh` | Same installer for Mac/Linux (desktop build only — Server needs Windows). |
| `server\` | The Server program (`xhark-server.exe`, 142 MB) + web panel assets. |
| `agent\` | The Agent program (`xhark-agent.exe`, 13 MB) + auto-configured `run-agent.bat`. |
| `desktop\` | Optional Tauri desktop client source (build it if you want a native window app). |

---

## ⚡ Super-quick start (for impatient people)

1. Unzip this folder somewhere permanent (like `C:\Xhark\`).
2. Double-click `start-here.bat`.
3. Click **YES** when Windows asks for admin permission.
4. Wait 5–15 minutes (first time only — downloads helper tools).
5. When it finishes, it shows you a web address like `https://192.168.1.50:5173`.
6. Open that address in a browser, accept the security warning, log in with `admin` / `admin`.
7. Change the password when asked.
8. Copy `agent\xhark-agent.exe` + `agent\run-agent.bat` to another Windows computer, double-click `run-agent.bat` there.
9. Back in your web panel, go to **Purgatory**, click **Approve** on the pending agent.
10. Done. You're controlling the other computer. 🎮

**Full version of these steps with screenshots-in-words: [INSTALL-FOR-KIDS.md](./INSTALL-FOR-KIDS.md)**

---

## 🚦 Choosing a mode

When the installer asks, pick how other computers reach your Server:

| Mode | One-line description | Best for |
|---|---|---|
| **local** (default) | Only your home/office Wi-Fi can reach it. Safest. | First-timers, home network, learning. |
| **tunnel** | A public link (Cloudflare or ngrok) lets anyone reach it. | Quick public access, no router setup. |
| **domain** | You own a website name and want it pointed at your Server. | Long-term public deployment. |
| **dev** | Only this exact computer (`127.0.0.1`). | Testing on one machine. |

**First time? Just press ENTER for `local`.** You can always run the installer again later with a different mode.

---

## 🔧 System requirements

- **Windows 10 or Windows 11** (x64). The Server and Agent are 64-bit Windows binaries.
- **Admin rights** on the computer (for firewall + service install).
- **Internet connection** for the first run (downloads ~500 MB of helper tools: Bun, Rust, etc.).
- **~200 MB free disk space** for the package + ~500 MB for installed tools.
- A modern browser (Chrome, Edge, Firefox, Brave — any works).

---

## 🛑 Stopping & restarting

- **Stop the Server:** Task Manager → find `xhark-server.exe` → End task. Or in PowerShell: `Stop-Process xhark-server -Force`.
- **Start the Server again (after first install):** Double-click `server\start-server.bat`. You don't need to run the full installer again.
- **Stop an Agent:** Close its black window, or restart that computer.
- **Start an Agent again:** Double-click `run-agent.bat` on that computer. It already has your secrets saved.

---

## ❓ Need help?

1. Re-read the step you're stuck on in **[INSTALL-FOR-KIDS.md](./INSTALL-FOR-KIDS.md)**.
2. Check the **troubleshooting table** at the bottom of that file.
3. Check the troubleshooting section in **[XHARK-INSTALL.md](./XHARK-INSTALL.md)** for more technical fixes.
4. If the installer itself is broken, run it from a PowerShell admin window with: `.\xhark-bootstrap.ps1 -Yes` and pick LOCAL mode.

---

## ⚠️ Use responsibly

Xhark is a powerful remote administration tool. Only use it on computers you own or have explicit permission to control. Using it on computers without permission is illegal and wrong. Be the kind of hacker who builds things, not the kind who breaks them.

---

**Made for tech enthusiasts of all ages. Have fun. 🚀**

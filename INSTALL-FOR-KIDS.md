# 🎮 Xhark — Super Easy Install Guide

> **Read this all the way through once before you start.** It takes about 5 minutes to read and 15 minutes to do. If you can install a video game, you can install Xhark.

---

## 🤔 What is Xhark?

Xhark is a remote control program. Think of it like this:

- You have a **Server** (the boss computer — usually yours).
- You have **Agents** (little helper programs that run on other Windows computers).
- The Server and the Agents talk to each other over the internet.
- From the Server's web page, you can see the Agent's screen, files, camera, and more — but only on computers you own or have permission to use.

```
   [Your computer]                 [Other computer]
   ┌─────────────┐                 ┌─────────────┐
   │   SERVER    │ ◄──talking──►   │    AGENT    │
   │  (the boss) │   over the web  │  (the helper)│
   └─────────────┘                 └─────────────┘
        │
        ▼
   You open a web page
   to control everything
```

You need **Windows 10 or Windows 11** for the Server. The Agent also needs Windows.

---

## 📦 What's inside the folder you downloaded?

When you unzip `Xhark-Windows-Ready.zip`, you'll see:

```
Xhark-Windows-Ready\
├── start-here.bat          ← YOU DOUBLE-CLICK THIS (the magic button)
├── INSTALL-FOR-KIDS.md     ← this file you're reading
├── XHARK-INSTALL.md        ← the grown-up version (read this if you're stuck)
├── README-ORIGINAL.txt     ← notes from the original makers
├── xhark-bootstrap.ps1     ← the installer program (runs by itself)
├── xhark-bootstrap.sh      ← for Mac/Linux (ignore on Windows)
├── server\                 ← the Server program lives here
│   ├── xhark-server.exe    ← the actual Server (a 142 MB program)
│   ├── start-server.bat    ← start the Server by hand (only if you want to)
│   └── public\             ← pictures and code for the web page
├── agent\                  ← the Agent program lives here
│   ├── xhark-agent.exe     ← the actual Agent (a 13 MB program)
│   └── run-agent.bat       ← starts the Agent (the installer fixes this for you)
└── desktop\                ← optional: a fancy window version (skip for now)
```

The only file you **have** to touch is `start-here.bat`. Everything else is automatic.

---

## ✅ Before you begin — a quick checklist

Make sure you have these ready. It's like checking you have batteries before playing a new toy.

| Check | What it means |
|---|---|
| ☐ Windows 10 or 11 computer | The Server only runs on Windows. |
| ☐ You are the "Admin" of the computer | When the installer asks for permission, click **YES**. Ask a grown-up if it's not your computer. |
| ☐ Internet connection | The installer downloads free helper programs (Bun, Rust, etc.). About 500 MB total. |
| ☐ About 20 minutes | First time takes longest. Next time is faster. |
| ☐ Antivirus might complain | Xhark is a "remote control" tool, so Windows Defender or your antivirus may show a scary warning. This is normal for this kind of program. If it blocks the file, you'll need to tell it "Allow" or "Restore." (Ask a grown-up.) |

> ⚠️ **Important rule:** Only use Xhark on computers you own, or that someone said you can use. Using it on computers you don't have permission for is wrong and against the law. Be a good hacker, not a bad one.

---

## 🚀 THE 5 STEPS — Let's go!

### Step 1: Unzip the folder

1. Find `Xhark-Windows-Ready.zip` (probably in your **Downloads** folder).
2. **Right-click** it → **"Extract All..."**
3. A window pops up asking where. Just click **"Extract"** (don't change anything).
4. Now you have a new folder called `Xhark-Windows-Ready`.

> 💡 **Where should it live?** Anywhere is fine, but `C:\Xhark\` is a good clean spot. Avoid your Desktop if you can — it gets messy. **Do NOT** put it inside `C:\Program Files\` — Windows gets bossy about permissions there.

---

### Step 2: Double-click `start-here.bat`

1. Open the `Xhark-Windows-Ready` folder.
2. Find the file called **`start-here.bat`**.
3. **Double-click** it.

**What happens next:**

- A blue or black window opens (this is called "PowerShell" — it's like a robot's command screen).
- A box pops up asking: **"Do you want to allow this app to make changes?"**
  → Click **YES**. (This is the installer asking for admin powers to open firewall ports.)
- You'll see lots of text scrolling by. That's normal. It's installing helper programs.

> 🐢 **Be patient.** The first time, this can take 5–15 minutes depending on your internet. It's downloading Bun (a JavaScript runner), Rust (a programming language), and maybe Cloudflare or ngrok (tunnel tools). Go get a snack.

---

### Step 3: Pick how you want to use Xhark

When the installer finishes downloading helpers, it will show you a menu or ask a question. The most important choice is the **MODE** — how other computers will reach your Server.

Think of it like choosing how people visit your house:

```
🏠 LOCAL mode    = Only people in your house (your home Wi-Fi) can visit.
                  Good for: trying it out, learning, home network.

🌉 TUNNEL mode  = A magic bridge lets anyone on the internet visit,
                  but they need a secret link. No setup needed.
                  Good for: showing friends, quick public access.

🌍 DOMAIN mode  = You bought a name like "myxhark.com" and want
                  everyone to use that name forever.
                  Good for: serious, long-term use.
```

**If this is your first time → just press ENTER for LOCAL mode.** It's the safest and easiest.

The installer then:
1. Opens the right doors in your firewall (so the Server can talk to the internet).
2. Starts the Server program.
3. Reads a secret code the Server prints (called the **SPKI pin** — think of it as a fingerprint).
4. Reads another secret code (the **agent token** — like a VIP pass).
5. Writes both secrets into `agent\run-agent.bat` for you automatically.
6. Tests that the web page works.
7. Shows you a summary like this:

```
=== XHARK READY ===
  Mode            : local
  Server panel    : https://192.168.1.50:5173
  SPKI pin        : sha256/AbCdEfGhIjKlMnOp=
  Agent token     : Ce$6wzhi4S@FvqV...!N9W
  Agent server URL: wss://192.168.1.50:5173
  Admin login     : admin / admin (change on first login)
```

**📝 Write down the "Server panel" web address and the "Agent token."** You'll need them in Step 5.

> 💡 The window will stay open at the end so you can read everything. When you're done reading, you can close it. **The Server keeps running in the background.**

---

### Step 4: Open the control panel (the web page)

1. Open a web browser (Chrome, Edge, Firefox — any of them).
2. Type the **Server panel** address into the address bar. It looks like:
   ```
   https://192.168.1.50:5173
   ```
   (Use the one the installer showed you. The numbers will be different for your computer.)

3. Your browser will show a scary screen:
   ```
   ⚠️ Your connection is not private
   Attackers might be trying to steal your information...
   ```
   **Don't panic!** This is normal. Xhark makes its own security certificate (like a homemade ID badge) and browsers don't recognize homemade ones.

4. Click **"Advanced"** → then **"Proceed to 192.168.1.50 (unsafe)"**.
   (It's safe because it's YOUR server on YOUR network.)

5. A login screen appears:
   - **Username:** `admin`
   - **Password:** `admin`

6. **The very first thing it makes you do is change the password.** Pick a good one — at least 12 letters/numbers, something only you know. Don't use "password123." 🙄

7. After you change the password, you're in! 🎉 You'll see the main panel.

> 🔍 Look around: there's a menu for **Purgatory** (where new Agents show up waiting for approval), **Clients**, **Files**, **Processes**, **Remote Desktop**, and more. Nothing works yet because no Agent is connected. Let's fix that.

---

### Step 5: Send an Agent to another computer

This is the cool part. You're going to put the Agent program on another Windows computer and watch it appear in your panel.

**On the OTHER computer (the one you want to control):**

1. Copy **two files** from your Server computer to the other one (use a USB stick, email, shared folder — whatever):
   - `agent\xhark-agent.exe`  (the Agent program)
   - `agent\run-agent.bat`    (the starter file — the installer already filled in your secrets!)

2. Put both files in the same folder on the other computer. Example: `C:\Xhark-Agent\`.

3. **Double-click `run-agent.bat`.**

4. A black window opens and the Agent connects to your Server. You'll see some text flash by. You can minimize the window but **don't close it** while you're using Xhark.

**Back on YOUR computer (the Server):**

5. Refresh the web panel (press F5 or click the refresh button).
6. Go to the **Purgatory** page (also called **Enrollment**).
7. You'll see the new computer listed as **PENDING** — like a kid waiting in line.
8. Click **Approve** (or whatever the green button is called).
9. Wait about 30 seconds.
10. The computer changes from `PENDING` to `ONLINE`! 🟢

**You did it.** Now click around the panel — Remote Desktop, Files, Processes — and you'll see the other computer. Welcome to Xhark. 🎮

---

## 🛑 How to stop Xhark

The Server runs in the background. To stop it:

1. Open **Task Manager** (press `Ctrl + Shift + Esc`).
2. Find `xhark-server.exe` in the list.
3. Right-click → **End task**.

Or, in PowerShell, type:
```powershell
Stop-Process xhark-server -Force
```

The Agent on the other computer stops when you close its black window, or when that computer restarts.

---

## 🔁 How to start Xhark again tomorrow

You don't need to run the installer again! The installer was a one-time thing.

**To start the Server again:**
- Double-click `server\start-server.bat` (NOT the installer).
- Or just double-click `start-here.bat` again — it's smart enough to skip the install part and just start the Server.

**To connect an Agent again:**
- On the other computer, double-click `run-agent.bat` again. (It already has your secrets saved.)

---

## 🧠 Quick troubleshooting (when stuff goes wrong)

| Problem | What to try |
|---|---|
| "Windows protected your PC" blue box when I run `start-here.bat` | Click **"More info"** → **"Run anyway."** Windows doesn't recognize the file because it's not from the Microsoft Store. |
| The installer says "ExecutionPolicy" something | Right-click `start-here.bat` → Run as administrator. Or open PowerShell as admin and run: `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` then try again. |
| The web page won't load | Check the Server is still running (Task Manager → look for `xhark-server.exe`). Check you typed the address right — it's `https://` with an `s`, and the port `:5173` at the end. |
| Browser says "Your connection is not private" | This is NORMAL. Click "Advanced" → "Proceed." See Step 4. |
| The Agent says "TLS verification failed" | The secret fingerprint (SPKI pin) is wrong, OR you used `https://` instead of `wss://`. The installer fixes both automatically — but if you edited `run-agent.bat` by hand, check those two things. |
| The Agent doesn't show up in Purgatory | Wait 30 seconds. Check the other computer's internet. Check the Server is running. Check the Agent's black window for error messages. |
| I want to use it over the real internet (not just home Wi-Fi) | Run the installer again with `-Mode tunnel` for a quick public link. Read the "Modes" section in `XHARK-INSTALL.md`. |
| Antivirus deleted `xhark-agent.exe` | This happens because Xhark looks like a "remote access tool" (which it is). Restore the file from quarantine, or add the folder to your antivirus exclusions. **Only do this if you trust the file.** |
| Everything is broken and I'm confused | Read `XHARK-INSTALL.md` (the grown-up version). If still stuck, run the installer again with the `-Yes` flag and pick LOCAL mode. |

---

## 📚 Words to know (the glossary)

| Word | What it means |
|---|---|
| **Server** | The boss program on your computer. It runs the web page you control everything from. |
| **Agent** | The helper program that runs on the computer you want to control. |
| **Panel** | The web page the Server gives you. You log in and control Agents from here. |
| **Purgatory** | The waiting room. New Agents show up here as "PENDING" until you click Approve. |
| **Token** | A long password. The Agent needs it to prove it's allowed to talk to your Server. |
| **SPKI pin** | A fingerprint of your Server's security certificate. The Agent checks it to make sure it's talking to YOUR Server and not an imposter. |
| **TLS** | The technology that makes web pages secure (the little padlock 🔒 in browsers). |
| **WSS** | "Secure WebSocket." This is how the Agent and Server talk. Always `wss://`, never `https://` for the Agent. |
| **Firewall** | Windows' security guard that decides what internet traffic is allowed in and out. The installer opens the right doors for you. |
| **Port** | Like a door number on a building. Xhark Server uses door **5173**. |
| **Tunnel** | A magic bridge that lets people on the internet reach your Server without you opening router doors. |
| **Bun** | A super-fast program runner. The Server is built with it. |
| **Rust** | A programming language. The optional Desktop app is built with it. |
| **Local mode** | Only your home network can reach the Server. Safest for beginners. |
| **Tunnel mode** | Anyone on the internet can reach the Server via a secret link. |
| **Domain mode** | You have a real website name (like `myxhark.com`) pointing at your Server. |

---

## 🎯 You're done!

If you made it this far, you have:
- ✅ A working Xhark Server on your Windows computer.
- ✅ A web panel you can log into.
- ✅ At least one Agent connected and approved.
- ✅ The ability to see the Agent's screen, files, and more.

**Next things to explore (in order):**
1. Try the **Remote Desktop** page — see the other computer's screen live.
2. Try the **Files** page — browse the other computer's files.
3. Try the **Processes** page — see what programs are running.
4. Read `XHARK-INSTALL.md` to learn about Tunnel mode and Domain mode.
5. When you're ready, try building the **Desktop app** (a fancy window version of the web panel) — see the "Building the desktop client" section in `XHARK-INSTALL.md`.

**Be smart. Be safe. Have fun.** 🚀

---

> ❓ **Stuck?** Re-read the step you're on. Then check the troubleshooting table. Then read `XHARK-INSTALL.md`. The answer is almost always there. If the installer finishes but something doesn't work, the most common fix is: close everything, run `start-here.bat` again, and pick LOCAL mode.

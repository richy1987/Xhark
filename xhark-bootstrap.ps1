#Requires -Version 5.1
<#
.SYNOPSIS
    Xhark one-click installer / launcher.
.DESCRIPTION
    Studies the Xhark package (server=xhark-server.exe Bun-compiled, agent=xhark-agent.exe
    Go-compiled, desktop=Tauri/Rust+bun) and:
      1. Installs every runtime the package needs (bun, rust, cloudflared, ngrok, Go, Caddy)
         with winget -> direct-download fallback, idempotent (skips what's present).
      2. Opens inbound + outbound firewall for the server port (5173) and optional TURN range.
      3. Configures the server env (admin creds, TLS offload, TURN).
      4. Launches the server, scrapes the SPKI pin it prints at boot, reads the agent token
         from data\save.json.
      5. Rewrites agent\run-agent.bat for the chosen access mode:
            local    -> wss://<LAN-IP>:5173 + SPKI pin (self-signed trust)
            tunnel   -> wss://<tunnel-host>:443, real TLS, no pin needed
            domain   -> wss://<fqdn>:443 behind Caddy+Let's Encrypt, no pin needed
      6. (optional) Builds the Tauri desktop client.
      7. Health-checks the panel and prints a summary with credentials + URLs.
.PARAMETER Mode
    local | tunnel | domain | dev   (default: local)
.PARAMETER Tunnel
    ngrok | cloudflare              (default: cloudflare; used when -Mode tunnel)
.PARAMETER Domain
    FQDN for -Mode domain (Caddy gets a Let's Encrypt cert for it).
.PARAMETER Port
    Server panel port. Default 5173 (matches README + agent + build.html).
.PARAMETER NgrokToken
    ngrok authtoken (required for -Tunnel ngrok on first run).
.PARAMETER CloudflaredCredFile
    Path to a named-tunnel credentials JSON. If omitted, a quick (trycloudflare) tunnel is used.
.PARAMETER TurnMinPort / TurnMaxPort
    TURN UDP relay range. Defaults 49152 / 65535.
.PARAMETER TurnExternalIp
    Public IP the TURN server advertises. Auto-detected if omitted.
.PARAMETER SkipDesktop
    Don't build the Tauri desktop client.
.PARAMETER DesktopOnly
    Only build the desktop client (skip server). For non-Windows-ish dev boxes.
.PARAMETER AdminUser / AdminPass
    Override the default admin/admin login baked into the server.
.PARAMETER Yes
    Assume yes to all prompts (for true one-click).
.EXAMPLE
    .\xhark-bootstrap.ps1 -Yes
    # LAN mode, two-click: right-click -> Run with PowerShell, then -Yes flow.
.EXAMPLE
    .\xhark-bootstrap.ps1 -Mode tunnel -Tunnel cloudflare -Yes
    # Public tunnel, no DNS, no pin needed on the agent.
.EXAMPLE
    .\xhark-bootstrap.ps1 -Mode domain -Domain panel.example.com -Yes
    # Real domain + Caddy auto-LetsEncrypt.
.NOTES
    Author: ANON for Manuel.  Server port typo (21574) in upstream start-server.bat
    corrected to 5173 here.
#>
[CmdletBinding()]
param(
    [ValidateSet('local','tunnel','domain','dev')]
    [string]$Mode = 'local',
    [ValidateSet('ngrok','cloudflare')]
    [string]$Tunnel = 'cloudflare',
    [string]$Domain = '',
    [int]$Port = 5173,
    [string]$NgrokToken = '',
    [string]$CloudflaredCredFile = '',
    [int]$TurnMinPort = 49152,
    [int]$TurnMaxPort = 65535,
    [string]$TurnExternalIp = '',
    [string]$AdminUser = '',
    [string]$AdminPass = '',
    [switch]$SkipDesktop,
    [switch]$DesktopOnly,
    [switch]$Yes
)

$ErrorActionPreference = 'Continue'   # was 'Stop' -- a scrape failure must NOT abort the whole install
$ProgressPreference    = 'SilentlyContinue'   # speed up Invoke-WebRequest

# ---------- paths ----------
$ScriptRoot   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ServerDir    = Join-Path $ScriptRoot 'server'
$AgentDir     = Join-Path $ScriptRoot 'agent'
$DesktopDir   = Join-Path $ScriptRoot 'desktop'
$ServerExe    = Join-Path $ServerDir 'xhark-server.exe'
$AgentExe     = Join-Path $AgentDir  'xhark-agent.exe'
$ServerData   = Join-Path $ServerDir 'data'
$SaveJson     = Join-Path $ServerData 'save.json'
$LogFile      = Join-Path $ServerData 'xhark-server.log'
$TunnelLog    = Join-Path $ServerData 'xhark-tunnel.log'

# ---------- helpers ----------
function Write-Step($msg){ Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Write-Ok($msg){   Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Write-Warn2($msg){Write-Host "  [WARN] $msg" -ForegroundColor Yellow }
function Write-Err($msg){  Write-Host "  [ERR]  $msg" -ForegroundColor Red }
function Write-Info($msg){ Write-Host "  ..    $msg" -ForegroundColor DarkGray }

function Confirm-Action($prompt){
    if($Yes){ return $true }
    $reply = Read-Host "$prompt [Y/n]"
    return ($reply -eq '' -or $reply -match '^[Yy]')
}

function Test-Command($name){
    $null -ne (Get-Command $name -ErrorAction SilentlyContinue)
}

# Bulletproof native-command runner for PowerShell 5.1.
# PS 5.1 turns ANY native stderr line into a NativeCommandError ErrorRecord,
# which throws even with $ErrorActionPreference='Continue' and even with 2>&1.
# This helper redirects stderr via async stream reads (so it never becomes
# ErrorRecords), captures the exit code, echoes the captured output to the
# host, and returns $LASTEXITCODE.
# Use it for every native CLI that writes progress/diagnostics to stderr:
#   bun, cargo, rustup, go, npm, cloudflared, ngrok, caddy, openssl, winget.
function Invoke-Native{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true, Position=0)][string]$Exe,
        [Parameter(Mandatory=$true, Position=1)][string[]]$Args,
        [string]$WorkingDirectory,
        [switch]$SuppressOutput
    )
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        if($WorkingDirectory){ $psi.WorkingDirectory = $WorkingDirectory }
        # Build the Arguments string manually (PS 5.1's ProcessStartInfo has no .ArgumentList).
        # Quote args that contain spaces; leave others bare. Good enough for the CLIs we call.
        $argParts = @()
        foreach($a in $Args){
            if($a -match '\s'){ $argParts += '"' + ($a -replace '"','\"') + '"' }
            else { $argParts += $a }
        }
        $psi.Arguments = ($argParts -join ' ')

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()
        # Read async to avoid deadlock on large stderr/stdout
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        $stdout = $outTask.Result
        $stderr = $errTask.Result
        if(-not $SuppressOutput){
            if($stdout){ $stdout | Out-Host }
            if($stderr){ $stderr | Out-Host }
        }
        return $proc.ExitCode
    } catch {
        Write-Warn2 "Invoke-Native failed to run '$Exe': $_"
        return 1
    }
}

# Wrapper that resolves the exe name via PATH and calls Invoke-Native.
# Returns the exit code. Never throws on stderr.
function Run-Cmd{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true, Position=0)][string]$Exe,
        [Parameter(Mandatory=$true, Position=1)][string[]]$Args,
        [string]$WorkingDirectory,
        [switch]$SuppressOutput
    )
    $resolved = Get-Command $Exe -ErrorAction SilentlyContinue
    if(-not $resolved){ Write-Warn2 "'$Exe' not found on PATH"; return 127 }
    $params = @{ Exe = $resolved.Source; Args = $Args }
    if($WorkingDirectory){ $params['WorkingDirectory'] = $WorkingDirectory }
    if($SuppressOutput){ $params['SuppressOutput'] = $true }
    return (Invoke-Native @params)
}

function Get-LanIp{
    # first non-loopback IPv4
    $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
          Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' -and $_.PrefixOrigin -ne 'WellKnown' } |
          Select-Object -First 1
    if($ip){ return $ip.IPAddress }
    return '127.0.0.1'
}

function Get-PublicIp{
    try { (Invoke-RestMethod 'https://api.ipify.org?format=text' -TimeoutSec 8).Trim() } catch { '' }
}

# ---------- self-elevation ----------
function Ensure-Admin{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $p=New-Object Security.Principal.WindowsPrincipal($id)
    if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        Write-Warn2 'Re-launching elevated (admin needed for firewall + service install).'
        $argList = $PSBoundParameters.GetEnumerator() | ForEach-Object {
            if($_.Value -is [switch]){ if($_.Value.IsPresent){ "-$($_.Key)" } }
            else { "-$($_.Key) `"$($_.Value)`"" }
        }
        # -NoExit keeps the elevated window open so the user can read the summary + any errors.
        # The script itself also pauses at the very end (FinalPause), so even -NoExit windows
        # close cleanly when the user presses Enter.
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -File `"$PSCommandPath`" $argList"
        exit 0
    }
}

Ensure-Admin

# ===================================================================
# 1. PREFLIGHT
# ===================================================================
Write-Step 'Preflight'

if(-not (Test-Path $ServerExe)){
    Write-Err "xhark-server.exe not found at $ServerExe"
    Write-Err 'Place this script in the repo root (next to server\, agent\, desktop\).'
    exit 1
}
Write-Ok "server exe present ($([math]::Round((Get-Item $ServerExe).Length/1MB,1)) MB)"

if($Mode -eq 'domain' -and -not $Domain){
    Write-Err '-Mode domain requires -Domain <fqdn>'
    exit 1
}
if($Mode -eq 'tunnel' -and $Tunnel -eq 'ngrok' -and -not $NgrokToken -and -not (Test-Path "$env:USERPROFILE\.ngrok2\ngrok.yml")){
    Write-Warn2 'ngrok needs an authtoken. Get one at https://dashboard.ngrok.com/get-started/your-authtoken'
    $NgrokToken = Read-Host 'Paste ngrok authtoken (blank to skip ngrok -> cloudflare)'
    if(-not $NgrokToken){ $Tunnel = 'cloudflare'; Write-Info 'switched tunnel to cloudflare' }
}

$lanIp = Get-LanIp
$pubIp = if($TurnExternalIp){ $TurnExternalIp } else { Get-PublicIp }
Write-Ok "LAN IP: $lanIp"
if($pubIp){ Write-Ok "Public IP: $pubIp (TURN external IP)" } else { Write-Warn2 'could not auto-detect public IP; pass -TurnExternalIp if you need TURN' }

# ===================================================================
# 2. RUNTIME INSTALL (idempotent, winget -> direct download)
# ===================================================================
Write-Step 'Runtime install (bun, rust, cloudflared, ngrok, Go, Caddy)'

function Install-Winget($id, $name){
    if($null -eq (Get-Command winget -ErrorAction SilentlyContinue)){ return $false }
    $already = winget list --id $id -e --accept-source-agreements 2>$null | Select-String $id
    if($already){ Write-Ok "$name already installed (winget)"; return $true }
    Write-Info "winget install $id"
    winget install --id $id -e --accept-source-agreements --accept-package-agreements --silent 2>$null | Out-Null
    $ok = $LASTEXITCODE -eq 0
    if($ok){ Write-Ok "$name installed via winget" } else { Write-Warn2 "winget install failed for $name" }
    return $ok
}

function Install-Bun{
    if(Test-Command bun){ Write-Ok 'bun present'; return }
    if(-not (Install-Winget 'Oven-sh.Bun' 'bun')){
        Write-Info 'falling back to bun.sh/install.ps1'
        iex (irm bun.sh/install.ps1)
        $env:Path = "$env:USERPROFILE\.bun\bin;$env:Path"
    }
    if(Test-Command bun){ Write-Ok 'bun ready' } else { Write-Err 'bun install failed' }
}

function Install-Rust{
    if(Test-Command cargo){ Write-Ok 'rust/cargo present'; return }
    if(-not (Install-Winget 'Rustlang.Rustup' 'rustup')){
        Write-Info 'falling back to rustup-init.exe'
        $tmp = "$env:TEMP\rustup-init.exe"
        iwr 'https://win.rustup.rs/x86_64' -OutFile $tmp
        & $tmp -y
        $env:Path = "$env:USERPROFILE\.cargo\bin;$env:Path"
    }
    if(Test-Command cargo){ Write-Ok 'rust ready' } else { Write-Err 'rust install failed' }
}

function Install-Go{
    if(Test-Command go){ Write-Ok 'go present'; return }
    Install-Winget 'GoLang.Go' 'go' | Out-Null
    if(Test-Command go){ Write-Ok 'go ready (server-side agent builds enabled)' } else { Write-Warn2 'go not installed; server-side agent builds disabled (prebuilt agent still works)' }
}

function Install-Caddy{
    if(Test-Command caddy){ Write-Ok 'caddy present'; return }
    if(-not (Install-Winget 'caddyserver.caddy' 'caddy')){
        Write-Info 'fallback: download caddy release'
        $arch = if($env:PROCESSOR_ARCHITECTURE -match 'ARM'){ 'windows-arm64' } else { 'windows-amd64' }
        $tmp = "$env:TEMP\caddy.zip"
        iwr "https://github.com/caddyserver/caddy/releases/latest/download/caddy_2.8.4_$arch.zip" -OutFile $tmp
        Expand-Archive $tmp -DestinationPath "$env:LOCALAPPDATA\caddy" -Force
        $env:Path = "$env:LOCALAPPDATA\caddy;$env:Path"
    }
    if(Test-Command caddy){ Write-Ok 'caddy ready' } else { Write-Err 'caddy install failed (needed for -Mode domain)' }
}

function Install-Cloudflared{
    if(Test-Command cloudflared){ Write-Ok 'cloudflared present'; return }
    if(-not (Install-Winget 'Cloudflare.cloudflared' 'cloudflared')){
        Write-Info 'fallback: download cloudflared release'
        $arch = if($env:PROCESSOR_ARCHITECTURE -match 'ARM'){ 'cloudflared-windows-arm64.exe' } else { 'cloudflared-windows-amd64.exe' }
        $dir = "$env:LOCALAPPDATA\cloudflared"
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        iwr "https://github.com/cloudflare/cloudflared/releases/latest/download/$arch" -OutFile "$dir\cloudflared.exe"
        $env:Path = "$dir;$env:Path"
    }
    if(Test-Command cloudflared){ Write-Ok 'cloudflared ready' } else { Write-Err 'cloudflared install failed' }
}

function Install-Ngrok{
    if(Test-Command ngrok){ Write-Ok 'ngrok present' }
    elseif(Install-Winget 'ngrok.ngrok' 'ngrok'){ }
    else{
        Write-Info 'fallback: download ngrok'
        $dir = "$env:LOCALAPPDATA\ngrok"
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        iwr 'https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-windows-amd64.zip' -OutFile "$env:TEMP\ngrok.zip"
        Expand-Archive "$env:TEMP\ngrok.zip" -DestinationPath $dir -Force
        $env:Path = "$dir;$env:Path"
    }
    if(Test-Command ngrok){
        Write-Ok 'ngrok ready'
        if($NgrokToken){
            ngrok config add-authtoken $NgrokToken 2>$null
            Write-Ok 'ngrok authtoken set'
        }
    } else { Write-Err 'ngrok install failed' }
}

Install-Bun
if(-not $SkipDesktop -or $DesktopOnly){ Install-Rust }
if(-not $DesktopOnly){ Install-Go }   # optional but enables server-side agent builds
if($Mode -eq 'domain'){ Install-Caddy }
if($Mode -eq 'tunnel' -and $Tunnel -eq 'cloudflare'){ Install-Cloudflared }
if($Mode -eq 'tunnel' -and $Tunnel -eq 'ngrok'){ Install-Ngrok }

# ===================================================================
# 3. FIREWALL (inbound + outbound)
# ===================================================================
if(-not $DesktopOnly){
    Write-Step 'Firewall (inbound + outbound)'
    function Add-FwRule($name,$dir,$proto,$localPort){
        Remove-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue
        New-NetFirewallRule -DisplayName $name -Direction $dir -Action Allow `
            -Protocol $proto -LocalPort $localPort -Profile Any -Enabled True | Out-Null
        Write-Ok "$name ($dir $proto $($localPort -join ','))"
    }
    Add-FwRule 'Xhark-Server-Inbound'  'Inbound'  'TCP' $Port
    Add-FwRule 'Xhark-Server-Outbound' 'Outbound' 'TCP' $Port
    # TURN: signaling 3478 tcp+udp, relay range udp
    Add-FwRule 'Xhark-TURN-Signal-In'  'Inbound'  'UDP' 3478
    Add-FwRule 'Xhark-TURN-Signal-Out' 'Outbound' 'UDP' 3478
    Add-FwRule 'Xhark-TURN-Relay-In'   'Inbound'  'UDP' "$TurnMinPort-$TurnMaxPort"
    Add-FwRule 'Xhark-TURN-Relay-Out'  'Outbound' 'UDP' "$TurnMinPort-$TurnMaxPort"
    Write-Ok 'firewall rules applied (5173 + TURN 3478/relay range)'
}

if($DesktopOnly){
    Write-Step 'Desktop-only mode: skipping server/tunnel/agent config'
    # jump straight to desktop build
    $SkipServer = $true
} else { $SkipServer = $false }

# ===================================================================
# 4. SERVER ENV CONFIG
# ===================================================================
if(-not $SkipServer){
    Write-Step 'Server env config'
    New-Item -ItemType Directory -Force -Path $ServerData | Out-Null

    # build the env block we feed to the server process
    $serverEnv = @{}
    if($AdminUser){ $serverEnv['XHARK_USER'] = $AdminUser }
    if($AdminPass){ $serverEnv['XHARK_PASS'] = $AdminPass }
    $serverEnv['XHARK_ROOT'] = $ServerDir
    if($Mode -eq 'domain' -or $Mode -eq 'tunnel'){
        # reverse proxy / tunnel terminates TLS -> server runs plain HTTP behind it
        $serverEnv['XHARK_TLS_OFFLOAD'] = 'true'
        Write-Ok 'XHARK_TLS_OFFLOAD=true (TLS terminated by proxy/tunnel)'
    }
    if($pubIp){
        $serverEnv['XHARK_TURN_EXTERNAL_IP'] = $pubIp
        $serverEnv['XHARK_TURN_MIN_PORT']    = $TurnMinPort
        $serverEnv['XHARK_TURN_MAX_PORT']    = $TurnMaxPort
        # TURN host = the public-facing hostname the agent will reach
        $turnHost = switch($Mode){
            'domain' { $Domain }
            'tunnel' { '' }  # filled after tunnel starts
            default  { $lanIp }
        }
        if($turnHost){ $serverEnv['XHARK_TURN_HOST'] = $turnHost }
    }

    # persist a .env for reference / re-launch
    $envFile = Join-Path $ServerDir '.env'
    $envLines = $serverEnv.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }
    Set-Content -Path $envFile -Value $envLines -Encoding UTF8
    Write-Ok "wrote $envFile"
}

# ===================================================================
# 5. LAUNCH SERVER + SCRAPE SPKI PIN + READ TOKEN
# ===================================================================
if(-not $SkipServer){
    Write-Step 'Launch server (scrape SPKI pin + read agent token)'

    # kill any stale instance
    Get-Process xhark-server -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 500

    # Robust boot capture: OS-level file redirect (no event races, no buffering surprises)
    $BootLog = Join-Path $ServerData 'boot-capture.log'
    $BootErr = Join-Path $ServerData 'boot-capture.err'
    Remove-Item $BootLog,$BootErr -ErrorAction SilentlyContinue

    $srvProc = Start-Process $ServerExe -WorkingDirectory $ServerDir `
        -RedirectStandardOutput $BootLog -RedirectStandardError $BootErr `
        -PassThru -WindowStyle Hidden

    Write-Info "server PID $($srvProc.Id); polling boot log for SPKI + save.json..."

    $spki = $null
    $token = $null
    $deadline = (Get-Date).AddSeconds(30)
    while((Get-Date) -lt $deadline -and -not $srvProc.HasExited){
        Start-Sleep -Milliseconds 600
        # read whatever the server has written so far (file may not exist yet on first tick)
        $bootText = ''
        if(Test-Path $BootLog){ $bootText += Get-Content $BootLog -Raw -ErrorAction SilentlyContinue }
        if(Test-Path $BootErr){ $bootText += "`n" + (Get-Content $BootErr -Raw -ErrorAction SilentlyContinue) }
        if(-not $spki -and $bootText -match 'Active SPKI pin:\s*(sha256/[A-Za-z0-9+/=]+)'){
            $spki = $matches[1]
        }
        # Scrape token from stdout too -- servers often print it at boot like
        #   "Agent token: <64chars>" or "agentToken: <...>" or just a bare 40-64 char string
        if(-not $token -and $bootText){
            if($bootText -match '(?i)agent\s*token\s*[:=]\s*([A-Za-z0-9!@#$%^&*_+\-]{32,128})'){ $token = $matches[1] }
            elseif($bootText -match '"agentToken"\s*:\s*"([A-Za-z0-9!@#$%^&*_+\-]{32,128})"'){ $token = $matches[1] }
            elseif($bootText -match '(?i)token\s*[:=]\s*([A-Za-z0-9!@#$%^&*_+\-]{40,128})'){ $token = $matches[1] }
        }
        if(Test-Path $SaveJson){
            try {
                $save = Get-Content $SaveJson -Raw | ConvertFrom-Json
                # try every plausible path the token might live at
                if($save.auth -and $save.auth.agentToken){ $token = $save.auth.agentToken }
                elseif($save.authToken){ $token = $save.authToken }
                elseif($save.agentToken){ $token = $save.agentToken }
                elseif($save.token){ $token = $save.token }
                elseif($save.auth -and $save.auth.token){ $token = $save.auth.token }
                # some builds store the pin in save.json -- use it if stdout scrape missed it
                if(-not $spki){
                    $json = Get-Content $SaveJson -Raw
                    $pm = [regex]::Match($json, 'sha256/[A-Za-z0-9+/=]{20,}')
                    if($pm.Success){ $spki = $pm.Value }
                }
            } catch {}
        }
        if($spki -and $token){ break }
    }

    # Fallback: compute SPKI from the cert file on disk if scrape failed (local/dev modes)
    if(-not $spki -and ($Mode -eq 'local' -or $Mode -eq 'dev')){
        $certPath = Join-Path $ServerData 'certs\server.crt'
        if(-not (Test-Path $certPath)){ $certPath = Join-Path $ServerData 'server.crt' }
        if(-not (Test-Path $certPath)){ $certPath = Join-Path $ServerDir 'certs\server.crt' }
        if(Test-Path $certPath){
            try {
                $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($certPath)
                $sha = [System.Security.Cryptography.SHA256]::Create()
                $computedPin = $null
                # try openssl first (true SPKI), then .NET public key value
                if(Get-Command openssl -ErrorAction SilentlyContinue){
                    try {
                        $pub = & openssl x509 -in $certPath -pubkey -noout 2>$null
                        $derBytes = $pub | & openssl pkey -pubin -outform DER 2>$null
                        if($derBytes){
                            $h = $sha.ComputeHash([byte[]]$derBytes)
                            $computedPin = "sha256/" + [Convert]::ToBase64String($h)
                        }
                    } catch {}
                }
                if(-not $computedPin){
                    try {
                        $kv = $cert.PublicKey.EncodedKeyValue.RawData
                        $h = $sha.ComputeHash($kv)
                        $computedPin = "sha256/" + [Convert]::ToBase64String($h)
                    } catch {}
                }
                if($computedPin){ $spki = $computedPin; Write-Info "SPKI computed from cert file (stdout scrape missed it)" }
            } catch { Write-Warn2 "cert-based SPKI computation failed: $_" }
        }
    }

    # dump combined boot output to the canonical log path
    $finalLog = ''
    if(Test-Path $BootLog){ $finalLog += Get-Content $BootLog -Raw -ErrorAction SilentlyContinue }
    if(Test-Path $BootErr){ $finalLog += "`n---STDERR---`n" + (Get-Content $BootErr -Raw -ErrorAction SilentlyContinue) }
    Set-Content -Path $LogFile -Value $finalLog -Encoding UTF8

    if(-not $spki){ Write-Warn2 'SPKI pin not found (local/dev: cert may not be generated yet; tunnel/domain: none needed)' }
    else { Write-Ok "SPKI pin: $spki" }
    if(-not $token){
        Write-Warn2 'agent token not found yet -- this is common on first boot.'
        Write-Warn2 'The token is usually minted after your FIRST admin login, OR printed by the server.'
        Write-Warn2 "Check the server console window, or open the panel and read it from Purgatory/Settings."
        Write-Warn2 "Or run unblock.ps1 after logging in once -- it will extract it from save.json."
        Write-Warn2 "run-agent.bat will be written with a PLACEHOLDER token. Edit it after you have the real one."
        $token = $null   # signal downstream to write a placeholder, not garbage
    }
    else { Write-Ok "agent token: $($token.Substring(0,8))...$($token.Substring($token.Length-4))" }
    Write-Ok "server log: $LogFile"
}

# ===================================================================
# 6. TUNNEL / DOMAIN EXPOSURE
# ===================================================================
$publicUrl = $null
if($Mode -eq 'tunnel' -and -not $SkipServer){
    Write-Step "Tunnel ($Tunnel)"
    if($Tunnel -eq 'cloudflare'){
        # quick tunnel (trycloudflare) unless named-tunnel cred file given
        $tunnelProc = Start-Process cloudflared -ArgumentList "tunnel --url http://localhost:$Port --no-autoupdate" `
            -PassThru -WindowStyle Hidden -RedirectStandardOutput $TunnelLog -RedirectStandardError "$TunnelLog.err"
        Write-Info "cloudflared PID $($tunnelProc.Id); scraping public URL..."
        $deadline = (Get-Date).AddSeconds(25)
        while((Get-Date) -lt $deadline){
            Start-Sleep -Milliseconds 800
            $logText = if(Test-Path $TunnelLog){ Get-Content $TunnelLog -Raw -ErrorAction SilentlyContinue } else { '' }
            $errText = if(Test-Path "$TunnelLog.err"){ Get-Content "$TunnelLog.err" -Raw -ErrorAction SilentlyContinue } else { '' }
            $all = "$logText $errText"
            if($all -match 'https://[a-z0-9-]+\.trycloudflare\.com'){ $publicUrl = $matches[0]; break }
        }
        if($publicUrl){ Write-Ok "cloudflare tunnel: $publicUrl" }
        else { Write-Err 'cloudflare tunnel URL not found; check tunnel log' }
    }
    elseif($Tunnel -eq 'ngrok'){
        $tunnelProc = Start-Process ngrok -ArgumentList "http $Port --log=stdout" `
            -PassThru -WindowStyle Hidden -RedirectStandardOutput $TunnelLog -RedirectStandardError "$TunnelLog.err"
        Write-Info "ngrok PID $($tunnelProc.Id); scraping public URL from local API..."
        $deadline = (Get-Date).AddSeconds(20)
        while((Get-Date) -lt $deadline){
            Start-Sleep -Milliseconds 800
            try {
                $t = Invoke-RestMethod 'http://localhost:4040/api/tunnels' -TimeoutSec 3
                $pub = $t.tunnels | Where-Object { $_.proto -eq 'https' } | Select-Object -First 1
                if($pub){ $publicUrl = $pub.public_url; break }
            } catch {}
        }
        if($publicUrl){ Write-Ok "ngrok tunnel: $publicUrl" }
        else { Write-Err 'ngrok tunnel URL not found; check tunnel log (auth token set?)' }
    }
}
elseif($Mode -eq 'domain' -and -not $SkipServer){
    Write-Step "Domain ($Domain) via Caddy + Let's Encrypt"
    $caddyfile = Join-Path $ServerData 'Caddyfile'
    @"
$Domain {
    reverse_proxy localhost:$Port
    encode gzip
}
"@ | Set-Content -Path $caddyfile -Encoding UTF8
    Start-Process caddy -ArgumentList "run --config `"$caddyfile`"" -WindowStyle Hidden
    Write-Ok "Caddy started; cert will be issued on first request to https://$Domain"
    $publicUrl = "https://$Domain"
}

# ===================================================================
# 7. REWRITE run-agent.bat FOR THE CHOSEN MODE
# ===================================================================
if(-not $SkipServer){
    Write-Step "Configure agent (agent\run-agent.bat) for mode=$Mode"

    $agentServer = switch($Mode){
        'local'  { "wss://${lanIp}:$Port" }
        'tunnel' { if($publicUrl){ $publicUrl -replace '^https','wss' } else { "wss://localhost:$Port" } }
        'domain' { "wss://$($Domain):443" }
        'dev'    { "wss://127.0.0.1:$Port" }
    }

    # pin or skip-verify per mode
    $pinLine   = if($spki -and ($Mode -eq 'local' -or $Mode -eq 'dev')){ "set XHARK_TLS_SPKI_PINS=$spki" } else { 'REM (no pin needed: real TLS via proxy/tunnel)' }
    $skipLine  = if($Mode -eq 'tunnel' -or $Mode -eq 'domain'){ 'set XHARK_TLS_INSECURE_SKIP_VERIFY=true' } else { 'REM set XHARK_TLS_INSECURE_SKIP_VERIFY=true' }

    # graceful token handling: placeholder if not found yet
    if($token){
        $tokenLine = "set XHARK_AGENT_TOKEN=$token"
        $tokenEnv  = $token
        $tokenNote = ''
    } else {
        $tokenLine = 'REM *** PASTE YOUR AGENT TOKEN HERE ***'
        $tokenLine += "`r`nset XHARK_AGENT_TOKEN=PASTE_TOKEN_HERE"
        $tokenEnv  = 'PASTE_TOKEN_HERE'
        $tokenNote = "`r`nREM *** TOKEN NOT FOUND AT BOOT ***`r`nREM Get it from: the server console, OR the panel Purgatory/Settings page,`r`nREM OR server\data\save.json -> auth.agentToken. Then run unblock.ps1 to auto-fill.`r`nREM Or just edit this line manually."
    }

    $bat = @"
@echo off
REM ============================================================
REM  Xhark Agent - auto-configured by xhark-bootstrap.ps1
REM  Mode: $Mode
REM  Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
REM ============================================================
setlocal
$tokenNote

set XHARK_SERVER=$agentServer
$tokenLine
$pinLine
$skipLine

REM --- OPTIONAL behaviour ---
REM set XHARK_ENABLE_PERSISTENCE=true
REM set XHARK_CAPTURE_INTERVAL=2000

"%~dp0xhark-agent.exe"
endlocal
"@
    Set-Content -Path (Join-Path $AgentDir 'run-agent.bat') -Value $bat -Encoding ASCII
    Write-Ok "XHARK_SERVER = $agentServer"
    if($token){ Write-Ok "agent run-agent.bat rewritten (token embedded)" }
    else { Write-Warn2 "agent run-agent.bat written with PLACEHOLDER token -- see note in file" }
    Write-Ok "agent run-agent.bat rewritten"

    # also drop a one-line .env for the agent so operators can `set` it manually
    $agentEnv = @"
XHARK_SERVER=$agentServer
XHARK_AGENT_TOKEN=$tokenEnv
$(if($spki -and ($Mode -eq 'local' -or $Mode -eq 'dev')){"XHARK_TLS_SPKI_PINS=$spki"}elseif($Mode -match 'tunnel|domain'){"XHARK_TLS_INSECURE_SKIP_VERIFY=true"})
"@
    Set-Content -Path (Join-Path $AgentDir '.env') -Value $agentEnv -Encoding UTF8
}

# ===================================================================
# 8. DESKTOP BUILD (optional)
# ===================================================================
if(-not $SkipDesktop){
    Write-Step 'Desktop client (Tauri)'
    if(-not (Test-Path $DesktopDir)){
        Write-Warn2 'desktop\ folder not present; skipping'
    }
    else{
        Push-Location $DesktopDir
        try {
            Write-Info 'bun install'
            $rc = Run-Cmd 'bun' @('install') -WorkingDirectory $DesktopDir
            if($rc -ne 0){ Write-Warn2 "bun install exited $rc (continuing anyway -- lockfile may already be fine)" }

            Write-Info 'bun run vendor (Inter + Font Awesome)'
            $rc = Run-Cmd 'bun' @('run','vendor') -WorkingDirectory $DesktopDir
            if($rc -ne 0){ Write-Warn2 "bun run vendor exited $rc (fonts may be missing; UI will still build)" }

            Write-Info 'cargo tauri build (first run compiles Rust; slow)'
            if(Test-Command cargo){
                if(-not (Get-Command cargo-tauri -ErrorAction SilentlyContinue)){
                    Write-Info 'installing tauri-cli (one-time)'
                    Run-Cmd 'cargo' @('install','tauri-cli','--version','^2','--locked','--force') -WorkingDirectory $DesktopDir -SuppressOutput | Out-Null
                }
                $rc = Run-Cmd 'cargo' @('tauri','build') -WorkingDirectory $DesktopDir
                if($rc -ne 0){ Write-Warn2 "cargo tauri build exited $rc (see output above; desktop is OPTIONAL -- server still works)" }
                $bundle = Join-Path $DesktopDir 'src-tauri\target\release\bundle'
                if(Test-Path $bundle){
                    Write-Ok "desktop installers in: $bundle"
                    Get-ChildItem $bundle -Recurse -Include *.msi,*.exe,*.appimage,*.dmg | ForEach-Object { Write-Info "  $($_.FullName)" }
                } else { Write-Warn2 'build finished but no bundle dir found (desktop is optional; server still works)' }
            } else {
                Write-Warn2 'cargo not on PATH; run bootstrap again in a fresh shell or install rust manually'
            }
        } finally { Pop-Location }
    }
}

# ===================================================================
# 9. HEALTHCHECK
# ===================================================================
if(-not $SkipServer){
    Write-Step 'Healthcheck'
    $checkUrl = switch($Mode){
        'local'  { "https://${lanIp}:$Port" }
        'tunnel' { $publicUrl }
        'domain' { "https://$Domain" }
        'dev'    { "https://127.0.0.1:$Port" }
    }
    if($checkUrl){
        Write-Info "probing $checkUrl ..."
        try {
            # ignore self-signed for local/dev
            $code = 'TLS12'; [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]$code
            $resp = Invoke-WebRequest $checkUrl -TimeoutSec 10 -UseBasicParsing -SkipCertificateCheck -ErrorAction Stop
            Write-Ok "panel reachable (HTTP $($resp.StatusCode))"
        } catch {
            try {
                $resp = Invoke-WebRequest $checkUrl -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
                Write-Ok "panel reachable (HTTP $($resp.StatusCode))"
            } catch { Write-Warn2 "panel probe failed: $($_.Exception.Message)" }
        }
    }
}

# ===================================================================
# 10. SUMMARY
# ===================================================================
Write-Step 'XHARK READY'
Write-Host ''
Write-Host "  Mode            : $Mode" -ForegroundColor White
Write-Host "  Server panel    : $(if($Mode -eq 'tunnel'){$publicUrl}elseif($Mode -eq 'domain'){"https://$Domain"}else{"https://${lanIp}:$Port"})" -ForegroundColor White
if($spki){ Write-Host "  SPKI pin        : $spki" -ForegroundColor White }
if($token){ Write-Host "  Agent token     : $token" -ForegroundColor Green }
else {
    Write-Host "  Agent token     : NOT FOUND AT BOOT (see below)" -ForegroundColor Yellow
    Write-Host "                   Get it from: panel -> Purgatory/Settings," -ForegroundColor Yellow
    Write-Host "                   or server console, or server\data\save.json -> auth.agentToken" -ForegroundColor Yellow
    Write-Host "                   Then edit agent\run-agent.bat OR run unblock.ps1" -ForegroundColor Yellow
}
Write-Host "  Agent server URL: $agentServer" -ForegroundColor White
Write-Host "  Admin login     : $(if($AdminUser){$AdminUser}else{'admin'}) / $(if($AdminPass){'(set)'}else{'admin (change on first login)'})" -ForegroundColor White
Write-Host "  Server log      : $LogFile" -ForegroundColor White
if($Mode -eq 'tunnel'){ Write-Host "  Tunnel log      : $TunnelLog" -ForegroundColor White }
Write-Host ''
Write-Host '  Next:' -ForegroundColor Yellow
Write-Host '   1. Open the panel URL above, accept the cert warning (local mode), log in.' -ForegroundColor Yellow
Write-Host '   2. On first login you are forced to change the admin password.' -ForegroundColor Yellow
if(-not $token){
    Write-Host '   3. After logging in, copy the agent token from Purgatory/Settings.' -ForegroundColor Yellow
    Write-Host '      Edit agent\run-agent.bat (replace PASTE_TOKEN_HERE) OR run unblock.ps1.' -ForegroundColor Yellow
    Write-Host '   4. Copy agent\xhark-agent.exe + agent\run-agent.bat to the target box, run run-agent.bat.' -ForegroundColor Yellow
    Write-Host '   5. Approve the pending agent in the panel Purgatory/Enrollment page.' -ForegroundColor Yellow
} else {
    Write-Host '   3. Copy agent\xhark-agent.exe + agent\run-agent.bat to the target Windows box, run run-agent.bat.' -ForegroundColor Yellow
    Write-Host '   4. Approve the pending agent in the panel Purgatory/Enrollment page.' -ForegroundColor Yellow
}
Write-Host ''
Write-Host '  To stop:  Stop-Process xhark-server -Force' -ForegroundColor DarkGray
if($Mode -eq 'tunnel'){ Write-Host '  (tunnel process keeps running in background; Stop-Process cloudflared/ngrok to end it)' -ForegroundColor DarkGray }
Write-Host ''

# ---------- final pause so the window never auto-closes ----------
if(-not $Yes){
    Write-Host 'Press Enter to close this window...' -ForegroundColor Cyan
    Read-Host | Out-Null
}

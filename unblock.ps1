#Requires -Version 5.1
<#
.SYNOPSIS
    Instant unblock for a Xhark server that's already running but whose
    bootstrap hung at the "scrape SPKI pin" step.
.DESCRIPTION
    The server is alive (you saw "server PID xxxx") but the bootstrap's
    event-based stdout capture missed the SPKI line. This script:
      1. Reads the agent token from server\data\save.json (robust, multi-path).
      2. Gets the SPKI pin THREE ways and prints all candidates:
           a) scrape it from the server's own boot output (restart w/ file redirect)
           b) compute it from the cert file on disk
           c) search save.json for a stored pin field
      3. Rewrites agent\run-agent.bat with the working values.
      4. Leaves the server running and prints a clean summary.
.PARAMETER Mode
    local | tunnel | domain   (default: local)
.PARAMETER LanIp
    Override the auto-detected LAN IP for run-agent.bat.
.EXAMPLE
    .\unblock.ps1
    .\unblock.ps1 -Mode tunnel
#>
[CmdletBinding()]
param(
    [ValidateSet('local','tunnel','domain')]
    [string]$Mode = 'local',
    [string]$LanIp = ''
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
# Handle double-nested unzip (Xhark-Windows-Ready\Xhark-Windows-Ready\)
if(-not (Test-Path (Join-Path $ScriptRoot 'server\xhark-server.exe'))){
    $inner = Get-ChildItem $ScriptRoot -Directory | Where-Object { Test-Path (Join-Path $ScriptRoot "$($_.Name)\server\xhark-server.exe") } | Select-Object -First 1
    if($inner){ $ScriptRoot = Join-Path $ScriptRoot $inner.Name }
}
$ServerDir  = Join-Path $ScriptRoot 'server'
$AgentDir   = Join-Path $ScriptRoot 'agent'
$ServerExe  = Join-Path $ServerDir 'xhark-server.exe'
$ServerData = Join-Path $ServerDir 'data'
$SaveJson   = Join-Path $ServerData 'save.json'
$BootLog    = Join-Path $ServerData 'boot-capture.log'
$BootErr    = Join-Path $ServerData 'boot-capture.err'

function Write-Step($m){ Write-Host "`n=== $m ===" -ForegroundColor Cyan }
function Write-Ok($m){   Write-Host "  [OK]   $m" -ForegroundColor Green }
function Write-Warn2($m){Write-Host "  [WARN] $m" -ForegroundColor Yellow }
function Write-Err($m){  Write-Host "  [ERR]  $m" -ForegroundColor Red }
function Write-Info($m){ Write-Host "  ..    $m" -ForegroundColor DarkGray }

# ---------- self-elevate ----------
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$p=New-Object Security.Principal.WindowsPrincipal($id)
if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
    Write-Warn2 'Re-launching elevated...'
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Mode `"$Mode`" -LanIp `"$LanIp`""
    exit 0
}

Write-Step 'Xhark Unblock -- extract SPKI + token from running server'

if(-not (Test-Path $ServerExe)){ Write-Err "server not found at $ServerExe"; exit 1 }

# ---------- 1. TOKEN from save.json ----------
Write-Step 'Step 1/4 -- Read agent token from save.json'
$token = $null
$storedPin = $null
if(Test-Path $SaveJson){
    try {
        $save = Get-Content $SaveJson -Raw | ConvertFrom-Json
        # try common paths
        if($save.auth -and $save.auth.agentToken){ $token = $save.auth.agentToken }
        elseif($save.authToken){ $token = $save.authToken }
        elseif($save.agentToken){ $token = $save.agentToken }
        elseif($save.token){ $token = $save.token }
        # search for a stored SPKI pin
        if($save.auth -and $save.auth.spkiPin){ $storedPin = $save.auth.spkiPin }
        elseif($save.spkiPin){ $storedPin = $save.spkiPin }
        elseif($save.tls -and $save.tls.spkiPin){ $storedPin = $save.tls.spkiPin }
        # deep search: any string field that looks like sha256/...
        $json = Get-Content $SaveJson -Raw
        $m = [regex]::Match($json, 'sha256/[A-Za-z0-9+/=]{20,}')
        if($m.Success -and -not $storedPin){ $storedPin = $m.Value }
        # deep search: any long token-ish string if we still have no token
        if(-not $token){
            $m2 = [regex]::Matches($json, '"[^"]{32,128}"') | Where-Object { $_.Value -match '[A-Za-z0-9!@#$%^&*]' } | Select-Object -Last 1
            if($m2){ $token = ($m2.Value -replace '"','') }
        }
    } catch { Write-Err "save.json parse failed: $_" }
}
if($token){ Write-Ok "agent token: $($token.Substring(0,8))...$($token.Substring([Math]::Max(0,$token.Length-4)))" }
else { Write-Err 'token not found in save.json' }
if($storedPin){ Write-Ok "stored SPKI pin found in save.json: $storedPin" }

# ---------- 2. SPKI from cert file ----------
Write-Step 'Step 2/4 -- Compute SPKI pin from cert file on disk'
$certCandidates = @()
$certPaths = @(
    (Join-Path $ServerData 'certs\server.crt'),
    (Join-Path $ServerData 'server.crt'),
    (Join-Path $ServerDir 'certs\server.crt')
) | Where-Object { Test-Path $_ } | Select-Object -Unique

$computedPin = $null
if($certPaths){
    $certPath = $certPaths[0]
    Write-Info "using cert: $certPath"
    try {
        $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($certPath)
        $sha = [System.Security.Cryptography.SHA256]::Create()

        # Candidate A: SubjectPublicKeyInfo via EncodedKeyValue (key value -- may or may not be full SPKI)
        try {
            $kv = $cert.PublicKey.EncodedKeyValue.RawData
            $hA = $sha.ComputeHash($kv)
            $pinA = "sha256/" + [Convert]::ToBase64String($hA)
            $certCandidates += $pinA
            Write-Info "candidate A (public key value): $pinA"
        } catch {}

        # Candidate B: full cert DER hash (cert pin, not SPKI -- but some servers use this)
        try {
            $raw = $cert.RawData
            $hB = $sha.ComputeHash($raw)
            $pinB = "sha256/" + [Convert]::ToBase64String($hB)
            $certCandidates += $pinB
            Write-Info "candidate B (full cert hash):   $pinB"
        } catch {}

        # Candidate C: OpenSSL if present (ground truth for SPKI)
        if(Get-Command openssl -ErrorAction SilentlyContinue){
            try {
                $pub = & openssl x509 -in $certPath -pubkey -noout 2>$null
                $derBytes = $pub | & openssl pkey -pubin -outform DER 2>$null
                if($derBytes){
                    $hC = $sha.ComputeHash([byte[]]$derBytes)
                    $pinC = "sha256/" + [Convert]::ToBase64String($hC)
                    $certCandidates = @($pinC) + $certCandidates  # openssl SPKI is most likely correct -> first
                    Write-Info "candidate C (openssl SPKI):     $pinC"
                }
            } catch { Write-Warn2 "openssl SPKI extraction failed: $_" }
        }
        $computedPin = $certCandidates[0]
    } catch { Write-Err "cert load failed: $_" }
} else {
    Write-Warn2 'no cert file found yet (server may not have generated one)'
}

# ---------- 3. SPKI from server boot output (ground truth) ----------
Write-Step 'Step 3/4 -- Scrape SPKI from server boot output (restart w/ file redirect)'
$scrapedPin = $null
try {
    # stop any running instance so we can cleanly restart and capture boot
    Get-Process xhark-server -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 800
    Remove-Item $BootLog,$BootErr -ErrorAction SilentlyContinue

    # load any .env the bootstrap wrote
    $envVars = @{}
    $envFile = Join-Path $ServerDir '.env'
    if(Test-Path $envFile){
        Get-Content $envFile | ForEach-Object {
            if($_ -match '^([^=]+)=(.*)$'){ $envVars[$matches[1]] = $matches[2] }
        }
    }

    $srv = Start-Process $ServerExe -WorkingDirectory $ServerDir `
        -RedirectStandardOutput $BootLog -RedirectStandardError $BootErr `
        -PassThru -WindowStyle Hidden
    Write-Info "server (re)started, PID $($srv.Id); polling boot log for SPKI..."

    $deadline = (Get-Date).AddSeconds(20)
    while((Get-Date) -lt $deadline -and -not $srv.HasExited){
        Start-Sleep -Milliseconds 600
        $allText = ''
        if(Test-Path $BootLog){ $allText += Get-Content $BootLog -Raw -ErrorAction SilentlyContinue }
        if(Test-Path $BootErr){ $allText += "`n" + (Get-Content $BootErr -Raw -ErrorAction SilentlyContinue) }
        if($allText -match 'Active SPKI pin:\s*(sha256/[A-Za-z0-9+/=]+)'){
            $scrapedPin = $matches[1]
            break
        }
        # also re-check save.json for token if we didn't have it
        if(-not $token -and (Test-Path $SaveJson)){
            try {
                $j = Get-Content $SaveJson -Raw | ConvertFrom-Json
                if($j.auth -and $j.auth.agentToken){ $token = $j.auth.agentToken }
            } catch {}
        }
    }
    if($scrapedPin){ Write-Ok "scraped SPKI from boot output: $scrapedPin" }
    else { Write-Warn2 'SPKI line not found in boot output within 20s (server may use TLS offload, or output is buffered)' }
} catch { Write-Err "boot scrape failed: $_" }

# ---------- pick the best SPKI ----------
$spki = $scrapedPin
if(-not $spki -and $storedPin){ $spki = $storedPin }
if(-not $spki -and $computedPin){ $spki = $computedPin }

# ---------- 4. LAN IP ----------
if(-not $LanIp){
    $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
          Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' -and $_.PrefixOrigin -ne 'WellKnown' } |
          Select-Object -First 1
    if($ip){ $LanIp = $ip.IPAddress } else { $LanIp = '127.0.0.1' }
}

# ---------- 5. Rewrite run-agent.bat ----------
Write-Step 'Step 4/4 -- Rewrite agent\run-agent.bat'
if($token -and $spki){
    $agentServer = "wss://${LanIp}:5173"
    $bat = @"
@echo off
REM ============================================================
REM  Xhark Agent - configured by unblock.ps1
REM  Mode: $Mode   Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
REM ============================================================
setlocal
set XHARK_SERVER=$agentServer
set XHARK_AGENT_TOKEN=$token
set XHARK_TLS_SPKI_PINS=$spki
REM set XHARK_TLS_INSECURE_SKIP_VERIFY=true
REM set XHARK_ENABLE_PERSISTENCE=true
"%~dp0xhark-agent.exe"
endlocal
"@
    Set-Content -Path (Join-Path $AgentDir 'run-agent.bat') -Value $bat -Encoding ASCII
    Write-Ok "run-agent.bat rewritten"
    Write-Ok "XHARK_SERVER = $agentServer"

    $agentEnv = @"
XHARK_SERVER=$agentServer
XHARK_AGENT_TOKEN=$token
XHARK_TLS_SPKI_PINS=$spki
"@
    Set-Content -Path (Join-Path $AgentDir '.env') -Value $agentEnv -Encoding UTF8
} else {
    Write-Warn2 'missing token or SPKI -- run-agent.bat NOT rewritten. See candidates below.'
}

# ---------- SUMMARY ----------
Write-Step 'UNBLOCK RESULT'
Write-Host ''
Write-Host "  Server status   : $(if(Get-Process xhark-server -ErrorAction SilentlyContinue){'RUNNING'}else{'NOT RUNNING -- start it with server\start-server.bat'})" -ForegroundColor White
Write-Host "  LAN IP          : $LanIp" -ForegroundColor White
Write-Host "  Panel URL       : https://${LanIp}:5173" -ForegroundColor White
if($token){ Write-Host "  Agent token     : $token" -ForegroundColor Green }
else { Write-Host "  Agent token     : NOT FOUND -- open the panel, log in, copy from Purgatory/Settings" -ForegroundColor Red }
if($spki){ Write-Host "  SPKI pin (used) : $spki" -ForegroundColor Green }
Write-Host ''
if($certCandidates.Count -gt 1){
    Write-Host '  Other SPKI candidates (if the agent rejects the one above, try these):' -ForegroundColor Yellow
    $certCandidates | Select-Object -Unique | ForEach-Object { Write-Host "    $_" -ForegroundColor Yellow }
}
if($storedPin -and $storedPin -ne $spki){ Write-Host "  Stored pin in save.json: $storedPin" -ForegroundColor DarkGray }
Write-Host ''
Write-Host '  Next:' -ForegroundColor Cyan
Write-Host '   1. Open https://localhost:5173 (or the Panel URL above) in a browser, accept the cert warning.' -ForegroundColor Cyan
Write-Host '   2. Log in (admin / admin, change password if first login).' -ForegroundColor Cyan
Write-Host '   3. Copy agent\xhark-agent.exe + agent\run-agent.bat to the target Windows box, run run-agent.bat.' -ForegroundColor Cyan
Write-Host '   4. Approve the pending agent in the panel Purgatory page.' -ForegroundColor Cyan
Write-Host ''
if($BootLog -and (Test-Path $BootLog)){ Write-Host "  Boot log: $BootLog" -ForegroundColor DarkGray }
if($BootErr -and (Test-Path $BootErr)){ Write-Host "  Boot err: $BootErr" -ForegroundColor DarkGray }
Write-Host ''

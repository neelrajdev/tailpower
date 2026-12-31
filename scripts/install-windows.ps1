<#
.SYNOPSIS
  Installs TailPower on Windows 10/11 with auto-start at logon (hidden, no console window)
  and a Tailscale-only Windows Firewall rule.

.PARAMETER BinaryPath
  Path to tailpower-windows-amd64.exe (or tailpower.exe). Defaults to searching the parent dist folder or current folder.

.PARAMETER Port
  TCP port for TailPower (default: 9473).

.PARAMETER BindMode
  Bind mode passed to setup ("auto" binds strictly to Tailscale IPv4; "127.0.0.1" is for `tailscale serve`).
#>
param(
  [string]$BinaryPath = "",
  [int]$Port = 9473,
  [ValidateSet("smart", "tailscale_only")]
  [string]$NetworkMode = "smart",
  [string]$BindMode = ""
)

$ErrorActionPreference = "Stop"

if (-not $BindMode) {
  $BindMode = if ($NetworkMode -eq "tailscale_only") { "auto" } else { "smart" }
}

$InstallDir = Join-Path $env:LOCALAPPDATA "TailPower"
$TargetExe  = Join-Path $InstallDir "tailpower.exe"
$Launcher   = Join-Path $InstallDir "launch-hidden.vbs"
$ConfigPath = Join-Path $env:APPDATA "TailPower\config.json"
$TaskName   = "TailPower"

if (-not $BinaryPath) {
  $candidates = @(
    (Join-Path $PSScriptRoot "..\dist\tailpower-windows-amd64.exe"),
    (Join-Path $PSScriptRoot "..\tailpower.exe"),
    (Join-Path $PSScriptRoot "tailpower.exe")
  )
  foreach ($c in $candidates) {
    if (Test-Path $c) { $BinaryPath = (Resolve-Path $c).Path; break }
  }
}

if (-not $BinaryPath -or -not (Test-Path $BinaryPath)) {
  throw "Could not find tailpower-windows-amd64.exe. Pass -BinaryPath <path>."
}

Write-Host "==> Installing TailPower to $InstallDir" -ForegroundColor Cyan
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null

# Stop any running instance before replacing binary.
Get-Process -Name "tailpower" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 300
Copy-Item -Path $BinaryPath -Destination $TargetExe -Force

# First-time interactive PIN setup.
if (-not (Test-Path $ConfigPath)) {
  Write-Host "`n==> First-time setup: choose your PIN (mode: $NetworkMode)" -ForegroundColor Cyan
  & $TargetExe setup --config $ConfigPath --port $Port --network $NetworkMode --bind $BindMode
  if ($LASTEXITCODE -ne 0) { throw "tailpower setup failed." }
} else {
  Write-Host "==> Existing config found at $ConfigPath (keeping current PIN/settings)" -ForegroundColor Yellow
}

# Create a tiny VBScript wrapper so Task Scheduler launches tailpower.exe with zero flashing console window.
$vbsContent = @"
Set WshShell = CreateObject("WScript.Shell")
WshShell.Run """$TargetExe"" serve --wait-tailscale --config ""$ConfigPath""", 0, False
"@
Set-Content -Path $Launcher -Value $vbsContent -Encoding ASCII

# Register Scheduled Task running in user's interactive session so Lock, Sleep, Restart & Shutdown all work.
Write-Host "==> Registering Windows Task Scheduler auto-start ($TaskName)" -ForegroundColor Cyan
$Action    = New-ScheduledTaskAction -Execute "wscript.exe" -Argument "`"$Launcher`"" -WorkingDirectory $InstallDir
$Trigger   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$Settings  = New-ScheduledTaskSettingsSet `
  -AllowStartIfOnBatteries `
  -DontStopIfGoingOnBatteries `
  -StartWhenAvailable `
  -ExecutionTimeLimit (New-TimeSpan -Seconds 0) `
  -RestartCount 3 `
  -RestartInterval (New-TimeSpan -Minutes 1)

$Principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Settings $Settings -Principal $Principal -Force | Out-Null

# Configure Windows Firewall rule scoped strictly to Tailscale (+ private Wi-Fi/Hotspot in smart mode).
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$RuleName = "TailPower (Private Networks)"
$RemoteAddresses = if ($NetworkMode -eq "tailscale_only") {
  @("100.64.0.0/10", "fd7a:115c:a1e0::/48")
} else {
  @("100.64.0.0/10", "fd7a:115c:a1e0::/48", "192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12", "169.254.0.0/16")
}
if ($isAdmin) {
  Write-Host "==> Configuring Windows Firewall rule ($NetworkMode)" -ForegroundColor Cyan
  Get-NetFirewallRule -DisplayName "TailPower (Tailscale Only)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
  Get-NetFirewallRule -DisplayName $RuleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
  New-NetFirewallRule `
    -DisplayName $RuleName `
    -Direction Inbound `
    -Action Allow `
    -Protocol TCP `
    -LocalPort $Port `
    -RemoteAddress $RemoteAddresses `
    -Profile Any | Out-Null
} else {
  $addrList = $RemoteAddresses -join ","
  Write-Host "`n[Note] Not running as Administrator — skipped Windows Firewall rule." -ForegroundColor Yellow
  Write-Host "If your phone cannot connect over Tailscale / Wi-Fi / Hotspot, run this once in Admin PowerShell:" -ForegroundColor Yellow
  Write-Host "  New-NetFirewallRule -DisplayName `"$RuleName`" -Direction Inbound -Action Allow -Protocol TCP -LocalPort $Port -RemoteAddress $addrList -Profile Any"
}

Write-Host "`n==> Starting TailPower..." -ForegroundColor Cyan
Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 2
& $TargetExe info
Write-Host "`nDone! Save the Tailscale, Wi-Fi, or Hotspot URL on your phone — TailPower auto-switches between all 3." -ForegroundColor Green

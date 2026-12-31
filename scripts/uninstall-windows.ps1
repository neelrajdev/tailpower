param(
  [switch]$PurgeConfig
)

$ErrorActionPreference = "SilentlyContinue"
$TaskName   = "TailPower"
$RuleName   = "TailPower (Tailscale Only)"
$InstallDir = Join-Path $env:LOCALAPPDATA "TailPower"
$ConfigDir  = Join-Path $env:APPDATA "TailPower"

Write-Host "==> Stopping and removing scheduled task '$TaskName'" -ForegroundColor Cyan
Stop-ScheduledTask -TaskName $TaskName
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
Get-Process -Name "tailpower" | Stop-Process -Force

if (Test-Path $InstallDir) {
  Remove-Item -Recurse -Force $InstallDir
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
  Get-NetFirewallRule -DisplayName "TailPower (Private Networks)" | Remove-NetFirewallRule
  Get-NetFirewallRule -DisplayName $RuleName | Remove-NetFirewallRule
} else {
  Write-Host "[Note] Run as Administrator to also remove the TailPower firewall rule." -ForegroundColor Yellow
}

if ($PurgeConfig -and (Test-Path $ConfigDir)) {
  Remove-Item -Recurse -Force $ConfigDir
  Write-Host "==> Removed config directory $ConfigDir" -ForegroundColor Yellow
}

Write-Host "TailPower uninstalled." -ForegroundColor Green

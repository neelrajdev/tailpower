<#
.SYNOPSIS
  Inspects Windows network adapters, displays your Wake-on-LAN MAC & broadcast address,
  checks Fast Startup status, and enables Magic Packet wake (when run as Administrator).
#>

$ErrorActionPreference = "Continue"
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Host "=== TailPower Wake-on-LAN Helper ===" -ForegroundColor Cyan

$adapters = Get-NetAdapter | Where-Object { $_.Status -eq "Up" -and $_.HardwareInterface -eq $true -and $_.Name -notmatch "Tailscale" }
foreach ($a in $adapters) {
  $ipCfg = Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 | Select-Object -First 1
  $mac = ($a.MacAddress -replace "-", ":").ToUpper()
  Write-Host "`nAdapter : $($a.Name) ($($a.InterfaceDescription))"
  Write-Host "  MAC   : $mac"
  if ($ipCfg) {
    $bytes = [System.Net.IPAddress]::Parse($ipCfg.IPAddress).GetAddressBytes()
    $maskLen = [int]$ipCfg.PrefixLength
    $maskInt = [uint32]([uint64]0xFFFFFFFF -shl (32 - $maskLen) -band 0xFFFFFFFF)
    $ipInt = ([uint32]$bytes[0] -shl 24) -bor ([uint32]$bytes[1] -shl 16) -bor ([uint32]$bytes[2] -shl 8) -bor [uint32]$bytes[3]
    $bcastInt = $ipInt -bor (-bnot $maskInt -band 0xFFFFFFFF)
    $bcast = "{0}.{1}.{2}.{3}" -f (($bcastInt -shr 24) -band 255), (($bcastInt -shr 16) -band 255), (($bcastInt -shr 8) -band 255), ($bcastInt -band 255)
    Write-Host "  IP    : $($ipCfg.IPAddress)/$maskLen"
    Write-Host "  Bcast : $bcast"
    Write-Host "  Relay : tailpower wol --mac $mac --broadcast $bcast" -ForegroundColor Green
  }

  if ($isAdmin) {
    try {
      Enable-NetAdapterPowerManagement -Name $a.Name -WakeOnMagicPacket -ErrorAction SilentlyContinue
      Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword "*WakeOnMagicPacket" -RegistryValue 1 -ErrorAction SilentlyContinue
      Write-Host "  WoL   : Enabled Wake-on-Magic-Packet (if driver supports it)" -ForegroundColor Green
    } catch {
      Write-Host "  WoL   : Check Device Manager -> Power Management manually." -ForegroundColor Yellow
    }
  } else {
    Write-Host "  WoL   : Re-run as Administrator to auto-enable Magic Packet wake." -ForegroundColor Yellow
  }
}

# Fast Startup (HiberbootEnabled=1) can prevent WoL from S5 full shutdown on many laptops.
$hiber = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -ErrorAction SilentlyContinue
if ($hiber -and $hiber.HiberbootEnabled -eq 1) {
  Write-Host "`n[Tip] Windows Fast Startup is currently ENABLED." -ForegroundColor Yellow
  Write-Host "      Many Windows laptops ignore Wake-on-LAN after shutdown unless Fast Startup is turned off:"
  Write-Host "      Control Panel -> Power Options -> Choose what the power buttons do -> Uncheck 'Turn on fast startup'"
} else {
  Write-Host "`n[OK] Windows Fast Startup is disabled." -ForegroundColor Green
}

Write-Host "`nBIOS/UEFI reminder:"
Write-Host "  1. Enable 'Wake on LAN' / 'Power on by PCI-E' in BIOS/UEFI."
Write-Host "  2. If using Ethernet (recommended for WoL), keep AC power connected."
Write-Host "  3. Disable ErP/EuP Deep Sleep in BIOS if the LAN LED turns off completely when powered down."

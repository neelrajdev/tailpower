# TailPower v2.1 — Laptop Daemon + Dedicated Phone App

Simple, instant remote power control and Wake-on-LAN for your **Windows 10/11 laptop**, with **automatic 3-path failover** (**Tailscale → Same Wi-Fi → Phone Hotspot**), a **dedicated native Flutter phone app** (Android APK ready + iOS source), and a built-in **frosted-glass mobile PWA**.

## Dedicated Phone App (`mobile/` & `dist/tailpower-android.apk`)

Built natively in Flutter 3.50 (Android & iOS source) with zero browser CORS limits:
- **Real GPU-blurred frosted-glass remote**:
  - **Vertical Power Track**: swipe **DOWN → Power Off**, swipe **UP → Restart** (spring-back safety + native haptic feedback).
  - **Horizontal Sleep Track**: swipe **RIGHT → Sleep**.
  - **Lock Screen** one-tap button.
- **3-Path Auto-Failover**: probes **Tailscale → Same Wi-Fi → Phone Hotspot** in parallel with live latency badges (`ms`), switching automatically if any path drops.
- **QR Code Pairing**: run `tailpower pair` on your laptop and scan the terminal QR code (or paste the `tailpower://pair?d=...` link) to auto-fill all 3 URLs, Wake-on-LAN MAC/broadcast, and a signed token.
- **Direct Phone Wake-on-LAN**: sends 102-byte UDP magic packets **straight from your phone** over Wi-Fi (no Raspberry Pi relay needed at home!), plus optional remote **Relay** wake when away from home.
- **Remember PIN & Biometric Unlock**: stores credentials encrypted via Android Keystore / iOS Keychain (`flutter_secure_storage`) with fingerprint/face unlock (`local_auth`).
- **Android Home Screen Widget & Quick Settings Tiles**:
  - Add the **TailPower** widget (`Lock · Sleep · Off`) directly to your Android home screen.
  - Edit your Android notification shade Quick Settings to add **PC Lock**, **PC Sleep**, and **PC Off** tiles — all work in the background even when the app is closed!

### Install the Android APK

1. Download `tailpower-android.apk` from the [Latest Release](https://github.com/neelrajdev/tailpower/releases/latest) on your Android phone and tap it to install (allow "Install unknown apps" for your browser/file manager), or run `adb install tailpower-android.apk`.
2. On your laptop, run `tailpower pair` to display your QR code.
3. Open **TailPower** on your phone, tap **Scan Laptop QR Code to Pair**, and scan!
4. *(Optional)* Long-press your home screen → **Widgets → TailPower**, and pull down Quick Settings → **Edit** to add **PC Lock**, **PC Sleep**, and **PC Off**.

### Building for iPhone (iOS)

The complete iOS project is included in `mobile/ios/` (with camera, FaceID, and local-network permissions preconfigured in `Info.plist`). On a Mac with Xcode:
```bash
cd mobile
flutter build ios --release
```

---

## Pre-built Deliverables (`dist/`)

- `tailpower-android.apk` — Dedicated native Android app (frosted glass sliders, direct WoL, QR pairing, biometrics, Home Screen Widget, Quick Settings Tiles)
- `tailpower-windows-amd64.exe` — Windows 10/11 x64 laptop daemon
- `tailpower-windows-arm64.exe` — Windows on ARM laptop daemon
- `tailpower-linux-amd64` — Home Linux PC / server (Wake-on-LAN relay)
- `tailpower-linux-arm64` — Raspberry Pi / ARM SBC (Wake-on-LAN relay)

---

## Laptop Setup (Windows 10/11)

1. Run the installer in PowerShell:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1
   ```
   This installs `tailpower.exe` to `%LOCALAPPDATA%\TailPower\`, sets up hidden Task Scheduler auto-start in your interactive session (so Lock, Sleep, Restart, and Shutdown all work cleanly), and adds a Windows Firewall rule for **Tailscale + private Wi-Fi/Hotspot subnets only**.
2. Pair your phone app instantly:
   ```powershell
   %LOCALAPPDATA%\TailPower\tailpower.exe pair
   ```
3. Check all 3 detected phone URLs & WoL MAC anytime:
   ```powershell
   %LOCALAPPDATA%\TailPower\tailpower.exe info
   ```

> **Note**: In `Now` mode, immediate shutdown, restart, sleep, and lock fire after a `120ms` socket-flush window so the phone gets confirmation right before Windows powers down.

## Wake-on-LAN Setup

1. On Windows, run `powershell -ExecutionPolicy Bypass -File .\scripts\setup-wol-windows.ps1` to view your MAC/broadcast IP, enable Magic Packet wake, and check Windows Fast Startup (disabling Fast Startup helps S5 Wake-on-LAN work reliably).
2. **At home on the same Wi-Fi**: tap **Wake (Wi-Fi)** in the phone app — sends UDP magic packets directly from the phone!
3. **From anywhere away from home**: run `tailpower relay` on an always-on device on your home LAN (e.g., Raspberry Pi with `scripts/tailpower-relay.service`) and configure its Tailscale URL as the **WoL Relay URL** in the phone app.

## Building & Testing from Source

```bash
# Go daemon & pairing QR
go test -v -race ./...
GOOS=windows GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o dist/tailpower-windows-amd64.exe .

# Dedicated Flutter phone app
cd mobile
flutter analyze
flutter test
flutter build apk --release
```

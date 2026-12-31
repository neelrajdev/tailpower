package main

import (
	"bufio"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"os"
	"strings"
	"time"

	"tailpower/internal/auth"
	"tailpower/internal/config"
	"tailpower/internal/pair"
	"tailpower/internal/power"
	"tailpower/internal/server"
	"tailpower/internal/wol"
)

const version = "2.1.0"

func main() {
	if len(os.Args) < 2 {
		cmdServe(nil)
		return
	}

	switch os.Args[1] {
	case "serve":
		cmdServe(os.Args[2:])
	case "relay":
		cmdRelay(os.Args[2:])
	case "setup":
		cmdSetup(os.Args[2:])
	case "pair":
		cmdPair(os.Args[2:])
	case "wol":
		cmdWoL(os.Args[2:])
	case "info":
		cmdInfo()
	case "version", "-v", "--version":
		fmt.Printf("TailPower v%s\n", version)
	case "help", "-h", "--help":
		printUsage()
	default:
		if strings.HasPrefix(os.Args[1], "-") {
			cmdServe(os.Args[1:])
			return
		}
		fmt.Fprintf(os.Stderr, "Unknown command: %s\n\n", os.Args[1])
		printUsage()
		os.Exit(2)
	}
}

func printUsage() {
	fmt.Println(`TailPower — Instant remote laptop power control (Tailscale + Wi-Fi + Hotspot)

Usage:
  tailpower setup   [flags]   Create config, set PIN, and generate API token
  tailpower pair    [flags]   Show a QR code & pairing link for the TailPower phone app
  tailpower serve   [flags]   Run the laptop power daemon + mobile PWA
  tailpower relay   [flags]   Run in always-on Wake-on-LAN relay mode (Pi/Linux/PC)
  tailpower wol     [flags]   Send a one-shot Wake-on-LAN magic packet
  tailpower info              Show Tailscale, Wi-Fi, Hotspot URLs and WoL MAC info
  tailpower version           Show version

Examples:
  tailpower setup
  tailpower pair
  tailpower serve --wait-tailscale
  tailpower serve --network smart
  tailpower relay --config relay.json
  tailpower wol --mac AA:BB:CC:DD:EE:FF --broadcast 192.168.1.255`)
}

func cmdSetup(args []string) {
	fs := flag.NewFlagSet("setup", flag.ExitOnError)
	cfgPath := fs.String("config", config.DefaultPath(), "path to config JSON")
	pinFlag := fs.String("pin", "", "PIN or passphrase (4-64 chars); prompts if omitted")
	deviceName := fs.String("name", "", "friendly device name shown on phone")
	port := fs.Int("port", config.DefaultPort, "HTTP listening port")
	netMode := fs.String("network", config.NetworkModeSmart, "network mode: 'smart' (Tailscale + Wi-Fi + Hotspot) or 'tailscale_only'")
	bind := fs.String("bind", "", "bind IP ('smart' for all private interfaces, 'auto' for Tailscale IPv4, or explicit IP)")
	genToken := fs.Bool("token", true, "generate a Bearer API token for Shortcuts/automation")
	relayURL := fs.String("relay-url", "", "optional TailPower WoL relay URL (e.g. http://100.x.y.z:9473)")
	_ = fs.Parse(args)

	cfg, err := config.NewDefault()
	if err != nil {
		log.Fatalf("init config: %v", err)
	}
	if *deviceName != "" {
		cfg.DeviceName = strings.TrimSpace(*deviceName)
	}
	cfg.Port = *port
	if *netMode == config.NetworkModeTailscaleOnly {
		cfg.NetworkMode = config.NetworkModeTailscaleOnly
	} else {
		cfg.NetworkMode = config.NetworkModeSmart
	}
	if *bind != "" {
		cfg.BindAddr = *bind
	} else if cfg.NetworkMode == config.NetworkModeTailscaleOnly {
		cfg.BindAddr = "auto"
	} else {
		cfg.BindAddr = "smart"
	}
	cfg.RelayURL = strings.TrimRight(strings.TrimSpace(*relayURL), "/")

	pin := *pinFlag
	if pin == "" {
		pin = promptPIN()
	}
	hash, err := auth.HashPIN(pin)
	if err != nil {
		log.Fatalf("invalid PIN: %v", err)
	}
	cfg.PINHash = hash

	var plainToken string
	if *genToken {
		plainToken, err = config.RandomHex(24)
		if err != nil {
			log.Fatalf("generate API token: %v", err)
		}
		cfg.APITokenHash = auth.HashToken(plainToken)
	}

	if err := config.Save(*cfgPath, cfg); err != nil {
		log.Fatalf("save config: %v", err)
	}

	ep := config.DetectEndpoints(cfg)
	lan := config.DetectPrimaryLAN()

	fmt.Println("\nTailPower v" + version + " configured successfully!")
	fmt.Printf("  Config file  : %s\n", *cfgPath)
	fmt.Printf("  Device name  : %s\n", cfg.DeviceName)
	fmt.Printf("  Network mode : %s (port %d)\n", cfg.NetworkMode, cfg.Port)
	printEndpoints(ep)
	if lan.MAC != "" {
		fmt.Printf("  WoL MAC      : %s (broadcast %s)\n", lan.MAC, lan.Broadcast)
	}
	if plainToken != "" {
		fmt.Println("\nOptional API Bearer token (shown once — save for Apple Shortcuts / Tasker):")
		fmt.Printf("  %s\n", plainToken)
	}
	fmt.Println("\nNext step: run `tailpower serve` (or scripts/install-windows.ps1 for auto-start).")
}

func promptPIN() string {
	reader := bufio.NewReader(os.Stdin)
	for {
		fmt.Print("Set your TailPower PIN / passphrase (6+ chars recommended, min 4): ")
		line, err := reader.ReadString('\n')
		if err != nil {
			log.Fatalf("read PIN: %v", err)
		}
		pin := strings.TrimSpace(line)
		if err := auth.ValidatePIN(pin); err != nil {
			fmt.Printf("  Error: %v\n", err)
			continue
		}
		fmt.Print("Confirm PIN / passphrase: ")
		confirm, err := reader.ReadString('\n')
		if err != nil {
			log.Fatalf("read confirmation: %v", err)
		}
		if strings.TrimSpace(confirm) != pin {
			fmt.Println("  PINs did not match. Try again.")
			continue
		}
		return pin
	}
}

func cmdServe(args []string) {
	runServer(args, server.ModeLaptop)
}

func cmdRelay(args []string) {
	runServer(args, server.ModeRelay)
}

func runServer(args []string, mode string) {
	fs := flag.NewFlagSet(mode, flag.ExitOnError)
	cfgPath := fs.String("config", config.DefaultPath(), "path to config JSON")
	bindOverride := fs.String("bind", "", "override bind address (smart, auto, 0.0.0.0, 127.0.0.1, or IP)")
	portOverride := fs.Int("port", 0, "override listening port")
	netModeOverride := fs.String("network", "", "override network mode (smart or tailscale_only)")
	dryRun := fs.Bool("dry-run", false, "simulate power commands without turning off the machine")
	waitTS := fs.Bool("wait-tailscale", false, "wait briefly for Tailscale IPv4 interface at boot (when using bind=auto)")
	allowNonTS := fs.Bool("allow-non-tailscale", false, "alias for --network smart")
	_ = fs.Parse(args)

	cfg, err := config.Load(*cfgPath)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			log.Fatalf("config not found at %s — run `tailpower setup` first", *cfgPath)
		}
		log.Fatalf("load config: %v", err)
	}
	if *netModeOverride != "" {
		cfg.NetworkMode = *netModeOverride
	}
	if *allowNonTS {
		cfg.NetworkMode = config.NetworkModeSmart
	}
	if *bindOverride != "" {
		cfg.BindAddr = *bindOverride
	}
	if *portOverride > 0 {
		cfg.Port = *portOverride
	}
	if *dryRun {
		cfg.DryRun = true
	}

	bindHost := cfg.BindAddr
	if bindHost == "smart" {
		// Listen on all interfaces so Tailscale, Same Wi-Fi, AND Phone Hotspot work instantly;
		// the server middleware strictly rejects any public internet IP.
		bindHost = "0.0.0.0"
	} else if bindHost == "auto" {
		if cfg.NetworkMode == config.NetworkModeSmart {
			bindHost = "0.0.0.0"
		} else {
			tsIP, err := resolveTailscaleIP(*waitTS)
			if err != nil {
				log.Printf("[warn] %v; falling back to 127.0.0.1", err)
				bindHost = "127.0.0.1"
			} else {
				bindHost = tsIP
			}
		}
	}

	addr := net.JoinHostPort(bindHost, fmt.Sprintf("%d", cfg.Port))
	pc := power.NewController(cfg.DryRun, cfg.DefaultGraceSeconds, nil)
	srv, err := server.New(cfg, *cfgPath, mode, pc)
	if err != nil {
		log.Fatalf("create server: %v", err)
	}

	ep := config.DetectEndpoints(cfg)
	log.Printf("TailPower v%s (%s mode, network=%s) listening on http://%s", version, mode, cfg.NetworkMode, addr)
	if ep.Tailscale != "" {
		log.Printf("  Path 1 (Tailscale) : %s", ep.Tailscale)
	}
	if ep.WiFi != "" {
		log.Printf("  Path 2 (Same Wi-Fi): %s", ep.WiFi)
	}
	if ep.Hotspot != "" {
		log.Printf("  Path 3 (Hotspot)   : %s", ep.Hotspot)
	}
	if cfg.DryRun {
		log.Printf("DRY-RUN mode enabled: power actions will be simulated only")
	}
	if err := srv.ListenAndServe(addr); err != nil {
		log.Fatalf("server exited: %v", err)
	}
}

func resolveTailscaleIP(wait bool) (string, error) {
	ip, err := config.DetectTailscaleIP()
	if err == nil || !wait {
		return ip, err
	}
	log.Printf("Waiting for Tailscale interface to come online...")
	deadline := time.Now().Add(2 * time.Minute)
	for time.Now().Before(deadline) {
		time.Sleep(3 * time.Second)
		if ip, err = config.DetectTailscaleIP(); err == nil {
			return ip, nil
		}
	}
	return "", errors.New("timed out waiting for Tailscale IPv4 address")
}

func cmdPair(args []string) {
	fs := flag.NewFlagSet("pair", flag.ExitOnError)
	cfgPath := fs.String("config", config.DefaultPath(), "path to config JSON")
	days := fs.Int("days", 365, "token validity in days")
	_ = fs.Parse(args)

	cfg, err := config.Load(*cfgPath)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			log.Fatalf("config not found at %s — run `tailpower setup` first", *cfgPath)
		}
		log.Fatalf("load config: %v", err)
	}
	if *days <= 0 || *days > 1825 {
		*days = 365
	}
	sm, err := auth.NewSessionManager(cfg.SessionSecret, time.Duration(*days)*24*time.Hour)
	if err != nil {
		log.Fatalf("init session signer: %v", err)
	}
	tok, exp, err := sm.Issue()
	if err != nil {
		log.Fatalf("issue pairing token: %v", err)
	}
	ep := config.DetectEndpoints(cfg)
	lan := config.DetectPrimaryLAN()
	payload := pair.Payload{
		Version:   2,
		Name:      cfg.DeviceName,
		Tailscale: ep.Tailscale,
		WiFi:      ep.WiFi,
		Hotspot:   ep.Hotspot,
		Relay:     cfg.RelayURL,
		MAC:       lan.MAC,
		Broadcast: lan.Broadcast,
		Token:     tok,
	}
	uri, err := pair.EncodeURI(payload)
	if err != nil {
		log.Fatalf("encode pairing URI: %v", err)
	}
	fmt.Printf("\nTailPower Phone Pairing — %s\n", cfg.DeviceName)
	fmt.Printf("Valid until: %s\n\n", exp.Format("2006-01-02"))
	if qrStr, err := pair.RenderTerminalQR(uri); err == nil {
		fmt.Print(qrStr)
	} else {
		fmt.Printf("(Could not render terminal QR: %v)\n", err)
	}
	fmt.Println("\nOr paste this pairing link into the TailPower phone app:")
	fmt.Println(uri)
	fmt.Println("\nIncluded paths:")
	printEndpoints(ep)
	if lan.MAC != "" {
		fmt.Printf("  Direct WoL    : %s (%s)\n", lan.MAC, lan.Broadcast)
	}
}

func cmdWoL(args []string) {
	fs := flag.NewFlagSet("wol", flag.ExitOnError)
	mac := fs.String("mac", "", "target MAC address (e.g. AA:BB:CC:DD:EE:FF)")
	bcast := fs.String("broadcast", "255.255.255.255", "directed subnet broadcast IPv4")
	port := fs.Int("port", 9, "UDP port (typically 9 or 7)")
	_ = fs.Parse(args)

	if *mac == "" {
		log.Fatal("--mac is required (example: tailpower wol --mac AA:BB:CC:DD:EE:FF --broadcast 192.168.1.255)")
	}
	if err := wol.Send(*mac, *bcast, *port); err != nil {
		log.Fatalf("Wake-on-LAN failed: %v", err)
	}
	fmt.Printf("Magic packet sent to %s via %s:%d\n", strings.ToUpper(*mac), *bcast, *port)
}

func cmdInfo() {
	host, _ := os.Hostname()
	cfg, err := config.Load(config.DefaultPath())
	if err != nil {
		cfg = &config.Config{Port: config.DefaultPort, NetworkMode: config.NetworkModeSmart}
	}
	ep := config.DetectEndpoints(cfg)
	lan := config.DetectPrimaryLAN()

	fmt.Printf("TailPower v%s\n", version)
	fmt.Printf("  Hostname      : %s\n", host)
	fmt.Printf("  Network mode  : %s\n", cfg.NetworkMode)
	printEndpoints(ep)
	fmt.Printf("  LAN Interface : %s\n", lan.InterfaceName)
	fmt.Printf("  LAN MAC (WoL) : %s\n", lan.MAC)
	fmt.Printf("  LAN Broadcast : %s\n", lan.Broadcast)
	fmt.Printf("  Config path   : %s\n", config.DefaultPath())
}

func printEndpoints(ep config.ConnectionEndpoints) {
	if ep.Tailscale != "" {
		fmt.Printf("  1. Tailscale  : %s\n", ep.Tailscale)
	} else {
		fmt.Printf("  1. Tailscale  : not detected\n")
	}
	if ep.WiFi != "" {
		fmt.Printf("  2. Same Wi-Fi : %s\n", ep.WiFi)
	} else {
		fmt.Printf("  2. Same Wi-Fi : not detected\n")
	}
	if ep.Hotspot != "" {
		fmt.Printf("  3. Hotspot    : %s\n", ep.Hotspot)
	} else {
		fmt.Printf("  3. Hotspot    : connect laptop to phone hotspot to auto-detect\n")
	}
	if ep.Hostname != "" {
		fmt.Printf("  mDNS fallback : %s\n", ep.Hostname)
	}
}

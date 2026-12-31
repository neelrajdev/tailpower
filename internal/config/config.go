package config

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
)

const (
	DefaultPort            = 9473
	DefaultSessionTTLHours = 168 // 7 days for personal phone PWA convenience
	DefaultGraceSeconds    = 0   // Instant execution by default (120ms socket flush only)

	NetworkModeSmart         = "smart"          // Tailscale + Same Wi-Fi/LAN + Phone Hotspot
	NetworkModeTailscaleOnly = "tailscale_only" // Strictly Tailscale & loopback
)

var (
	tailscaleV4Prefix = netip.MustParsePrefix("100.64.0.0/10")
	tailscaleV6Prefix = netip.MustParsePrefix("fd7a:115c:a1e0::/48")

	privateV4Prefixes = []netip.Prefix{
		netip.MustParsePrefix("10.0.0.0/8"),
		netip.MustParsePrefix("172.16.0.0/12"),
		netip.MustParsePrefix("192.168.0.0/16"),
		netip.MustParsePrefix("169.254.0.0/16"),
	}
	privateV6Prefix = netip.MustParsePrefix("fc00::/7")
	linkLocalV6     = netip.MustParsePrefix("fe80::/10")

	// Well-known mobile hotspot subnets:
	// iOS Personal Hotspot (172.20.10.0/28), Android Wi-Fi Hotspot (192.168.43.0/24),
	// Windows Mobile Hotspot (192.168.137.0/24).
	hotspotPrefixes = []netip.Prefix{
		netip.MustParsePrefix("172.20.10.0/28"),
		netip.MustParsePrefix("192.168.43.0/24"),
		netip.MustParsePrefix("192.168.137.0/24"),
	}
)

// WoLTarget represents a Wake-on-LAN destination device.
type WoLTarget struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	MAC       string `json:"mac"`
	Broadcast string `json:"broadcast"`
	Port      int    `json:"port"`
	HostURL   string `json:"host_url,omitempty"`
}

// ConnectionEndpoints exposes discovered URLs for all 3 access methods.
type ConnectionEndpoints struct {
	Tailscale string `json:"tailscale,omitempty"`
	WiFi      string `json:"wifi,omitempty"`
	Hotspot   string `json:"hotspot,omitempty"`
	Hostname  string `json:"hostname,omitempty"`
}

// Config holds persisted runtime and security settings for TailPower.
type Config struct {
	DeviceName          string      `json:"device_name"`
	NetworkMode         string      `json:"network_mode"` // "smart" (default) or "tailscale_only"
	BindAddr            string      `json:"bind_addr"`    // "smart" (0.0.0.0 guarded), "auto" (Tailscale IP), or explicit IP
	Port                int         `json:"port"`
	AllowNonTailscale   bool        `json:"allow_non_tailscale"` // Legacy alias; treated as private-network smart mode
	TrustedProxy        bool        `json:"trusted_proxy"`
	PINHash             string      `json:"pin_hash"`
	APITokenHash        string      `json:"api_token_hash,omitempty"`
	SessionSecret       string      `json:"session_secret"`
	SessionTTLHours     int         `json:"session_ttl_hours"`
	DefaultGraceSeconds int         `json:"default_grace_seconds"`
	DryRun              bool        `json:"dry_run"`
	RelayURL            string      `json:"relay_url,omitempty"`
	WiFiURL             string      `json:"wifi_url,omitempty"`    // Optional manual override for Same Wi-Fi URL
	HotspotURL          string      `json:"hotspot_url,omitempty"` // Optional manual override for Phone Hotspot URL
	WoLTargets          []WoLTarget `json:"wol_targets,omitempty"`
}

// DefaultPath returns the OS-appropriate default config file path.
func DefaultPath() string {
	if runtime.GOOS == "windows" {
		if appData := os.Getenv("APPDATA"); appData != "" {
			return filepath.Join(appData, "TailPower", "config.json")
		}
	}
	if xdg := os.Getenv("XDG_CONFIG_HOME"); xdg != "" {
		return filepath.Join(xdg, "tailpower", "config.json")
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "tailpower.config.json"
	}
	return filepath.Join(home, ".config", "tailpower", "config.json")
}

// NewDefault returns a fresh Config populated with safe defaults and a random session secret.
func NewDefault() (*Config, error) {
	secret, err := RandomHex(32)
	if err != nil {
		return nil, fmt.Errorf("generate session secret: %w", err)
	}
	host, _ := os.Hostname()
	if host == "" {
		host = "My Laptop"
	}
	return &Config{
		DeviceName:          host,
		NetworkMode:         NetworkModeSmart,
		BindAddr:            "smart",
		Port:                DefaultPort,
		AllowNonTailscale:   false,
		TrustedProxy:        false,
		SessionSecret:       secret,
		SessionTTLHours:     DefaultSessionTTLHours,
		DefaultGraceSeconds: DefaultGraceSeconds,
		DryRun:              false,
		WoLTargets:          []WoLTarget{},
	}, nil
}

// RandomHex generates n random bytes encoded as lowercase hex.
func RandomHex(n int) (string, error) {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

// Load reads and validates a JSON configuration file.
func Load(path string) (*Config, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var cfg Config
	if err := json.Unmarshal(data, &cfg); err != nil {
		return nil, fmt.Errorf("parse config %s: %w", path, err)
	}
	if cfg.Port <= 0 || cfg.Port > 65535 {
		cfg.Port = DefaultPort
	}
	if cfg.NetworkMode == "" {
		if cfg.BindAddr == "auto" {
			cfg.NetworkMode = NetworkModeTailscaleOnly
		} else {
			cfg.NetworkMode = NetworkModeSmart
		}
	}
	if cfg.BindAddr == "" {
		if cfg.NetworkMode == NetworkModeTailscaleOnly {
			cfg.BindAddr = "auto"
		} else {
			cfg.BindAddr = "smart"
		}
	}
	if cfg.SessionTTLHours <= 0 {
		cfg.SessionTTLHours = DefaultSessionTTLHours
	}
	if cfg.DefaultGraceSeconds < 0 {
		cfg.DefaultGraceSeconds = 0
	}
	if cfg.DeviceName == "" {
		host, _ := os.Hostname()
		cfg.DeviceName = host
	}
	if cfg.SessionSecret == "" {
		return nil, errors.New("config missing session_secret; re-run `tailpower setup`")
	}
	for i := range cfg.WoLTargets {
		if cfg.WoLTargets[i].Port <= 0 {
			cfg.WoLTargets[i].Port = 9
		}
		if cfg.WoLTargets[i].Broadcast == "" {
			cfg.WoLTargets[i].Broadcast = "255.255.255.255"
		}
	}
	return &cfg, nil
}

// Save atomically writes config JSON with owner-only permissions.
func Save(path string, cfg *Config) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return fmt.Errorf("create config dir: %w", err)
	}
	data, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return fmt.Errorf("marshal config: %w", err)
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, append(data, '\n'), 0o600); err != nil {
		return fmt.Errorf("write config temp file: %w", err)
	}
	if err := os.Rename(tmp, path); err != nil {
		_ = os.Remove(tmp)
		return fmt.Errorf("replace config file: %w", err)
	}
	return nil
}

// IsTailscaleOrLoopback reports whether addr belongs to loopback or Tailscale IP ranges.
func IsTailscaleOrLoopback(addr netip.Addr) bool {
	addr = addr.Unmap()
	if !addr.IsValid() {
		return false
	}
	if addr.IsLoopback() {
		return true
	}
	if addr.Is4() {
		return tailscaleV4Prefix.Contains(addr)
	}
	if addr.Is6() {
		return tailscaleV6Prefix.Contains(addr)
	}
	return false
}

// IsAllowedClientIP checks whether addr is permitted under the active network mode.
// In "smart" mode, allows Tailscale, loopback, and private RFC1918 / link-local LAN/hotspot subnets
// while still blocking all public internet IP addresses.
func IsAllowedClientIP(addr netip.Addr, mode string) bool {
	addr = addr.Unmap()
	if !addr.IsValid() {
		return false
	}
	if IsTailscaleOrLoopback(addr) {
		return true
	}
	if mode == NetworkModeTailscaleOnly {
		return false
	}
	if addr.Is4() {
		for _, p := range privateV4Prefixes {
			if p.Contains(addr) {
				return true
			}
		}
		return false
	}
	if addr.Is6() {
		return privateV6Prefix.Contains(addr) || linkLocalV6.Contains(addr)
	}
	return false
}

// IsHotspotAddr reports whether addr belongs to common phone/OS tethering subnets.
func IsHotspotAddr(addr netip.Addr) bool {
	addr = addr.Unmap()
	if !addr.IsValid() || !addr.Is4() {
		return false
	}
	for _, p := range hotspotPrefixes {
		if p.Contains(addr) {
			return true
		}
	}
	return false
}

func isVirtualInterfaceName(lower string) bool {
	return strings.Contains(lower, "tailscale") ||
		strings.Contains(lower, "docker") ||
		strings.Contains(lower, "veth") ||
		strings.Contains(lower, "vbox") ||
		strings.Contains(lower, "vmware") ||
		strings.Contains(lower, "hyper-v") ||
		strings.Contains(lower, "wsl") ||
		strings.Contains(lower, "virbr") ||
		strings.Contains(lower, "br-")
}

// DetectTailscaleIP returns the first local Tailscale IPv4 address (100.64.0.0/10).
func DetectTailscaleIP() (string, error) {
	ifaces, err := net.Interfaces()
	if err == nil {
		var fallback string
		for _, iface := range ifaces {
			if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
				continue
			}
			addrs, err := iface.Addrs()
			if err != nil {
				continue
			}
			nameLower := strings.ToLower(iface.Name)
			isTSName := strings.Contains(nameLower, "tailscale") || strings.Contains(nameLower, "ts") || strings.Contains(nameLower, "utun")
			for _, a := range addrs {
				ip := extractIP(a)
				if ip == nil {
					continue
				}
				addr, ok := netip.AddrFromSlice(ip)
				if !ok {
					continue
				}
				addr = addr.Unmap()
				if addr.Is4() && tailscaleV4Prefix.Contains(addr) {
					if isTSName {
						return addr.String(), nil
					}
					if fallback == "" {
						fallback = addr.String()
					}
				}
			}
		}
		if fallback != "" {
			return fallback, nil
		}
	}

	out, err := exec.Command("tailscale", "ip", "-4").Output()
	if err == nil {
		for _, line := range strings.Split(strings.TrimSpace(string(out)), "\n") {
			line = strings.TrimSpace(line)
			if addr, parseErr := netip.ParseAddr(line); parseErr == nil && tailscaleV4Prefix.Contains(addr.Unmap()) {
				return addr.Unmap().String(), nil
			}
		}
	}

	return "", errors.New("no active Tailscale IPv4 address found")
}

// DetectEndpoints discovers URLs for Tailscale, Same Wi-Fi/LAN, and Phone Hotspot paths.
func DetectEndpoints(cfg *Config) ConnectionEndpoints {
	port := cfg.Port
	if port <= 0 {
		port = DefaultPort
	}
	host, _ := os.Hostname()
	ep := ConnectionEndpoints{}
	if host != "" {
		ep.Hostname = fmt.Sprintf("http://%s.local:%d", strings.ToLower(host), port)
	}

	if tsIP, err := DetectTailscaleIP(); err == nil && tsIP != "" {
		ep.Tailscale = fmt.Sprintf("http://%s:%d", tsIP, port)
	}

	ifaces, err := net.Interfaces()
	if err == nil {
		var wifiFallback string
		var hotspotFallback string
		for _, iface := range ifaces {
			if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
				continue
			}
			lower := strings.ToLower(iface.Name)
			if isVirtualInterfaceName(lower) {
				continue
			}
			addrs, err := iface.Addrs()
			if err != nil {
				continue
			}
			isHotspotName := strings.Contains(lower, "hotspot") ||
				strings.Contains(lower, "tether") ||
				strings.Contains(lower, "rndis") ||
				strings.Contains(lower, "usb") ||
				strings.Contains(lower, "bnep") ||
				strings.Contains(lower, "bluetooth")

			for _, a := range addrs {
				ip := extractIP(a)
				if ip == nil {
					continue
				}
				v4 := ip.To4()
				if v4 == nil || !v4.IsPrivate() {
					continue
				}
				addr, ok := netip.AddrFromSlice(v4)
				if !ok || tailscaleV4Prefix.Contains(addr) || addr.IsLinkLocalUnicast() {
					continue
				}
				urlStr := fmt.Sprintf("http://%s:%d", v4.String(), port)
				if IsHotspotAddr(addr) || isHotspotName {
					if ep.Hotspot == "" {
						ep.Hotspot = urlStr
					}
					continue
				}
				if strings.Contains(lower, "wi-fi") || strings.Contains(lower, "wifi") || strings.Contains(lower, "wlan") || strings.Contains(lower, "en0") {
					if ep.WiFi == "" {
						ep.WiFi = urlStr
					}
				} else if wifiFallback == "" {
					wifiFallback = urlStr
				} else if hotspotFallback == "" && urlStr != ep.WiFi && urlStr != wifiFallback {
					hotspotFallback = urlStr
				}
			}
		}
		if ep.WiFi == "" && wifiFallback != "" {
			ep.WiFi = wifiFallback
		}
		if ep.Hotspot == "" && hotspotFallback != "" {
			ep.Hotspot = hotspotFallback
		}
	}

	if cfg.WiFiURL != "" {
		ep.WiFi = strings.TrimRight(cfg.WiFiURL, "/")
	}
	if cfg.HotspotURL != "" {
		ep.Hotspot = strings.TrimRight(cfg.HotspotURL, "/")
	}
	return ep
}

// PrimaryLANInfo describes the machine's main non-Tailscale LAN interface for Wake-on-LAN.
type PrimaryLANInfo struct {
	InterfaceName string `json:"interface_name"`
	IP            string `json:"ip"`
	MAC           string `json:"mac"`
	Broadcast     string `json:"broadcast"`
}

// DetectPrimaryLAN returns the primary physical/private LAN interface MAC and broadcast IP.
func DetectPrimaryLAN() PrimaryLANInfo {
	ifaces, err := net.Interfaces()
	if err != nil {
		return PrimaryLANInfo{Broadcast: "255.255.255.255"}
	}
	var candidate PrimaryLANInfo
	for _, iface := range ifaces {
		if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		if len(iface.HardwareAddr) != 6 {
			continue
		}
		lower := strings.ToLower(iface.Name)
		if isVirtualInterfaceName(lower) {
			continue
		}
		addrs, err := iface.Addrs()
		if err != nil {
			continue
		}
		for _, a := range addrs {
			ipNet, ok := a.(*net.IPNet)
			if !ok || ipNet.IP == nil {
				continue
			}
			v4 := ipNet.IP.To4()
			if v4 == nil {
				continue
			}
			addr, ok := netip.AddrFromSlice(v4)
			if !ok || tailscaleV4Prefix.Contains(addr) || addr.IsLinkLocalUnicast() {
				continue
			}
			if !v4.IsPrivate() {
				continue
			}
			bcast := calcBroadcast(v4, ipNet.Mask)
			info := PrimaryLANInfo{
				InterfaceName: iface.Name,
				IP:            v4.String(),
				MAC:           strings.ToUpper(iface.HardwareAddr.String()),
				Broadcast:     bcast,
			}
			if strings.Contains(lower, "eth") || strings.Contains(lower, "en") || strings.Contains(lower, "ethernet") {
				return info
			}
			if candidate.MAC == "" {
				candidate = info
			}
		}
	}
	if candidate.Broadcast == "" {
		candidate.Broadcast = "255.255.255.255"
	}
	return candidate
}

func extractIP(a net.Addr) net.IP {
	switch v := a.(type) {
	case *net.IPNet:
		return v.IP
	case *net.IPAddr:
		return v.IP
	default:
		return nil
	}
}

func calcBroadcast(ip net.IP, mask net.IPMask) string {
	v4 := ip.To4()
	if v4 == nil || len(mask) != 4 {
		return "255.255.255.255"
	}
	b := make(net.IP, 4)
	for i := 0; i < 4; i++ {
		b[i] = v4[i] | ^mask[i]
	}
	return b.String()
}

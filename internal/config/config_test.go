package config

import (
	"net/netip"
	"path/filepath"
	"testing"
)

func TestIsTailscaleOrLoopback(t *testing.T) {
	cases := []struct {
		ip   string
		want bool
	}{
		{"127.0.0.1", true},
		{"::1", true},
		{"100.64.0.1", true},
		{"100.100.100.100", true},
		{"100.127.255.254", true},
		{"fd7a:115c:a1e0::1", true},
		{"100.63.255.255", false},
		{"100.128.0.1", false},
		{"192.168.1.50", false},
		{"10.0.0.5", false},
		{"8.8.8.8", false},
	}
	for _, tc := range cases {
		addr := netip.MustParseAddr(tc.ip)
		if got := IsTailscaleOrLoopback(addr); got != tc.want {
			t.Errorf("IsTailscaleOrLoopback(%s) = %v, want %v", tc.ip, got, tc.want)
		}
	}
}

func TestIsAllowedClientIPAndHotspot(t *testing.T) {
	cases := []struct {
		ip          string
		smartWant   bool
		tsOnlyWant  bool
		hotspotWant bool
	}{
		{"127.0.0.1", true, true, false},
		{"100.90.10.2", true, true, false},
		{"192.168.1.50", true, false, false},
		{"10.0.0.12", true, false, false},
		{"172.20.10.3", true, false, true},   // iPhone Personal Hotspot
		{"192.168.43.8", true, false, true},  // Android Hotspot
		{"192.168.137.4", true, false, true}, // Windows Hotspot
		{"8.8.8.8", false, false, false},
		{"203.0.113.10", false, false, false},
	}
	for _, tc := range cases {
		addr := netip.MustParseAddr(tc.ip)
		if got := IsAllowedClientIP(addr, NetworkModeSmart); got != tc.smartWant {
			t.Errorf("smart IsAllowedClientIP(%s) = %v, want %v", tc.ip, got, tc.smartWant)
		}
		if got := IsAllowedClientIP(addr, NetworkModeTailscaleOnly); got != tc.tsOnlyWant {
			t.Errorf("tailscale_only IsAllowedClientIP(%s) = %v, want %v", tc.ip, got, tc.tsOnlyWant)
		}
		if got := IsHotspotAddr(addr); got != tc.hotspotWant {
			t.Errorf("IsHotspotAddr(%s) = %v, want %v", tc.ip, got, tc.hotspotWant)
		}
	}
}

func TestSaveLoadRoundTrip(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "config.json")
	cfg, err := NewDefault()
	if err != nil {
		t.Fatalf("NewDefault: %v", err)
	}
	cfg.DeviceName = "Work Laptop"
	cfg.PINHash = "pbkdf2-sha256$120000$aa$bb"
	cfg.WiFiURL = "http://192.168.1.50:9473"
	cfg.HotspotURL = "http://172.20.10.3:9473"
	if err := Save(path, cfg); err != nil {
		t.Fatalf("Save: %v", err)
	}
	loaded, err := Load(path)
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	if loaded.DeviceName != "Work Laptop" || loaded.NetworkMode != NetworkModeSmart || loaded.HotspotURL != "http://172.20.10.3:9473" {
		t.Fatalf("mismatch after load: %+v", loaded)
	}
}

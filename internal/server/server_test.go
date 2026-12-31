package server

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"

	"tailpower/internal/auth"
	"tailpower/internal/config"
	"tailpower/internal/power"
)

func newTestServer(t *testing.T, netMode string) (*Server, string) {
	t.Helper()
	cfg, err := config.NewDefault()
	if err != nil {
		t.Fatalf("NewDefault: %v", err)
	}
	hash, err := auth.HashPIN("559922")
	if err != nil {
		t.Fatalf("HashPIN: %v", err)
	}
	cfg.DeviceName = "Test Laptop"
	cfg.NetworkMode = netMode
	cfg.PINHash = hash
	cfg.APITokenHash = auth.HashToken("tok_test_123")
	cfg.DryRun = true

	cfgPath := filepath.Join(t.TempDir(), "config.json")
	pc := power.NewController(true, 0, nil)
	srv, err := New(cfg, cfgPath, ModeLaptop, pc)
	if err != nil {
		t.Fatalf("server.New: %v", err)
	}
	return srv, "tok_test_123"
}

func TestSmartModeAllowsTailscaleWiFiHotspotAndBlocksPublicIP(t *testing.T) {
	srv, _ := newTestServer(t, config.NetworkModeSmart)
	for _, tc := range []struct {
		ip   string
		want int
	}{
		{"100.88.12.5:5555", http.StatusOK},
		{"192.168.1.44:5555", http.StatusOK},
		{"172.20.10.3:5555", http.StatusOK},
		{"203.0.113.10:5555", http.StatusForbidden},
	} {
		req := httptest.NewRequest(http.MethodGet, "/api/health", nil)
		req.RemoteAddr = tc.ip
		rec := httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, req)
		if rec.Code != tc.want {
			t.Errorf("ip=%s got %d, want %d", tc.ip, rec.Code, tc.want)
		}
	}
}

func TestTailscaleOnlyModeBlocksLAN(t *testing.T) {
	srv, _ := newTestServer(t, config.NetworkModeTailscaleOnly)
	req := httptest.NewRequest(http.MethodGet, "/api/health", nil)
	req.RemoteAddr = "192.168.1.44:5555"
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for LAN IP in tailscale_only mode, got %d", rec.Code)
	}
}

func TestSiblingOriginCORSAndCrossPathSessionToken(t *testing.T) {
	srv, _ := newTestServer(t, config.NetworkModeSmart)
	h := srv.Handler()

	// Login over Tailscale IP
	req := httptest.NewRequest(http.MethodPost, "/api/login", bytes.NewBufferString(`{"pin":"559922"}`))
	req.RemoteAddr = "100.88.12.5:4321"
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("login failed: %d %s", rec.Code, rec.Body.String())
	}
	var loginRes struct {
		SessionToken string `json:"session_token"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &loginRes); err != nil || loginRes.SessionToken == "" {
		t.Fatalf("expected session_token in login response: %v %s", err, rec.Body.String())
	}

	// Cross-origin call from Tailscale page to Same Wi-Fi IP using session_token
	req = httptest.NewRequest(http.MethodGet, "/api/status", nil)
	req.RemoteAddr = "192.168.1.25:4321"
	req.Header.Set("Origin", "http://100.88.12.5:9473")
	req.Header.Set("Sec-Fetch-Site", "cross-site")
	req.Header.Set("Authorization", "Bearer "+loginRes.SessionToken)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected cross-path status 200, got %d %s", rec.Code, rec.Body.String())
	}
	if rec.Header().Get("Access-Control-Allow-Origin") != "http://100.88.12.5:9473" {
		t.Fatalf("missing sibling CORS header: %q", rec.Header().Get("Access-Control-Allow-Origin"))
	}

	// Untrusted public Origin blocked
	req = httptest.NewRequest(http.MethodPost, "/api/power", bytes.NewBufferString(`{"action":"shutdown"}`))
	req.RemoteAddr = "192.168.1.25:4321"
	req.Header.Set("Origin", "https://evil.example")
	req.Header.Set("Sec-Fetch-Site", "cross-site")
	req.Header.Set("Authorization", "Bearer "+loginRes.SessionToken)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for untrusted origin, got %d", rec.Code)
	}
}

func TestScheduleCancelWoLAndNetworkSettings(t *testing.T) {
	srv, tok := newTestServer(t, config.NetworkModeSmart)
	h := srv.Handler()

	// Save custom Wi-Fi & Hotspot paths
	req := httptest.NewRequest(http.MethodPost, "/api/settings/network", bytes.NewBufferString(`{"wifi_url":"http://192.168.1.50:9473","hotspot_url":"http://172.20.10.3:9473","relay_url":""}`))
	req.RemoteAddr = "100.88.12.5:4321"
	req.Header.Set("Authorization", "Bearer "+tok)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("save network settings failed: %d %s", rec.Code, rec.Body.String())
	}

	// Schedule & cancel shutdown
	req = httptest.NewRequest(http.MethodPost, "/api/power", bytes.NewBufferString(`{"action":"shutdown","delay_seconds":600,"force":true}`))
	req.RemoteAddr = "172.20.10.3:4321"
	req.Header.Set("Authorization", "Bearer "+tok)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("schedule power over hotspot failed: %d %s", rec.Code, rec.Body.String())
	}

	req = httptest.NewRequest(http.MethodPost, "/api/power/cancel", bytes.NewBufferString(`{}`))
	req.RemoteAddr = "172.20.10.3:4321"
	req.Header.Set("Authorization", "Bearer "+tok)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("cancel failed: %d %s", rec.Code, rec.Body.String())
	}
}

package server

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"sync"
	"time"

	"tailpower/internal/auth"
	"tailpower/internal/config"
	"tailpower/internal/power"
	"tailpower/internal/sysinfo"
	"tailpower/internal/web"
	"tailpower/internal/wol"
)

// Mode distinguishes a full laptop control daemon from an always-on WoL relay.
const (
	ModeLaptop = "laptop"
	ModeRelay  = "relay"
)

// Server hosts the TailPower REST API and embedded mobile PWA.
type Server struct {
	mu         sync.RWMutex
	cfg        *config.Config
	cfgPath    string
	mode       string
	power      *power.Controller
	collector  *sysinfo.Collector
	sessions   *auth.SessionManager
	limiter    *auth.RateLimiter
	staticFS   fs.FS
	httpServer *http.Server
	handler    http.Handler
}

// New constructs a Server configured with multi-path network guards, auth, and embedded PWA assets.
func New(cfg *config.Config, cfgPath, mode string, pc *power.Controller) (*Server, error) {
	if mode != ModeRelay {
		mode = ModeLaptop
	}
	sessions, err := auth.NewSessionManager(cfg.SessionSecret, time.Duration(cfg.SessionTTLHours)*time.Hour)
	if err != nil {
		return nil, err
	}
	if pc == nil {
		pc = power.NewController(cfg.DryRun, cfg.DefaultGraceSeconds, nil)
	}
	staticFS, err := web.StaticFS()
	if err != nil {
		return nil, fmt.Errorf("load embedded web assets: %w", err)
	}
	s := &Server{
		cfg:       cfg,
		cfgPath:   cfgPath,
		mode:      mode,
		power:     pc,
		collector: sysinfo.NewCollector(),
		sessions:  sessions,
		limiter:   auth.NewRateLimiter(),
		staticFS:  staticFS,
	}
	s.handler = s.buildHandler()
	return s, nil
}

// Handler returns the root HTTP handler (useful for tests).
func (s *Server) Handler() http.Handler {
	return s.handler
}

func (s *Server) buildHandler() http.Handler {
	mux := http.NewServeMux()

	// Public routes (still restricted by network guard middleware)
	mux.HandleFunc("GET /api/health", s.handleHealth)
	mux.HandleFunc("GET /api/session", s.handleSession)
	mux.HandleFunc("POST /api/login", s.handleLogin)
	mux.HandleFunc("POST /api/logout", s.handleLogout)

	// Authenticated API routes
	mux.HandleFunc("GET /api/status", s.requireAuth(s.handleStatus))
	mux.HandleFunc("POST /api/power", s.requireAuth(s.handlePower))
	mux.HandleFunc("POST /api/power/cancel", s.requireAuth(s.handlePowerCancel))
	mux.HandleFunc("POST /api/settings/network", s.requireAuth(s.handleSaveNetworkSettings))
	mux.HandleFunc("GET /api/wol/targets", s.requireAuth(s.handleWoLList))
	mux.HandleFunc("POST /api/wol/wake", s.requireAuth(s.handleWoLWake))
	mux.HandleFunc("POST /api/wol/targets", s.requireAuth(s.handleWoLAdd))
	mux.HandleFunc("DELETE /api/wol/targets/{id}", s.requireAuth(s.handleWoLDelete))

	// Static PWA files
	fileServer := http.FileServer(http.FS(s.staticFS))
	mux.HandleFunc("GET /", func(w http.ResponseWriter, r *http.Request) {
		p := r.URL.Path
		if strings.HasPrefix(p, "/api/") {
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "not found"})
			return
		}
		if p == "/sw.js" {
			w.Header().Set("Cache-Control", "no-cache")
		} else if p == "/" || strings.HasSuffix(p, ".html") {
			w.Header().Set("Cache-Control", "no-store")
		} else {
			w.Header().Set("Cache-Control", "public, max-age=3600")
		}
		if p == "/manifest.json" {
			w.Header().Set("Content-Type", "application/manifest+json; charset=utf-8")
		}
		if p != "/" && !strings.Contains(p, ".") {
			r = r.Clone(r.Context())
			r.URL.Path = "/"
		}
		fileServer.ServeHTTP(w, r)
	})

	return s.securityHeaders(s.networkGuard(s.corsAndFetchGuard(mux)))
}

func (s *Server) securityHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		// Allow connect-src to http:/https: so the PWA can probe & fail over seamlessly
		// across Tailscale, Same Wi-Fi, and Phone Hotspot IPs while keeping scripts strictly self-only.
		h.Set("Content-Security-Policy", "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self' http: https:; manifest-src 'self'; worker-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'")
		h.Set("X-Frame-Options", "DENY")
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("Permissions-Policy", "camera=(), geolocation=(), microphone=()")
		h.Set("Cross-Origin-Resource-Policy", "same-origin")
		h.Set("Cross-Origin-Opener-Policy", "same-origin-allow-popups")
		if r.TLS != nil || strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https") {
			h.Set("Strict-Transport-Security", "max-age=300; includeSubDomains")
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) effectiveNetworkMode() string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if s.cfg.AllowNonTailscale || s.cfg.NetworkMode == "" {
		return config.NetworkModeSmart
	}
	return s.cfg.NetworkMode
}

func (s *Server) networkGuard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mode := s.effectiveNetworkMode()
		ip := s.clientIP(r)
		if !ip.IsValid() || !config.IsAllowedClientIP(ip, mode) {
			log.Printf("[security] blocked request from %s (mode=%s)", r.RemoteAddr, mode)
			msg := "access restricted to Tailscale, local Wi-Fi, or hotspot network"
			if mode == config.NetworkModeTailscaleOnly {
				msg = "access restricted to Tailscale network"
			}
			writeJSON(w, http.StatusForbidden, map[string]string{"error": msg})
			return
		}
		next.ServeHTTP(w, r)
	})
}

// isAllowedSiblingOrigin permits CORS between the user's own Tailscale, Wi-Fi,
// Hotspot, or .local origins while rejecting arbitrary public web origins.
func (s *Server) isAllowedSiblingOrigin(origin string) bool {
	u, err := url.Parse(origin)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return false
	}
	host := u.Hostname()
	if host == "localhost" || strings.HasSuffix(strings.ToLower(host), ".local") || strings.HasSuffix(strings.ToLower(host), ".ts.net") {
		return true
	}
	addr, err := netip.ParseAddr(host)
	if err != nil {
		return false
	}
	return config.IsAllowedClientIP(addr, s.effectiveNetworkMode())
}

func (s *Server) corsAndFetchGuard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Add("Vary", "Origin, Sec-Fetch-Dest, Sec-Fetch-Mode, Sec-Fetch-Site")

		origin := r.Header.Get("Origin")
		sameHost := false
		if origin != "" {
			if u, err := url.Parse(origin); err == nil && strings.EqualFold(u.Host, r.Host) {
				sameHost = true
			}
		}

		siblingAllowed := origin != "" && !sameHost && s.isAllowedSiblingOrigin(origin)
		if siblingAllowed {
			w.Header().Set("Access-Control-Allow-Origin", origin)
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
			w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
			w.Header().Set("Access-Control-Max-Age", "600")
		}

		if r.Method == http.MethodOptions {
			if origin != "" && !sameHost && !siblingAllowed {
				writeJSON(w, http.StatusForbidden, map[string]string{"error": "origin not allowed"})
				return
			}
			w.WriteHeader(http.StatusNoContent)
			return
		}

		// Block untrusted cross-site requests before auth.
		site := r.Header.Get("Sec-Fetch-Site")
		if site != "" && site != "same-origin" && site != "same-site" && site != "none" && !siblingAllowed {
			mode := r.Header.Get("Sec-Fetch-Mode")
			dest := r.Header.Get("Sec-Fetch-Dest")
			if !(site == "cross-site" && mode == "navigate" && r.Method == http.MethodGet && dest != "object" && dest != "embed") {
				writeJSON(w, http.StatusForbidden, map[string]string{"error": "cross-site request blocked"})
				return
			}
		}

		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			if origin != "" && !sameHost && !siblingAllowed {
				writeJSON(w, http.StatusForbidden, map[string]string{"error": "origin mismatch"})
				return
			}
		}

		next.ServeHTTP(w, r)
	})
}

func (s *Server) clientIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	remote, err := netip.ParseAddr(host)
	if err != nil {
		return netip.Addr{}
	}
	remote = remote.Unmap()

	s.mu.RLock()
	trustedProxy := s.cfg.TrustedProxy
	s.mu.RUnlock()

	if trustedProxy && remote.IsLoopback() {
		if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
			first := strings.TrimSpace(strings.Split(xff, ",")[0])
			if proxied, perr := netip.ParseAddr(first); perr == nil {
				return proxied.Unmap()
			}
		}
	}
	return remote
}

func (s *Server) isAuthenticated(r *http.Request) bool {
	if tok := auth.ReadCookie(r); tok != "" && s.sessions.Verify(tok) {
		return true
	}
	if hdr := r.Header.Get("Authorization"); strings.HasPrefix(strings.ToLower(hdr), "bearer ") {
		raw := strings.TrimSpace(hdr[7:])
		// Accept either a signed session token (for seamless Wi-Fi / Hotspot / Tailscale switching)
		// or the static automation Bearer API token.
		if s.sessions.Verify(raw) {
			return true
		}
		s.mu.RLock()
		tokenHash := s.cfg.APITokenHash
		s.mu.RUnlock()
		if auth.VerifyToken(raw, tokenHash) {
			return true
		}
	}
	return false
}

func (s *Server) requireAuth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !s.isAuthenticated(r) {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication required"})
			return
		}
		next(w, r)
	}
}

func (s *Server) snapshotEndpoints() config.ConnectionEndpoints {
	s.mu.RLock()
	cfgCopy := *s.cfg
	s.mu.RUnlock()
	return config.DetectEndpoints(&cfgCopy)
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	s.mu.RLock()
	name := s.cfg.DeviceName
	s.mu.RUnlock()
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":           true,
		"mode":         s.mode,
		"device_name":  name,
		"network_mode": s.effectiveNetworkMode(),
		"endpoints":    s.snapshotEndpoints(),
		"timestamp":    time.Now().UTC(),
	})
}

func (s *Server) handleSession(w http.ResponseWriter, r *http.Request) {
	s.mu.RLock()
	name := s.cfg.DeviceName
	relayURL := s.cfg.RelayURL
	pinConfigured := s.cfg.PINHash != ""
	s.mu.RUnlock()

	ep := s.snapshotEndpoints()
	tsIP, _ := config.DetectTailscaleIP()
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, map[string]any{
		"authenticated":  s.isAuthenticated(r),
		"pin_configured": pinConfigured,
		"mode":           s.mode,
		"device_name":    name,
		"network_mode":   s.effectiveNetworkMode(),
		"dry_run":        s.power.DryRun(),
		"tailscale_ip":   tsIP,
		"endpoints":      ep,
		"relay_url":      relayURL,
	})
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	key := s.clientIP(r).String()
	if allowed, wait := s.limiter.Allow(key); !allowed {
		sec := int(wait.Seconds()) + 1
		w.Header().Set("Retry-After", fmt.Sprintf("%d", sec))
		writeJSON(w, http.StatusTooManyRequests, map[string]any{
			"error":       fmt.Sprintf("too many attempts; retry in %ds", sec),
			"retry_after": sec,
		})
		return
	}

	var req struct {
		PIN string `json:"pin"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid request body"})
		return
	}

	s.mu.RLock()
	pinHash := s.cfg.PINHash
	s.mu.RUnlock()

	if pinHash == "" {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "PIN not configured; run `tailpower setup`"})
		return
	}

	if !auth.VerifyPIN(req.PIN, pinHash) {
		lockout := s.limiter.RecordFailure(key)
		msg := "incorrect PIN"
		if lockout > 0 {
			msg = fmt.Sprintf("incorrect PIN; locked for %ds", int(lockout.Seconds()))
		}
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": msg})
		return
	}

	s.limiter.RecordSuccess(key)
	token, exp, err := s.sessions.Issue()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to create session"})
		return
	}
	s.sessions.SetCookie(w, r, token, exp)
	// Return session_token so the PWA can reuse it seamlessly when failing over across Tailscale, Wi-Fi & Hotspot origins.
	writeJSON(w, http.StatusOK, map[string]any{
		"authenticated": true,
		"session_token": token,
		"expires_at":    exp,
		"endpoints":     s.snapshotEndpoints(),
	})
}

func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request) {
	s.sessions.ClearCookie(w, r)
	w.Header().Set("Clear-Site-Data", `"cookies", "storage", "cache"`)
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

type statusResponse struct {
	sysinfo.Snapshot
	NetworkMode string                     `json:"network_mode"`
	Endpoints   config.ConnectionEndpoints `json:"endpoints"`
}

func (s *Server) handleStatus(w http.ResponseWriter, r *http.Request) {
	s.mu.RLock()
	name := s.cfg.DeviceName
	relayURL := s.cfg.RelayURL
	s.mu.RUnlock()
	lastMsg, lastAt := s.power.LastEvent()
	snap := s.collector.Collect(name, s.mode, s.power.DryRun(), relayURL, s.power.Pending(), lastMsg, lastAt)
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, statusResponse{
		Snapshot:    snap,
		NetworkMode: s.effectiveNetworkMode(),
		Endpoints:   s.snapshotEndpoints(),
	})
}

func (s *Server) handleSaveNetworkSettings(w http.ResponseWriter, r *http.Request) {
	var req struct {
		WiFiURL    string `json:"wifi_url"`
		HotspotURL string `json:"hotspot_url"`
		RelayURL   string `json:"relay_url"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid request body"})
		return
	}
	for label, val := range map[string]string{
		"wifi_url":    req.WiFiURL,
		"hotspot_url": req.HotspotURL,
		"relay_url":   req.RelayURL,
	} {
		val = strings.TrimSpace(val)
		if val == "" {
			continue
		}
		u, err := url.Parse(val)
		if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": label + " must be a valid http:// or https:// URL"})
			return
		}
	}

	s.mu.Lock()
	s.cfg.WiFiURL = strings.TrimRight(strings.TrimSpace(req.WiFiURL), "/")
	s.cfg.HotspotURL = strings.TrimRight(strings.TrimSpace(req.HotspotURL), "/")
	s.cfg.RelayURL = strings.TrimRight(strings.TrimSpace(req.RelayURL), "/")
	var saveErr error
	if s.cfgPath != "" {
		saveErr = config.Save(s.cfgPath, s.cfg)
	}
	s.mu.Unlock()
	if saveErr != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed saving settings: " + saveErr.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":        true,
		"endpoints": s.snapshotEndpoints(),
	})
}

func (s *Server) handlePower(w http.ResponseWriter, r *http.Request) {
	if s.mode != ModeLaptop {
		writeJSON(w, http.StatusBadRequest, map[string]string{
			"error": "power actions are only available on the laptop daemon (this server is running in Wake-on-LAN relay mode)",
		})
		return
	}
	var req power.Request
	if err := decodeJSON(w, r, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid request body"})
		return
	}
	if _, err := power.ParseAction(string(req.Action)); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}

	pending, msg, err := s.power.Apply(req)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"message":        msg,
		"pending_action": pending,
		"dry_run":        s.power.DryRun(),
	})
	if fl, ok := w.(http.Flusher); ok {
		fl.Flush()
	}
}

func (s *Server) handlePowerCancel(w http.ResponseWriter, r *http.Request) {
	cancelled, msg, err := s.power.Cancel()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":        true,
		"cancelled": cancelled,
		"message":   msg,
	})
}

type wolTargetView struct {
	config.WoLTarget
	Online bool `json:"online"`
}

func (s *Server) handleWoLList(w http.ResponseWriter, r *http.Request) {
	s.mu.RLock()
	targets := append([]config.WoLTarget(nil), s.cfg.WoLTargets...)
	s.mu.RUnlock()

	views := make([]wolTargetView, len(targets))
	var wg sync.WaitGroup
	for i, t := range targets {
		views[i] = wolTargetView{WoLTarget: t}
		if t.HostURL != "" {
			wg.Add(1)
			go func(idx int, hostURL string) {
				defer wg.Done()
				views[idx].Online = wol.ProbeHealth(r.Context(), hostURL, 900*time.Millisecond)
			}(i, t.HostURL)
		}
	}
	wg.Wait()

	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, map[string]any{
		"targets":  views,
		"self_lan": config.DetectPrimaryLAN(),
	})
}

func (s *Server) handleWoLWake(w http.ResponseWriter, r *http.Request) {
	var req struct {
		TargetID  string `json:"target_id"`
		MAC       string `json:"mac"`
		Broadcast string `json:"broadcast"`
		Port      int    `json:"port"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid request body"})
		return
	}

	mac := req.MAC
	bcast := req.Broadcast
	port := req.Port
	targetName := mac

	if req.TargetID != "" {
		s.mu.RLock()
		found := false
		for _, t := range s.cfg.WoLTargets {
			if t.ID == req.TargetID {
				mac = t.MAC
				bcast = t.Broadcast
				port = t.Port
				targetName = t.Name
				found = true
				break
			}
		}
		s.mu.RUnlock()
		if !found {
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "Wake-on-LAN target not found"})
			return
		}
	}

	if err := wol.Send(mac, bcast, port); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"message": fmt.Sprintf("Magic packet sent to %s (%s)", targetName, strings.ToUpper(mac)),
	})
}

func (s *Server) handleWoLAdd(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name      string `json:"name"`
		MAC       string `json:"mac"`
		Broadcast string `json:"broadcast"`
		Port      int    `json:"port"`
		HostURL   string `json:"host_url"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid request body"})
		return
	}
	req.Name = strings.TrimSpace(req.Name)
	if req.Name == "" || len(req.Name) > 60 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "device name must be 1-60 characters"})
		return
	}
	hw, err := wol.ParseMAC(req.MAC)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	if req.Broadcast == "" {
		req.Broadcast = "255.255.255.255"
	} else if ip := net.ParseIP(strings.TrimSpace(req.Broadcast)); ip == nil || ip.To4() == nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "broadcast must be a valid IPv4 address"})
		return
	}
	if req.Port <= 0 || req.Port > 65535 {
		req.Port = 9
	}
	if req.HostURL != "" {
		u, err := url.Parse(strings.TrimSpace(req.HostURL))
		if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "host_url must be a valid http:// or https:// URL"})
			return
		}
		req.HostURL = strings.TrimRight(u.String(), "/")
	}

	b := make([]byte, 6)
	_, _ = rand.Read(b)
	target := config.WoLTarget{
		ID:        hex.EncodeToString(b),
		Name:      req.Name,
		MAC:       strings.ToUpper(hw.String()),
		Broadcast: strings.TrimSpace(req.Broadcast),
		Port:      req.Port,
		HostURL:   req.HostURL,
	}

	s.mu.Lock()
	if len(s.cfg.WoLTargets) >= 24 {
		s.mu.Unlock()
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "maximum of 24 saved WoL devices reached"})
		return
	}
	s.cfg.WoLTargets = append(s.cfg.WoLTargets, target)
	var saveErr error
	if s.cfgPath != "" {
		saveErr = config.Save(s.cfgPath, s.cfg)
	}
	s.mu.Unlock()

	if saveErr != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed saving config: " + saveErr.Error()})
		return
	}
	writeJSON(w, http.StatusCreated, target)
}

func (s *Server) handleWoLDelete(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.mu.Lock()
	idx := -1
	for i, t := range s.cfg.WoLTargets {
		if t.ID == id {
			idx = i
			break
		}
	}
	if idx == -1 {
		s.mu.Unlock()
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "target not found"})
		return
	}
	s.cfg.WoLTargets = append(s.cfg.WoLTargets[:idx], s.cfg.WoLTargets[idx+1:]...)
	var saveErr error
	if s.cfgPath != "" {
		saveErr = config.Save(s.cfgPath, s.cfg)
	}
	s.mu.Unlock()

	if saveErr != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed saving config: " + saveErr.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

// ListenAndServe starts the HTTP server on addr with sensible timeouts.
func (s *Server) ListenAndServe(addr string) error {
	s.httpServer = &http.Server{
		Addr:              addr,
		Handler:           s.handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
	return s.httpServer.ListenAndServe()
}

func decodeJSON(w http.ResponseWriter, r *http.Request, dst any) error {
	r.Body = http.MaxBytesReader(w, r.Body, 16*1024)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		return err
	}
	if err := dec.Decode(&struct{}{}); err != io.EOF {
		return errors.New("unexpected trailing JSON data")
	}
	return nil
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

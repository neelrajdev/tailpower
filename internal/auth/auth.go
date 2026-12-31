package auth

import (
	"crypto/hmac"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	SessionCookieName = "tailpower_session"
	pbkdf2Iterations  = 120000
	pbkdf2KeyLen      = 32
	saltLen           = 16
	maxAttemptsWindow = 5 * time.Minute
	maxFailedBefore   = 5
	maxTrackedClients = 1024
)

// ValidatePIN enforces minimum/maximum length for a PIN or passphrase.
func ValidatePIN(pin string) error {
	trimmed := strings.TrimSpace(pin)
	if len(trimmed) < 4 {
		return errors.New("PIN must be at least 4 characters")
	}
	if len(trimmed) > 64 {
		return errors.New("PIN must be 64 characters or fewer")
	}
	return nil
}

// HashPIN derives a salted PBKDF2-HMAC-SHA256 encoded string.
func HashPIN(pin string) (string, error) {
	if err := ValidatePIN(pin); err != nil {
		return "", err
	}
	salt := make([]byte, saltLen)
	if _, err := rand.Read(salt); err != nil {
		return "", err
	}
	dk, err := pbkdf2.Key(sha256.New, pin, salt, pbkdf2Iterations, pbkdf2KeyLen)
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("pbkdf2-sha256$%d$%s$%s",
		pbkdf2Iterations,
		hex.EncodeToString(salt),
		hex.EncodeToString(dk),
	), nil
}

// VerifyPIN checks a plaintext PIN against an encoded PBKDF2-HMAC-SHA256 hash.
func VerifyPIN(pin, encoded string) bool {
	parts := strings.Split(encoded, "$")
	if len(parts) != 4 || parts[0] != "pbkdf2-sha256" {
		return false
	}
	iters, err := strconv.Atoi(parts[1])
	if err != nil || iters < 10000 || iters > 2000000 {
		return false
	}
	salt, err := hex.DecodeString(parts[2])
	if err != nil || len(salt) == 0 {
		return false
	}
	want, err := hex.DecodeString(parts[3])
	if err != nil || len(want) == 0 {
		return false
	}
	got, err := pbkdf2.Key(sha256.New, pin, salt, iters, len(want))
	if err != nil {
		return false
	}
	return subtle.ConstantTimeCompare(got, want) == 1
}

// HashToken hashes a high-entropy bearer API token with SHA-256.
func HashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return "sha256$" + hex.EncodeToString(sum[:])
}

// VerifyToken checks a bearer token in constant time against its stored SHA-256 hash.
func VerifyToken(token, encoded string) bool {
	if token == "" || encoded == "" {
		return false
	}
	got := HashToken(token)
	return subtle.ConstantTimeCompare([]byte(got), []byte(encoded)) == 1
}

type sessionPayload struct {
	Exp int64  `json:"exp"`
	JTI string `json:"jti"`
}

// SessionManager issues and verifies HMAC-SHA256 signed session tokens.
type SessionManager struct {
	secret []byte
	ttl    time.Duration
}

// NewSessionManager creates a session manager using a hex-encoded secret.
func NewSessionManager(hexSecret string, ttl time.Duration) (*SessionManager, error) {
	secret, err := hex.DecodeString(hexSecret)
	if err != nil || len(secret) < 16 {
		return nil, errors.New("invalid session secret")
	}
	if ttl <= 0 {
		ttl = 24 * time.Hour
	}
	return &SessionManager{secret: secret, ttl: ttl}, nil
}

// Issue creates a signed session value and its expiration timestamp.
func (s *SessionManager) Issue() (string, time.Time, error) {
	nonce := make([]byte, 12)
	if _, err := rand.Read(nonce); err != nil {
		return "", time.Time{}, err
	}
	exp := time.Now().Add(s.ttl)
	payload, err := json.Marshal(sessionPayload{
		Exp: exp.Unix(),
		JTI: hex.EncodeToString(nonce),
	})
	if err != nil {
		return "", time.Time{}, err
	}
	encoded := base64.RawURLEncoding.EncodeToString(payload)
	sig := s.sign(encoded)
	return encoded + "." + sig, exp, nil
}

// Verify validates a session token signature and expiration.
func (s *SessionManager) Verify(token string) bool {
	encoded, sig, ok := strings.Cut(token, ".")
	if !ok || encoded == "" || sig == "" {
		return false
	}
	want := s.sign(encoded)
	if subtle.ConstantTimeCompare([]byte(sig), []byte(want)) != 1 {
		return false
	}
	raw, err := base64.RawURLEncoding.DecodeString(encoded)
	if err != nil {
		return false
	}
	var p sessionPayload
	if err := json.Unmarshal(raw, &p); err != nil {
		return false
	}
	return time.Now().Unix() < p.Exp
}

func (s *SessionManager) sign(data string) string {
	mac := hmac.New(sha256.New, s.secret)
	mac.Write([]byte(data))
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// SetCookie writes the session cookie with secure flags matching the request scheme.
func (s *SessionManager) SetCookie(w http.ResponseWriter, r *http.Request, token string, exp time.Time) {
	https := isHTTPSRequest(r)
	name := SessionCookieName
	if https {
		name = "__Host-" + SessionCookieName
	}
	http.SetCookie(w, &http.Cookie{
		Name:     name,
		Value:    token,
		Path:     "/",
		Expires:  exp,
		MaxAge:   int(time.Until(exp).Seconds()),
		HttpOnly: true,
		SameSite: http.SameSiteStrictMode,
		Secure:   https,
	})
}

// ReadCookie extracts the session token from either the __Host- or standard cookie.
func ReadCookie(r *http.Request) string {
	if c, err := r.Cookie("__Host-" + SessionCookieName); err == nil && c.Value != "" {
		return c.Value
	}
	if c, err := r.Cookie(SessionCookieName); err == nil && c.Value != "" {
		return c.Value
	}
	return ""
}

// ClearCookie removes both session cookie variants.
func (s *SessionManager) ClearCookie(w http.ResponseWriter, r *http.Request) {
	https := isHTTPSRequest(r)
	for _, name := range []string{SessionCookieName, "__Host-" + SessionCookieName} {
		http.SetCookie(w, &http.Cookie{
			Name:     name,
			Value:    "",
			Path:     "/",
			Expires:  time.Unix(0, 0),
			MaxAge:   -1,
			HttpOnly: true,
			SameSite: http.SameSiteStrictMode,
			Secure:   https || strings.HasPrefix(name, "__Host-"),
		})
	}
}

func isHTTPSRequest(r *http.Request) bool {
	if r.TLS != nil {
		return true
	}
	return strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https")
}

type clientState struct {
	failures    int
	firstFailed time.Time
	lockedUntil time.Time
}

// RateLimiter applies progressive cooldown lockouts on repeated bad PINs.
type RateLimiter struct {
	mu      sync.Mutex
	clients map[string]*clientState
	now     func() time.Time
}

// NewRateLimiter creates a thread-safe login attempt limiter.
func NewRateLimiter() *RateLimiter {
	return &RateLimiter{
		clients: make(map[string]*clientState),
		now:     time.Now,
	}
}

// Allow checks if a client key is currently permitted to attempt login.
// If blocked, returns false and the remaining lockout duration.
func (rl *RateLimiter) Allow(key string) (bool, time.Duration) {
	rl.mu.Lock()
	defer rl.mu.Unlock()
	now := rl.now()
	st, ok := rl.clients[key]
	if !ok {
		return true, 0
	}
	if now.Before(st.lockedUntil) {
		return false, time.Until(st.lockedUntil)
	}
	if now.Sub(st.firstFailed) > maxAttemptsWindow && st.lockedUntil.Before(now) {
		delete(rl.clients, key)
	}
	return true, 0
}

// RecordFailure increments failure count and locks out after threshold breaches.
func (rl *RateLimiter) RecordFailure(key string) time.Duration {
	rl.mu.Lock()
	defer rl.mu.Unlock()
	now := rl.now()
	if len(rl.clients) >= maxTrackedClients {
		for k, v := range rl.clients {
			if now.Sub(v.firstFailed) > maxAttemptsWindow && now.After(v.lockedUntil) {
				delete(rl.clients, k)
			}
		}
	}
	st, ok := rl.clients[key]
	if !ok || (now.Sub(st.firstFailed) > maxAttemptsWindow && now.After(st.lockedUntil)) {
		st = &clientState{firstFailed: now}
		rl.clients[key] = st
	}
	st.failures++
	if st.failures >= maxFailedBefore {
		extra := st.failures - maxFailedBefore
		backoff := 30 * time.Second
		for i := 0; i < extra && i < 6; i++ {
			backoff *= 2
		}
		if backoff > 15*time.Minute {
			backoff = 15 * time.Minute
		}
		st.lockedUntil = now.Add(backoff)
		return backoff
	}
	return 0
}

// RecordSuccess clears failure tracking for a client key.
func (rl *RateLimiter) RecordSuccess(key string) {
	rl.mu.Lock()
	defer rl.mu.Unlock()
	delete(rl.clients, key)
}

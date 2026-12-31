package auth

import (
	"testing"
	"time"
)

func TestHashAndVerifyPIN(t *testing.T) {
	hash, err := HashPIN("482910")
	if err != nil {
		t.Fatalf("HashPIN: %v", err)
	}
	if !VerifyPIN("482910", hash) {
		t.Fatal("expected correct PIN to verify")
	}
	if VerifyPIN("000000", hash) {
		t.Fatal("expected wrong PIN to fail")
	}
}

func TestValidatePIN(t *testing.T) {
	if err := ValidatePIN("123"); err == nil {
		t.Fatal("expected short PIN to fail")
	}
	if err := ValidatePIN("1234"); err != nil {
		t.Fatalf("expected 4-char PIN to pass: %v", err)
	}
}

func TestSessionManager(t *testing.T) {
	sm, err := NewSessionManager("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", time.Hour)
	if err != nil {
		t.Fatalf("NewSessionManager: %v", err)
	}
	tok, _, err := sm.Issue()
	if err != nil {
		t.Fatalf("Issue: %v", err)
	}
	if !sm.Verify(tok) {
		t.Fatal("expected issued token to verify")
	}
	if sm.Verify(tok + "x") {
		t.Fatal("expected tampered token to fail")
	}
}

func TestRateLimiterLockout(t *testing.T) {
	rl := NewRateLimiter()
	now := time.Now()
	rl.now = func() time.Time { return now }

	for i := 0; i < 4; i++ {
		if d := rl.RecordFailure("100.64.0.2"); d != 0 {
			t.Fatalf("unexpected early lockout on failure %d: %v", i+1, d)
		}
	}
	d := rl.RecordFailure("100.64.0.2")
	if d <= 0 {
		t.Fatal("expected lockout on 5th failure")
	}
	allowed, wait := rl.Allow("100.64.0.2")
	if allowed || wait <= 0 {
		t.Fatalf("expected client blocked, got allowed=%v wait=%v", allowed, wait)
	}
	rl.RecordSuccess("100.64.0.2")
	if ok, _ := rl.Allow("100.64.0.2"); !ok {
		t.Fatal("expected client cleared after success")
	}
}

func TestTokenHashVerify(t *testing.T) {
	h := HashToken("supersecret")
	if !VerifyToken("supersecret", h) {
		t.Fatal("expected matching token to verify")
	}
	if VerifyToken("wrong", h) {
		t.Fatal("expected mismatched token to fail")
	}
}

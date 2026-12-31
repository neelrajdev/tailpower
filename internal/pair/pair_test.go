package pair

import (
	"encoding/base64"
	"encoding/json"
	"strings"
	"testing"
)

func TestEncodeURIAndRenderQR(t *testing.T) {
	p := Payload{
		Version:   2,
		Name:      "Work Laptop",
		Tailscale: "http://100.88.1.2:9473",
		WiFi:      "http://192.168.1.40:9473",
		Hotspot:   "http://172.20.10.3:9473",
		MAC:       "AA:BB:CC:DD:EE:FF",
		Broadcast: "192.168.1.255",
		Token:     "abc.sig",
	}
	uri, err := EncodeURI(p)
	if err != nil {
		t.Fatalf("EncodeURI: %v", err)
	}
	rawEnc, ok := strings.CutPrefix(uri, "tailpower://pair?d=")
	if !ok {
		t.Fatalf("unexpected URI prefix: %s", uri)
	}
	raw, err := base64.RawURLEncoding.DecodeString(rawEnc)
	if err != nil {
		t.Fatalf("decode base64url: %v", err)
	}
	var got Payload
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	if got.Name != p.Name || got.Token != p.Token || got.Hotspot != p.Hotspot {
		t.Fatalf("payload mismatch: %+v vs %+v", got, p)
	}
	qrStr, err := RenderTerminalQR(uri)
	if err != nil || !strings.Contains(qrStr, "█") {
		t.Fatalf("unexpected QR render: err=%v len=%d", err, len(qrStr))
	}
}

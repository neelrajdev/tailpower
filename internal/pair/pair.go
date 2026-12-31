package pair

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"strings"

	"rsc.io/qr"
)

// Payload is the compact QR/deep-link pairing object consumed by the TailPower phone app.
type Payload struct {
	Version   int    `json:"v"`
	Name      string `json:"n"`
	Tailscale string `json:"t,omitempty"`
	WiFi      string `json:"w,omitempty"`
	Hotspot   string `json:"h,omitempty"`
	Relay     string `json:"r,omitempty"`
	MAC       string `json:"m,omitempty"`
	Broadcast string `json:"b,omitempty"`
	Token     string `json:"k"`
}

// EncodeURI encodes a Payload into a compact `tailpower://pair?d=<base64url>` string.
func EncodeURI(p Payload) (string, error) {
	if p.Version == 0 {
		p.Version = 2
	}
	raw, err := json.Marshal(p)
	if err != nil {
		return "", fmt.Errorf("marshal pairing payload: %w", err)
	}
	return "tailpower://pair?d=" + base64.RawURLEncoding.EncodeToString(raw), nil
}

// RenderTerminalQR renders text as a scannable QR code using Unicode half-blocks.
func RenderTerminalQR(text string) (string, error) {
	code, err := qr.Encode(text, qr.L)
	if err != nil {
		return "", err
	}
	size := code.Size
	const quiet = 2
	total := size + quiet*2
	isBlack := func(x, y int) bool {
		qx := x - quiet
		qy := y - quiet
		if qx < 0 || qy < 0 || qx >= size || qy >= size {
			return false
		}
		return code.Black(qx, qy)
	}

	var b strings.Builder
	// Render dark-on-light quiet zone using inverted blocks for reliable scanning in dark terminals.
	for y := 0; y < total; y += 2 {
		for x := 0; x < total; x++ {
			top := !isBlack(x, y)
			bottom := true
			if y+1 < total {
				bottom = !isBlack(x, y+1)
			}
			switch {
			case top && bottom:
				b.WriteRune('█')
			case top && !bottom:
				b.WriteRune('▀')
			case !top && bottom:
				b.WriteRune('▄')
			default:
				b.WriteRune(' ')
			}
		}
		b.WriteByte('\n')
	}
	return b.String(), nil
}

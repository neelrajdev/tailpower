package wol

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/http"
	"strings"
	"time"
)

// ParseMAC parses a 6-byte Ethernet MAC address accepting colons, hyphens, or dots.
func ParseMAC(raw string) (net.HardwareAddr, error) {
	s := strings.TrimSpace(raw)
	if s == "" {
		return nil, errors.New("MAC address is required")
	}
	hw, err := net.ParseMAC(s)
	if err != nil {
		return nil, fmt.Errorf("invalid MAC address %q: %w", raw, err)
	}
	if len(hw) != 6 {
		return nil, fmt.Errorf("expected 6-byte MAC address, got %d bytes", len(hw))
	}
	return hw, nil
}

// BuildMagicPacket constructs a standard 102-byte Wake-on-LAN magic packet.
func BuildMagicPacket(mac net.HardwareAddr) ([]byte, error) {
	if len(mac) != 6 {
		return nil, fmt.Errorf("expected 6-byte MAC address, got %d bytes", len(mac))
	}
	packet := make([]byte, 102)
	for i := 0; i < 6; i++ {
		packet[i] = 0xFF
	}
	for i := 0; i < 16; i++ {
		copy(packet[6+i*6:], mac)
	}
	return packet, nil
}

// Send broadcasts Wake-on-LAN magic packets (3x for UDP reliability).
func Send(macStr, broadcastAddr string, port int) error {
	mac, err := ParseMAC(macStr)
	if err != nil {
		return err
	}
	if broadcastAddr == "" {
		broadcastAddr = "255.255.255.255"
	}
	if port <= 0 || port > 65535 {
		port = 9
	}
	packet, err := BuildMagicPacket(mac)
	if err != nil {
		return err
	}

	dests := []string{fmt.Sprintf("%s:%d", broadcastAddr, port)}
	if broadcastAddr != "255.255.255.255" {
		dests = append(dests, fmt.Sprintf("255.255.255.255:%d", port))
	}

	var sent int
	var lastErr error
	for _, dest := range dests {
		addr, err := net.ResolveUDPAddr("udp4", dest)
		if err != nil {
			lastErr = err
			continue
		}
		conn, err := net.DialUDP("udp4", nil, addr)
		if err != nil {
			lastErr = err
			continue
		}
		for i := 0; i < 3; i++ {
			if _, werr := conn.Write(packet); werr != nil {
				lastErr = werr
			} else {
				sent++
			}
			time.Sleep(25 * time.Millisecond)
		}
		_ = conn.Close()
	}

	if sent == 0 {
		if lastErr != nil {
			return fmt.Errorf("failed sending magic packet: %w", lastErr)
		}
		return errors.New("failed sending magic packet")
	}
	return nil
}

// ProbeHealth checks whether a remote TailPower host URL responds to /api/health.
func ProbeHealth(ctx context.Context, hostURL string, timeout time.Duration) bool {
	if hostURL == "" {
		return false
	}
	url := strings.TrimRight(hostURL, "/") + "/api/health"
	reqCtx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, url, nil)
	if err != nil {
		return false
	}
	client := &http.Client{Timeout: timeout}
	resp, err := client.Do(req)
	if err != nil {
		return false
	}
	_ = resp.Body.Close()
	return resp.StatusCode == http.StatusOK
}

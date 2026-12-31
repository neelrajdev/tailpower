package wol

import (
	"bytes"
	"testing"
)

func TestBuildMagicPacket(t *testing.T) {
	mac, err := ParseMAC("AA:BB:CC:DD:EE:FF")
	if err != nil {
		t.Fatalf("ParseMAC: %v", err)
	}
	pkt, err := BuildMagicPacket(mac)
	if err != nil {
		t.Fatalf("BuildMagicPacket: %v", err)
	}
	if len(pkt) != 102 {
		t.Fatalf("expected 102 bytes, got %d", len(pkt))
	}
	if !bytes.Equal(pkt[:6], []byte{0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF}) {
		t.Fatalf("invalid sync stream: %x", pkt[:6])
	}
	for i := 0; i < 16; i++ {
		if !bytes.Equal(pkt[6+i*6:6+(i+1)*6], mac) {
			t.Fatalf("repetition %d mismatch", i)
		}
	}
}

func TestParseMACRejectsInvalid(t *testing.T) {
	if _, err := ParseMAC("not-a-mac"); err == nil {
		t.Fatal("expected error for invalid MAC")
	}
}

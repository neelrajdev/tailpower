package sysinfo

import (
	"runtime"
	"time"

	"tailpower/internal/config"
	"tailpower/internal/power"
)

// BatteryInfo describes laptop battery and AC power state.
type BatteryInfo struct {
	Present   bool   `json:"present"`
	Percent   int    `json:"percent"`
	Charging  bool   `json:"charging"`
	OnAC      bool   `json:"on_ac"`
	Status    string `json:"status"`
	TimeLeftM int    `json:"time_left_minutes,omitempty"`
}

// MemoryInfo describes physical RAM utilization.
type MemoryInfo struct {
	TotalMB uint64  `json:"total_mb"`
	UsedMB  uint64  `json:"used_mb"`
	AvailMB uint64  `json:"avail_mb"`
	Percent float64 `json:"percent"`
}

// Snapshot is the complete telemetry payload served to the phone PWA.
type Snapshot struct {
	Mode        string                 `json:"mode"` // "laptop" or "relay"
	DeviceName  string                 `json:"device_name"`
	Hostname    string                 `json:"hostname"`
	OS          string                 `json:"os"`
	Arch        string                 `json:"arch"`
	TailscaleIP string                 `json:"tailscale_ip"`
	LAN         config.PrimaryLANInfo  `json:"lan"`
	ActiveUser  string                 `json:"active_user"`
	UptimeSec   uint64                 `json:"uptime_seconds"`
	CPUPercent  float64                `json:"cpu_percent"`
	Memory      MemoryInfo             `json:"memory"`
	Battery     BatteryInfo            `json:"battery"`
	Pending     *power.ScheduledState  `json:"pending_action"`
	LastMessage string                 `json:"last_message,omitempty"`
	LastEventAt *time.Time             `json:"last_event_at,omitempty"`
	DryRun      bool                   `json:"dry_run"`
	RelayURL    string                 `json:"relay_url,omitempty"`
	Timestamp   time.Time              `json:"timestamp"`
}

// Collector samples OS telemetry safely from background requests.
type Collector struct {
	sampler platformSampler
}

// NewCollector creates a platform telemetry collector and primes CPU sampling.
func NewCollector() *Collector {
	return &Collector{sampler: newPlatformSampler()}
}

// Collect returns a fresh telemetry snapshot.
func (c *Collector) Collect(deviceName, mode string, dryRun bool, relayURL string, pending *power.ScheduledState, lastMsg string, lastAt time.Time) Snapshot {
	snap := c.sampler.sample()
	snap.Mode = mode
	snap.DeviceName = deviceName
	snap.OS = runtime.GOOS
	snap.Arch = runtime.GOARCH
	snap.DryRun = dryRun
	snap.RelayURL = relayURL
	snap.Pending = pending
	snap.LastMessage = lastMsg
	if !lastAt.IsZero() {
		t := lastAt
		snap.LastEventAt = &t
	}
	if tsIP, err := config.DetectTailscaleIP(); err == nil {
		snap.TailscaleIP = tsIP
	}
	snap.LAN = config.DetectPrimaryLAN()
	snap.Timestamp = time.Now()
	return snap
}

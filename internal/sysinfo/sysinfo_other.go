//go:build !windows

package sysinfo

import (
	"bufio"
	"math"
	"os"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
)

type platformSampler interface {
	sample() Snapshot
}

type unixSampler struct {
	mu        sync.Mutex
	hasPrev   bool
	prevTotal uint64
	prevIdle  uint64
	lastCPU   float64
}

func newPlatformSampler() platformSampler {
	s := &unixSampler{}
	_ = s.readCPU()
	return s
}

func (s *unixSampler) sample() Snapshot {
	host, _ := os.Hostname()
	active := "unknown"
	if u, err := user.Current(); err == nil && u.Username != "" {
		active = u.Username
	}
	return Snapshot{
		Hostname:   host,
		ActiveUser: active,
		UptimeSec:  readUnixUptime(),
		CPUPercent: s.readCPU(),
		Memory:     readUnixMemory(),
		Battery:    readUnixBattery(),
	}
}

func readUnixUptime() uint64 {
	data, err := os.ReadFile("/proc/uptime")
	if err != nil {
		return 0
	}
	fields := strings.Fields(string(data))
	if len(fields) == 0 {
		return 0
	}
	sec, err := strconv.ParseFloat(fields[0], 64)
	if err != nil || sec < 0 {
		return 0
	}
	return uint64(sec)
}

func (s *unixSampler) readCPU() float64 {
	f, err := os.Open("/proc/stat")
	if err != nil {
		return 0
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	if !sc.Scan() {
		return 0
	}
	fields := strings.Fields(sc.Text())
	if len(fields) < 5 || fields[0] != "cpu" {
		return 0
	}
	var total, idle uint64
	for i := 1; i < len(fields); i++ {
		v, err := strconv.ParseUint(fields[i], 10, 64)
		if err != nil {
			continue
		}
		total += v
		if i == 4 || i == 5 { // idle + iowait
			idle += v
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if !s.hasPrev {
		s.prevTotal = total
		s.prevIdle = idle
		s.hasPrev = true
		return 0
	}
	dTotal := total - s.prevTotal
	dIdle := idle - s.prevIdle
	s.prevTotal = total
	s.prevIdle = idle
	if dTotal == 0 {
		return s.lastCPU
	}
	busy := uint64(0)
	if dTotal > dIdle {
		busy = dTotal - dIdle
	}
	pct := math.Round((float64(busy)/float64(dTotal))*1000) / 10
	s.lastCPU = pct
	return pct
}

func readUnixMemory() MemoryInfo {
	f, err := os.Open("/proc/meminfo")
	if err != nil {
		return MemoryInfo{}
	}
	defer f.Close()
	var totalKB, availKB uint64
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := sc.Text()
		if strings.HasPrefix(line, "MemTotal:") {
			totalKB = parseKB(line)
		} else if strings.HasPrefix(line, "MemAvailable:") {
			availKB = parseKB(line)
		}
	}
	if totalKB == 0 {
		return MemoryInfo{}
	}
	totalMB := totalKB / 1024
	availMB := availKB / 1024
	usedMB := totalMB - availMB
	pct := math.Round((float64(totalKB-availKB)/float64(totalKB))*1000) / 10
	return MemoryInfo{
		TotalMB: totalMB,
		UsedMB:  usedMB,
		AvailMB: availMB,
		Percent: pct,
	}
}

func parseKB(line string) uint64 {
	fields := strings.Fields(line)
	if len(fields) < 2 {
		return 0
	}
	v, _ := strconv.ParseUint(fields[1], 10, 64)
	return v
}

func readUnixBattery() BatteryInfo {
	matches, _ := filepath.Glob("/sys/class/power_supply/BAT*")
	if len(matches) == 0 {
		return BatteryInfo{
			Present: false,
			OnAC:    true,
			Status:  "AC Power",
		}
	}
	dir := matches[0]
	capBytes, err := os.ReadFile(filepath.Join(dir, "capacity"))
	if err != nil {
		return BatteryInfo{Present: false, OnAC: true, Status: "AC Power"}
	}
	pct, _ := strconv.Atoi(strings.TrimSpace(string(capBytes)))
	statusBytes, _ := os.ReadFile(filepath.Join(dir, "status"))
	status := strings.TrimSpace(string(statusBytes))
	if status == "" {
		status = "Unknown"
	}
	charging := strings.EqualFold(status, "Charging")
	onAC := charging || strings.EqualFold(status, "Full")
	return BatteryInfo{
		Present:  true,
		Percent:  pct,
		Charging: charging,
		OnAC:     onAC,
		Status:   status,
	}
}

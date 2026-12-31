//go:build windows

package sysinfo

import (
	"math"
	"os"
	"os/user"
	"strings"
	"sync"
	"syscall"
	"unsafe"
)

var (
	modKernel32              = syscall.NewLazyDLL("kernel32.dll")
	procGetSystemPowerStatus = modKernel32.NewProc("GetSystemPowerStatus")
	procGlobalMemoryStatusEx = modKernel32.NewProc("GlobalMemoryStatusEx")
	procGetTickCount64       = modKernel32.NewProc("GetTickCount64")
	procGetSystemTimes       = modKernel32.NewProc("GetSystemTimes")
)

type systemPowerStatus struct {
	ACLineStatus        byte
	BatteryFlag         byte
	BatteryLifePercent  byte
	SystemStatusFlag    byte
	BatteryLifeTime     uint32
	BatteryFullLifeTime uint32
}

type memoryStatusEx struct {
	dwLength                uint32
	dwMemoryLoad            uint32
	ullTotalPhys            uint64
	ullAvailPhys            uint64
	ullTotalPageFile        uint64
	ullAvailPageFile        uint64
	ullTotalVirtual         uint64
	ullAvailVirtual         uint64
	ullAvailExtendedVirtual uint64
}

type fileTime struct {
	low  uint32
	high uint32
}

func (f fileTime) u64() uint64 {
	return uint64(f.high)<<32 | uint64(f.low)
}

type windowsSampler struct {
	mu          sync.Mutex
	hasPrev     bool
	prevIdle    uint64
	prevKernel  uint64
	prevUser    uint64
	lastCPUPct  float64
}

func newPlatformSampler() platformSampler {
	s := &windowsSampler{}
	_, _ = s.readCPU()
	return s
}

func (s *windowsSampler) sample() Snapshot {
	host, _ := os.Hostname()
	snap := Snapshot{
		Hostname:   host,
		ActiveUser: activeUserName(),
		UptimeSec:  readUptimeSec(),
		CPUPercent: s.readCPUPercent(),
		Memory:     readMemory(),
		Battery:    readBattery(),
	}
	return snap
}

func activeUserName() string {
	if u, err := user.Current(); err == nil && u.Username != "" {
		parts := strings.Split(u.Username, `\`)
		return parts[len(parts)-1]
	}
	if name := os.Getenv("USERNAME"); name != "" {
		return name
	}
	return "unknown"
}

func readUptimeSec() uint64 {
	r1, _, _ := procGetTickCount64.Call()
	return uint64(r1) / 1000
}

func (s *windowsSampler) readCPU() (float64, bool) {
	var idle, kernel, usr fileTime
	r1, _, _ := procGetSystemTimes.Call(
		uintptr(unsafe.Pointer(&idle)),
		uintptr(unsafe.Pointer(&kernel)),
		uintptr(unsafe.Pointer(&usr)),
	)
	if r1 == 0 {
		return 0, false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if !s.hasPrev {
		s.prevIdle = idle.u64()
		s.prevKernel = kernel.u64()
		s.prevUser = usr.u64()
		s.hasPrev = true
		return 0, true
	}
	dIdle := idle.u64() - s.prevIdle
	dKernel := kernel.u64() - s.prevKernel
	dUser := usr.u64() - s.prevUser
	s.prevIdle = idle.u64()
	s.prevKernel = kernel.u64()
	s.prevUser = usr.u64()

	total := dKernel + dUser
	if total == 0 {
		return s.lastCPUPct, true
	}
	busy := uint64(0)
	if total > dIdle {
		busy = total - dIdle
	}
	pct := math.Round((float64(busy)/float64(total))*1000) / 10
	if pct < 0 {
		pct = 0
	}
	if pct > 100 {
		pct = 100
	}
	s.lastCPUPct = pct
	return pct, true
}

func (s *windowsSampler) readCPUPercent() float64 {
	pct, _ := s.readCPU()
	return pct
}

func readMemory() MemoryInfo {
	var ms memoryStatusEx
	ms.dwLength = uint32(unsafe.Sizeof(ms))
	r1, _, _ := procGlobalMemoryStatusEx.Call(uintptr(unsafe.Pointer(&ms)))
	if r1 == 0 || ms.ullTotalPhys == 0 {
		return MemoryInfo{}
	}
	totalMB := ms.ullTotalPhys / (1024 * 1024)
	availMB := ms.ullAvailPhys / (1024 * 1024)
	usedMB := totalMB - availMB
	pct := math.Round((float64(ms.ullTotalPhys-ms.ullAvailPhys)/float64(ms.ullTotalPhys))*1000) / 10
	return MemoryInfo{
		TotalMB: totalMB,
		UsedMB:  usedMB,
		AvailMB: availMB,
		Percent: pct,
	}
}

func readBattery() BatteryInfo {
	var ps systemPowerStatus
	r1, _, _ := procGetSystemPowerStatus.Call(uintptr(unsafe.Pointer(&ps)))
	if r1 == 0 {
		return BatteryInfo{Status: "Unknown"}
	}
	onAC := ps.ACLineStatus == 1
	noBattery := ps.BatteryFlag == 128 || ps.BatteryFlag == 255 && ps.BatteryLifePercent == 255
	if noBattery {
		return BatteryInfo{
			Present: false,
			OnAC:    onAC,
			Status:  "AC Power (Desktop)",
		}
	}
	pct := int(ps.BatteryLifePercent)
	if pct > 100 {
		pct = -1
	}
	charging := (ps.BatteryFlag & 8) != 0
	status := "Discharging"
	if charging {
		status = "Charging"
	} else if onAC {
		status = "Plugged in"
	}
	timeLeft := 0
	if ps.BatteryLifeTime != 0xFFFFFFFF && ps.BatteryLifeTime > 0 {
		timeLeft = int(ps.BatteryLifeTime / 60)
	}
	return BatteryInfo{
		Present:   true,
		Percent:   pct,
		Charging:  charging,
		OnAC:      onAC,
		Status:    status,
		TimeLeftM: timeLeft,
	}
}

type platformSampler interface {
	sample() Snapshot
}

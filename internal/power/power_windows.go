//go:build windows

package power

import (
	"fmt"
	"os/exec"
	"syscall"
)

var (
	modUser32         = syscall.NewLazyDLL("user32.dll")
	procLockWorkStat  = modUser32.NewProc("LockWorkStation")
	modPowrProf       = syscall.NewLazyDLL("powrprof.dll")
	procSetSuspendSt  = modPowrProf.NewProc("SetSuspendState")
)

type windowsExecutor struct{}

func newPlatformExecutor() Executor {
	return &windowsExecutor{}
}

func hideWindow(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
}

func (w *windowsExecutor) Execute(action Action, force bool) error {
	switch action {
	case ActionShutdown:
		args := []string{"/s", "/t", "0"}
		if force {
			args = append(args, "/f")
		}
		args = append(args, "/c", "TailPower remote shutdown")
		cmd := exec.Command("shutdown.exe", args...)
		hideWindow(cmd)
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("shutdown.exe failed: %w (%s)", err, string(out))
		}
		return nil

	case ActionRestart:
		args := []string{"/r", "/t", "0"}
		if force {
			args = append(args, "/f")
		}
		args = append(args, "/c", "TailPower remote restart")
		cmd := exec.Command("shutdown.exe", args...)
		hideWindow(cmd)
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("shutdown.exe /r failed: %w (%s)", err, string(out))
		}
		return nil

	case ActionSleep:
		// SetSuspendState(hibernate=0, forceCritical=0, disableWakeEvent=0)
		// Falls back to rundll32 if needed.
		r1, _, err := procSetSuspendSt.Call(0, 0, 0)
		if r1 != 0 {
			return nil
		}
		cmd := exec.Command("rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0")
		hideWindow(cmd)
		if out, runErr := cmd.CombinedOutput(); runErr != nil {
			return fmt.Errorf("sleep failed (syscall: %v; fallback: %w: %s)", err, runErr, string(out))
		}
		return nil

	case ActionLock:
		r1, _, err := procLockWorkStat.Call()
		if r1 == 0 {
			return fmt.Errorf("LockWorkStation failed: %w", err)
		}
		return nil

	default:
		return fmt.Errorf("unsupported Windows action %q", action)
	}
}

func (w *windowsExecutor) AbortOSShutdown() error {
	cmd := exec.Command("shutdown.exe", "/a")
	hideWindow(cmd)
	return cmd.Run()
}

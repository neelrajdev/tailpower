//go:build !windows

package power

import (
	"fmt"
	"log"
)

type otherExecutor struct{}

func newPlatformExecutor() Executor {
	return &otherExecutor{}
}

func (o *otherExecutor) Execute(action Action, force bool) error {
	log.Printf("[power] non-Windows platform: action=%s force=%v (no-op; use Windows binary or --dry-run)", action, force)
	return fmt.Errorf("native power execution is built for Windows 10/11 (received %s)", action)
}

func (o *otherExecutor) AbortOSShutdown() error {
	return nil
}

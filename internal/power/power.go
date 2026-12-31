package power

import (
	"errors"
	"fmt"
	"log"
	"sync"
	"time"
)

// Action represents a power control command.
type Action string

const (
	ActionShutdown Action = "shutdown"
	ActionRestart  Action = "restart"
	ActionSleep    Action = "sleep"
	ActionLock     Action = "lock"
)

// ParseAction validates a requested power action string.
func ParseAction(s string) (Action, error) {
	switch Action(s) {
	case ActionShutdown, ActionRestart, ActionSleep, ActionLock:
		return Action(s), nil
	default:
		return "", fmt.Errorf("unsupported action %q", s)
	}
}

// Request describes an immediate or delayed power command.
type Request struct {
	Action       Action `json:"action"`
	Force        bool   `json:"force"`
	DelaySeconds int    `json:"delay_seconds"`
	Reason       string `json:"reason,omitempty"`
}

// ScheduledState exposes any pending delayed power action.
type ScheduledState struct {
	Action           Action    `json:"action"`
	Force            bool      `json:"force"`
	ExecuteAt        time.Time `json:"execute_at"`
	RemainingSeconds int       `json:"remaining_seconds"`
	Reason           string    `json:"reason,omitempty"`
}

// Executor executes native OS power actions.
type Executor interface {
	Execute(action Action, force bool) error
	AbortOSShutdown() error
}

// Controller manages immediate execution, delayed timers, and cancellation.
type Controller struct {
	mu          sync.Mutex
	dryRun      bool
	graceSec    int
	exec        Executor
	timer       *time.Timer
	pending     *ScheduledState
	pendingID   uint64
	lastMessage string
	lastAt      time.Time
}

// NewController constructs a power Controller.
func NewController(dryRun bool, defaultGraceSeconds int, exec Executor) *Controller {
	if exec == nil {
		exec = newPlatformExecutor()
	}
	if defaultGraceSeconds < 0 {
		defaultGraceSeconds = 0
	}
	return &Controller{
		dryRun:   dryRun,
		graceSec: defaultGraceSeconds,
		exec:     exec,
	}
}

// DryRun reports whether commands are simulated instead of executed.
func (c *Controller) DryRun() bool {
	return c.dryRun
}

// Apply triggers an immediate or delayed power command.
// If delay is 0 for shutdown/restart, uses default grace seconds so the HTTP response finishes cleanly.
func (c *Controller) Apply(req Request) (*ScheduledState, string, error) {
	if _, err := ParseAction(string(req.Action)); err != nil {
		return nil, "", err
	}
	if req.DelaySeconds < 0 || req.DelaySeconds > 7*24*3600 {
		return nil, "", errors.New("delay_seconds must be between 0 and 604800 (7 days)")
	}

	delay := time.Duration(req.DelaySeconds) * time.Second

	// Instant execution: tiny 120ms flush window so HTTP 200 reaches the phone before OS cuts power/network.
	if req.DelaySeconds == 0 {
		if req.Action == ActionLock || req.Action == ActionSleep {
			return c.scheduleLocked(req, 120*time.Millisecond, true)
		}
		grace := time.Duration(c.graceSec) * time.Second
		if grace <= 0 {
			grace = 120 * time.Millisecond
			return c.scheduleLocked(req, grace, true)
		}
		if c.dryRun && grace > 3*time.Second {
			grace = 3 * time.Second
		}
		return c.scheduleLocked(req, grace, false)
	}

	return c.scheduleLocked(req, delay, false)
}

func (c *Controller) scheduleLocked(req Request, delay time.Duration, shortAck bool) (*ScheduledState, string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	if c.timer != nil {
		c.timer.Stop()
		c.timer = nil
	}
	c.pendingID++
	id := c.pendingID

	execAt := time.Now().Add(delay)
	state := &ScheduledState{
		Action:           req.Action,
		Force:            req.Force,
		ExecuteAt:        execAt,
		RemainingSeconds: int(delay.Round(time.Second).Seconds()),
		Reason:           req.Reason,
	}

	// Only surface user-cancellable scheduled state if >= 2s away or non-shortAck.
	if !shortAck {
		c.pending = state
	} else {
		c.pending = nil
	}

	mode := "executing"
	if c.dryRun {
		mode = "DRY-RUN simulating"
	}
	msg := fmt.Sprintf("%s %s in %s", mode, req.Action, formatDuration(delay))
	if req.Force {
		msg += " (force)"
	}
	if shortAck {
		msg = fmt.Sprintf("%s %s now", mode, req.Action)
	}
	c.lastMessage = msg
	c.lastAt = time.Now()
	log.Printf("[power] %s", msg)

	c.timer = time.AfterFunc(delay, func() {
		c.mu.Lock()
		if c.pendingID != id {
			c.mu.Unlock()
			return
		}
		c.pending = nil
		c.timer = nil
		c.lastAt = time.Now()
		if c.dryRun {
			c.lastMessage = fmt.Sprintf("DRY-RUN completed %s", req.Action)
			c.mu.Unlock()
			log.Printf("[power] DRY-RUN would execute action=%s force=%v", req.Action, req.Force)
			return
		}
		c.lastMessage = fmt.Sprintf("triggered %s", req.Action)
		c.mu.Unlock()

		if err := c.exec.Execute(req.Action, req.Force); err != nil {
			log.Printf("[power] ERROR executing %s: %v", req.Action, err)
			c.mu.Lock()
			c.lastMessage = fmt.Sprintf("error running %s: %v", req.Action, err)
			c.lastAt = time.Now()
			c.mu.Unlock()
		}
	})

	cp := *state
	if shortAck {
		return nil, msg, nil
	}
	return &cp, msg, nil
}

// Cancel stops any pending scheduled action and attempts to abort any OS-level shutdown timer.
func (c *Controller) Cancel() (bool, string, error) {
	c.mu.Lock()
	hadPending := c.timer != nil || c.pending != nil
	if c.timer != nil {
		c.timer.Stop()
		c.timer = nil
	}
	c.pendingID++
	prev := c.pending
	c.pending = nil
	c.mu.Unlock()

	var osErr error
	if !c.dryRun {
		osErr = c.exec.AbortOSShutdown()
	}

	if hadPending && prev != nil {
		msg := fmt.Sprintf("Cancelled scheduled %s", prev.Action)
		c.mu.Lock()
		c.lastMessage = msg
		c.lastAt = time.Now()
		c.mu.Unlock()
		log.Printf("[power] %s", msg)
		return true, msg, nil
	}
	if osErr == nil && !c.dryRun {
		return true, "Cleared any pending Windows shutdown timer", nil
	}
	return false, "No scheduled action to cancel", nil
}

// Pending returns a snapshot of the active scheduled action, if any.
func (c *Controller) Pending() *ScheduledState {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.pending == nil {
		return nil
	}
	rem := int(time.Until(c.pending.ExecuteAt).Round(time.Second).Seconds())
	if rem < 0 {
		rem = 0
	}
	cp := *c.pending
	cp.RemainingSeconds = rem
	return &cp
}

// LastEvent returns the latest action summary string and timestamp.
func (c *Controller) LastEvent() (string, time.Time) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.lastMessage, c.lastAt
}

func formatDuration(d time.Duration) string {
	d = d.Round(time.Second)
	if d < time.Minute {
		return fmt.Sprintf("%ds", int(d.Seconds()))
	}
	m := int(d.Minutes())
	s := int(d.Seconds()) % 60
	if m < 60 {
		if s == 0 {
			return fmt.Sprintf("%dm", m)
		}
		return fmt.Sprintf("%dm %ds", m, s)
	}
	h := m / 60
	m = m % 60
	if m == 0 {
		return fmt.Sprintf("%dh", h)
	}
	return fmt.Sprintf("%dh %dm", h, m)
}

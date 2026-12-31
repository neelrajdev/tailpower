package power

import (
	"sync"
	"testing"
	"time"
)

type fakeExec struct {
	mu      sync.Mutex
	actions []Action
	forces  []bool
	aborts  int
}

func (f *fakeExec) Execute(action Action, force bool) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.actions = append(f.actions, action)
	f.forces = append(f.forces, force)
	return nil
}

func (f *fakeExec) AbortOSShutdown() error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.aborts++
	return nil
}

func TestScheduleAndCancel(t *testing.T) {
	fx := &fakeExec{}
	ctrl := NewController(false, 5, fx)
	pending, _, err := ctrl.Apply(Request{Action: ActionShutdown, DelaySeconds: 60, Force: true})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	if pending == nil || pending.Action != ActionShutdown || !pending.Force {
		t.Fatalf("unexpected pending state: %+v", pending)
	}
	cancelled, _, err := ctrl.Cancel()
	if err != nil || !cancelled {
		t.Fatalf("expected cancel to succeed: cancelled=%v err=%v", cancelled, err)
	}
	if ctrl.Pending() != nil {
		t.Fatal("expected nil pending after cancel")
	}
	time.Sleep(50 * time.Millisecond)
	fx.mu.Lock()
	defer fx.mu.Unlock()
	if len(fx.actions) != 0 {
		t.Fatalf("expected zero executed actions after cancel, got %v", fx.actions)
	}
	if fx.aborts != 1 {
		t.Fatalf("expected 1 AbortOSShutdown call, got %d", fx.aborts)
	}
}

func TestDryRunDoesNotExecute(t *testing.T) {
	fx := &fakeExec{}
	ctrl := NewController(true, 0, fx)
	if _, _, err := ctrl.Apply(Request{Action: ActionLock, DelaySeconds: 0}); err != nil {
		t.Fatalf("Apply: %v", err)
	}
	time.Sleep(750 * time.Millisecond)
	fx.mu.Lock()
	defer fx.mu.Unlock()
	if len(fx.actions) != 0 {
		t.Fatalf("expected dry-run not to invoke executor, got %v", fx.actions)
	}
}

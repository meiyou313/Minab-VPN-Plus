package service

import (
	"context"
	"maps"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/meiyou313/Minab-VPN-Plus/core/internal/config"
	"github.com/meiyou313/Minab-VPN-Plus/core/internal/logx"
	"github.com/meiyou313/Minab-VPN-Plus/core/internal/netstate"
	"github.com/meiyou313/Minab-VPN-Plus/core/internal/proxy"
)

const (
	defaultMonitorTickInterval  = time.Second
	defaultMonitorConfirmGap    = 1500 * time.Millisecond
	defaultMonitorReconnectWait = 15 * time.Second
	monitorTestTimeout          = 10 * time.Second
)

// MonitorView reports the live background monitor state and settings via
// GET /api/status and PUT /api/monitor.
type MonitorView struct {
	Active          bool             `json:"active"`
	Status          string           `json:"status,omitempty"`
	SwitchedTo      string           `json:"switched_to,omitempty"`
	LastCheckAt     time.Time        `json:"last_check_at,omitzero"`
	LastActionAt    time.Time        `json:"last_action_at,omitzero"`
	CurrentFailures int              `json:"current_failures,omitempty"`
	Pings           map[string]int64 `json:"pings,omitempty"`
	Config          config.Monitor   `json:"config"`
}

type monitorState struct {
	mu              sync.Mutex
	active          bool
	status          string
	switchedTo      string
	lastCheckAt     time.Time
	lastActionAt    time.Time
	currentFailures int
	pings           map[string]int64
	cancelWork      context.CancelFunc

	// Injectable hooks and timings for deterministic unit tests.
	testFn        func(ctx context.Context, engine *proxyEngine) (ok bool, sessionReplaced bool)
	pingFn        func(ctx context.Context, codes []string) []proxy.LocationPing
	reconnectFn   func(ctx context.Context) error
	switchFn      func(ctx context.Context, code string) error
	nowFn         func() time.Time
	tickInterval  time.Duration
	confirmGap    time.Duration
	reconnectWait time.Duration
}

type monitorRunner struct {
	d                   *Daemon
	lastEngine          *proxyEngine
	lastFailoverCheck   time.Time
	lastReconnectCheck  time.Time
	wasFailoverEnabled  bool
	wasReconnectEnabled bool
}

func newMonitorRunner(d *Daemon) *monitorRunner {
	return &monitorRunner{d: d}
}

func (d *Daemon) wakeMonitor() {
	if d.monitorWake == nil {
		return
	}
	select {
	case d.monitorWake <- struct{}{}:
	default:
	}
}

func (d *Daemon) cancelMonitorWork() {
	d.monitor.mu.Lock()
	cancel := d.monitor.cancelWork
	d.monitor.mu.Unlock()
	if cancel != nil {
		cancel()
	}
}

func (d *Daemon) monitorTickInterval() time.Duration {
	d.monitor.mu.Lock()
	v := d.monitor.tickInterval
	d.monitor.mu.Unlock()
	if v > 0 {
		return v
	}
	return defaultMonitorTickInterval
}

func (d *Daemon) monitorConfirmGap() time.Duration {
	d.monitor.mu.Lock()
	v := d.monitor.confirmGap
	d.monitor.mu.Unlock()
	if v > 0 {
		return v
	}
	return defaultMonitorConfirmGap
}

func (d *Daemon) monitorReconnectWait() time.Duration {
	d.monitor.mu.Lock()
	v := d.monitor.reconnectWait
	d.monitor.mu.Unlock()
	if v > 0 {
		return v
	}
	return defaultMonitorReconnectWait
}

func (d *Daemon) monitorNow() time.Time {
	d.monitor.mu.Lock()
	fn := d.monitor.nowFn
	d.monitor.mu.Unlock()
	if fn != nil {
		return fn()
	}
	return time.Now()
}

// MonitorStatus returns a snapshot of the background monitor's state and config.
// Its Pings map is seeded from d.pings and overlaid with d.monitor.pings so
// GET /api/status and GET /api/locations always report identical delays.
func (d *Daemon) MonitorStatus() MonitorView {
	cfg := d.config().Monitor
	locPings, _ := d.lastPings()
	d.monitor.mu.Lock()
	defer d.monitor.mu.Unlock()
	var pings map[string]int64
	if len(locPings) > 0 || len(d.monitor.pings) > 0 {
		pings = make(map[string]int64, len(locPings)+len(d.monitor.pings))
		for _, p := range locPings {
			c := strings.ToLower(strings.TrimSpace(p.Code))
			if c == "" {
				continue
			}
			if p.OK() {
				pings[c] = p.PingMS
			} else if p.Error != "" {
				pings[c] = -1
			}
		}
		maps.Copy(pings, d.monitor.pings)
	}
	return MonitorView{
		Active:          d.monitor.active,
		Status:          d.monitor.status,
		SwitchedTo:      d.monitor.switchedTo,
		LastCheckAt:     d.monitor.lastCheckAt,
		LastActionAt:    d.monitor.lastActionAt,
		CurrentFailures: d.monitor.currentFailures,
		Pings:           pings,
		Config:          cfg,
	}
}

// syncMonitorPingsFromLocations propagates manual or startup location ping
// measurements into d.monitor.pings so Smart Auto-Failover shows the exact same
// real-delay values immediately. Must not be called with d.mu held.
func (d *Daemon) syncMonitorPingsFromLocations(results []proxy.LocationPing) {
	if len(results) == 0 {
		return
	}
	d.monitor.mu.Lock()
	defer d.monitor.mu.Unlock()
	if d.monitor.pings == nil {
		d.monitor.pings = make(map[string]int64, len(results))
	}
	for _, r := range results {
		c := strings.ToLower(strings.TrimSpace(r.Code))
		if c == "" {
			continue
		}
		if r.OK() {
			d.monitor.pings[c] = r.PingMS
		} else if !r.Cached {
			d.monitor.pings[c] = -1
		}
	}
}

// SetMonitor updates and persists the background monitoring configuration
// without restarting the proxy engine.
func (d *Daemon) SetMonitor(m config.Monitor) (MonitorView, error) {
	cleaned := config.CleanMonitor(m)
	d.mu.Lock()
	next := d.cfg
	next.Monitor = cleaned.Clone()
	d.mu.Unlock()

	if err := next.Validate(); err != nil {
		return MonitorView{}, err
	}
	if err := config.Save(d.paths.Config, next); err != nil {
		return MonitorView{}, err
	}

	d.mu.Lock()
	d.cfg.Monitor = cleaned.Clone()
	d.mu.Unlock()

	if !cleaned.SmartFailoverEnabled && !cleaned.AutoReconnectEnabled {
		d.cancelMonitorWork()
		d.monitor.mu.Lock()
		d.monitor.active = false
		d.monitor.status = ""
		d.monitor.switchedTo = ""
		d.monitor.currentFailures = 0
		d.monitor.mu.Unlock()
	}
	d.wakeMonitor()
	return d.MonitorStatus(), nil
}

func (d *Daemon) runMonitor() {
	runner := newMonitorRunner(d)
	ticker := time.NewTicker(d.monitorTickInterval())
	defer ticker.Stop()

	for {
		select {
		case <-d.stop:
			d.cancelMonitorWork()
			return
		case <-ticker.C:
		case <-d.monitorWake:
		}
		runner.step(d.monitorNow())
	}
}

func (d *Daemon) currentPhase() string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.state.Phase
}

func (r *monitorRunner) step(now time.Time) {
	d := r.d
	cfg := d.config()
	m := cfg.Monitor
	engine := d.currentEngine()
	phase := d.currentPhase()

	ready := (m.SmartFailoverEnabled || m.AutoReconnectEnabled) &&
		!d.isOff() &&
		engine != nil &&
		phase == PhaseRunning &&
		!d.ConnectPending() &&
		!d.autoConnecting() &&
		!netstate.ReportedDown()

	if !ready {
		d.cancelMonitorWork()
		r.lastEngine = nil
		r.lastFailoverCheck = time.Time{}
		r.lastReconnectCheck = time.Time{}
		r.wasFailoverEnabled = false
		r.wasReconnectEnabled = false
		d.monitor.mu.Lock()
		d.monitor.active = false
		d.monitor.currentFailures = 0
		if (!m.SmartFailoverEnabled && !m.AutoReconnectEnabled) || d.isOff() {
			d.monitor.status = ""
			d.monitor.switchedTo = ""
		}
		d.monitor.mu.Unlock()
		return
	}

	if r.lastEngine != engine {
		r.lastEngine = engine
		r.lastFailoverCheck = now
		r.lastReconnectCheck = now
		r.wasFailoverEnabled = m.SmartFailoverEnabled
		r.wasReconnectEnabled = m.AutoReconnectEnabled
		d.monitor.mu.Lock()
		d.monitor.active = true
		d.monitor.currentFailures = 0
		if d.monitor.status == "" {
			d.monitor.status = "watching"
		}
		d.monitor.mu.Unlock()
		return
	}

	if m.SmartFailoverEnabled && !r.wasFailoverEnabled {
		r.lastFailoverCheck = now
	}
	r.wasFailoverEnabled = m.SmartFailoverEnabled

	if m.AutoReconnectEnabled && !r.wasReconnectEnabled {
		r.lastReconnectCheck = now
	}
	r.wasReconnectEnabled = m.AutoReconnectEnabled

	d.monitor.mu.Lock()
	d.monitor.active = true
	if d.monitor.status == "" {
		d.monitor.status = "watching"
	}
	d.monitor.mu.Unlock()

	failoverDue := m.SmartFailoverEnabled &&
		now.Sub(r.lastFailoverCheck) >= time.Duration(m.FailoverIntervalSec)*time.Second
	reconnectDue := m.AutoReconnectEnabled &&
		now.Sub(r.lastReconnectCheck) >= time.Duration(m.AutoReconnectIntervalSec)*time.Second

	if !failoverDue && !reconnectDue {
		return
	}
	r.executeCycle(now, cfg, engine, failoverDue, reconnectDue)
}

func (r *monitorRunner) executeCycle(now time.Time, cfg config.Config, engine *proxyEngine, failoverDue, reconnectDue bool) {
	d := r.d
	m := cfg.Monitor

	baseCtx := context.Background()
	ctx, cancel := context.WithCancel(baseCtx)
	d.monitor.mu.Lock()
	if prev := d.monitor.cancelWork; prev != nil {
		prev()
	}
	d.monitor.cancelWork = cancel
	d.monitor.mu.Unlock()

	stopWatcher := make(chan struct{})
	if d.stop != nil {
		go func() {
			select {
			case <-d.stop:
				cancel()
			case <-stopWatcher:
			}
		}()
	}
	defer func() {
		close(stopWatcher)
		cancel()
		d.monitor.mu.Lock()
		d.monitor.cancelWork = nil
		d.monitor.mu.Unlock()
	}()

	// Refresh live Real Delay for every selected failover server in the
	// background concurrently with the active tunnel Real Test.
	pingStarted := false
	pingDone := make(chan struct{})
	if failoverDue && len(m.FailoverServers) > 0 {
		pingStarted = true
		codes := append([]string(nil), m.FailoverServers...)
		go func() {
			defer close(pingDone)
			results := d.runMonitorPing(ctx, codes)
			if ctx.Err() != nil {
				return
			}
			d.recordMonitorPings(codes, results)
		}()
	}

	currentCode := strings.ToLower(strings.TrimSpace(cfg.Proxy.Country))
	if currentCode == "" || currentCode == proxy.FastestCountry {
		selected, _ := engine.selection()
		currentCode = strings.ToLower(strings.TrimSpace(selected.CountryCode))
	}

	needed := config.DefaultReconnectTests
	if failoverDue && m.SmartFailoverEnabled {
		needed = m.FailoverTestsFor(currentCode)
	}

	for attempt := 1; attempt <= needed; attempt++ {
		if ctx.Err() != nil || d.isOff() || d.currentEngine() != engine {
			if pingStarted {
				cancel()
				<-pingDone
			}
			return
		}
		d.setMonitorProgress("testing", "", attempt-1, false)
		ok, _ := d.runMonitorTest(ctx, engine)
		if ctx.Err() != nil || d.isOff() || d.currentEngine() != engine {
			if pingStarted {
				cancel()
				<-pingDone
			}
			return
		}
		checkedAt := d.monitorNow()
		d.monitor.mu.Lock()
		d.monitor.lastCheckAt = checkedAt
		d.monitor.mu.Unlock()
		if ok {
			d.setMonitorProgress("watching", "", 0, false)
			if pingStarted {
				select {
				case <-pingDone:
				case <-ctx.Done():
				}
			}
			doneAt := d.monitorNow()
			if failoverDue {
				r.lastFailoverCheck = doneAt
			}
			if reconnectDue {
				r.lastReconnectCheck = doneAt
			}
			return
		}
		d.setMonitorProgress("testing", "", attempt, false)
		if attempt < needed {
			gap := d.monitorConfirmGap()
			timer := time.NewTimer(gap)
			select {
			case <-ctx.Done():
				timer.Stop()
				if pingStarted {
					<-pingDone
				}
				return
			case <-timer.C:
			}
		}
	}

	if pingStarted {
		select {
		case <-pingDone:
		case <-ctx.Done():
			return
		}
	}
	if ctx.Err() != nil || d.isOff() || d.currentEngine() != engine {
		return
	}

	tryFailover := func() {
		if !pingStarted && len(m.FailoverServers) > 0 {
			codes := append([]string(nil), m.FailoverServers...)
			results := d.runMonitorPing(ctx, codes)
			if ctx.Err() != nil || d.isOff() {
				return
			}
			d.recordMonitorPings(codes, results)
		}

		candidates := d.healthyFailoverCandidates(m.FailoverServers, currentCode)
		for _, cand := range candidates {
			if ctx.Err() != nil || d.isOff() {
				return
			}
			upper := strings.ToUpper(cand.code)
			d.setMonitorProgress("switching", upper, needed, false)
			if err := d.runMonitorSwitch(ctx, cand.code); err != nil {
				if ctx.Err() != nil || d.isOff() {
					return
				}
				logx.Warn("monitor switch failed country=%s err=%s", upper, logx.Err(err))
				continue
			}
			newEngine := d.currentEngine()
			if newEngine == nil {
				continue
			}
			ok, _ := d.runMonitorTest(ctx, newEngine)
			if ctx.Err() != nil || d.isOff() {
				return
			}
			if ok {
				logx.Info("monitor switched to healthy server country=%s ping_ms=%d", upper, cand.pingMs)
				d.setMonitorProgress("switched", upper, 0, true)
				r.lastEngine = newEngine
				doneAt := d.monitorNow()
				r.lastFailoverCheck = doneAt
				r.lastReconnectCheck = doneAt
				return
			}
		}
		logx.Warn("monitor failover found no healthy server")
		d.setMonitorProgress("no_healthy_server", "", 0, true)
		r.lastEngine = d.currentEngine()
		doneAt := d.monitorNow()
		r.lastFailoverCheck = doneAt
		r.lastReconnectCheck = doneAt
	}

	both := m.SmartFailoverEnabled && m.AutoReconnectEnabled
	if both || m.AutoReconnectEnabled {
		d.setMonitorProgress("reconnecting", "", needed, false)
		err := d.runMonitorReconnect(ctx)
		if ctx.Err() != nil || d.isOff() {
			return
		}
		if err == nil {
			if newEngine := d.currentEngine(); newEngine != nil {
				ok, _ := d.runMonitorTest(ctx, newEngine)
				if ctx.Err() != nil || d.isOff() {
					return
				}
				if ok {
					logx.Info("monitor reconnected to same server")
					d.setMonitorProgress("reconnected", "", 0, true)
					r.lastEngine = newEngine
					doneAt := d.monitorNow()
					r.lastFailoverCheck = doneAt
					r.lastReconnectCheck = doneAt
					return
				}
			}
		} else {
			logx.Warn("monitor reconnect failed err=%s", logx.Err(err))
		}
		if both {
			tryFailover()
			return
		}
		d.setMonitorProgress("watching", "", 0, true)
		r.lastEngine = d.currentEngine()
		doneAt := d.monitorNow()
		r.lastFailoverCheck = doneAt
		r.lastReconnectCheck = doneAt
		return
	}

	if m.SmartFailoverEnabled {
		tryFailover()
	}
}

func (d *Daemon) setMonitorProgress(status, switchedTo string, failures int, stampAction bool) {
	var actionAt time.Time
	if stampAction {
		actionAt = d.monitorNow()
	}
	d.monitor.mu.Lock()
	d.monitor.status = status
	d.monitor.switchedTo = switchedTo
	d.monitor.currentFailures = failures
	if stampAction {
		d.monitor.lastActionAt = actionAt
	}
	d.monitor.mu.Unlock()
}

type failoverCandidate struct {
	code   string
	pingMs int64
}

func (d *Daemon) healthyFailoverCandidates(selected []string, currentCode string) []failoverCandidate {
	d.monitor.mu.Lock()
	pings := make(map[string]int64, len(d.monitor.pings))
	maps.Copy(pings, d.monitor.pings)
	d.monitor.mu.Unlock()

	var out []failoverCandidate
	for _, code := range selected {
		c := strings.ToLower(strings.TrimSpace(code))
		if c == "" || c == currentCode {
			continue
		}
		ms, ok := pings[c]
		if !ok || ms <= 0 {
			continue
		}
		out = append(out, failoverCandidate{code: c, pingMs: ms})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].pingMs != out[j].pingMs {
			return out[i].pingMs < out[j].pingMs
		}
		return out[i].code < out[j].code
	})
	return out
}

func (d *Daemon) recordMonitorPings(requested []string, results []proxy.LocationPing) {
	if results == nil {
		return
	}
	d.monitor.mu.Lock()
	if d.monitor.pings == nil {
		d.monitor.pings = make(map[string]int64, len(requested))
	}
	seen := make(map[string]bool, len(results))
	fresh := make([]proxy.LocationPing, 0, len(results))
	for _, r := range results {
		c := strings.ToLower(strings.TrimSpace(r.Code))
		if c == "" {
			continue
		}
		seen[c] = true
		if r.OK() && !r.Cached {
			d.monitor.pings[c] = r.PingMS
			fresh = append(fresh, r)
		} else if !r.Cached {
			d.monitor.pings[c] = -1
			fresh = append(fresh, r)
		}
	}
	for _, req := range requested {
		c := strings.ToLower(strings.TrimSpace(req))
		if c != "" && !seen[c] {
			d.monitor.pings[c] = -1
			fresh = append(fresh, proxy.LocationPing{Code: strings.ToUpper(c), Error: "timeout"})
		}
	}
	d.monitor.mu.Unlock()

	if len(fresh) == 0 {
		return
	}
	// Merge background monitor ping results into d.pings (without holding
	// d.monitor.mu) so GET /api/locations and GET /api/status stay identical.
	d.mu.Lock()
	existing := make(map[string]proxy.LocationPing, len(d.pings))
	for _, p := range d.pings {
		existing[strings.ToUpper(strings.TrimSpace(p.Code))] = p
	}
	for i := range fresh {
		code := strings.ToUpper(strings.TrimSpace(fresh[i].Code))
		fresh[i].Code = code
		if fresh[i].Name == "" {
			if prev, ok := existing[code]; ok {
				fresh[i].Name = prev.Name
				if fresh[i].City == "" {
					fresh[i].City = prev.City
				}
				if fresh[i].Server == "" {
					fresh[i].Server = prev.Server
				}
				fresh[i].Recommended = prev.Recommended
			} else {
				fresh[i].Name = d.countryNameLocked(code)
			}
		}
	}
	d.pings = proxy.MergePings(d.pings, fresh)
	if !d.pingedAt.IsZero() {
		d.pingedAt = time.Now()
	}
	d.mu.Unlock()
}

func (d *Daemon) runMonitorTest(ctx context.Context, engine *proxyEngine) (bool, bool) {
	d.monitor.mu.Lock()
	fn := d.monitor.testFn
	d.monitor.mu.Unlock()
	if fn != nil {
		return fn(ctx, engine)
	}
	return d.defaultMonitorTest(ctx, engine)
}

func (d *Daemon) defaultMonitorTest(ctx context.Context, engine *proxyEngine) (bool, bool) {
	controller, release, err := d.useController(engine, wakeForTest)
	if err != nil {
		return false, false
	}
	result := proxy.RunConnectionTest(controller, proxy.ConnectionTestURL, 0, monitorTestTimeout)
	release()
	if !result.OK && proxy.SessionReplaced(result.Error) && ctx.Err() == nil && !d.isOff() {
		if c2, r2, err2 := d.useController(engine, wakeForTest); err2 == nil {
			result = proxy.RunConnectionTest(c2, proxy.ConnectionTestURL, 0, monitorTestTimeout)
			r2()
		}
	}
	if ctx.Err() != nil || d.isOff() {
		return false, false
	}
	if result.OK {
		d.mu.Lock()
		if d.engine == engine && !d.off {
			if d.lastTest != nil && d.lastTest.OK && !d.lastTest.At.Before(engine.startedAt) {
				updated := withDelay(*d.lastTest, result)
				d.lastTest = &updated
			} else {
				r := result
				d.lastTest = &r
			}
		}
		d.mu.Unlock()
		return true, false
	}
	return false, proxy.SessionReplaced(result.Error)
}

func (d *Daemon) runMonitorPing(ctx context.Context, codes []string) []proxy.LocationPing {
	d.monitor.mu.Lock()
	fn := d.monitor.pingFn
	d.monitor.mu.Unlock()
	if fn != nil {
		return fn(ctx, codes)
	}
	results, _, err := d.PingAll(ctx, codes, true, PingProgress{})
	if err != nil {
		return nil
	}
	return results
}

func (d *Daemon) runMonitorReconnect(ctx context.Context) error {
	d.monitor.mu.Lock()
	fn := d.monitor.reconnectFn
	d.monitor.mu.Unlock()
	if fn != nil {
		return fn(ctx)
	}
	return d.defaultMonitorReconnect(ctx)
}

func (d *Daemon) defaultMonitorReconnect(ctx context.Context) error {
	oldEngine := d.currentEngine()
	if oldEngine != nil {
		oldEngine.resetTransport()
	}
	d.RequestRestart()
	newEngine, err := d.waitForNewRunningEngine(ctx, oldEngine)
	if err != nil {
		return err
	}
	_, release, err := d.useController(newEngine, wakeForClient)
	if err != nil {
		return err
	}
	release()
	return nil
}

func (d *Daemon) runMonitorSwitch(ctx context.Context, code string) error {
	d.monitor.mu.Lock()
	fn := d.monitor.switchFn
	d.monitor.mu.Unlock()
	if fn != nil {
		return fn(ctx, code)
	}
	return d.defaultMonitorSwitch(ctx, code)
}

func (d *Daemon) defaultMonitorSwitch(ctx context.Context, code string) error {
	oldEngine := d.currentEngine()
	if err := d.SetLocation(strings.ToUpper(code)); err != nil {
		return err
	}
	newEngine, err := d.waitForNewRunningEngine(ctx, oldEngine)
	if err != nil {
		return err
	}
	_, release, err := d.useController(newEngine, wakeForClient)
	if err != nil {
		return err
	}
	release()
	return nil
}

func (d *Daemon) waitForNewRunningEngine(ctx context.Context, oldEngine *proxyEngine) (*proxyEngine, error) {
	deadline := time.Now().Add(d.monitorReconnectWait())
	poll := 200 * time.Millisecond
	if d.monitorReconnectWait() < time.Second {
		poll = 20 * time.Millisecond
	}
	for {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		if d.isOff() {
			return nil, errProxyNotRunning
		}
		if e := d.currentEngine(); e != nil && e != oldEngine && d.currentPhase() == PhaseRunning {
			return e, nil
		}
		if !time.Now().Before(deadline) {
			return nil, context.DeadlineExceeded
		}
		timer := time.NewTimer(poll)
		select {
		case <-ctx.Done():
			timer.Stop()
			return nil, ctx.Err()
		case <-timer.C:
		}
	}
}

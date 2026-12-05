package service

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"slices"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/meiyou313/Minab-VPN-Plus/core/internal/config"
	"github.com/meiyou313/Minab-VPN-Plus/core/internal/proxy"
	"github.com/meiyou313/Minab-VPN-Plus/core/internal/serverlist"
)

func newMonitorTestDaemon(t *testing.T, country string, m config.Monitor) (*Daemon, *proxyEngine) {
	t.Helper()
	d := newTestDaemon(t)
	e := &proxyEngine{}
	d.mu.Lock()
	d.cfg.Proxy.Country = country
	d.cfg.Monitor = config.CleanMonitor(m)
	d.engine = e
	d.state = engineState{Phase: PhaseRunning, Message: "Proxy running"}
	d.mu.Unlock()
	d.monitor.mu.Lock()
	d.monitor.confirmGap = time.Millisecond
	d.monitor.tickInterval = 5 * time.Millisecond
	d.monitor.mu.Unlock()
	return d, e
}

func TestMonitorAutoReconnectOnly(t *testing.T) {
	now := time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC)
	d, e1 := newMonitorTestDaemon(t, "DE", config.Monitor{
		AutoReconnectEnabled:     true,
		AutoReconnectIntervalSec: 15,
	})
	d.monitor.mu.Lock()
	d.monitor.nowFn = func() time.Time { return now }
	d.monitor.mu.Unlock()

	var mu sync.Mutex
	var results []bool
	reconnects := 0

	d.monitor.mu.Lock()
	d.monitor.testFn = func(context.Context, *proxyEngine) (bool, bool) {
		mu.Lock()
		defer mu.Unlock()
		if len(results) == 0 {
			return true, false
		}
		v := results[0]
		results = results[1:]
		return v, false
	}
	d.monitor.reconnectFn = func(context.Context) error {
		mu.Lock()
		reconnects++
		mu.Unlock()
		e2 := &proxyEngine{}
		d.mu.Lock()
		d.engine = e2
		d.mu.Unlock()
		return nil
	}
	d.monitor.mu.Unlock()

	r := newMonitorRunner(d)
	// First sight of engine arms monitoring and waits one interval.
	r.step(now)
	if st := d.MonitorStatus(); !st.Active || st.Status != "watching" {
		t.Fatalf("initial status = %+v", st)
	}

	// Healthy round: no reconnect.
	now = now.Add(15 * time.Second)
	mu.Lock()
	results = []bool{true}
	mu.Unlock()
	r.step(now)
	if st := d.MonitorStatus(); st.Status != "watching" || st.CurrentFailures != 0 || reconnects != 0 {
		t.Fatalf("after healthy check: %+v reconnects=%d", st, reconnects)
	}

	// Transient 1st failure recovered on 2nd fast confirmation test: no reconnect.
	now = now.Add(15 * time.Second)
	mu.Lock()
	results = []bool{false, true}
	mu.Unlock()
	r.step(now)
	if st := d.MonitorStatus(); st.Status != "watching" || st.CurrentFailures != 0 || reconnects != 0 {
		t.Fatalf("transient failure should not reconnect: %+v reconnects=%d", st, reconnects)
	}

	// 2 consecutive failures -> fast reconnect -> post-reconnect verification passes.
	now = now.Add(15 * time.Second)
	mu.Lock()
	results = []bool{false, false, true}
	mu.Unlock()
	r.step(now)
	if reconnects != 1 {
		t.Fatalf("reconnects = %d, want 1", reconnects)
	}
	st := d.MonitorStatus()
	if st.Status != "reconnected" || st.LastActionAt.IsZero() || st.CurrentFailures != 0 {
		t.Fatalf("unexpected reconnected status: %+v", st)
	}
	if d.currentEngine() == e1 {
		t.Fatal("expected engine to have rotated on reconnect")
	}
}

func TestMonitorSmartFailoverPerServerCountsAndLowestPing(t *testing.T) {
	now := time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC)
	d, _ := newMonitorTestDaemon(t, "DE", config.Monitor{
		SmartFailoverEnabled: true,
		FailoverIntervalSec:  20,
		FailoverServers:      []string{"de", "nl", "fr", "jp", "uk"},
		FailoverTestCounts:   map[string]int{"de": 3, "nl": 1},
	})
	d.monitor.mu.Lock()
	d.monitor.nowFn = func() time.Time { return now }
	d.monitor.mu.Unlock()

	var mu sync.Mutex
	var testQueue []bool
	var pingedCodes []string
	var switchedTo []string
	var failSwitchFor string

	d.monitor.mu.Lock()
	d.monitor.pingFn = func(_ context.Context, codes []string) []proxy.LocationPing {
		mu.Lock()
		pingedCodes = append([]string(nil), codes...)
		mu.Unlock()
		return []proxy.LocationPing{
			{Code: "FR", PingMS: 90},
			{Code: "NL", PingMS: 140},
			{Code: "JP", PingMS: 250},
			{Code: "UK", Error: "timeout"},
			{Code: "DE", Error: "timeout"},
		}
	}
	d.monitor.testFn = func(context.Context, *proxyEngine) (bool, bool) {
		mu.Lock()
		defer mu.Unlock()
		if len(testQueue) == 0 {
			return false, false
		}
		v := testQueue[0]
		testQueue = testQueue[1:]
		return v, false
	}
	d.monitor.switchFn = func(_ context.Context, code string) error {
		mu.Lock()
		switchedTo = append(switchedTo, code)
		fail := code == failSwitchFor
		mu.Unlock()
		if fail {
			return errors.New("switch error")
		}
		d.mu.Lock()
		d.cfg.Proxy.Country = code
		d.engine = &proxyEngine{}
		d.mu.Unlock()
		return nil
	}
	d.monitor.mu.Unlock()

	r := newMonitorRunner(d)
	r.step(now)

	// DE requires 3 failed tests: 2 failures + 3rd pass must NOT switch.
	now = now.Add(20 * time.Second)
	mu.Lock()
	testQueue = []bool{false, false, true}
	mu.Unlock()
	r.step(now)
	if len(switchedTo) != 0 {
		t.Fatalf("should not switch before 3 failures for DE, switched=%v", switchedTo)
	}
	st := d.MonitorStatus()
	if !slices.Equal(pingedCodes, []string{"de", "fr", "jp", "nl", "uk"}) {
		t.Fatalf("pingedCodes = %v, want all selected servers", pingedCodes)
	}
	if st.Pings["fr"] != 90 || st.Pings["nl"] != 140 || st.Pings["jp"] != 250 || st.Pings["uk"] != -1 || st.Pings["de"] != -1 {
		t.Fatalf("unexpected MonitorView.Pings = %+v", st.Pings)
	}

	// 3 consecutive failures on DE -> FR (90ms) fails post-switch test -> rotates to NL (140ms) -> succeeds.
	now = now.Add(20 * time.Second)
	mu.Lock()
	testQueue = []bool{
		false, false, false, // 3 failures for DE
		false, // FR fails post-switch test
		true,  // NL passes post-switch test
	}
	mu.Unlock()
	r.step(now)
	if !slices.Equal(switchedTo, []string{"fr", "nl"}) {
		t.Fatalf("switchedTo = %v, want [fr nl]", switchedTo)
	}
	st = d.MonitorStatus()
	if st.Status != "switched" || st.SwitchedTo != "NL" {
		t.Fatalf("unexpected switched status: %+v", st)
	}

	// Now on NL (FailoverTestCounts["nl"] == 1): 1 failure confirms outage immediately!
	// If all backups fail post-switch test -> status becomes "no_healthy_server".
	now = now.Add(20 * time.Second)
	mu.Lock()
	switchedTo = nil
	testQueue = []bool{
		false, // 1 failure confirms NL down
		false, // FR fails
		false, // JP fails
	}
	mu.Unlock()
	r.step(now)
	if !slices.Equal(switchedTo, []string{"fr", "jp"}) {
		t.Fatalf("expected rotation through fr then jp, got %v", switchedTo)
	}
	if st := d.MonitorStatus(); st.Status != "no_healthy_server" {
		t.Fatalf("status = %q, want no_healthy_server", st.Status)
	}
}

func TestMonitorFailoverUsesFreshPing(t *testing.T) {
	oldNetwork, oldPing := networkNow, pingLocations
	t.Cleanup(func() { networkNow, pingLocations = oldNetwork, oldPing })
	networkNow = func() (string, bool) { return "home", true }

	var measured []string
	pingLocations = func(_ context.Context, targets []proxy.Candidate, _ string, _ func(proxy.LocationPing)) []proxy.LocationPing {
		var out []proxy.LocationPing
		for _, c := range targets {
			measured = append(measured, c.CountryCode)
			out = append(out, proxy.LocationPing{Code: c.CountryCode, PingMS: 75})
		}
		return out
	}

	d := newTestDaemon(t)
	addTestAccount(t, d, "pinger")
	setCoreControlPlane(t, func(r *http.Request) (*http.Response, error) {
		return coreResponse(r, http.StatusOK, `{"token":"`+lazyPassToken()+`"}`, quotaHeader(1)), nil
	})
	d.mu.Lock()
	d.countries = []serverlist.Country{pingCountry("DE"), pingCountry("NL")}
	d.pings = []proxy.LocationPing{{Code: "NL", PingMS: 320}}
	d.pingSkip = map[string]time.Time{"NL": time.Now().Add(10 * time.Minute)}
	d.pingSkipNetwork = "home"
	d.mu.Unlock()

	results := d.runMonitorPing(context.Background(), []string{"de", "nl"})
	if !slices.Equal(measured, []string{"DE", "NL"}) && !slices.Equal(measured, []string{"NL", "DE"}) {
		t.Fatalf("monitor ping measured %v; must measure all servers fresh despite slowPingSkip", measured)
	}
	if len(results) != 2 {
		t.Fatalf("got %d results, want 2", len(results))
	}
	for _, r := range results {
		if r.Cached {
			t.Fatalf("result %s marked Cached=true; monitor pings must be fresh", r.Code)
		}
	}
}

func TestMonitorBothEnabledTriesReconnectBeforeFailover(t *testing.T) {
	now := time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC)

	// Subcase A: reconnect succeeds and passes post-reconnect test -> no failover switch.
	t.Run("reconnect_succeeds", func(t *testing.T) {
		d, _ := newMonitorTestDaemon(t, "DE", config.Monitor{
			SmartFailoverEnabled:     true,
			FailoverIntervalSec:      30,
			FailoverServers:          []string{"de", "nl", "fr"},
			AutoReconnectEnabled:     true,
			AutoReconnectIntervalSec: 10,
		})
		d.monitor.mu.Lock()
		d.monitor.nowFn = func() time.Time { return now }
		d.monitor.mu.Unlock()

		var events []string
		queue := []bool{false, false, true}
		d.monitor.mu.Lock()
		d.monitor.testFn = func(context.Context, *proxyEngine) (bool, bool) {
			v := queue[0]
			queue = queue[1:]
			return v, false
		}
		d.monitor.pingFn = func(_ context.Context, codes []string) []proxy.LocationPing {
			events = append(events, "ping")
			return []proxy.LocationPing{{Code: "NL", PingMS: 50}, {Code: "FR", PingMS: 100}}
		}
		d.monitor.reconnectFn = func(context.Context) error {
			events = append(events, "reconnect")
			d.mu.Lock()
			d.engine = &proxyEngine{}
			d.mu.Unlock()
			return nil
		}
		d.monitor.switchFn = func(_ context.Context, code string) error {
			events = append(events, "switch:"+code)
			return nil
		}
		d.monitor.mu.Unlock()

		r := newMonitorRunner(d)
		r.step(now)
		now = now.Add(10 * time.Second) // Only reconnectDue=true
		r.step(now)

		if !slices.Equal(events, []string{"reconnect"}) {
			t.Fatalf("events = %v, want [reconnect] only", events)
		}
		if st := d.MonitorStatus(); st.Status != "reconnected" {
			t.Fatalf("status = %q, want reconnected", st.Status)
		}
	})

	// Subcase B: reconnect interval fires, reconnect still fails -> triggers fresh ping + lowest-ping switch.
	t.Run("reconnect_fails_then_failover", func(t *testing.T) {
		d, _ := newMonitorTestDaemon(t, "DE", config.Monitor{
			SmartFailoverEnabled:     true,
			FailoverIntervalSec:      30,
			FailoverServers:          []string{"de", "nl", "fr"},
			AutoReconnectEnabled:     true,
			AutoReconnectIntervalSec: 10,
		})
		d.monitor.mu.Lock()
		d.monitor.nowFn = func() time.Time { return now }
		d.monitor.mu.Unlock()

		var events []string
		queue := []bool{
			false, false, // 2 failures trigger reconnect
			false,        // post-reconnect test still fails
			true,         // switched FR test passes
		}
		d.monitor.mu.Lock()
		d.monitor.testFn = func(context.Context, *proxyEngine) (bool, bool) {
			v := queue[0]
			queue = queue[1:]
			return v, false
		}
		d.monitor.pingFn = func(_ context.Context, codes []string) []proxy.LocationPing {
			events = append(events, "ping")
			return []proxy.LocationPing{{Code: "NL", PingMS: 150}, {Code: "FR", PingMS: 65}}
		}
		d.monitor.reconnectFn = func(context.Context) error {
			events = append(events, "reconnect")
			d.mu.Lock()
			d.engine = &proxyEngine{}
			d.mu.Unlock()
			return nil
		}
		d.monitor.switchFn = func(_ context.Context, code string) error {
			events = append(events, "switch:"+code)
			d.mu.Lock()
			d.cfg.Proxy.Country = code
			d.engine = &proxyEngine{}
			d.mu.Unlock()
			return nil
		}
		d.monitor.mu.Unlock()

		r := newMonitorRunner(d)
		r.step(now)
		now = now.Add(10 * time.Second) // Only reconnectDue=true
		r.step(now)

		if !slices.Equal(events, []string{"reconnect", "ping", "switch:fr"}) {
			t.Fatalf("events = %v, want [reconnect ping switch:fr]", events)
		}
		if st := d.MonitorStatus(); st.Status != "switched" || st.SwitchedTo != "FR" {
			t.Fatalf("status = %+v, want switched to FR", st)
		}
	})
}

func TestMonitorManualDisconnectCancelsActiveWork(t *testing.T) {
	var nowMu sync.Mutex
	now := time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC)

	d, _ := newMonitorTestDaemon(t, "DE", config.Monitor{
		SmartFailoverEnabled:     true,
		FailoverIntervalSec:      5,
		FailoverServers:          []string{"de", "nl"},
		AutoReconnectEnabled:     true,
		AutoReconnectIntervalSec: 5,
	})
	d.monitor.mu.Lock()
	d.monitor.nowFn = func() time.Time {
		nowMu.Lock()
		defer nowMu.Unlock()
		return now
	}
	d.monitor.mu.Unlock()

	testStarted := make(chan struct{})
	testCancelled := make(chan struct{})
	var recovered atomic.Bool

	d.monitor.mu.Lock()
	d.monitor.testFn = func(ctx context.Context, _ *proxyEngine) (bool, bool) {
		close(testStarted)
		<-ctx.Done()
		close(testCancelled)
		return false, false
	}
	d.monitor.pingFn = func(ctx context.Context, _ []string) []proxy.LocationPing {
		<-ctx.Done()
		return nil
	}
	d.monitor.reconnectFn = func(context.Context) error {
		recovered.Store(true)
		return nil
	}
	d.monitor.switchFn = func(context.Context, string) error {
		recovered.Store(true)
		return nil
	}
	d.monitor.mu.Unlock()

	done := make(chan struct{})
	go func() {
		defer close(done)
		d.runMonitor()
	}()
	t.Cleanup(func() {
		d.stopOnce.Do(func() { close(d.stop) })
		<-done
	})

	// Wait until runMonitor arms the engine, then advance the clock past 5s.
	waitForCondition(t, 2*time.Second, func() bool { return d.MonitorStatus().Active })
	nowMu.Lock()
	now = now.Add(6 * time.Second)
	nowMu.Unlock()
	d.wakeMonitor()

	select {
	case <-testStarted:
	case <-time.After(2 * time.Second):
		t.Fatal("monitor test did not start")
	}

	// User manually disconnects while a check is in flight.
	d.SetOn(false)

	select {
	case <-testCancelled:
	case <-time.After(2 * time.Second):
		t.Fatal("manual SetOn(false) did not cancel in-flight monitor check")
	}
	if recovered.Load() {
		t.Fatal("monitor must never reconnect or switch after manual SetOn(false)")
	}
	waitForCondition(t, 2*time.Second, func() bool {
		st := d.MonitorStatus()
		return !st.Active && st.Status == ""
	})
}

func TestMonitorPutEndpointAndStatusView(t *testing.T) {
	d, _ := runLazyDaemon(t)
	engineBefore := d.currentEngine()
	if engineBefore == nil {
		t.Fatal("expected running engine")
	}
	client := newDashboardClient(t, d)

	payload := config.Monitor{
		SmartFailoverEnabled:     true,
		FailoverServers:          []string{"DE", "nl"},
		FailoverTestCounts:       map[string]int{"DE": 3},
		FailoverIntervalSec:      10,
		AutoReconnectEnabled:     true,
		AutoReconnectIntervalSec: 15,
	}
	rec := client.do(http.MethodPut, "/api/monitor", payload)
	if rec.Code != http.StatusOK {
		t.Fatalf("PUT /api/monitor got %d %s", rec.Code, rec.Body.String())
	}
	view := decodeBody[MonitorView](t, rec)
	if !view.Config.SmartFailoverEnabled || !view.Config.AutoReconnectEnabled {
		t.Fatalf("unexpected returned monitor config: %+v", view.Config)
	}
	if !slices.Equal(view.Config.FailoverServers, []string{"de", "nl"}) {
		t.Fatalf("normalized servers = %v, want [de nl]", view.Config.FailoverServers)
	}
	if view.Config.FailoverTestsFor("de") != 3 {
		t.Fatalf("FailoverTestsFor(de) = %d, want 3", view.Config.FailoverTestsFor("de"))
	}

	// Engine must NOT restart on monitor config updates.
	if d.currentEngine() != engineBefore {
		t.Fatal("PUT /api/monitor must not restart the running engine")
	}

	// Verify GET /api/status exposes the monitor view.
	statusRec := client.do(http.MethodGet, "/api/status", nil)
	if statusRec.Code != http.StatusOK {
		t.Fatalf("GET /api/status got %d", statusRec.Code)
	}
	var status map[string]json.RawMessage
	if err := json.Unmarshal(statusRec.Body.Bytes(), &status); err != nil {
		t.Fatal(err)
	}
	if _, ok := status["monitor"]; !ok {
		t.Fatal("GET /api/status missing monitor field")
	}

	// Verify config persisted to disk.
	data, err := os.ReadFile(d.paths.Config)
	if err != nil {
		t.Fatal(err)
	}
	var disk config.Config
	if err := json.Unmarshal(data, &disk); err != nil {
		t.Fatal(err)
	}
	if !disk.Monitor.SmartFailoverEnabled || disk.Monitor.FailoverIntervalSec != 10 || disk.Monitor.AutoReconnectIntervalSec != 15 {
		t.Fatalf("monitor config not persisted: %+v", disk.Monitor)
	}

	// Turning both switches OFF clears active/status cleanly.
	offRec := client.do(http.MethodPut, "/api/monitor", config.DefaultMonitor())
	if offRec.Code != http.StatusOK {
		t.Fatalf("PUT /api/monitor off got %d", offRec.Code)
	}
	offView := decodeBody[MonitorView](t, offRec)
	if offView.Active || offView.Status != "" || offView.CurrentFailures != 0 {
		t.Fatalf("expected clean off state, got %+v", offView)
	}
}

func TestPingAndMonitorBidirectionalSync(t *testing.T) {
	d := newTestDaemon(t)
	d.mu.Lock()
	d.countries = []serverlist.Country{pingCountry("DE"), pingCountry("NL"), pingCountry("FR")}
	d.mu.Unlock()
	addTestAccount(t, d, "sync")
	setCoreControlPlane(t, func(r *http.Request) (*http.Response, error) {
		return coreResponse(r, http.StatusOK, `{"token":"`+lazyPassToken()+`"}`, quotaHeader(1)), nil
	})
	oldPing := pingLocations
	t.Cleanup(func() { pingLocations = oldPing })
	pingLocations = func(_ context.Context, targets []proxy.Candidate, _ string, _ func(proxy.LocationPing)) []proxy.LocationPing {
		return []proxy.LocationPing{
			{Code: "NL", Name: "Netherlands", PingMS: 42},
			{Code: "DE", Name: "Germany", PingMS: 88},
			{Code: "FR", Name: "France", Error: "timeout"},
		}
	}

	if _, _, err := d.PingAll(context.Background(), nil, true, PingProgress{}); err != nil {
		t.Fatal(err)
	}
	st := d.MonitorStatus()
	if st.Pings["nl"] != 42 || st.Pings["de"] != 88 || st.Pings["fr"] != -1 {
		t.Fatalf("manual PingAll did not sync into MonitorStatus.Pings: %+v", st.Pings)
	}

	// Background monitor updates must also merge back into d.pings.
	d.recordMonitorPings([]string{"de", "nl", "fr"}, []proxy.LocationPing{
		{Code: "NL", PingMS: 95},
		{Code: "DE", PingMS: 31},
		{Code: "FR", PingMS: 60},
	})
	locPings, _ := d.lastPings()
	byCode := map[string]proxy.LocationPing{}
	for _, p := range locPings {
		byCode[p.Code] = p
	}
	if byCode["DE"].PingMS != 31 || byCode["NL"].PingMS != 95 || !byCode["FR"].OK() || byCode["FR"].PingMS != 60 {
		t.Fatalf("recordMonitorPings did not sync back into lastPings: %+v", byCode)
	}
	if locPings[0].Code != "DE" || locPings[1].Code != "FR" || locPings[2].Code != "NL" {
		t.Fatalf("lastPings not sorted by updated ping: %+v", locPings)
	}
}

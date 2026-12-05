package proxy

import (
	"context"
	"errors"
	"net/netip"
	"sync/atomic"
	"testing"

	"github.com/meiyou313/Minab-VPN-Plus/core/internal/routing"
)

func TestCleanExitDNSBlocksDoHAndSkipsRoutingLookup(t *testing.T) {
	t.Parallel()

	upstream := &countingOpener{}
	routed := NewRoutedOpener(upstream)

	var lookups atomic.Int32
	routed.lookup = func(context.Context, string) ([]netip.Addr, error) {
		lookups.Add(1)
		return []netip.Addr{netip.MustParseAddr("1.2.3.4")}, nil
	}
	router, err := routing.New(routing.Config{
		Direct:         []string{"10.0.0.0/8"},
		ResolveDomains: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	routed.SetRouter(router)
	routed.SetCleanExitDNS(true)

	// Competing DoH / DoT / canary endpoints must be blocked on both TCP and UDP.
	for _, target := range []string{
		"dns.google:443",
		"cloudflare-dns.com:443",
		"1.1.1.1:443",
		"8.8.8.8:443",
		"use-application-dns.net:443",
		"mask.icloud.com:443",
		"1.1.1.1:853",
	} {
		if _, err := routed.OpenTunnel(target); !errors.Is(err, ErrBlockedByRule) {
			t.Fatalf("TCP %s while CleanExitDNS on: got %v, want ErrBlockedByRule", target, err)
		}
		if _, err := routed.OpenUDP(target, ""); !errors.Is(err, ErrBlockedByRule) {
			t.Fatalf("UDP %s while CleanExitDNS on: got %v, want ErrBlockedByRule", target, err)
		}
	}

	// Normal site goes through Mozilla without calling o.lookup.
	conn, err := routed.OpenTunnel("browserleaks.com:443")
	if err != nil {
		t.Fatalf("normal target: %v", err)
	}
	_ = conn.Close()
	if got := lookups.Load(); got != 0 {
		t.Fatalf("o.lookup called %d times with CleanExitDNS on, want 0", got)
	}

	// Toggling CleanExitDNS off restores normal routing lookup and DoH access.
	routed.SetCleanExitDNS(false)
	conn, err = routed.OpenTunnel("dns.google:443")
	if err != nil {
		t.Fatalf("dns.google after CleanExitDNS off: %v", err)
	}
	_ = conn.Close()
	if got := lookups.Load(); got == 0 {
		t.Fatal("expected o.lookup to be called once CleanExitDNS is turned off")
	}
}

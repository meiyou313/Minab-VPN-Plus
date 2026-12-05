package tun

import (
	"testing"

	"golang.org/x/net/dns/dnsmessage"
)

func TestFakeDNSCleanDNSRefusesCanaryDomains(t *testing.T) {
	f := NewDesktopFakeDNS()
	f.SetCleanDNS(true)

	for _, name := range []string{
		"use-application-dns.net.",
		"mask.icloud.com.",
		"mask-h2.icloud.com.",
	} {
		msg, addrs := answers(t, f, name, dnsmessage.TypeA)
		if msg.Header.RCode != dnsmessage.RCodeNameError {
			t.Fatalf("%s with CleanDNS on: RCode = %v, want NXDOMAIN", name, msg.Header.RCode)
		}
		if len(addrs) != 0 {
			t.Fatalf("%s with CleanDNS on: got %v, want no answers", name, addrs)
		}
	}

	// Normal domain still gets a fake address.
	msg, addrs := answers(t, f, "browserleaks.com.", dnsmessage.TypeA)
	if msg.Header.RCode != dnsmessage.RCodeSuccess || len(addrs) != 1 || !IsFake(addrs[0]) {
		t.Fatalf("normal domain reply unexpected: header=%+v addrs=%v", msg.Header, addrs)
	}

	// Turning CleanDNS off restores fake address for canary domains.
	f.SetCleanDNS(false)
	msg, addrs = answers(t, f, "use-application-dns.net.", dnsmessage.TypeA)
	if msg.Header.RCode != dnsmessage.RCodeSuccess || len(addrs) != 1 {
		t.Fatalf("canary after CleanDNS off: header=%+v addrs=%v", msg.Header, addrs)
	}
}

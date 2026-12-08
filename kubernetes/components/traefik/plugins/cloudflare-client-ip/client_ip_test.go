package cloudflareclientip

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

// seen is what the next handler got.
type seen struct {
	remoteAddr    string
	realIP        string
	forwardedFor  []string
	connectingIPs []string
}

func serve(t *testing.T, remoteAddr string, header http.Header) seen {
	t.Helper()
	// Filled field by field through a pointer: Yaegi 0.16 loses a whole struct assigned to a
	// variable the closure captured.
	got := &seen{}
	next := http.HandlerFunc(func(_ http.ResponseWriter, req *http.Request) {
		got.remoteAddr = req.RemoteAddr
		got.realIP = req.Header.Get("X-Real-Ip")
		got.forwardedFor = req.Header.Values("X-Forwarded-For")
		got.connectingIPs = req.Header.Values("CF-Connecting-Ip")
	})
	handler, err := New(context.Background(), next, CreateConfig(), "cloudflare-client-ip")
	if err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodGet, "https://example.test/", nil)
	req.RemoteAddr = remoteAddr
	req.Header = header
	handler.ServeHTTP(httptest.NewRecorder(), req)
	return *got
}

// The edge's address and the headers Traefik's entry point sets, as the plugin finds them.
const edge = "172.70.1.1:41234"

func edgeHeaders(connectingIPs ...string) http.Header {
	h := http.Header{}
	h.Set("X-Real-Ip", "172.70.1.1")
	for _, v := range connectingIPs {
		h.Add("CF-Connecting-Ip", v)
	}
	return h
}

func TestVisitorBecomesTheClient(t *testing.T) {
	for _, c := range []struct {
		name       string
		header     string
		remoteAddr string
		realIP     string
	}{
		{"IPv4", "192.0.2.10", "192.0.2.10:41234", "192.0.2.10"},
		{"IPv6", "2001:db8::10", "[2001:db8::10]:41234", "2001:db8::10"},
		{"IPv4 written as IPv6", "::ffff:192.0.2.10", "192.0.2.10:41234", "192.0.2.10"},
		{"spaces around it", " 192.0.2.10 ", "192.0.2.10:41234", "192.0.2.10"},
		{"IPv6 in another spelling", "2001:DB8:0:0::10", "[2001:db8::10]:41234", "2001:db8::10"},
	} {
		t.Run(c.name, func(t *testing.T) {
			got := serve(t, edge, edgeHeaders(c.header))
			if got.remoteAddr != c.remoteAddr {
				t.Errorf("RemoteAddr %q, want %q", got.remoteAddr, c.remoteAddr)
			}
			if got.realIP != c.realIP {
				t.Errorf("X-Real-Ip %q, want %q", got.realIP, c.realIP)
			}
			if len(got.forwardedFor) != 0 {
				t.Errorf("X-Forwarded-For %q, want none", got.forwardedFor)
			}
			if len(got.connectingIPs) != 1 || got.connectingIPs[0] != c.header {
				t.Errorf("CF-Connecting-Ip %q, want it unchanged", got.connectingIPs)
			}
		})
	}
}

// Traefik's proxy appends RemoteAddr's host to X-Forwarded-For, so anything left in it would come
// before the visitor.
func TestForwardedForIsDeleted(t *testing.T) {
	h := edgeHeaders("192.0.2.10")
	h.Add("X-Forwarded-For", "203.0.113.66")
	h.Add("X-Forwarded-For", "198.51.100.7, 172.70.1.1")
	got := serve(t, edge, h)
	if len(got.forwardedFor) != 0 {
		t.Errorf("X-Forwarded-For %q, want none", got.forwardedFor)
	}
	if got.remoteAddr != "192.0.2.10:41234" {
		t.Errorf("RemoteAddr %q", got.remoteAddr)
	}
}

func TestPortWithoutOneIsZero(t *testing.T) {
	got := serve(t, "172.70.1.1", edgeHeaders("192.0.2.10"))
	if got.remoteAddr != "192.0.2.10:0" {
		t.Errorf("RemoteAddr %q, want 192.0.2.10:0", got.remoteAddr)
	}
}

func TestRequestIsUntouchedWithoutOnePlainAddress(t *testing.T) {
	for _, c := range []struct {
		name   string
		values []string
	}{
		{"absent", nil},
		{"empty", []string{""}},
		{"not an address", []string{"visitor.example"}},
		{"address with a port", []string{"192.0.2.10:443"}},
		{"a list", []string{"192.0.2.10, 198.51.100.7"}},
		{"a list without spaces", []string{"192.0.2.10,198.51.100.7"}},
		{"two fields", []string{"192.0.2.10", "198.51.100.7"}},
		{"two equal fields", []string{"192.0.2.10", "192.0.2.10"}},
		{"IPv6 with a zone", []string{"fe80::1%eth0"}},
		{"IPv6 in brackets", []string{"[2001:db8::10]"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			h := edgeHeaders(c.values...)
			h.Add("X-Forwarded-For", "203.0.113.66")
			got := serve(t, edge, h)
			if got.remoteAddr != edge {
				t.Errorf("RemoteAddr %q, want %q", got.remoteAddr, edge)
			}
			if got.realIP != "172.70.1.1" {
				t.Errorf("X-Real-Ip %q, want it unchanged", got.realIP)
			}
			if len(got.forwardedFor) != 1 || got.forwardedFor[0] != "203.0.113.66" {
				t.Errorf("X-Forwarded-For %q, want it unchanged", got.forwardedFor)
			}
			if len(got.connectingIPs) != len(c.values) {
				t.Errorf("CF-Connecting-Ip %q, want it unchanged", got.connectingIPs)
			}
		})
	}
}

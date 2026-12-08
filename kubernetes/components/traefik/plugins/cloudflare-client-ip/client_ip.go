// Package cloudflareclientip is a Traefik middleware that makes the visitor's address Cloudflare
// passes on (CF-Connecting-IP) the request's client address, in place of the Cloudflare server that
// connected (kubernetes/components/traefik/README.md, "Cloudflare client IP"). It runs only behind
// cloudflare-allowlist, so the header can only be Cloudflare's. It runs in Traefik's Go
// interpreter (Yaegi 0.16), so: standard library only.
package cloudflareclientip

import (
	"context"
	"net"
	"net/http"
	"net/netip"
	"strings"
)

// Config is empty: the middleware has no settings.
type Config struct{}

func CreateConfig() *Config {
	return &Config{}
}

type ClientIP struct {
	next http.Handler
}

func New(_ context.Context, next http.Handler, _ *Config, _ string) (http.Handler, error) {
	return &ClientIP{next: next}, nil
}

// ServeHTTP sets the visitor's address where Traefik and the app look for the client: X-Real-Ip,
// and RemoteAddr, which every later middleware (forwardAuth among them) reads and Traefik's proxy
// appends to X-Forwarded-For. X-Forwarded-For is deleted first, so the app gets the visitor alone -
// setting it here is not enough, the proxy would append the edge after it. A header that is not one
// plain address changes nothing: the request goes on with Cloudflare's address, as without the
// plugin.
func (c *ClientIP) ServeHTTP(rw http.ResponseWriter, req *http.Request) {
	if ip, ok := visitor(req.Header); ok {
		req.Header.Set("X-Real-Ip", ip)
		// Traefik's server always sets host:port; "0" keeps the proxy writing X-Forwarded-For
		// should one ever come without a port, since it skips an address it cannot split.
		_, port, err := net.SplitHostPort(req.RemoteAddr)
		if err != nil {
			port = "0"
		}
		req.RemoteAddr = net.JoinHostPort(ip, port)
		req.Header.Del("X-Forwarded-For")
	}
	c.next.ServeHTTP(rw, req)
}

// visitor is the address in CF-Connecting-IP when the header is one field holding one address. An
// IPv4 address written as IPv6 (::ffff:a.b.c.d) comes back as IPv4; one with a zone is refused,
// since no visitor on the internet has one.
func visitor(h http.Header) (string, bool) {
	values := h.Values("CF-Connecting-Ip")
	if len(values) != 1 {
		return "", false
	}
	value := strings.TrimSpace(values[0])
	if strings.Contains(value, ",") {
		return "", false
	}
	addr, err := netip.ParseAddr(value)
	if err != nil || addr.Zone() != "" {
		return "", false
	}
	return addr.Unmap().String(), true
}

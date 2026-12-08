package cloudflareclientip

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"sort"
	"strings"
	"testing"
)

// sourceFiles are what Traefik loads: go.mod, the manifest and every non-test .go file.
func sourceFiles(t *testing.T) []string {
	t.Helper()
	files := []string{"go.mod", ".traefik.yml"}
	gos, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	sort.Strings(gos)
	for _, f := range gos {
		if !strings.HasSuffix(f, "_test.go") {
			files = append(files, f)
		}
	}
	return files
}

// Traefik reads the plugin only at start; the hash in helmchartconfig.yaml changes with the source
// and so rolls Traefik.
func TestHelmChartConfigNamesThisSource(t *testing.T) {
	h := sha256.New()
	for _, name := range sourceFiles(t) {
		b, err := os.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		h.Write([]byte(name + "\x00"))
		h.Write(b)
	}
	want := hex.EncodeToString(h.Sum(nil))[:16]

	config, err := os.ReadFile("../../helmchartconfig.yaml")
	if err != nil {
		t.Fatal(err)
	}
	m := regexp.MustCompile(`cloudflare-client-ip/source: "([0-9a-f]*)"`).FindSubmatch(config)
	if m == nil || string(m[1]) != want {
		t.Fatalf(`helmchartconfig.yaml must carry cloudflare-client-ip/source: "%s"`, want)
	}
}

// The ConfigMap Traefik loads the plugin from must carry exactly these files.
func TestKustomizationListsEverySourceFile(t *testing.T) {
	k, err := os.ReadFile("../../kustomization.yaml")
	if err != nil {
		t.Fatal(err)
	}
	listed := map[string]bool{}
	for _, m := range regexp.MustCompile(`plugins/cloudflare-client-ip/([^\s]+)`).FindAllSubmatch(k, -1) {
		listed[string(m[1])] = true
	}
	for _, f := range sourceFiles(t) {
		if !listed[f] {
			t.Errorf("kustomization.yaml does not list plugins/cloudflare-client-ip/%s", f)
		}
		delete(listed, f)
	}
	for f := range listed {
		t.Errorf("kustomization.yaml lists plugins/cloudflare-client-ip/%s, which is not a source file", f)
	}
}

// The plugin's Middleware, one copy per app (kubernetes/charts/cloudflare-only).
const middlewareFile = "../../../../charts/cloudflare-only/files/middleware.yaml"

// The Middleware's settings must be ones New accepts: Traefik decodes them by field name, in any
// case, and a value New refuses breaks every route that uses the Middleware. Config has no fields,
// so any setting is one too many.
func TestMiddlewareSettingsAreAccepted(t *testing.T) {
	b, err := os.ReadFile(middlewareFile)
	if err != nil {
		t.Fatal(err)
	}
	fields := reflect.ValueOf(CreateConfig()).Elem()
	found := false
	indent := -1
	for _, line := range strings.Split(string(b), "\n") {
		setting := strings.TrimSpace(line)
		depth := len(line) - len(strings.TrimLeft(line, " "))
		if key, value, _ := strings.Cut(setting, ":"); key == "cloudflare-client-ip" {
			found = true
			if strings.TrimSpace(value) == "{}" {
				break
			}
			indent = depth
			continue
		}
		if indent < 0 || setting == "" || strings.HasPrefix(setting, "#") {
			continue
		}
		if depth <= indent {
			break
		}
		key, _, _ := strings.Cut(strings.TrimPrefix(setting, "- "), ":")
		field := fields.FieldByNameFunc(func(name string) bool { return strings.EqualFold(name, key) })
		if !field.IsValid() {
			t.Fatalf("%s: %s is no setting of Config", middlewareFile, key)
		}
	}
	if !found {
		t.Fatalf("%s has no cloudflare-client-ip Middleware", middlewareFile)
	}
	if _, err := New(context.Background(), http.NotFoundHandler(), CreateConfig(), "cloudflare-client-ip"); err != nil {
		t.Fatalf("%s: %v", middlewareFile, err)
	}
}

// The plugin only acts inside the cloudflare-only chain, right after the allowlist that proves a
// request comes from Cloudflare: earlier it would trust any client's CF-Connecting-IP, later the
// rate limit and the upload scan would still see Cloudflare's edge.
func TestChainRunsItAfterTheAllowlist(t *testing.T) {
	b, err := os.ReadFile(middlewareFile)
	if err != nil {
		t.Fatal(err)
	}
	var chain []string
	inChain := false
	for _, line := range strings.Split(string(b), "\n") {
		setting := strings.TrimSpace(line)
		switch {
		case setting == "chain:":
			inChain = true
		case inChain && strings.HasPrefix(setting, "- name:"):
			chain = append(chain, strings.TrimSpace(strings.TrimPrefix(setting, "- name:")))
		case inChain && setting == "---":
			inChain = false
		}
	}
	for i, name := range chain {
		if name == "cloudflare-allowlist" && i+1 < len(chain) && chain[i+1] == "cloudflare-client-ip" {
			return
		}
	}
	t.Fatalf("%s: the chain %v must name cloudflare-client-ip directly after cloudflare-allowlist", middlewareFile, chain)
}

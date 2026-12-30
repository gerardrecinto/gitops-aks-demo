package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func get(t *testing.T, cfg Config, path string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	NewHandler(cfg).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
	return rec
}

func TestHealth(t *testing.T) {
	rec := get(t, Config{}, "/health")
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"ok"`) {
		t.Fatalf("got %d %s", rec.Code, rec.Body)
	}
}

func TestVersionReportsBuildAndEnvironment(t *testing.T) {
	rec := get(t, Config{Version: "abc1234", Environment: "dev"}, "/version")
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if body["version"] != "abc1234" || body["environment"] != "dev" {
		t.Fatalf("unexpected body %v", body)
	}
}

func TestVersionNeverReturnsTheSecret(t *testing.T) {
	rec := get(t, Config{APIKeyPresent: true}, "/version")
	if !strings.Contains(rec.Body.String(), `"api_key_configured":true`) {
		t.Fatalf("flag missing: %s", rec.Body)
	}
}

func TestItems(t *testing.T) {
	var got []item
	if err := json.Unmarshal(get(t, Config{}, "/api/items").Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	if len(got) != 3 {
		t.Fatalf("want 3 items, got %d", len(got))
	}
}

func TestMetricsExposed(t *testing.T) {
	if rec := get(t, Config{}, "/metrics"); rec.Code != http.StatusOK {
		t.Fatalf("got %d", rec.Code)
	}
}

func TestUnknownMethodRejected(t *testing.T) {
	rec := httptest.NewRecorder()
	NewHandler(Config{}).ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/health", nil))
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("got %d", rec.Code)
	}
}

func TestMetricsCountRequestsButNotProbes(t *testing.T) {
	h := NewHandler(Config{})
	for _, path := range []string{"/api/items", "/api/items", "/health"} {
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, path, nil))
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/metrics", nil))
	body := rec.Body.String()
	for _, want := range []string{
		`http_requests_total{code="200",route="/api/items"} 2`,
		`http_requests_total{code="500",route="/api/items"} 0`,
		`http_request_duration_seconds_count{route="/api/items"} 2`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("missing %s", want)
		}
	}
	if strings.Contains(body, `route="/health"`) {
		t.Error("/health must not count toward the SLO")
	}
}

func TestInjectedFaultFailsRequestsAndIsCounted(t *testing.T) {
	h := NewHandler(Config{Fault: Fault{ErrorRate: 1}})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/items", nil))
	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("got %d", rec.Code)
	}
	if got := get(t, Config{Fault: Fault{ErrorRate: 1}}, "/health"); got.Code != http.StatusOK {
		t.Fatalf("health must ignore the fault, got %d", got.Code)
	}
	m := httptest.NewRecorder()
	h.ServeHTTP(m, httptest.NewRequest(http.MethodGet, "/metrics", nil))
	if !strings.Contains(m.Body.String(), `http_requests_total{code="500",route="/api/items"} 1`) {
		t.Error("the failed request was not counted")
	}
}

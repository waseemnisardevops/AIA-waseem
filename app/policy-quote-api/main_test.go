package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestHealthHandler(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	w := httptest.NewRecorder()

	healthHandler(w, req)

	if w.Code != http.StatusOK {
		t.Errorf("expected status 200, got %d", w.Code)
	}

	body := w.Body.String()
	if !strings.Contains(body, "healthy") {
		t.Errorf("expected body to contain 'healthy', got: %s", body)
	}
}

func TestQuoteHandler_SecretNotMounted(t *testing.T) {
	old := secretPath
	secretPath = filepath.Join(t.TempDir(), "does-not-exist")
	defer func() { secretPath = old }()

	w := httptest.NewRecorder()
	quoteHandler(w, httptest.NewRequest(http.MethodGet, "/quote", nil))

	if w.Code != http.StatusServiceUnavailable {
		t.Errorf("expected 503 when secret not mounted, got %d", w.Code)
	}
}

func TestQuoteHandler_SecretMountedAndRotated(t *testing.T) {
	old := secretPath
	secretPath = filepath.Join(t.TempDir(), "db-password")
	defer func() { secretPath = old }()

	call := func() (int, string) {
		w := httptest.NewRecorder()
		quoteHandler(w, httptest.NewRequest(http.MethodGet, "/quote", nil))
		return w.Code, w.Body.String()
	}

	if err := os.WriteFile(secretPath, []byte("supersecretpassword123\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	code, body := call()
	if code != http.StatusOK || !strings.Contains(body, `"length":22`) {
		t.Fatalf("unexpected response: %d %s", code, body)
	}
	if strings.Contains(body, "supersecretpassword123") {
		t.Fatal("response must never contain the secret value")
	}

	// Rotation: the file changes in place; the next request sees the new value.
	if err := os.WriteFile(secretPath, []byte("rotated-value"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, body = call(); !strings.Contains(body, `"length":13`) {
		t.Errorf("rotated secret not picked up: %s", body)
	}
}

func TestQuoteHandler_EmptySecret(t *testing.T) {
	old := secretPath
	secretPath = filepath.Join(t.TempDir(), "db-password")
	defer func() { secretPath = old }()
	if err := os.WriteFile(secretPath, []byte("  \n"), 0o600); err != nil {
		t.Fatal(err)
	}
	w := httptest.NewRecorder()
	quoteHandler(w, httptest.NewRequest(http.MethodGet, "/quote", nil))
	if w.Code != http.StatusInternalServerError {
		t.Errorf("expected 500 for empty secret, got %d", w.Code)
	}
}

func TestRootHandler(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	w := httptest.NewRecorder()

	rootHandler(w, req)

	if w.Code != http.StatusOK {
		t.Errorf("expected status 200, got %d", w.Code)
	}

	body := w.Body.String()
	if !strings.Contains(body, "policy-quote-api") {
		t.Errorf("expected body to contain service name, got: %s", body)
	}
}

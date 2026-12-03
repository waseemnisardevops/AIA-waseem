// policy-quote-api — Kestrel Life sample application
//
// A minimal Go HTTP service demonstrating:
//   - Health endpoint (GET /health)
//   - Quote endpoint (GET /quote) — reads a secret mounted via CSI driver
//
// The secret is mounted at /mnt/secrets/db-password by the Secrets Store
// CSI driver (B5). The pod uses Workload Identity — no stored credentials.
//
// Build: docker build -t policy-quote-api .
// Run:   docker run -p 8080:8080 policy-quote-api

package main

import (
	"fmt"
	"log"
	"net/http"
	"os"
	"strings"
	"time"
)

const port = "8080"

// secretPath is where the CSI driver mounts the secret. It is a variable so
// tests can point it at a temporary file.
var secretPath = "/mnt/secrets/db-password"

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("/health", healthHandler)
	mux.HandleFunc("/quote", quoteHandler)
	mux.HandleFunc("/", rootHandler)

	srv := &http.Server{
		Addr:         ":" + port,
		Handler:      mux,
		ReadTimeout:  10 * time.Second,
		WriteTimeout: 10 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	log.Printf("policy-quote-api starting on port %s", port)
	if err := srv.ListenAndServe(); err != nil {
		log.Fatalf("server failed: %v", err)
	}
}

// healthHandler returns 200 OK — used by K8s liveness and readiness probes.
func healthHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	fmt.Fprintln(w, `{"status":"healthy","service":"policy-quote-api"}`)
}

// quoteHandler reads a secret from the CSI-mounted path and returns a masked
// confirmation that the secret was successfully read.
//
// The actual secret value is never logged or returned — only its length and
// first character are shown as evidence that the mount works.
func quoteHandler(w http.ResponseWriter, r *http.Request) {
	secret, err := os.ReadFile(secretPath)
	if err != nil {
		// Secret not mounted — expected in local dev without Key Vault
		http.Error(w, `{"error":"secret not available","hint":"ensure CSI driver mount is configured"}`, http.StatusServiceUnavailable)
		log.Printf("WARN: could not read secret from %s: %v", secretPath, err)
		return
	}

	secretStr := strings.TrimSpace(string(secret))
	if len(secretStr) == 0 {
		http.Error(w, `{"error":"secret is empty"}`, http.StatusInternalServerError)
		return
	}

	// Mask the secret — never log or return the actual value
	masked := string(secretStr[0]) + strings.Repeat("*", len(secretStr)-1)

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	fmt.Fprintf(w, `{"status":"ok","secret_read":true,"masked_value":"%s","length":%d}`,
		masked, len(secretStr))
	log.Printf("INFO: /quote called — secret read successfully (length=%d)", len(secretStr))
}

func rootHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	fmt.Fprintln(w, `{"service":"policy-quote-api","version":"1.0.0","endpoints":["/health","/quote"]}`)
}

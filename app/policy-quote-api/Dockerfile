# Multi-stage build — produces a minimal, non-root distroless image (R6)
# Stage 1: Build
FROM golang:1.22-alpine AS builder

WORKDIR /src

COPY go.mod ./
RUN go mod download

COPY . .

# Build a fully static binary (no libc dependency — works in distroless)
RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
    go build -ldflags="-w -s" -o /policy-quote-api .

# Run tests during build (fail fast)
RUN go test ./...

# Stage 2: Runtime — distroless/static (no shell, no package manager, minimal attack surface)
FROM gcr.io/distroless/static:nonroot

LABEL org.opencontainers.image.title="policy-quote-api" \
      org.opencontainers.image.description="Kestrel Life sample application" \
      org.opencontainers.image.vendor="Kestrel Life" \
      org.opencontainers.image.source="https://github.com/kestrel-life/platform"

# Copy binary from builder
COPY --from=builder /policy-quote-api /policy-quote-api

# R6: Run as non-root (UID 65532 is the nonroot user in distroless)
USER 65532:65532

# Secret mount point (populated by CSI driver at runtime — B5)
# The directory is created as part of the distroless image spec;
# in practice the CSI driver mounts it into the pod filesystem.

EXPOSE 8080

ENTRYPOINT ["/policy-quote-api"]

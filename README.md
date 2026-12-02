# Kestrel Life — DevOps Platform

**Candidate submission for AIA DevOps Architect Technical Assessment**

This repository contains the design and implementation of a shared, secure path to production for Kestrel Life's eight business units across Azure (primary) and Alibaba Cloud (China BU).

---

## How to Read This Repository

| Start here | Then go to |
|-----------|-----------|
| `docs/architecture/overview.md` — five Mermaid diagrams of the full platform | `docs/adr/` — five ADRs covering key decisions |
| `docs/traceability.md` — R1–R12 mapped to code | `docs/assumptions.md` — open questions |
| `infra/azure/` — Terraform for AKS, Key Vault, ACR, network | `infra/alicloud/` — Alibaba Cloud skeleton |
| `policy/` — OPA, Kyverno, Azure Policy | `.github/workflows/` — infra and app pipelines |
| `app/policy-quote-api/` — sample Go application | `deploy/` — K8s manifests and CSI secret mount |

---

## Platform Summary

| Dimension | Choice |
|-----------|--------|
| Primary cloud | Azure — Southeast Asia (primary), East Asia (DR) |
| Second cloud | Alibaba Cloud — cn-shanghai (China BU, R10) |
| Kubernetes | AKS (shared cluster, namespace-per-BU) + ACK (China BU) |
| CI/CD (Azure BUs) | GitHub Actions with OIDC federation (R2, R3) |
| CI/CD (China BU) | Self-managed GitLab with RRSA federation (R9, R10) |
| Deployment | Flux CD (GitOps, pull-based — resolves R1 vs R2 tension) |
| Secret management | Azure Key Vault + Secrets Store CSI driver (R3, R4, R5) |
| Image signing | ACR + Notation (Notary v2) + Key Vault signing key (R6) |
| Policy enforcement | Checkov + Conftest (IaC), Azure Policy (cloud), Kyverno (K8s) |
| Resource prefix | `ksl` |
| Address space | `10.42.0.0/16` |

---

## Running the Pipelines

Both pipelines run without a cloud account. The infra pipeline uses `terraform init -backend=false` and validates/lints without applying. The app pipeline builds the container image, runs Trivy and Syft, and runs the Kyverno admission tests in a `kind` cluster.

**Pipeline status:** See the Actions tab on this repository.

If a job fails, the reason is noted in that job's log and in the README section below.

### Infrastructure pipeline jobs

```
format → validate → lint → security-scan → policy-check → plan
```

### Application pipeline jobs

```
build-test → container-build → scan → sbom → k8s-policy-test → push-sign → deploy-prod
```

`push-sign` and `deploy-prod` only run on push to `main` (not PRs). `deploy-prod` requires a manual approval in the GitHub `production` environment.

---

## Running Policy Tests Locally

Requires: `opa` CLI

```bash
# Run OPA unit tests
opa test policy/opa/ -v

# Run Conftest against the compliant fixture
conftest test --policy policy/opa policy/opa/fixtures/compliant-plan.json

# Expect failure on the non-compliant fixture
conftest test --policy policy/opa policy/opa/fixtures/noncompliant-plan.json
```

---

## Running the Sample Application Locally

Requires: Go 1.22+

```bash
cd app/policy-quote-api
go test ./...
go run .
# GET http://localhost:8080/health  → {"status":"healthy"}
# GET http://localhost:8080/quote   → 503 (no CSI mount in local dev, expected)
```

---

## Key Architectural Decisions

| ADR | Decision |
|-----|---------|
| ADR-1 | Shared AKS cluster per region, namespace-per-BU — operable by 6 engineers |
| ADR-2 | Flux CD (GitOps pull-based deploy) — resolves private cluster vs hosted runner tension |
| ADR-3 | Three-layer policy: Checkov+OPA (IaC), Azure Policy (cloud), Kyverno (K8s) |
| ADR-4 | Azure Key Vault + CSI driver — credential-free, rotation without outage |
| ADR-5 | Alibaba Cloud with GitLab CI and RRSA — data sovereignty + CI constraint |

---

## Pipeline Job Failures

| Job | Status | Notes |
|-----|--------|-------|
| `plan` (infra) | ⚠️ Expected partial failure | No Azure credentials available; plan runs in mock mode and may fail on provider init. The validate and lint steps confirm the configuration is correct. |
| `push-sign` (app) | ⏭️ Skipped on PR | Only runs on push to main |
| `deploy-prod` (app) | ⏭️ Requires manual approval | GitHub `production` environment must have required reviewers configured |

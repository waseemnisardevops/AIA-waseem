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
| Deployment | Argo CD (GitOps, pull-based — resolves R1 vs R2 tension) |
| Secret management | Azure Key Vault + Secrets Store CSI driver (R3, R4, R5) |
| Image signing | Notation (Notary v2). CI uses a self-signed test cert; production would use a Key Vault key via the Notation plugin (not implemented) |
| Policy enforcement | Checkov + Conftest (IaC), Azure Policy (cloud), Kyverno (K8s) |
| Resource prefix | `ksl` |
| Address space | `10.42.0.0/16` |

---

## Why Terraform

- **One tool for both clouds.** The same language, review flow and policy checks cover Azure and the Alibaba Cloud BU (R7). Bicep is Azure-only.
- **Policy checks on the plan.** Checkov and OPA/Conftest read Terraform code and plan JSON, and `terraform test` runs offline with mocked providers (B1).
- **Known to most platform engineers**, which matters for a team of six (R11).

OpenTofu is a drop-in alternative; I would switch if the group objects to Terraform's licence. Bicep would be the choice only if the platform were Azure-only.

## How a BU team onboards

1. **Platform team** copies `deploy/platform/bus/bu-platform/` to a folder for the new BU, sets the namespace and the BU's Entra ID group, and adds an Argo CD project like `deploy/gitops/appproject-bu-platform.yaml`. That gives the BU a namespace with a quota, a limit range, a network policy and read-only access (ADR-1).
2. **BU team** puts its service in its own repository with a Dockerfile and Kubernetes manifests, and uses the same pipeline as `app/policy-quote-api` (build, test, Trivy gate, SBOM, signing, approval).
3. **Releases** go through Git: Argo CD pulls the change into the BU's namespace, and Kyverno checks every pod.
4. **Audit** reads the evidence per BU: see `docs/audit-evidence.md`.

The pipeline is not yet a reusable workflow that BU repositories can call; today each repository would copy it.

## Running the Pipelines

Both pipelines run without a cloud account. The infra pipeline validates, lints and scans the Terraform, then runs `terraform test` with a mocked Azure provider. The app pipeline builds the container image, runs Trivy (scan and SBOM), and runs the Kyverno admission tests in a `kind` cluster.

Cloud sign-in uses OIDC federation (`azure/login`, no client secret). The Azure side is in `infra/azure/github-oidc.tf`: a read-only **plan** identity trusted for `main` and pull requests, and a **release** identity trusted only for the `staging` environment, which may only import images into the registry. The workflow steps run only when the repository variables `AZURE_PLAN_CLIENT_ID` or `AZURE_RELEASE_CLIENT_ID`, plus `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` and `ACR_NAME`, are set, so they are skipped in this repository.

**Pipeline status:** See the Actions tab on this repository.

If a job fails, the reason is noted in that job's log and in the README section below.

### Infrastructure pipeline jobs

```
format → validate → lint → security-scan → policy-check → test → plan (Azure, OIDC; only when configured)
```

### Application pipeline jobs

```
build-test → container-build → scan (Trivy scan + SBOM) → k8s-policy-test → push-sign → deploy-prod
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

Requires: Go 1.27+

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
| ADR-2 | Argo CD (GitOps pull-based deploy) — resolves private cluster vs hosted runner tension |
| ADR-3 | Three-layer policy: Checkov+OPA (IaC), Azure Policy (cloud), Kyverno (K8s) |
| ADR-4 | Azure Key Vault + CSI driver — credential-free, rotation without outage |
| ADR-5 | Alibaba Cloud with GitLab CI and RRSA — data sovereignty + CI constraint |

---

## What runs, and what is only designed

Both pipelines are green on `main`.

| Area | Status |
|------|--------|
| Terraform fmt, validate, TFLint, Checkov (65 pass, 4 documented skips in `infra/azure/.checkov.yaml`) | Runs in CI |
| OPA unit tests and Conftest on compliant and non-compliant plan fixtures | Runs in CI |
| Go build and tests, image build, Trivy scan, CycloneDX SBOM (Trivy, kept as a build artifact) | Runs in CI |
| Kyverno admission in a kind cluster (compliant pod admitted, non-compliant rejected) | Runs in CI |
| Notation sign and verify against GHCR | Runs in CI, with a self-signed test cert |
| Signature verification at admission (R6) | Runs in CI (kind): Kyverno `verifyImages` admits a trusted signature (pinned to digest) and rejects unsigned and untrusted-signer images. Production trust anchor and ACR pattern not wired |
| `terraform test` (B1) | Runs in CI with a mocked azurerm provider: plans the real modules and asserts private AKS API, KMS encryption of Secrets, no local admin, workload identity, NAT outbound, private Key Vault with purge protection and a 180-day HSM key, private registry with no admin user, mandatory tags, and rejects an invalid `data-class`. Evidence: `infra/azure/tests/platform.tftest.hcl` |
| `terraform plan` and ACR import with OIDC sign-in | Written (`azure/login`, federated credential, no secret). Skipped: runs only when the Azure repository variables are set |
| Production approval gate | Defined via the `production` environment. Reviewers must be configured in repo settings |
| Trivy | Runs in CI. Two steps: a CRITICAL+HIGH report (non-blocking) and a gate that fails the build on any CRITICAL. Exceptions only through `app/policy-quote-api/.trivyignore.yaml`, each with an `expired_at` date. Current image: 0 findings |
| Argo CD GitOps deploy (ADR-2) | Runs in CI (kind): Argo CD syncs the app from Git (`deploy/gitops/`), reverts manual drift, and leaves rotated secrets alone. Not installed on AKS by Terraform, and the production deploy job only prints the steps |
| Runtime secret and rotation (B5) | Runs in CI (kind): the real app manifests deploy under Kyverno, the app reads a mounted secret, the secret is rotated, and the same pod serves the new value with 0 restarts. Evidence: `deploy/overlays/kind/test-rotation.sh`. Limit: a Kubernetes Secret stands in for the Key Vault CSI leg (`deploy/secretprovider/`), which needs a real Azure subscription |
| BU onboarding kit (`deploy/platform/`) | Runs in CI (kind): applied to the BU namespace and tested (read-only access, no Secrets, no other namespaces, limit range and quota reject oversized pods). Network policy is applied, not tested in kind |
| Compliance evidence per BU | Runs in CI: artifact `compliance-evidence` and the run summary (control results, per-BU policy reports, guardrails, Argo CD state, namespaces with no BU owner) and artifact `scan-evidence` (SBOM and Trivy results). See `docs/audit-evidence.md` |
| Azure Policy definitions and assignments (`policy/azure-policy`) | Formatted and validated in CI. Not applied (no Azure account) |
| Alibaba Cloud IaC | Skeleton, not validated |

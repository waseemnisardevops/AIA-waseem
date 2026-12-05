# ADR-5: Approach for the Second Cloud (China BU — Alibaba Cloud)

**Status:** Accepted  
**Date:** 2025-07  
**Deciders:** Platform Architect, China BU Lead, Security Lead, Legal/Compliance

---

## Context

R10 defines specific constraints for the China BU:
1. The China BU runs on Alibaba Cloud in mainland China.
2. Customer personal data, and the keys that protect it, must stay in mainland China.
3. Access from mainland China to GitHub.com and to the Azure platform is slow and not reliable.

Additionally, R9 states that the BU currently uses self-managed GitLab (hosted in mainland China) for CI/CD and cannot move to GitHub for at least 12 months.

The question is: how do we apply the same platform controls to the China BU while respecting data sovereignty, CI tool constraints, and the unreliable connectivity to GitHub and Azure?

---

## Options Considered

### Option A: Extend the Azure platform to China via Azure China (21Vianet)
- **Description:** Use Azure operated by 21Vianet (the separate Azure region in China).
- **Pros:** Same tooling (Azure Policy, AKS, Key Vault).
- **Cons:** Azure China (21Vianet) is a separate entity with separate APIs, different SLAs, and Azure AD is not globally federated with Azure China. GitHub Actions OIDC federation does not work with Azure China. The brief specifies Alibaba Cloud for this BU. Dismissed.

### Option B: Deploy the platform to Alibaba Cloud, use the existing GitLab CI, minimise dependencies on GitHub and Azure
- **Description:** Mirror the platform building blocks on Alibaba Cloud: ACK (Kubernetes), Alibaba KMS (key management), Alibaba ACR (container registry). Use the self-managed GitLab CI (hosted in China) for all pipeline steps. Use RRSA for credential-free workload identity.
- **Pros:** Satisfies all constraints: data stays in China, CI runs locally, no GitHub/Azure dependency.
- **Cons:** Two separate platforms to maintain; Alibaba Cloud tooling is less mature than Azure in some areas; the platform team needs Alibaba Cloud expertise.

### Option C: Hybrid — GitLab CI with shared GitHub Actions templates
- **Description:** GitLab CI runs the pipeline steps locally in China, but imports pipeline templates from a shared GitHub repository.
- **Pros:** Reuses the same pipeline logic.
- **Cons:** Requires GitLab to reach GitHub — the brief says this connection is slow and unreliable. Dismissed as a primary mechanism (can be used for initial sync only).

---

## Decision

**Option B: Alibaba Cloud with self-managed GitLab CI.**

### Platform components (China BU)

| Azure Component | Alibaba Cloud Equivalent |
|----------------|--------------------------|
| AKS | ACK (Alibaba Container Service for Kubernetes) |
| Azure Key Vault (CMK) | Alibaba KMS with HSM protection |
| Azure Container Registry | Alibaba Container Registry (ACR) |
| Azure Workload Identity | RRSA (RAM Roles for Service Accounts) |
| GitHub Actions (OIDC) | GitLab CI with OIDC → Alibaba RAM |
| Azure Monitor / Log Analytics | Alibaba Cloud Monitor + ActionTrail |
| Azure Policy | Alibaba Cloud Config |

### CI pipeline in China (R9)

The GitLab CI pipeline in mainland China must meet the same controls as the GitHub Actions pipeline. Parity is achieved by:
1. Storing the same pipeline template logic (lint, scan, sign, deploy) in the internal GitLab instance.
2. Using RRSA OIDC federation for all cloud access — no stored access keys in GitLab CI variables.
3. Using Trivy (open-source; scanning and SBOM in one tool) for scanning and SBOM. Its vulnerability database must be mirrored inside China, because downloads from outside are unreliable (R10).
4. Using Notation with an Alibaba KMS signing key for image signing.
5. The same Kyverno policies deployed to ACK as on AKS.

### Data sovereignty controls

- All KMS keys are created in `cn-shanghai` (or `cn-beijing` as DR) with `origin: Aliyun_KMS` and `protectionLevel: HSM`. Key material never leaves mainland China.
- Alibaba ACR is deployed in `cn-shanghai`. No cross-region replication to regions outside China.
- Application secrets are stored in Alibaba KMS, accessed via RRSA — no data leaves the VPC.

### Transition path (R9 — 3-month timeline)

The GitLab BU must meet the same pipeline controls within 3 months before it moves to the standard GitHub pipeline (if that transition ever occurs). The 3-month plan:

| Month | Deliverable |
|-------|------------|
| M1 | RRSA federation configured; no long-lived access keys in GitLab CI variables |
| M1 | Trivy (scan and SBOM) added to GitLab CI pipeline |
| M2 | Notation image signing configured with Alibaba KMS key |
| M2 | Kyverno policies deployed to ACK; registry restriction enforced |
| M3 | Alibaba Cloud Config rules deployed; compliance view available |
| M3 | Pipeline controls verified against the same test matrix as GitHub Actions |

---

## Consequences

- **Positive:** Data sovereignty satisfied; no reliability dependency on GitHub or Azure; GitLab BU gets a compliant pipeline within 3 months.
- **Negative:** Platform team needs to maintain expertise in both Azure and Alibaba Cloud tooling; two compliance dashboards (Azure Defender + Alibaba Security Center) — mitigated by log forwarding to a central SIEM where regulations permit.
- **Risk:** Alibaba Cloud API surface and SDK versions differ from Azure. Terraform `aliyun/alicloud` provider is less mature than `hashicorp/azurerm`. Mitigated by pinning provider versions and testing before upgrades.

---

## What Would Change This Decision

- If a future regulation prohibits log forwarding outside mainland China entirely, the central SIEM integration must be dropped and compliance evidence kept locally.
- If the China BU moves to GitHub (after the 12-month constraint), reassess whether to migrate from Alibaba Cloud to Azure China or continue with Alibaba Cloud + GitHub Actions.
- If HashiCorp Vault is adopted group-wide (see ADR-4), consider deploying a Vault cluster in mainland China for the China BU's secret management.

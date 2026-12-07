# Rollout Plan (A5)

This document covers how BUs move from audit to enforcement mode, how the exception process works, and how the legacy CI BU meets the same controls.

---

## Phase 1: Foundation (Weeks 1–4)

**Goal:** Platform infrastructure deployed; audit mode policies active; no BU is blocked.

| Week | Activity | Owner |
|------|----------|-------|
| 1 | Deploy Azure platform (AKS, Key Vault, ACR, network) via Terraform | Platform team |
| 1 | Deploy Argo CD to each cluster; create one `AppProject` per BU; bootstrap GitOps | Platform team |
| 1 | Deploy Kyverno to AKS clusters in `Audit` mode | Platform team |
| 2 | Assign Azure Policy initiative at Management Group in `Audit` mode | Platform team |
| 2 | Configure per-BU compliance dashboards in Defender for Cloud | Platform team + Audit team |
| 3 | Onboard first BU (pilot): copy `deploy/platform/bus/bu-platform/` (namespace, quota, limit range, network policy, read-only role binding) and its Argo CD project | Platform team + BU1 |
| 3 | Pilot BU deploys sample workload; policy violations surfaced, not blocked | BU1 engineers |
| 4 | Review audit findings from pilot BU; update policies if false positives exist | Platform team |
| 4 | Publish exception process and documentation to all BU leads | Platform team |

---

## Phase 2: Soft Enforcement (Weeks 5–8)

**Goal:** All BUs onboarded in audit mode; teams fixing violations before enforcement date is announced.

| Week | Activity | Owner |
|------|----------|-------|
| 5–6 | Onboard remaining Azure BUs with the same kit, one folder per BU | Platform team |
| 5–6 | BU teams review audit findings; file exceptions for legitimate edge cases | BU leads |
| 7 | Confirm all exception requests reviewed; approved exceptions documented | Security Lead |
| 8 | Announce enforcement date (end of quarter, as per R8) | CTO / Platform team |

---

## Phase 3: Enforcement (End of Quarter)

**Goal:** All guardrails in Deny/Enforce mode; exception process active.

| Step | Action |
|------|--------|
| 1 | Switch Kyverno policies from `Audit` to `Enforce` on all clusters |
| 2 | Switch Azure Policy assignments from `Audit` to `Deny` |
| 3 | Confirm no BU release pipeline is broken (exception holders have approved exceptions in place) |
| 4 | Notify all BU leads that enforcement is active |

---

## Exception Process (R8)

A BU release must not be blocked without a documented, time-limited exception path.

### How to request an exception

1. The BU lead or engineer raises a **GitHub Issue** in the platform repository using the `policy-exception` template.
2. The issue must state:
   - Which policy is being excepted (policy ID and rule name)
   - Why the exception is needed (business or technical reason)
   - The proposed end date (maximum 90 days; extendable once with additional approval)
   - The compensating control in place during the exception period
3. The Security Lead and Platform Architect review within **2 business days**.
4. If approved, the platform team adds the resource/namespace to the policy exclusion list (Kyverno `exclude` block or Azure Policy exclusion scope) and sets a calendar reminder for the exception end date.
5. If the exception is not renewed before the end date, the exclusion is removed automatically by a GitOps-managed policy that re-applies the full enforcement configuration.

### Exception tracking

Exceptions are tracked as GitHub Issues, with a `docs/exceptions/` file created per approved exception and appear in the monthly compliance report to the audit team.

---

## Legacy CI BU Transition (R9)

The China BU uses self-managed GitLab (mainland China) and cannot move to GitHub for at least 12 months. It must meet the same pipeline controls within 3 months.

### 3-Month Plan

**Month 1 — Credential hygiene and scanning**

| Task | Detail |
|------|--------|
| Configure RRSA OIDC federation | GitLab CI obtains a short-lived Alibaba STS credential per job. All stored access keys removed from GitLab CI variables. |
| Add Trivy to GitLab CI pipeline | Same gate as GitHub: fail on any CRITICAL, report HIGH, time-limited exceptions file. |
| Generate SBOM with Trivy | CycloneDX SBOM for every image pushed, same as the GitHub pipeline. |
| Deploy Kyverno to ACK in Audit mode | Surface violations without blocking. |

**Month 2 — Supply chain and signing**

| Task | Detail |
|------|--------|
| Configure Notation with Alibaba KMS key | Images signed as part of the GitLab CI push job. |
| Deploy ACR registry restriction Kyverno policy | Reject pods pulling from non-approved registries. |
| Configure Kyverno mandatory label policy | Surface label violations (Audit mode still). |
| Test end-to-end | Pilot workload goes through full GitLab pipeline with signing and K8s admission. |

**Month 3 — Compliance view and enforcement**

| Task | Detail |
|------|--------|
| Deploy Alibaba Cloud Config rules | Equivalent of Azure Policy: tag enforcement, private ACR, KMS key rotation. |
| Switch Kyverno on ACK to Enforce mode | Registry restriction and label policies enforced. |
| Enable Alibaba Security Center | Per-BU compliance view available to audit team. |
| Run compliance verification test | Platform team validates all pipeline controls are equivalent to GitHub Actions pipeline. |

After Month 3, the China BU's pipeline meets R3, R4, R5, R6, R7, R9, R12. The transition to GitHub Actions (after the 12-month constraint) is a separate project.

---

## Ongoing Operations

| Cadence | Activity |
|---------|----------|
| Daily | Argo CD sync monitor (alert if Applications are OutOfSync or unhealthy) |
| Weekly | Review Kyverno policy reports across all clusters |
| Monthly | Compliance report to audit team (Defender for Cloud per BU + Alibaba Security Center) |
| Quarterly | AKS cluster upgrade (rolling, one cluster at a time) |
| Every 180 days | CMK rotation (automated — monitor Key Vault rotation alerts) |
| Annually | Full policy review — are controls still appropriate? |

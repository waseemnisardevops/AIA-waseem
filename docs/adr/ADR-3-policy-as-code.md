# ADR-3: Policy as Code Across Clouds

**Status:** Accepted  
**Date:** 2025-07  
**Deciders:** Platform Architect, Security Lead, Compliance Lead

---

## Context

R7 requires the same security controls to apply on every cloud the group uses, with one compliance view per BU. R8 requires all guardrails to move from audit to enforcement mode. R3, R6, and R12 each define specific controls that must be enforced. The platform spans Azure (primary) and Alibaba Cloud (China BU). The tooling must be operable by a 6-engineer team (R11).

The question is: which tools enforce policy, at which layers, and how do we achieve consistent coverage across clouds?

---

## Options Considered

### Option A: Azure Policy only
- **Description:** Use Azure Policy for all controls. It has built-in definitions for most requirements.
- **Pros:** Native Azure integration; no additional tooling; covers the cloud control plane.
- **Cons:** Cannot cover Kubernetes admission (need a separate K8s-aware tool); does not cover Alibaba Cloud (R7); no PR-time feedback for developers.

### Option B: OPA/Gatekeeper + Conftest everywhere
- **Description:** OPA for all three layers — Conftest for IaC, Gatekeeper for K8s admission, and OPA policy exported to Alibaba Cloud via custom webhook.
- **Pros:** Single policy language (Rego); consistent across clouds.
- **Cons:** Gatekeeper is more complex to operate than Kyverno for a small team; Rego has a steep learning curve for BU teams writing policies; Alibaba Cloud integration requires custom webhook hosting.

### Option C: Three-layer model — Checkov + Conftest (IaC), Azure Policy (cloud plane), Kyverno (K8s admission)
- **Description:** Each layer uses the best-fit tool for its context.
  - **Layer 1 (PR/IaC):** Checkov (pre-built rules library) + Conftest/OPA (custom Kestrel Life rules)
  - **Layer 2 (cloud control plane):** Azure Policy (Azure BUs), Alibaba Cloud Config (China BU)
  - **Layer 3 (K8s admission):** Kyverno on all clusters (Azure and Alibaba ACK)
- **Pros:** Each tool is best-in-class for its layer; Checkov covers hundreds of built-in cloud rules; Kyverno uses YAML policies (lower barrier than Rego for BU teams); Azure Policy is native and managed; consistent K8s layer across both clouds.
- **Cons:** Three tools to learn and operate; policy logic is not expressed in a single language.

---

## Decision

**Option C: Three-layer model.**

| Layer | Tool | Scope | Trigger |
|-------|------|-------|---------|
| 1 — IaC PR | Checkov + Conftest/OPA | Terraform plan JSON | Pull request |
| 2 — Cloud control plane | Azure Policy (Azure) / Alibaba Cloud Config (China BU) | All resource creates/updates | Real-time, Deny mode (R8) |
| 3 — K8s admission | Kyverno | All pods on all clusters | kubectl apply |

**Control enforced at all three layers (B3 requirement): mandatory tags (R12)**
- Layer 1, pull request: `policy/opa/tagging.rego` denies any planned resource missing `bu-code`, `data-class`, `cost-centre` or `owner`, or with an invalid `data-class`. Tests: `tagging_test.rego` (compliant and non-compliant), plus the Conftest fixtures. The Terraform tests (`infra/azure/tests/`) also assert the tags and reject an invalid `data-class`.
- Layer 2, Azure control plane: `policy/azure-policy/require-tags.tf`, one definition per tag, an initiative, and a management-group assignment in Deny mode. Validated in CI, not applied.
- Layer 3, Kubernetes admission: `policy/kyverno/require-labels.yaml` rejects pods without the same four keys as labels (Kubernetes has labels, not tags). Tested in the kind job.

The registry control is enforced at all three points too, but with a different rule at each: OPA and Azure Policy check that the registry is private; Kyverno checks that images come from it.

Additional controls:
- Mandatory tags (R12): Layer 1 (Conftest), Layer 2 (Azure Policy)
- No privileged containers (R6): Layer 3 (Kyverno)
- Signed images only (R6): Layer 3 (Kyverno `verifyImages`, type Notary). Rejects unsigned images and images from an untrusted signer; pins admitted images to a digest. Tested in the kind job. It needs the registry to be reachable from the Kyverno admission controller at admission time, and with `failurePolicy: Fail` a registry outage blocks new pods (fail closed, by design).
- Private network only (R1): Layer 1 (Checkov + Conftest), Layer 2 (Azure Policy)

---

## Implementation note

Kyverno Helm chart is pinned to 3.2.7 in CI. Newer Kyverno releases (v1.20+) no longer accept `kyverno.io/v1 ClusterPolicy`. The policies need migrating to the CEL-based `policies.kyverno.io` types before the pin can be lifted. This is tracked as technical debt. The signature policy uses the same API and moves with it (to `ImageValidatingPolicy`).

## Consequences

- **Positive:** Defence in depth — a control missed at Layer 1 is caught at Layer 2 or 3; each layer is independently verifiable; Kyverno provides consistent enforcement across Azure and Alibaba ACK.
- **Negative:** Three tools; policy drift is possible if a control exists in one layer but not others. Mitigated by the traceability matrix (A4) which maps each requirement to specific policy files.
- **Risk:** Azure Policy propagation delay (up to 30 minutes for new assignments). Mitigated by Checkov catching issues before resources are created.

---

## What Would Change This Decision

- If the team needs a single policy language across all layers for auditability, migrate Kyverno policies to OPA/Gatekeeper and use Rego everywhere.
- If Alibaba Cloud Config becomes insufficient for the China BU's compliance requirements, evaluate deploying OPA as a webhook on ACK directly.

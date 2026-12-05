# ADR-4: Secrets and Key Management

**Status:** Accepted  
**Date:** 2025-07  
**Deciders:** Platform Architect, Security Lead

---

## Context

Multiple requirements converge on this decision:
- **R3:** No long-lived credentials in pipelines or workloads.
- **R4:** CMK for Confidential data; rotation every 180 days; rotation must not cause an outage.
- **R5:** Kubernetes Secrets encrypted at rest with a CMK.
- **B5:** Show how the sample application gets a secret from Key Vault at runtime without a stored credential, and how a rotated secret reaches the application.

The question is: what is the architecture for key management, secret distribution, and rotation across both clouds?

---

## Options Considered

### Option A: Kubernetes Secrets only (no external secret store)
- **Description:** Store all application secrets as Kubernetes Secrets, encrypted with a CMK at the etcd layer.
- **Pros:** Simplest; no additional components.
- **Cons:** R5 satisfied but secrets are still base64-encoded in etcd; no rotation mechanism; CI pipelines need a credential to create/update secrets (violates R3 at scale); no central audit trail per BU (R7).

### Option B: Hashicorp Vault
- **Description:** Self-hosted Vault cluster as the central secret store for both Azure and Alibaba.
- **Pros:** Powerful; works across clouds; native Kubernetes auth.
- **Cons:** Requires the 6-engineer team to operate a highly available Vault cluster, manage Vault's own unseal keys, and patch it — significant operational overhead (R11). Single point of failure if the Vault cluster is unhealthy.

### Option C: Azure Key Vault (Azure) + Alibaba KMS (China BU) with CSI driver
- **Description:** Use the cloud-native secret stores. Azure Key Vault for all Azure BUs; Alibaba KMS for the China BU. The Secrets Store CSI driver mounts secrets into pods as files. Rotation is handled natively by each cloud's key management service. Workload Identity (Azure) and RRSA (Alibaba) provide credential-free access.
- **Pros:** Fully managed; no infrastructure to operate beyond configuration; native rotation policies; fine-grained RBAC per secret; audit logs in Azure Monitor / Alibaba ActionTrail (R7); data residency guaranteed (China data in Alibaba KMS, R10).
- **Cons:** Two different secret stores to manage (Azure KV + Alibaba KMS); vendor lock-in; CSI driver must be installed on every cluster.

---

## Decision

**Option C: Azure Key Vault (Azure BUs) + Alibaba KMS (China BU), accessed via Secrets Store CSI driver and Workload Identity / RRSA.**

### Key hierarchy

```
Key Vault CMK (RSA 2048, HSM-backed)
  └── Encrypts: Kubernetes Secrets in etcd via the AKS KMS plugin (R5)
  └── Encrypts: AKS node disks via a Disk Encryption Set (separate from R5)
  └── Encrypts: ACR storage CMK (R4)
```

### Rotation without outage (R4)

Key Vault supports key versioning. When a new key version is created by the auto-rotation policy (30 days before expiry):
1. The new version is activated; previous versions stay available for decrypting existing data.
2. The AKS KMS plugin and the Disk Encryption Set reference a **specific key version** (AKS rejects a versionless key ID; this was caught by the Terraform tests). After Key Vault rotates the key, the next `terraform apply` reads the key's new current version and moves both to it. Until that apply has run, they keep using the previous version, which therefore must stay enabled. The expected Terraform behaviour still needs to be verified in a real subscription.
3. Existing Kubernetes Secrets in etcd stay encrypted under the old key version until they are rewritten. After each rotation the platform team runs `kubectl get secrets -A -o json | kubectl replace -f -` to re-encrypt them under the new version. Until that runs, the old key version must not be disabled or deleted. This is the recovery-relevant step: never delete old versions until re-encryption is confirmed.
4. For application secrets: the CSI driver polls Key Vault every 2 minutes (configured via `secretRotationInterval` on AKS). When a secret value is updated in Key Vault, the mounted file is updated in place. The application reads the file on the next request — no pod restart required.

### Credential-free access (R3)

**Azure BUs:**
- Pods use Azure Workload Identity (OIDC federation between AKS and Azure AD).
- The pod's Kubernetes ServiceAccount is annotated with the managed identity's client ID.
- AKS issues a pod OIDC token; the CSI driver exchanges it for an Azure AD token; Key Vault validates the token and returns the secret.
- Zero stored credentials anywhere.

**China BU:**
- Same pattern using RRSA (RAM Roles for Service Accounts) on Alibaba ACK.
- ACK issues a pod OIDC token; the application or CSI driver exchanges it for an Alibaba STS credential; Alibaba KMS validates and returns the secret.

### Rotation handling in the application

The sample application (`policy-quote-api`) reads the secret from `/mnt/secrets/db-password` on each request. Because the CSI driver updates the file in place (not via a Kubernetes Secret object that requires pod restart), the application transparently picks up the new value. This is the simplest possible rotation integration — no SDK, no polling, no restart.

---

## Consequences

- **Positive:** R3, R4, R5 satisfied; no stored credentials; rotation without outage; audit trail in Azure Monitor; data residency guaranteed for China BU.
- **Negative:** CSI driver must be healthy on every cluster; if Key Vault is unreachable from the VNet (private endpoint issue), applications cannot read secrets. Mitigated by mounting secrets with `objectVersion: ""` (always latest) so that cached versions are served if Key Vault is briefly unavailable.
- **Risk:** CSI driver version drift between clusters. Mitigated by managing driver version via Argo CD as part of the platform bootstrap.

---

## What Would Change This Decision

- If the group acquires a third cloud with no native secret store comparable to Key Vault, Hashicorp Vault (Option B) becomes the unifying layer.
- If the operational team grows sufficiently to absorb Vault operations, centralising on Vault improves portability.
- If Azure Key Vault SLA becomes a concern, evaluate Azure Key Vault Managed HSM for dedicated HSM capacity.

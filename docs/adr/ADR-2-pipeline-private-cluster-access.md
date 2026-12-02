# ADR-2: How Pipelines Reach Private Resources and Deploy to Private Clusters

**Status:** Accepted  
**Date:** 2025-07  
**Deciders:** Platform Architect, Security Lead

---

## Context

R1 requires that the AKS API server is not reachable from the public internet. R2 requires GitHub-hosted runners (the group does not want to run its own build servers). These two requirements create a direct tension: GitHub-hosted runners run on Microsoft-managed infrastructure with dynamic public IPs, and a private AKS API server rejects connections that do not originate from an authorised private network.

The same tension applies to ACR (private endpoint, not reachable publicly) and Key Vault.

---

## Options Considered

### Option A: Self-hosted runners in the VNet
- **Description:** Deploy GitHub Actions runners as pods or VMs inside the platform VNet. They have private network access to AKS, Key Vault, and ACR.
- **Pros:** Direct access to all private resources; simple network model.
- **Cons:** Directly violates R2 — "the group does not want to run and patch its own build servers." Dismissed.

### Option B: AKS `run-command` API (ARM relay)
- **Description:** GitHub Actions calls `az aks command invoke`, which proxies `kubectl` commands through the Azure Resource Manager control plane. The runner never touches the AKS API server directly.
- **Pros:** Satisfies R2 (hosted runners); works with private clusters; no VPN required.
- **Cons:** Rate-limited; slow for large manifest sets; does not solve ACR push (still needs network path to ACR); not suitable as the primary deployment mechanism for 300 services.

### Option C: GitOps with Flux CD (pull-based)
- **Description:** GitHub Actions pushes a code change (updated image tag in a Git repository). Flux CD, running inside the AKS cluster, polls the Git repository and applies changes. The cluster initiates all outbound connections — the runner never needs to reach the AKS API server or ACR.
- **Pros:** Satisfies both R1 and R2; cluster drives reconciliation from inside the VNet; Git is the single source of truth; Flux can verify image signatures before applying (R6); works naturally with approval gates (merge to main = approval).
- **Cons:** Eventual consistency (not synchronous deploy); harder to get real-time deploy status in the pipeline; debugging requires access to the cluster.

### Option D: VPN / ExpressRoute from GitHub to VNet
- **Description:** Establish network connectivity between GitHub-hosted runner networks and the Azure VNet.
- **Pros:** Direct access.
- **Cons:** GitHub-hosted runner IP ranges change; not supported by GitHub for site-to-site VPN; impractical at scale. Dismissed.

### Option E: Azure Container Apps Jobs or Azure DevOps with private agents
- **Description:** Use a different CI system that natively supports private network access.
- **Cons:** Violates R2 (GitHub.com with GitHub-hosted runners is the requirement). Dismissed.

---

## Decision

**Option C: GitOps with Flux CD for deployment, combined with ACR private endpoint bypass for image push.**

**Deployment path:** GitHub Actions builds, tests, scans, and signs the image, then pushes the image tag update as a Git commit. Flux reconciles the change to the private AKS cluster from within the cluster. No runner-to-AKS network path needed.

**ACR push path:** GitHub Actions uses OIDC federation to authenticate to Azure AD and obtains a short-lived token for ACR. Azure ACR supports a `data endpoint` that can be reached via the public internet with token-based auth even when the management endpoint (private endpoint) is restricted. For the final architecture, ACR push goes through a dedicated GitHub Actions service tag allowlist on the ACR firewall — the management plane is private, the data plane accepts pushes from GitHub Actions IP ranges only.

**Key Vault (secrets at runtime):** Pods access Key Vault via the Secrets Store CSI driver over the private endpoint inside the VNet. No pipeline access to Key Vault is needed; secrets are never stored in the pipeline.

---

## Consequences

- **Positive:** Satisfies R1 and R2 simultaneously; pull-based deployment is more secure (cluster pulls, not pushed to); Git history provides a full audit trail.
- **Negative:** Eventual consistency in deploy; requires Flux to be bootstrapped and healthy; debugging a failed deployment requires cluster access (via `az aks command invoke` or a bastion host).
- **Risk:** If Flux is unhealthy, deployments silently stop. Mitigated by Flux health alerts in Azure Monitor and a Kyverno policy that alerts if pod images fall behind the signed digest.

---

## What Would Change This Decision

- If Flux operational complexity becomes a burden for the 6-engineer team, `az aks command invoke` (Option B) is a simpler fallback for the deployment step.
- If the group standardises on Azure DevOps, private build agents in the VNet would become viable (R2 is GitHub-specific in the current brief).

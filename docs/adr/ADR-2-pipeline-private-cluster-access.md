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

### Option C: GitOps, pull-based (Argo CD or Flux)
- **Description:** GitHub Actions pushes a code change (updated image tag in a Git repository). A GitOps controller running inside the AKS cluster polls the Git repository and applies changes. The cluster initiates all outbound connections, so the runner never needs to reach the AKS API server.
- **Pros:** Satisfies both R1 and R2; the cluster drives reconciliation from inside the VNet; Git is the single source of truth; automated self-heal reverts manual drift; works naturally with approval gates (merge to main is the approval).
- **Cons:** Eventual consistency (not synchronous deploy); a controller to operate; neither Argo CD nor Flux verifies image signatures by itself, so signatures are checked by Kyverno at admission (R6, demonstrated in kind).

#### Choosing the GitOps tool: Argo CD (chosen) or Flux

| | Argo CD (chosen) | Flux |
|--|------------------|------|
| Deploy status visible to BU teams and audit | Yes (UI and Application status). The UI is private, so users still need a network path to it | No UI. Status needs cluster access |
| BU isolation on a shared cluster | `AppProject` per BU limits repos, namespaces and cluster-scoped kinds | Kustomizations with service-account impersonation |
| Footprint | Heavier (API server, repo server, controller, Redis, optional Dex) | Lighter |
| Azure support | Self-managed. I could not confirm a Microsoft-managed Argo CD extension for AKS | Microsoft-managed GitOps extension for AKS |
| Same tool on the China BU | I believe Alibaba's ACK One GitOps is based on Argo CD (to verify) | Self-managed |

**Why Argo CD:** eight BUs and an audit team need to see what is deployed where without cluster access, and `AppProject` gives a clean per-BU boundary that fits ADR-1. **Cost:** more components for six engineers to run, and no Microsoft-managed install.

**Layout:** one Argo CD per cluster (Southeast Asia, East Asia, Alibaba), each pulling from Git. A central Argo CD managing remote clusters would need network access to every private API server, which this design avoids. The price is no single pane across clusters.

### Option D: VPN / ExpressRoute from GitHub to VNet
- **Description:** Establish network connectivity between GitHub-hosted runner networks and the Azure VNet.
- **Pros:** Direct access.
- **Cons:** GitHub-hosted runner IP ranges change; not supported by GitHub for site-to-site VPN; impractical at scale. Dismissed.

### Option E: Azure Container Apps Jobs or Azure DevOps with private agents
- **Description:** Use a different CI system that natively supports private network access.
- **Cons:** Violates R2 (GitHub.com with GitHub-hosted runners is the requirement). Dismissed.

### Option F: GitHub-hosted runners injected into the group's VNet
- **Description:** GitHub offers hosted runners that run inside a customer VNet (Azure private networking). GitHub still operates and patches them.
- **Pros:** Direct private access to AKS, Key Vault and ACR, so it also solves registry push and Terraform apply. Does not mean running our own build servers.
- **Cons:** A paid GitHub Enterprise feature; couples the design to that feature; it needs a commercial and contractual check on whether it counts as "GitHub-hosted" under R2. Not evaluated in this repository.

---

## Decision

**Deployment: Option C with Argo CD.** GitHub Actions builds, tests, scans and signs the image, then writes the new image tag to Git. Argo CD, running inside the cluster, pulls the change and applies it. The cluster makes only outbound connections (through the NAT Gateway, see below).

**What is demonstrated:** in the kind job, Argo CD (core install) is installed after the Kyverno policies, syncs `policy-quote-api` from Git (`deploy/gitops/`), reverts a manual `replicas` change, and leaves a rotated secret alone. **What is not built:** Argo CD on AKS via Terraform, the full install with Entra ID sign-in and a private ingress (admin account disabled), a per-environment overlay whose image tag the pipeline updates, and the Git credential for a private repository.

**Secrets at runtime:** Pods read Key Vault over the private endpoint with Workload Identity. No pipeline access to Key Vault is needed.

### Open problem: getting an image into a private registry

The registry has public network access disabled (R1), so a GitHub-hosted runner cannot push to it directly. This repository does **not** solve that: CI pushes to GHCR as a stand-in for ACR. The candidates are:

1. **Stage and import (preferred).** The runner builds and signs, pushes to a staging location (GHCR), then triggers `az acr import` through Azure Resource Manager using OIDC. Import runs inside Azure, so no runner-to-registry network path is needed. To verify: the registry must allow trusted Microsoft services, and signatures (OCI referrers) must be copied together with the image, which `az acr import` may not do and might need `oras copy`.
2. **ACR Tasks.** The build runs inside Azure. Gives up GitHub-hosted builds for the image step.
3. **Option F (VNet-injected hosted runners).** Simplest technically, subject to the R2 and licensing check above.

Choice: start with 1 and validate it in a real subscription (deliverable B7). Fall back to 3 if signatures cannot be carried across.

**What is built for option 1:** the `push-sign` job runs `az acr import` after signing (skipped without Azure). In `infra/azure/github-oidc.tf`, a release identity trusts only `repo:waseemnisardevops/AIA-waseem:environment:staging` and holds a custom role on the registry with two actions only: read, and `importImage/action`. The registry allows trusted Azure services (`network_rule_bypass_option = "AzureServices"`). These settings are asserted by the Terraform tests. **Still to verify on Azure:** that import works with public access off, and whether the Notation signature is copied with the image.

### Open problem: Terraform apply against private resources

`terraform plan` can run on a hosted runner. `apply` cannot create keys in a Key Vault with public access disabled, or write to private state storage, because those are data-plane calls. Options: a short-lived, audited firewall exception during apply; running apply from a pipeline inside Azure; or Option F. This is the same R1 versus R2 trade-off as above and is not demonstrated here.

---

## Outbound traffic from the cluster

A private API server controls inbound access only. Argo CD and the nodes still make outbound connections (Git, image pulls, Azure services), so the outbound path is a separate decision.

| Option | Fixed IP | Restricts destinations | Cost and effort |
|--------|----------|------------------------|-----------------|
| Default load-balancer outbound | Shared with the cluster load balancer | No | Lowest. Limited SNAT capacity |
| **NAT Gateway (chosen)** | Yes, dedicated | **No** | Low |
| Azure Firewall with FQDN rules | Yes | **Yes, by domain name** | Highest. Needs route table and rules |

**Decision:** AKS uses `outbound_type = "userAssignedNATGateway"`. A NAT Gateway with one static public IP is attached to both AKS subnets (`infra/azure/modules/network`). A policy rule (`policy/opa/network.rego`) fails the pull request if a cluster goes back to load-balancer outbound.

**Why:** a dedicated, known outbound IP; far more SNAT capacity than the default load balancer; and simple enough for six engineers to run.

**Trade-off (be explicit about it):** a NAT Gateway does not filter destinations. A compromised pod can still call any internet address. This design accepts that for now and relies on in-cluster controls (Kyverno, network policies, Defender for Containers) to limit the risk. It is weaker than a firewall for a regulated insurer.

**What would change this decision:** an audit finding or regulator requirement for destination allow-listing, or an exfiltration risk assessment. Then move to Azure Firewall with FQDN rules (allow `github.com` for Argo CD plus the endpoints AKS requires) and `outbound_type = "userDefinedRouting"`. Check Azure documentation for how to migrate an existing cluster.

**Not built:** the firewall option, per-namespace egress network policies, and the credential Argo CD uses to read a private repository (prefer a GitHub App, which Argo CD supports for repository access; otherwise a read-only deploy key held in Key Vault).

---

## Consequences

- **Positive:** Satisfies R1 and R2 simultaneously; pull-based deployment is more secure (cluster pulls, not pushed to); Git history provides a full audit trail.
- **Negative:** Eventual consistency in deploy; requires Argo CD to be installed and healthy on every cluster; debugging a failed deployment requires cluster access (via `az aks command invoke` or a bastion host).
- **Risk:** If Argo CD is unhealthy, deployments silently stop. Mitigated by alerts on Application sync and health status (Argo CD metrics into Azure Monitor) and a Kyverno policy that alerts if pod images fall behind the signed digest.

---

## What Would Change This Decision

- If running Argo CD on every cluster becomes a burden for the 6-engineer team, Flux through Microsoft's managed AKS extension is the lighter alternative, and `az aks command invoke` (Option B) is a fallback for the deployment step.
- If BUs do not need to see deploy status without cluster access, Flux's smaller footprint wins.
- If the group standardises on Azure DevOps, private build agents in the VNet would become viable (R2 is GitHub-specific in the current brief).
- If GitHub VNet-injected runners are acceptable under R2, they would replace the stage-and-import workaround and the apply exception.

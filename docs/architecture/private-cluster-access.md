# How people and pipelines reach the private AKS cluster

The AKS API server is private (R1): it has a private IP in the VNet and no public address. This page explains how work still gets done. It covers both the platform team and the pipelines.

**Status key:** *Built* means present in the Terraform in this repository (validated and scanned, not deployed). *Designed* means described here only.

---

## 1. What "private" means here

| Setting | Where | Status |
|---------|-------|--------|
| `private_cluster_enabled = true` | `infra/azure/modules/aks/main.tf` | Built |
| Private DNS zone `privatelink.<region>.azmk8s.io`, linked to the VNet | `infra/azure/modules/network/main.tf` | Built |
| User-assigned cluster identity with *Private DNS Zone Contributor* and *Network Contributor* | `modules/aks/main.tf`, `main.tf` | Built |
| Entra ID sign-in and Azure RBAC for Kubernetes, local admin account disabled (`local_account_disabled = true`) | `modules/aks/main.tf` | Built |
| Rules that reject a non-private cluster | `policy/opa/network.rego` (plan), `policy/azure-policy/restrict-public-access.tf` (cloud) | OPA built and tested; Azure Policy written, never applied |

Why not "authorized IP ranges"? That keeps a public endpoint and only filters it. It does not meet R1.

---

## 2. Who needs access, and how

```mermaid
flowchart LR
    subgraph Outside["Outside the VNet"]
        Dev["BU developer"]
        Runner["GitHub-hosted runner"]
        Admin["Platform engineer"]
    end

    Git["Git repository"]
    ARM["Azure Resource Manager"]

    subgraph VNet["VNet 10.42.0.0/16"]
        API["AKS API server\\n(private endpoint)"]
        Flux["Flux CD\\n(inside cluster)"]
        Jump["Admin access point\\n(Bastion or VPN)"]
    end

    Dev -->|"git push, never kubectl"| Git
    Runner -->|"writes image tag"| Git
    Flux -->|"pulls, outbound only"| Git
    Flux -->|"applies"| API
    Admin -->|"normal debugging"| Jump
    Jump -->|"kubectl over private network"| API
    Admin -.->|"break-glass:\\naz aks command invoke"| ARM
    ARM -.->|"runs command inside cluster"| API

    classDef designed fill:#fff3cd,stroke:#b8860b,stroke-dasharray: 5 5
    class Flux,Jump designed
```

| Who | Normal path | Status |
|-----|-------------|--------|
| **BU developers** | Push to Git. They do not use `kubectl` against production. | Designed |
| **GitHub-hosted runners** | Never connect to the API server. They write the new image tag to Git; Flux applies it. | Designed (CI deploy job only prints these steps) |
| **Platform engineers, day to day** | Sign in with Entra ID, connect through Azure Bastion, a jump host, or VPN/ExpressRoute into the VNet, then `kubectl` over the private network. | Designed. No Bastion, VPN or jump host in the Terraform |
| **Platform engineers, break-glass** | `az aks command invoke` sends a command through Azure Resource Manager, which runs it inside the cluster. No network path needed. | Available on AKS by default. Not set up as a procedure |
| **Audit team** | Reads evidence from Log Analytics and Defender for Cloud, not from the cluster. | Designed |

---

## 3. Rules for the break-glass path

`az aks command invoke` is powerful, so it needs controls:

- Use Entra ID with Azure RBAC only. The local admin account is disabled in the code.
- Grant the cluster-admin role through a time-limited elevation (for example Privileged Identity Management), not a standing role. *Designed.*
- Send the Azure activity log (who ran what, and when) to Log Analytics and alert on use. *Designed.*
- It is rate limited and slow, so it is for emergencies and not a deployment method (see ADR-2).
- The command runs in a pod that pulls an image from the Microsoft registry. If outbound traffic is later locked down, that endpoint must be allowed.

---

## 4. Things that commonly break, and what to check

| Symptom | Likely cause |
|---------|--------------|
| `kubectl` cannot resolve the cluster name | The caller is outside the VNet, or its DNS does not use the linked private DNS zone. In a hub-and-spoke network the zone must also be linked to the hub, or DNS forwarded. |
| Cluster creation fails with a DNS error | The cluster identity is not user-assigned, or lacks *Private DNS Zone Contributor* on the zone. |
| Cluster creation fails with a permission error | Missing *Network Contributor* on the VNet. |
| Pipeline `kubectl` times out | A hosted runner cannot reach a private API server. This is expected; use GitOps. |
| Flux cannot fetch from Git | No outbound path from the cluster to GitHub. The egress design (firewall allow-list) is not built here. |

---

## 5. Open items

- No Bastion, VPN or jump host is defined in Terraform. Someone must decide which one the group will use.
- The egress path from the cluster to GitHub for Flux is not designed.
- Break-glass elevation and alerting are described, not built.
- None of this has been tested on a real subscription. Private-cluster DNS and identity wiring are where deployments most often fail, so a real deployment (B7) is the proper test.

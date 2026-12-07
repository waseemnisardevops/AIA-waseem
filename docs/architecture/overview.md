# Architecture Overview — Kestrel Life Shared Platform

## Platform Summary

Kestrel Life's shared platform provides a standard, secure path to production for all eight business units. The primary cloud is Microsoft Azure (Southeast Asia + East Asia DR). The China BU runs on Alibaba Cloud in mainland China due to data sovereignty requirements (R10).

---

## How to read these diagrams

Solid boxes are implemented in this repository (Terraform written, validated and scanned; not deployed to a real subscription). **Dashed amber boxes are designed only or only partly demonstrated** (Argo CD's sync is demonstrated in the kind CI job, but it is not installed on AKS by Terraform) and not built here. Names use the `ksl` prefix and `prod` as an example environment.

## Diagram 1: Azure Platform Topology

```mermaid
flowchart TB
    subgraph Corp["Kestrel Life corporate network (office or VPN)"]
        Dev["Developers and\nplatform engineers\n(Entra ID sign-in)"]
        Egress["Corporate internet egress\n(proxy / firewall)"]
        Hub["Corporate network edge\n(VPN gateway or ExpressRoute)"]
    end

    subgraph GitHub["GitHub.com (SaaS on the public internet)"]
        Git["Repositories\n(app, infra, GitOps)\nSSO to the GitHub organisation"]
        Runner["GitHub-hosted runner\n(build, scan, sign)"]
        Stage["Staging registry (GHCR)\nstand-in in this repo"]
    end

    subgraph Azure_SEA["Azure: Southeast Asia (primary)"]
        ARM["Azure Resource Manager\n(control plane)"]
        subgraph RG["Resource group: ksl-rg-platform-prod"]
            subgraph VNet["VNet 10.42.0.0/16 (NSG on every subnet)"]
                subgraph AKS_Subnet["AKS subnets 10.42.0.0/20 + 10.42.16.0/20"]
                    AKS["AKS cluster ksl-aks-prod\nprivate API server\nKMS etcd encryption"]
                    NS["One namespace per Azure BU\n(RBAC, quota, network policy)"]
                    Argo["Argo CD\n(pulls from Git)"]
                    Kyverno["Kyverno\n(admission policies)"]
                end
                NAT["NAT Gateway\nstatic outbound IP\n(no destination filtering)"]
                subgraph PE_Subnet["Private endpoint subnet 10.42.32.0/24"]
                    KV_PE["Key Vault\nprivate endpoint"]
                    ACR_PE["ACR\nprivate endpoint"]
                end
            end
            KV["Key Vault (Premium)\nHSM-backed key, 180-day rotation\npublic access off"]
            ACR["Container Registry (Premium)\npublic access off, zone redundant"]
            LAW["Log Analytics workspace"]
        end
        DNS["Private DNS zones\nvaultcore, azurecr, azmk8s"]
    end

    subgraph Azure_EA["Azure: East Asia (DR)"]
        ACR_DR["ACR replica\n(geo-replication, built)"]
        AKS_DR["AKS, Key Vault\n(same pattern, designed only)"]
    end

    Dev -->|"git push, pull requests\n(HTTPS)"| Egress
    Egress -->|"to GitHub.com"| Git
    Git -->|"triggers workflows"| Runner
    Dev -.->|"admin access only\n(kubectl, Azure portal)"| Hub
    Hub -.->|"private connection\nto the VNet"| VNet
    Runner -->|"1. push signed image"| Stage
    Runner -->|"2. OIDC login, az acr import"| ARM
    ARM -->|"3. triggers import"| ACR
    ACR -.->|"4. pulls image from staging\n(done inside Azure)"| Stage
    Runner -->|"5. write new image tag"| Git
    Argo -->|"6. pulls (outbound only)"| NAT
    NAT -->|"fixed public IP"| Git
    Argo -->|"7. applies in-cluster"| AKS
    Kyverno -->|"checks every workload"| AKS
    AKS -->|"8. pulls image"| ACR_PE
    AKS -->|"9. reads secrets\n(Workload Identity)"| KV_PE
    KV_PE --- KV
    ACR_PE --- ACR
    AKS -.->|"logs"| LAW
    KV -.->|"audit logs"| LAW
    ACR -.->|"geo-replication"| ACR_DR

    classDef designed fill:#fff3cd,stroke:#b8860b,stroke-dasharray: 5 5
    class Argo,AKS_DR,Stage,NS,Egress,Hub designed
```

**Where people sit:** developers and platform engineers work on the corporate network, in the office or over VPN. They are never on the public internet directly. GitHub.com is a SaaS service, so they still reach it, but through the corporate egress, signing in with Entra ID single sign-on. Admin access to private Azure resources (for example `kubectl` against the private API server) goes over a private connection from the corporate network into the VNet. Normal deployments need no such access: they go through Git and Argo CD.

**What is not shown or not solved:**
- The corporate egress, the VPN gateway or ExpressRoute, and the hub network that links the corporate network to the platform VNet are designed only. They are not in the Terraform (assumption A-14).
- The registry has public access disabled, so the runner cannot push to it directly. Steps 1 to 4 (stage and import) are the preferred option in ADR-2 and have not been tested; whether signatures carry across the import is unverified.
- Outbound traffic leaves through a NAT Gateway (fixed IP, built in Terraform). It does not restrict destinations. Azure Firewall with domain rules is the stronger option and is not built (ADR-2).
- The China BU is not in this diagram. It runs on Alibaba Cloud (Diagram 4).

---

## Diagram 2: CI/CD Flow

```mermaid
sequenceDiagram
    participant Dev as Developer (corporate network)
    participant GH as GitHub.com
    participant Runner as GitHub-hosted runner
    participant Stage as Staging registry (GHCR)
    participant ARM as Azure Resource Manager
    participant ACR as Azure ACR (private)
    participant Argo as Argo CD (in-cluster)
    participant AKS as AKS (private)
    participant KV as Azure Key Vault

    Dev->>GH: git push (pull request)
    GH->>Runner: trigger workflow
    Runner->>Runner: build, test, Trivy scan, SBOM, Notation sign
    Runner->>Stage: push signed image (no Azure network path needed)
    Runner->>GH: request OIDC token
    GH-->>Runner: short-lived JWT (no stored secret, R3)
    Runner->>ARM: sign in with JWT, run az acr import
    ARM->>ACR: import image
    ACR->>Stage: pull image (inside Azure)
    Note over Runner,ACR: Open item: confirm the signature is carried across the import
    Runner->>GH: commit new image tag to GitOps repo
    Note over Runner,GH: Production job waits for approval (environment reviewers)
    Argo->>GH: poll for changes (outbound only)
    GH-->>Argo: new image tag
    Argo->>AKS: sync manifests (inside the cluster)
    AKS->>ACR: pull image over private endpoint
    AKS->>KV: read secret via CSI driver and Workload Identity (R3)
    KV-->>AKS: secret value
```

**Status:** in this repository the pipeline builds, scans, signs and verifies in CI, and pushes to GHCR. The Argo CD sync step is demonstrated in the kind job (`deploy/gitops/`). The Azure sign-in, import, Argo CD on AKS and Key Vault steps are designed and not run.

---

## Diagram 3: Key Hierarchy

```mermaid
flowchart TD
    subgraph KV["Azure Key Vault (Premium HSM)"]
        CMK["Customer-Managed Key\nksl-cmk-prod\nRSA 2048\nAuto-rotate: 180 days"]
    end

    subgraph DES["Disk Encryption Set"]
        DES1["ksl-des-aks-prod\n(AKS node disks)"]
    end

    subgraph ACR_ENC["ACR Encryption"]
        ACR1["kslacrprod\n(registry storage encrypted\nwith CMK, R4)"]
    end

    subgraph Secrets["Key Vault Secrets"]
        S1["db-password\n(Confidential, R4)"]
        S2["api-key\n(Confidential, R4)"]
    end

    subgraph Rotation["Rotation (R4)"]
        ROT["Auto-rotation 30 days\nbefore expiry\nOld version kept active\nduring grace period\n→ zero downtime"]
    end

    CMK -->|"DEK wrapping"| DES1
    CMK -->|"DEK wrapping"| ACR1
    CMK -->|"KMS plugin (R5)"| ETCD["Kubernetes Secrets\nin etcd"]
    CMK --> ROT
    ROT -->|"new version"| CMK
```

---

## Diagram 4: Multi-Cloud Overview

```mermaid
flowchart LR
    subgraph Corp["Kestrel Life Group"]
        MG["Azure Management Group\n(policy enforcement)"]
    end

    subgraph Azure["Azure (7 BUs)"]
        SEA["Southeast Asia\nPrimary\nAKS + KV + ACR"]
        EA["East Asia\nDR\nAKS + KV + ACR"]
        Policy["Azure Policy\n(R7, R8)\nSame controls\nacross all BU subs"]
    end

    subgraph Alibaba["Alibaba Cloud cn-shanghai (China BU)"]
        ACK["ACK Cluster\nPrivate API server"]
        AliKMS["Alibaba KMS\nHSM-backed\nData stays in China"]
        AliACR["Alibaba Container Registry"]
        GitLab["Self-managed GitLab\n(CI runners in China)"]
    end

    subgraph Compliance["Compliance View (R7)"]
        MDC["Microsoft Defender\nfor Cloud\n(Azure BUs)"]
        AliSec["Alibaba Security Center\n(China BU)"]
        SIEM["Central SIEM\n(log forwarding\nwhere permitted)"]
    end

    MG -->|"Policy assignment"| Azure
    Corp -->|"Security baseline\n(same controls)"| Alibaba
    GitLab -->|"OIDC federation\n(RRSA, R3)"| ACK
    GitLab -->|"push images"| AliACR
    ACK -->|"pull secrets\n(no stored key)"| AliKMS
    Azure --> MDC
    Alibaba --> AliSec
    MDC --> SIEM
    AliSec --> SIEM
```

---

## Diagram 5: Policy Enforcement Layers (B3)

```mermaid
flowchart LR
    PR["Pull Request\n(IaC change)"] -->|"Layer 1"| L1

    subgraph L1["Layer 1: PR / IaC"]
        Checkov["Checkov\n(IaC security scan)"]
        Conftest["Conftest + OPA\n(custom rules:\nR1 network, R6 registry,\nR12 tagging)"]
        TFLint["TFLint\n(style + best practice)"]
    end

    L1 -->|"terraform apply"| L2

    subgraph L2["Layer 2: Azure Control Plane"]
        AzPolicy["Azure Policy\n(Deny mode, R8)\n• require-tags (R12)\n• no-public-access (R1)\n• aks-private-cluster (R1)\nAssigned at Mgmt Group"]
    end

    L2 -->|"kubectl apply"| L3

    subgraph L3["Layer 3: Kubernetes Admission"]
        Kyverno["Kyverno\n(Enforce mode)\n• restrict-image-registry (R6)\n• require-mandatory-labels (R12)\n• disallow-privileged (R6)\n• verify-image-signature (R6)"]
    end

    L3 -->|"runtime"| L4

    subgraph L4["Runtime Telemetry"]
        Defender["Microsoft Defender\nfor Containers\n(threat detection)"]
        Monitor["Azure Monitor\n+ Log Analytics\n(compliance evidence, R7)"]
    end
```

---

## Diagram 6: Identity flows (no stored credentials, R3)

Every arrow is a short-lived token exchange; nothing in the diagram is a client secret, access key or password.

```mermaid
flowchart LR
    subgraph CI["1. Pipeline to Azure (GitHub Actions)"]
        GHJob["Workflow job\n(id-token: write)"]
        GHOIDC["GitHub OIDC issuer\ntoken.actions.githubusercontent.com"]
        FedCI["Federated credential\non a managed identity\n(subject: repo + branch/environment)"]
        EntraCI["Entra ID"]
        AzRes["Azure Resource Manager\n(plan, ACR import)"]
        GHJob -->|"1. request JWT"| GHOIDC
        GHOIDC -->|"2. short-lived JWT"| GHJob
        GHJob -->|"3. azure/login"| EntraCI
        FedCI -.->|"trust rule"| EntraCI
        EntraCI -->|"4. access token"| AzRes
    end

    subgraph WL["2. Pod to Key Vault (AKS Workload Identity)"]
        Pod["policy-quote-api pod\nSA policy-quote-api-sa"]
        AKSIss["AKS OIDC issuer"]
        FedWL["Federated credential on\nksl-mi-policy-quote-api\n(subject: system:serviceaccount:\npolicy-quote-api:policy-quote-api-sa)"]
        EntraWL["Entra ID"]
        KV["Key Vault\n(Key Vault Secrets User)"]
        Pod -->|"1. projected SA token"| EntraWL
        AKSIss -.->|"signs SA token"| Pod
        FedWL -.->|"trust rule"| EntraWL
        EntraWL -->|"2. access token"| Pod
        Pod -->|"3. read secret via CSI driver\n(private endpoint)"| KV
    end

    subgraph CN["3. China BU (Alibaba Cloud), designed"]
        GL["GitLab CI job\n(ID token)"]
        RAMOIDC["RAM OIDC provider"]
        STS["Alibaba STS\n(temporary credential)"]
        ACKPod["ACK pod (RRSA)"]
        KMS["Alibaba KMS"]
        GL -->|"JWT"| RAMOIDC --> STS
        ACKPod -->|"SA token"| RAMOIDC
        STS -->|"assume RAM role"| KMS
    end

    classDef designed fill:#fff3cd,stroke:#b8860b,stroke-dasharray: 5 5
    class GL,RAMOIDC,STS,ACKPod,KMS designed
```

**Status:** flow 1 is written in both workflows and skipped in CI (no Azure account). Flow 2 is in Terraform (federated credential, role assignment) and the deployment manifests; the Key Vault leg is not run. Flow 3 is in `infra/alicloud/` as a skeleton.

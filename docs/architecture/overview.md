# Architecture Overview — Kestrel Life Shared Platform

## Platform Summary

Kestrel Life's shared platform provides a standard, secure path to production for all eight business units. The primary cloud is Microsoft Azure (Southeast Asia + East Asia DR). The China BU runs on Alibaba Cloud in mainland China due to data sovereignty requirements (R10).

---

## Diagram 1: Azure Platform Topology

```mermaid
flowchart TB
    subgraph Internet["Public Internet"]
        GHCR["GitHub Actions\nRunners"]
        Dev["Developer\nWorkstation"]
    end

    subgraph Azure_SEA["Azure — Southeast Asia (Primary)"]
        subgraph RG["Resource Group: ksl-rg-platform-prod"]
            subgraph VNet["VNet: 10.42.0.0/16"]
                subgraph AKS_Subnet["AKS Subnet 10.42.0.0/20"]
                    AKS["AKS Cluster\nksl-aks-prod\n(Private API Server)"]
                    NS_A["Namespace: bu-alpha"]
                    NS_B["Namespace: bu-beta"]
                    NS_C["Namespace: bu-china (mirror)"]
                    Flux["Flux CD\n(GitOps controller)"]
                    Kyverno["Kyverno\n(Admission)"]
                end
                subgraph PE_Subnet["Private Endpoint Subnet 10.42.32.0/24"]
                    KV_PE["Key Vault\nPrivate Endpoint"]
                    ACR_PE["ACR\nPrivate Endpoint"]
                end
            end
            KV["Azure Key Vault\nksl-kv-prod\n(Premium HSM)"]
            ACR["Azure Container Registry\nkslacrtestprod\n(Premium)"]
            LAW["Log Analytics\nWorkspace"]
        end
        DNS["Private DNS Zones\nprivatelink.vaultcore.azure.net\nprivatelink.azurecr.io\nprivatelink.*.azmk8s.io"]
    end

    subgraph Azure_EA["Azure — East Asia (DR)"]
        AKS_DR["AKS Cluster DR\n(same topology)"]
        KV_DR["Key Vault DR"]
        ACR_DR["ACR DR"]
    end

    Dev -->|"az login (OIDC)"| Azure_SEA
    GHCR -->|"OIDC federation\n(no client secret)"| ACR
    GHCR -->|"Flux image update\n(Git push)"| Flux
    Flux -->|"kubectl apply\n(in-cluster)"| AKS
    AKS -->|"Private endpoint"| KV_PE
    AKS -->|"Private endpoint"| ACR_PE
    KV_PE --- KV
    ACR_PE --- ACR
    KV -.-|"CMK rotation\n180 days"| AKS
    AKS -.-|"Logs"| LAW
    KV -.-|"Audit logs"| LAW
    Azure_SEA -.->|"Geo-replication"| Azure_EA
```

---

## Diagram 2: CI/CD Flow

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub.com
    participant Runner as GitHub-hosted Runner
    participant ACR as Azure ACR
    participant KV as Azure Key Vault
    participant Flux as Flux CD (in-cluster)
    participant AKS as AKS (private)

    Dev->>GH: git push (PR)
    GH->>Runner: Trigger workflow
    Runner->>Runner: build / test / scan / sbom
    Runner->>GH: OIDC token request
    GH-->>Runner: JWT (id_token)
    Runner->>ACR: Exchange JWT for ACR token (no stored secret, R3)
    ACR-->>Runner: Short-lived registry token
    Runner->>ACR: docker push + notation sign (R6)
    Runner->>GH: Update image tag in GitOps repo (Flux source)
    Flux->>GH: Poll for changes (every 1m)
    GH-->>Flux: New image tag detected
    Flux->>AKS: Apply manifests (in-cluster, no inbound access needed)
    AKS->>KV: Fetch secret via CSI driver (Workload Identity, R3/R5)
    KV-->>AKS: Short-lived secret value
```

---

## Diagram 3: Key Hierarchy

```mermaid
flowchart TD
    subgraph KV["Azure Key Vault (Premium HSM)"]
        CMK["Customer-Managed Key\nksl-cmk-prod\nRSA 2048\nAuto-rotate: 180 days"]
    end

    subgraph DES["Disk Encryption Set"]
        DES1["ksl-des-aks-prod\n(wraps AKS node OS disks\n+ etcd data, R5)"]
    end

    subgraph ACR_ENC["ACR Encryption"]
        ACR1["kslacrtestprod\n(registry storage encrypted\nwith CMK, R4)"]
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
    CMK -.->|"envelope encryption"| S1
    CMK -.->|"envelope encryption"| S2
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
        Kyverno["Kyverno\n(Enforce mode)\n• restrict-image-registry (R6)\n• require-mandatory-labels (R12)\n• disallow-privileged (R6)"]
    end

    L3 -->|"runtime"| L4

    subgraph L4["Runtime Telemetry"]
        Defender["Microsoft Defender\nfor Containers\n(threat detection)"]
        Monitor["Azure Monitor\n+ Log Analytics\n(compliance evidence, R7)"]
    end
```

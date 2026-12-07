# Assumptions and Open Questions (A3)

This document records assumptions made during the design and implementation, and identifies who should confirm each one.

---

## Assumptions

| ID | Assumption | Confirm with | Impact if Wrong |
|----|-----------|--------------|-----------------|
| A-01 | Azure AD (Entra ID) is the group's identity provider. Azure Workload Identity federation is therefore available for all Azure BUs. | CTO / Azure platform owner | If a different IdP is used, the OIDC federation configuration changes but the pattern holds. |
| A-02 | A single Azure Management Group exists (or can be created) spanning all BU subscriptions. Azure Policy is assigned at this level. | Cloud governance team | Without a Management Group, policies must be assigned per subscription — same effect, more toil. |
| A-03 | The self-managed GitLab instance in mainland China is accessible from the ACK cluster and from developer workstations within China. It is not reachable from outside mainland China (consistent with R10 connectivity constraints). | China BU lead | If GitLab is reachable globally, the CI federation architecture can be simplified. |
| A-04 | BU application teams own their namespace but do not have cluster-admin or node-level access. The platform team is the only cluster-admin. | Platform Engineering Lead | If BUs need cluster-admin, the shared cluster model must be reconsidered (see ADR-1). |
| A-05 | The 180-day key rotation period (R4) applies to all keys. Some regulations (e.g., PCI-DSS) require shorter periods. The design uses 180 days as stated; if any BU has a stricter requirement, the rotation policy can be tightened per Key Vault instance. | Compliance / Legal | Shorter rotation periods may require more frequent re-encryption operations. |
| A-06 | "Outage" in R4 means application-visible downtime (failed reads/writes). Cryptographic re-wrapping operations in Azure are transparent — this assumption is correct per Azure documentation. | Azure specialist | If re-wrapping causes even brief latency spikes, a maintenance window may be required. |
| A-07 | The China BU's GitLab instance can issue OIDC JWTs per job (requires GitLab 15.7+ and OIDC token configuration). | China BU engineering lead | If GitLab version is older, stored access keys may be temporarily required until GitLab is upgraded. |
| A-08 | "Approved pipeline" (R6) means a GitHub Actions workflow on the main branch of the official platform repository. Only images with a valid Notation signature from that pipeline's signing key are admitted. | Security Lead | If multiple pipelines are approved, the trust store configuration needs to list all signing keys. |
| A-09 | The DR region (East Asia) is an active-passive DR, not active-active. Data is geo-replicated but traffic does not normally flow to East Asia. | CTO / Architecture board | Active-active DR would require a different network and load balancing design. |
| A-10 | The platform team will manage Argo CD (one instance per cluster) as part of the platform bootstrap. BU teams push to their application repository and get read access to their own Applications through their `AppProject`; they do not administer Argo CD. | Platform Engineering Lead | If BUs need to manage their own Argo CD settings, project roles and a self-service model must be added. |
| A-11 | "One compliance view per BU" (R7) means a filtered view of Azure Defender for Cloud scoped to each BU's subscription, accessible to the BU's compliance lead. Central view available to the audit team. | Audit team | If the audit team requires a cross-cloud single pane, a third-party CSPM (e.g., Prisma Cloud) may be needed. |
| A-12 | Kubernetes version 1.30 is current and supported at the time of deployment. Patch versions are managed by the platform team on a quarterly cycle. | Platform Engineering Lead | If a BU requires a specific older K8s version, a compatibility matrix must be maintained. |
| A-13 | R6 requires images to be "scanned" but sets no severity threshold. The CI gate fails the build on any CRITICAL finding; HIGH findings are reported but do not block, and go into the patching backlog. Findings that cannot be fixed yet are accepted only through `app/policy-quote-api/.trivyignore.yaml`, each with a reason and an `expired_at` date; changes to that file need code-owner approval (`.github/CODEOWNERS`). | Security Lead / CISO | If HIGH must also block, change the gate's severity to `CRITICAL,HIGH`. Releases would then stop more often, so the exception process and BU patching routines must be ready first. |
| A-14 | Developers, platform engineers and auditors work from the corporate network, in the office or over VPN, never directly from the public internet. GitHub.com is reached through the corporate internet egress with Entra ID single sign-on to the GitHub organisation (an IP allow list for the organisation would need GitHub Enterprise Cloud). Admin access to private Azure resources uses a private connection (VPN gateway or ExpressRoute into a hub network peered with the platform VNet). None of this network is in the Terraform. | Network team / CISO | If staff can work from unmanaged networks, GitHub access needs stronger controls (conditional access, device compliance). If there is no hub network, the platform VNet needs its own VPN gateway or Azure Bastion for admin access. |

---

## Open Questions

| ID | Question | Owner | Priority |
|----|---------|-------|----------|
| OQ-01 | Does any BU have a regulatory requirement (MAS TRM, local data protection law) that explicitly mandates cluster-level isolation rather than namespace isolation? | Legal / Compliance per BU | High — answer changes ADR-1 |
| OQ-02 | Is there an existing Azure Management Group hierarchy, or does one need to be created as part of this project? | Cloud governance team | High — needed for Azure Policy scope |
| OQ-03 | What is the current GitLab version running in mainland China? Does it support OIDC CI tokens? | China BU engineering lead | High — required for R9 within 3 months |
| OQ-04 | Which teams constitute the "audit team" for R7 compliance views? Do they have Azure AD accounts, or do they need a separate reporting mechanism? | CISO / Internal Audit | Medium |
| OQ-05 | Is there an existing SIEM? Should platform logs (Azure Monitor, Alibaba ActionTrail) be forwarded to it? What data classification rules apply to log data leaving mainland China? | Security Operations / Legal (China) | Medium |
| OQ-06 | Does the exception process (R8) need to integrate with an existing ITSM (e.g., ServiceNow)? Or is a GitHub Issue + approval workflow sufficient? | Platform Engineering Lead / ITSM team | Medium |
| OQ-07 | Are there any BUs currently running workloads classified as "Restricted" (above "Confidential")? The design handles Confidential — Restricted may need dedicated HSM capacity. | Data owners per BU | Medium |
| OQ-08 | What is the target RTO/RPO for the DR region (East Asia)? This determines whether AKS cluster bootstrap scripts must run automatically on failover. | CTO | Low for initial rollout |
| OQ-09 | How long must compliance evidence (pipeline results, policy reports, approvals, scan results) be kept, and in what form? CI keeps it for 90 days; production would export it to write-once storage. | Compliance / Internal Audit | Medium |

# Risks and Trade-offs (A6)

The top five risks of this design and how to reduce them.

---

## Risk 1: GitOps deployment lag causes compliance gap

**Likelihood:** Medium | **Impact:** High

**Description:** Argo CD polls the GitOps repository (every 3 minutes by default, configurable) and applies changes asynchronously. If Argo CD is unhealthy (crash, misconfiguration, network issue), new deployments silently stop reconciling. A BU team could believe their change is deployed when it has not been applied. If a security patch is included in the deployment, the gap between push and apply creates a window of exposure.

**Mitigations:**
- Alert on Applications that are OutOfSync or not Healthy for more than 10 minutes (Argo CD metrics into Azure Monitor).
- Kyverno policy that alerts (not blocks) if a pod's image digest does not match the latest signed image in ACR.
- Argo CD dashboard and Application status visible to the platform team and, read-only, to each BU for its own project.
- BU teams check deploy status in Argo CD (private UI, so they need a network path) or with `kubectl get applications -n argocd`.

**Residual risk:** Acceptable — Argo CD is widely used in production; the monitoring coverage reduces the window significantly.

---

## Risk 2: CMK rotation disrupts AKS or dependent services

**Likelihood:** Low | **Impact:** Critical

**Description:** Although Azure's key rotation is designed to be transparent, there are edge cases. If the Disk Encryption Set's permission to the Key Vault is revoked at the moment a new key version is activated, AKS nodes that need to restart cannot decrypt their OS disks and will fail to come up. This would take down the entire cluster.

**Mitigations:**
- Never revoke old key versions immediately; Key Vault retains all versions and old versions remain usable until explicitly deleted.
- The AKS KMS plugin and Disk Encryption Set use a specific key version, moved to the new version by the next Terraform apply. Old key versions stay enabled until that apply has run and Secrets are re-encrypted (see ADR-4).
- Test key rotation in a dev environment before each production rotation.
- Monitor Key Vault key expiry in Azure Monitor; alert at P-30 days (rotation trigger) and P-7 days (escalation).
- Role assignment `Key Vault Crypto Service Encryption User` on the DES identity is permanent — it must not be removed.

**Residual risk:** Low with mitigations in place.

---

## Risk 3: Shared cluster blast radius — namespace boundary weakness

**Likelihood:** Low | **Impact:** High

**Description:** A bug in Kyverno, an RBAC misconfiguration, or a Kubernetes privilege escalation CVE could allow a workload in one BU's namespace to access another BU's resources or the cluster control plane. This is the fundamental trade-off of the shared cluster model (ADR-1).

**Mitigations:**
- Kyverno `disallow-privileged` policy blocks `hostPath`, privileged containers, and root execution — the most common privilege escalation vectors.
- Node-level isolation: BUs with high sensitivity can request a dedicated node pool with taints (available via exception process).
- Microsoft Defender for Containers monitors for suspicious process execution, container escapes, and lateral movement.
- AKS runs with Azure CNI + network policy, so namespace network isolation is enforced at the kernel level (eBPF/Azure NPM), not just at the application layer.
- Regular penetration testing of the shared cluster boundary (annual, by a third party).

**Residual risk:** Medium. The design is a reasonable trade-off for a 6-engineer team. If a BU's workload is classified Restricted, a dedicated cluster should be provisioned.

---

## Risk 4: GitLab BU fails to meet 3-month pipeline parity deadline

**Likelihood:** Medium | **Impact:** Medium

**Description:** The China BU's self-managed GitLab pipeline parity depends on the GitLab version supporting OIDC CI tokens, the Alibaba KMS Notation plugin being available, and the BU engineering team having capacity to execute the transition plan. Any of these can slip.

**Mitigations:**
- Confirm GitLab version and OIDC support in Week 1 (OQ-03 from assumptions).
- Assign a platform team engineer as a dedicated point of contact for the China BU transition.
- If OIDC is not available on the current GitLab version, use a time-limited exception (90 days) for a service account with restricted permissions while GitLab is upgraded.
- Month-by-month milestones with explicit sign-off — slip is visible early.

**Residual risk:** Acceptable if monitored. The exception process (R8) covers the gap period.

---

## Risk 5: Six-engineer team is a single point of operational failure

**Likelihood:** Medium | **Impact:** High

**Description:** The platform team has six engineers. If two or three leave simultaneously (attrition is common in platform engineering), the remaining team may be unable to operate 3 clusters, the policy estate, Argo CD, and Kyverno simultaneously. A major incident (cluster failure + CMK issue) during low staffing could cause extended outage.

**Mitigations:**
- All infrastructure is Terraform/GitOps — no tribal knowledge required to understand the system state.
- Runbooks for common operations (AKS upgrade, CMK rotation, exception handling) stored in the repository under `docs/runbooks/` (to be created as part of platform hardening).
- On-call rotation covers platform incidents; escalation path documented.
- Cross-train BU senior engineers as platform champions who can assist with Argo CD and Kyverno issues.
- Hiring contingency: two engineers leaving triggers an urgent hire.

**Residual risk:** Medium. This is an organisational risk, not a technical one. The technical design minimises toil (managed services, GitOps), but human capacity remains a constraint.

---

## Trade-off Summary

| Trade-off | What was gained | What was given up |
|-----------|----------------|-------------------|
| Shared cluster (ADR-1) | Operable by 6 engineers; lower cost | Softer blast radius boundary |
| GitOps for deploy (ADR-2) | R1 and R2 satisfied together | Eventual consistency; async deploy status |
| Cloud-native secret stores (ADR-4) | No self-hosted Vault; full managed lifecycle | Vendor lock-in; two tools (Azure KV + Alibaba KMS) |
| Namespace-per-BU isolation | Fast BU onboarding; central compliance | Shared control plane risk |
| Three-layer policy (ADR-3) | Defence in depth | Three tools to operate (Checkov, Azure Policy, Kyverno) |

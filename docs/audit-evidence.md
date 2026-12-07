# Audit evidence per BU

This page is for the audit team. It answers one question for each control: **what is the evidence, where is it kept, and how do I see it for one BU?**

**Status key:** *Produced* means the repository generates this evidence today, in CI. *Designed* means it is described here but needs the real Azure or Alibaba platform, which is not deployed.

---

## How evidence is tied to a BU

Every piece of evidence carries the BU it belongs to, so it can be filtered:

| Where | BU key | Set by |
|-------|--------|--------|
| Azure resources | Tag `bu-code` (with `data-class`, `cost-centre`, `owner`) | Terraform (`local.common_tags`), required by OPA, the Terraform tests and Azure Policy (R12) |
| Kubernetes namespace | Label `ksl.io/bu-code`; one namespace per BU | `deploy/base/namespace.yaml`, onboarded with `deploy/platform/bus/<bu>/` |
| Kubernetes pods | Label `bu-code` | Required by Kyverno `require-mandatory-labels` |
| Deployments | One Argo CD project per BU | `deploy/gitops/appproject-<bu>.yaml` |
| Pipeline runs | The BU's application repository | GitHub |

---

## Evidence for each control

| Control | Req | Evidence | Where it is kept | Filter to one BU | Status |
|---------|-----|----------|------------------|------------------|--------|
| Every resource carries the mandatory tags | R12 | Terraform test and OPA results; Azure Policy compliance state | CI logs; Azure Policy | Resource Graph by `bu-code` (query below) | CI: Produced. Azure Policy: Designed |
| No public endpoints on Kubernetes API, Key Vault, registry | R1 | Checkov and Terraform test results; Azure Policy compliance state | CI logs; Azure Policy | Resource Graph by `bu-code` | CI: Produced. Azure Policy: Designed |
| Images scanned, no CRITICAL findings | R6 | `trivy-results.json` and `sbom.cdx.json` per build | Artifact `scan-evidence` (90 days) | The BU's repository and image | Produced |
| Only signed images run | R6 | Signature test results; in production, Kyverno admission results and policy reports | Artifact `compliance-evidence`; CI log | Namespace | CI: Produced. Production: Designed |
| Workloads follow the guardrails (registry, labels, non-root, no privilege) | R6, R12 | Kyverno policy reports per namespace (pass, fail, warn) | Artifact `compliance-evidence` (`kyverno-policyreports.json`, `summary.md`) | Namespace label `ksl.io/bu-code` | Produced in CI. Production: Designed (export reports to Log Analytics) |
| BU isolation on the shared cluster | ADR-1, R11 | Quota, limit range, network policy and role binding per namespace; onboarding test results | Artifact `compliance-evidence` (`bu-guardrails.json`) | Namespace | Produced |
| Changes only through Git, drift reverted | ADR-2, R8 | Argo CD application state and synced commit; Git history; pull-request checks | Artifact `compliance-evidence` (`argocd-applications.json`); GitHub | Argo CD project | Produced |
| Production deployments approved by a named person | B2 | GitHub deployment history for the `production` environment: who approved, when, which commit | GitHub (Settings → Environments → production; Actions run) | The BU's repository | Produced |
| No long-lived credentials | R3 | Terraform tests on the federated credentials and roles; workflows use only the short-lived `GITHUB_TOKEN`; in production, Entra ID sign-in logs | CI logs; Entra ID | Identity per BU pipeline | CI: Produced. Sign-in logs: Designed |
| Keys rotate every 180 days | R4 | Rotation policy asserted by the Terraform tests; in production, Key Vault key versions and audit logs | CI logs; Key Vault | Vault per BU or `bu-code` tag | CI: Produced. Key Vault logs: Designed (diagnostic settings are not in the Terraform) |
| Exceptions are documented and time-limited | R8 | `.trivyignore.yaml` entries with reason and `expired_at`; their approval in Git; exception issues | Git history; GitHub issues | The BU's repository | Mechanism produced; issue template Designed |
| China BU, same controls | R7, R10 | Alibaba ActionTrail, Cloud Config and Security Center; the same Kyverno reports on ACK | Alibaba Cloud, kept in mainland China | Resource tag `bu-code` | Designed |

---

## What one CI run produces

Every run of the application pipeline publishes two artifacts and a summary:

- **`compliance-evidence`** (from the kind job):
  - `summary.md`: the controls tested in this run with their real result, a per-BU table (policy report pass/fail/warn, quota use, network policies, developer access, Argo CD sync state and commit), and namespaces that have policy findings but **no BU owner**;
  - raw JSON: namespaces, Kyverno policies and policy reports, BU guardrails, Argo CD applications.
- **`scan-evidence`** (from the Trivy job): the SBOM and the full vulnerability results.
- **Run summary page:** the same `summary.md` is shown on the run's page in GitHub, so an auditor can read it without downloading anything.

**Example from a real run:** BU `platform` (namespace `policy-quote-api`): 15 policy passes, 0 failures, quota in use, 1 network policy, developers read-only, Argo CD Synced and Healthy at the tested commit. The run also listed `local-path-storage` (a kind system component) with 6 policy failures and no BU owner: in production that is exactly the kind of finding that must get an owner or an exception.

---

## A per-BU compliance view in production (designed)

1. **Azure Policy** is assigned at the management group, so it covers every BU subscription (assumption A-02). Each BU sees its own subscription's compliance.
2. **Azure Resource Graph** joins policy results to the `bu-code` tag, giving one view per BU across subscriptions. Example (not run):

   ```kusto
   policyresources
   | where type =~ "microsoft.policyinsights/policystates"
   | extend resourceId = tolower(tostring(properties.resourceId)),
            policy = tostring(properties.policyDefinitionName),
            state = tostring(properties.complianceState)
   | join kind=leftouter (
       resources | project resourceId = tolower(id), bu = tostring(tags["bu-code"])
     ) on resourceId
   | summarize compliant = countif(state =~ "Compliant"),
               noncompliant = countif(state =~ "NonCompliant") by bu, policy
   | order by bu asc, noncompliant desc
   ```
3. **Microsoft Defender for Cloud** gives the regulatory-compliance dashboard, scoped per BU subscription.
4. **Kubernetes:** Kyverno policy reports are exported (for example with Policy Reporter) to Log Analytics, and filtered by namespace label `ksl.io/bu-code`.
5. **China BU:** Alibaba Cloud Config and Security Center provide the same view, kept in mainland China (R10). A combined cross-cloud view is an open question (OQ-05).

---

## Retention

- CI artifacts are kept for **90 days** (set in the workflow). That is enough for a demonstration, not for a regulated insurer.
- In production, evidence would be exported to write-once storage (for example Azure Storage with an immutability policy) for the period Compliance requires. That period is open question OQ-09.

## Limits

- The CI evidence comes from a throwaway kind cluster, not production.
- Azure Policy, Defender for Cloud, Key Vault logs and Entra ID sign-in logs need the real platform, which is not deployed.
- Kyverno reports show workloads that exist. Workloads that were **blocked** at admission never exist, so their evidence is the test results and, in production, admission events.

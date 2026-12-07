#!/usr/bin/env bash
# Collects compliance evidence from the cluster, grouped by BU (goal: "give the audit
# team evidence of compliance for each BU"; R7). Writes raw JSON/YAML plus summary.md,
# and adds the summary to the GitHub run page. See docs/audit-evidence.md.
#
# Control results come from the workflow as RESULT_<id>=<success|failure|skipped>.
set -uo pipefail
OUT=${1:-evidence}
mkdir -p "$OUT"

grab() { # grab <file> <kubectl args...>; never fails the collection
  local f=$1; shift
  kubectl "$@" > "$OUT/$f" 2>/dev/null || echo '{"items":[]}' > "$OUT/$f"
}
grab namespaces.json                      get namespaces -o json
grab kyverno-policyreports.json           get policyreports -A -o json
grab kyverno-clusterpolicyreports.json    get clusterpolicyreports -o json
grab kyverno-clusterpolicies.json         get clusterpolicies -o json
grab bu-guardrails.json                   get resourcequotas,limitranges,networkpolicies,rolebindings -A -o json
grab argocd-applications.json             -n argocd get applications -o json

python3 - "$OUT" <<'PY'
import json, os, sys, datetime
out = sys.argv[1]
load = lambda f: json.load(open(os.path.join(out, f))).get("items", [])

controls = {  # result id -> (control, requirement)
    "admit_compliant":     ("Compliant pod admitted (approved registry, labels, non-root)", "R6, R12"),
    "reject_noncompliant": ("Non-compliant pod rejected (public image, no labels, root)", "R6, R12"),
    "bu_onboarding":       ("BU guardrails: read-only RBAC, no Secrets, limit range and quota enforced", "ADR-1, R11"),
    "gitops_sync":         ("App deployed from Git by Argo CD (no kubectl apply)", "ADR-2, R1, R2"),
    "self_heal":           ("Manual drift reverted to Git", "ADR-2, R8"),
    "rotation":            ("Rotated secret reaches the running pod, 0 restarts", "R4, B5"),
    "signatures":          ("Only images signed by the trusted key are admitted", "R6"),
}
icon = {"success": "PASS", "failure": "FAIL", "skipped": "SKIPPED", "cancelled": "CANCELLED"}

def bu_of(labels):  # namespaces carry ksl.io/bu-code; pods and resources carry bu-code
    return labels.get("bu-code") or labels.get("ksl.io/bu-code")
ns_bu = {n["metadata"]["name"]: bu_of(n["metadata"].get("labels", {}))
         for n in load("namespaces.json")}
bus = {ns: bu for ns, bu in ns_bu.items() if bu}

reports = {}
for r in load("kyverno-policyreports.json"):
    ns = r.get("metadata", {}).get("namespace")
    s = r.get("summary", {})
    agg = reports.setdefault(ns, {"pass": 0, "fail": 0, "warn": 0, "error": 0})
    for k in agg:
        agg[k] += s.get(k, 0)

guard = {}
for o in load("bu-guardrails.json"):
    ns = o.get("metadata", {}).get("namespace")
    g = guard.setdefault(ns, {"quota": "none", "netpol": 0, "rbac": []})
    kind = o.get("kind")
    if kind == "ResourceQuota":
        used, hard = o.get("status", {}).get("used", {}), o.get("status", {}).get("hard", {})
        g["quota"] = f'pods {used.get("pods", "0")}/{hard.get("pods", "?")}, cpu limits {used.get("limits.cpu", "0")}/{hard.get("limits.cpu", "?")}'
    elif kind == "NetworkPolicy":
        g["netpol"] += 1
    elif kind == "RoleBinding" and o["metadata"].get("name") == "bu-developers-view":
        g["rbac"] = [f'{s.get("name")} -> {o.get("roleRef", {}).get("name")}' for s in o.get("subjects", [])]

apps = {}
for a in load("argocd-applications.json"):
    ns = a.get("spec", {}).get("destination", {}).get("namespace")
    st = a.get("status", {})
    apps[ns] = f'{st.get("sync", {}).get("status", "?")} / {st.get("health", {}).get("status", "?")} @ {st.get("sync", {}).get("revision", "?")[:7]}'

lines = [
    "## Compliance evidence",
    f'Run `{os.environ.get("GITHUB_RUN_ID", "local")}`, commit `{os.environ.get("GITHUB_SHA", "local")[:7]}`, '
    f'collected {datetime.datetime.now(datetime.timezone.utc):%Y-%m-%d %H:%M} UTC. Cluster: kind (CI test cluster).',
    "",
    "### Controls verified in this run",
    "| Control | Requirement | Result |",
    "|---------|-------------|--------|",
]
for cid, (name, req) in controls.items():
    res = os.environ.get(f"RESULT_{cid}", "not run")
    lines.append(f"| {name} | {req} | {icon.get(res, res)} |")
lines += [
    "",
    "### Per BU",
    "| BU (`bu-code`) | Namespace | Kyverno report pass / fail / warn | Quota used | Network policies | Developer access | Argo CD sync / health @ revision |",
    "|----------------|-----------|-----------------------------------|------------|------------------|------------------|----------------------------------|",
]
for ns, bu in sorted(bus.items()):
    r = reports.get(ns, {"pass": 0, "fail": 0, "warn": 0})
    g = guard.get(ns, {"quota": "none", "netpol": 0, "rbac": []})
    lines.append(f'| {bu} | {ns} | {r["pass"]} / {r["fail"]} / {r["warn"]} | {g["quota"]} | {g["netpol"]} | {", ".join(g["rbac"]) or "none"} | {apps.get(ns, "not managed")} |')
unowned = [(ns, r) for ns, r in sorted(reports.items()) if ns not in bus and (r["fail"] or r["warn"])]
lines += [
    "",
    "### Namespaces with no BU owner and policy findings",
    "Resources outside any BU namespace that break a policy (for example components that existed before the policies were applied). Each needs an owner or an exception.",
    "",
    "| Namespace | Kyverno report fail / warn |",
    "|-----------|----------------------------|",
] + ([f'| {ns} | {r["fail"]} / {r["warn"]} |' for ns, r in unowned] or ["| none | - |"])
lines += [
    "",
    "Raw evidence in this artifact: `namespaces.json`, `kyverno-clusterpolicies.json`, `kyverno-policyreports.json`, "
    "`kyverno-clusterpolicyreports.json`, `bu-guardrails.json`, `argocd-applications.json`. See `docs/audit-evidence.md`.",
]
text = "\n".join(lines) + "\n"
open(os.path.join(out, "summary.md"), "w").write(text)
if os.environ.get("GITHUB_STEP_SUMMARY"):
    open(os.environ["GITHUB_STEP_SUMMARY"], "a").write(text)
print(text)
PY

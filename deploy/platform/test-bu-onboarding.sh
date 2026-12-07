#!/usr/bin/env bash
# Evidence that the BU onboarding kit works (ADR-1, R11):
#   1. read-only access for the BU's group, only in its own namespace, no Secrets
#   2. a pod asking for more than the BU's share is rejected
# Needs: the kind cluster with Kyverno and the policy-quote-api namespace.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
NS=policy-quote-api
GROUP=bu-platform-developers

echo "== Onboard the BU namespace"
kubectl apply -k deploy/platform/bus/bu-platform
kubectl -n "$NS" get resourcequota,limitrange,networkpolicy,rolebinding

can() { kubectl auth can-i "$@" --as=dev-user --as-group="$GROUP" 2>/dev/null || true; }
expect() { # expect <yes|no> <description> <can-i args...>
  local want=$1 desc=$2; shift 2
  local got; got=$(can "$@")
  [ "$got" = "$want" ] && echo "PASS: $desc ($got)" || { echo "FAIL: $desc (expected $want, got $got)"; exit 1; }
}
echo "== RBAC: BU developers"
expect yes "BU developers can view pods in their namespace"      get pods -n "$NS"
expect no  "BU developers cannot change deployments by hand"      create deployments -n "$NS"
expect no  "BU developers cannot read Secrets"                    get secrets -n "$NS"
expect no  "BU developers cannot see another namespace"           get pods -n kube-system

echo "== Quota: a pod larger than the BU's share"
OUT=$(cat <<YAML | kubectl apply -f - 2>&1 || true
apiVersion: v1
kind: Pod
metadata:
  name: too-big
  namespace: $NS
  labels: {app: too-big, bu-code: platform, data-class: Internal, cost-centre: CC-PLATFORM-001, owner: platform-team}
spec:
  securityContext: {runAsNonRoot: true, runAsUser: 65532}
  containers:
    - name: app
      image: kslacrtestdev.azurecr.io/policy-quote-api:ci
      securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: [ALL]}}
      resources:
        requests: {cpu: "3", memory: 3Gi}
        limits: {cpu: "3", memory: 3Gi}
YAML
)
echo "Kubernetes said: $OUT"
echo "$OUT" | grep -qiE "forbidden.*(exceeded quota|maximum)" \
  && echo "PASS: oversized pod rejected by the BU's quota or limit range" \
  || { echo "FAIL: oversized pod was not rejected by quota or limit range"; exit 1; }
echo "ALL BU ONBOARDING CHECKS PASSED"

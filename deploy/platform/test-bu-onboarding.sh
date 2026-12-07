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

pod() { # pod <name> <containers> <cpu per container> <memory per container>
  echo "apiVersion: v1
kind: Pod
metadata:
  name: $1
  namespace: $NS
  labels: {app: $1, bu-code: platform, data-class: Internal, cost-centre: CC-PLATFORM-001, owner: platform-team}
spec:
  securityContext: {runAsNonRoot: true, runAsUser: 65532}
  containers:"
  for i in $(seq 1 "$2"); do echo "    - name: c$i
      image: kslacrtestdev.azurecr.io/policy-quote-api:ci
      securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: [ALL]}}
      resources: {requests: {cpu: \"$3\", memory: $4}, limits: {cpu: \"$3\", memory: $4}}"; done
}
rejected() { # rejected <description> <regex> <pod args...>
  local desc=$1 rx=$2; shift 2
  local out; out=$(pod "$@" | kubectl apply -f - 2>&1 || true)
  echo "Kubernetes said: $out"
  echo "$out" | grep -qiE "$rx" && echo "PASS: $desc" || { echo "FAIL: $desc"; exit 1; }
}
echo "== Limit range: one container larger than the per-container maximum"
rejected "container over the per-container maximum is rejected (limit range)" "forbidden.*maximum" too-big 1 3 3Gi
echo "== Quota: containers each within the maximum, but more than the BU's total share"
rejected "pod over the BU's total share is rejected (resource quota)" "forbidden.*exceeded quota" too-many 5 900m 512Mi
echo "ALL BU ONBOARDING CHECKS PASSED"

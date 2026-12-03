#!/usr/bin/env bash
# B5 evidence: the app reads a mounted secret at runtime, and a rotated value
# reaches the SAME running pod (no restart) because the app re-reads the file.
set -euo pipefail
NS=policy-quote-api
APP=policy-quote-api

kubectl -n "$NS" rollout status "deploy/$APP" --timeout=180s
POD=$(kubectl -n "$NS" get pod -l app=$APP -o jsonpath='{.items[0].metadata.name}')
UID_BEFORE=$(kubectl -n "$NS" get pod "$POD" -o jsonpath='{.metadata.uid}')

kubectl -n "$NS" port-forward "svc/$APP" 8080:80 >/tmp/pf.log 2>&1 &
PF=$!
trap 'kill $PF 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -sf localhost:8080/health >/dev/null && break; sleep 1; done

length() { curl -sf localhost:8080/quote | grep -o '"length":[0-9]*' | cut -d: -f2; }

echo "== Before rotation =="
curl -sf localhost:8080/quote; echo
BEFORE=$(length)
[ "$BEFORE" = "17" ] || { echo "FAIL: expected length 17, got '$BEFORE'"; exit 1; }

echo "== Rotating secret =="
kubectl -n "$NS" create secret generic policy-quote-api-secrets \
  --from-literal=db-password="rotated-secret-value-v2" --dry-run=client -o yaml | kubectl apply -f -

# kubelet refreshes mounted secrets on its sync period (~1-2 min)
for i in $(seq 1 30); do
  NOW=$(length || true)
  if [ "$NOW" = "23" ]; then break; fi
  echo "waiting for kubelet to refresh mounted secret ($i/30)..."; sleep 10
done
echo "== After rotation =="
curl -sf localhost:8080/quote; echo
[ "$(length)" = "23" ] || { echo "FAIL: rotated secret did not reach the app"; exit 1; }

UID_AFTER=$(kubectl -n "$NS" get pod "$POD" -o jsonpath='{.metadata.uid}')
RESTARTS=$(kubectl -n "$NS" get pod "$POD" -o jsonpath='{.status.containerStatuses[0].restartCount}')
[ "$UID_BEFORE" = "$UID_AFTER" ] && [ "$RESTARTS" = "0" ] || { echo "FAIL: pod was replaced or restarted"; exit 1; }
echo "PASS: rotated secret reached the running pod ($POD) with 0 restarts"

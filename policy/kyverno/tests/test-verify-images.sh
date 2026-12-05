#!/usr/bin/env bash
# R6 evidence: Kyverno admits an image signed by the trusted key and rejects
#   (1) an unsigned image and (2) an image signed by a different, untrusted key.
# Needs: a kind cluster named ksl-test with Kyverno installed, plus docker,
# kubectl, notation and python3. Uses a throwaway registry on the kind network.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

NODE="${KIND_NODE:-ksl-test-control-plane}"
APP_DIR=app/policy-quote-api
TEMPLATE=policy/kyverno/templates/verify-image-signature.yaml.tpl
NS=verify-demo

echo "== 1. Throwaway registry on the kind network"
docker rm -f ksl-registry >/dev/null 2>&1 || true
docker run -d --name ksl-registry --network kind -p 127.0.0.1:5000:5000 registry:2 >/dev/null
REG_IP=$(docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' ksl-registry)
for _ in $(seq 1 30); do curl -sf localhost:5000/v2/ >/dev/null && break; sleep 1; done
echo "registry reachable inside the cluster network at ${REG_IP}:5000 (plain HTTP, test only)"

echo "== 2. Let the kind node pull from it over HTTP"
docker exec "$NODE" mkdir -p "/etc/containerd/certs.d/${REG_IP}:5000"
docker exec -i "$NODE" sh -c "cat > /etc/containerd/certs.d/${REG_IP}:5000/hosts.toml" <<TOML
server = "http://${REG_IP}:5000"
[host."http://${REG_IP}:5000"]
  capabilities = ["pull", "resolve"]
TOML

echo "== 3. Test signing keys: one trusted, one not"
notation cert generate-test --default ksl-ci-signing >/dev/null
notation cert generate-test ksl-untrusted >/dev/null
CERT=$(find "$HOME/.config/notation" -name 'ksl-ci-signing.crt' | head -1)
[ -n "$CERT" ] || { echo "FAIL: trusted cert not found"; exit 1; }

echo "== 4. Three images with different digests"
ref_for() { # build, push, print repo@digest
  docker build -q --label "ksl.test=$1" -t "localhost:5000/policy-quote-api:$1" "$APP_DIR" >/dev/null
  docker push -q "localhost:5000/policy-quote-api:$1" >/dev/null
  docker inspect -f '{{index .RepoDigests 0}}' "localhost:5000/policy-quote-api:$1"
}
SIGNED=$(ref_for signed); UNSIGNED=$(ref_for unsigned); UNTRUSTED=$(ref_for untrusted)
notation sign --insecure-registry --key ksl-ci-signing "$SIGNED"
notation sign --insecure-registry --key ksl-untrusted  "$UNTRUSTED"
echo "signed by trusted key: $SIGNED"
echo "unsigned:              $UNSIGNED"
echo "signed by other key:   $UNTRUSTED"

echo "== 5. Render and apply the policy (trust anchor = the trusted cert only)"
python3 - "$TEMPLATE" "$CERT" "$REG_IP" > /tmp/verify-policy.yaml <<'PY'
import sys
tpl, cert, ip = sys.argv[1:4]
cert_lines = open(cert).read().strip().splitlines()
out = []
lines = open(tpl).read().splitlines()
for i, line in enumerate(lines):
    if line.strip() == "__TRUST_ANCHOR_CERT__":
        # indent two spaces deeper than the "cert: |-" key above it
        key = lines[i - 1]
        pad = " " * (len(key) - len(key.lstrip()) + 2)
        out += [pad + c for c in cert_lines]
    else:
        out.append(line.replace("kslacr*.azurecr.io/*", f"{ip}:5000/*"))
print("\n".join(out))
PY
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace "$NS" ksl.io/verify-signatures=true --overwrite
for i in 1 2 3 4 5 6; do kubectl apply -f /tmp/verify-policy.yaml && break; sleep 10; [ "$i" = 6 ] && exit 1; done
sleep 20   # let the verify webhook register

pod() { cat <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: $1
  namespace: $NS
  labels: {app: $1, bu-code: platform, data-class: Internal, cost-centre: CC-PLATFORM-001, owner: platform-team}
spec:
  securityContext: {runAsNonRoot: true, runAsUser: 65532}
  containers:
    - name: app
      image: ${REG_IP}:5000/policy-quote-api:$2
      securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: [ALL]}}
YAML
}

echo "== 6a. Trusted signature: must be ADMITTED, and pinned to a digest"
pod signed signed | kubectl apply -f -
IMG=$(kubectl -n "$NS" get pod signed -o jsonpath='{.spec.containers[0].image}')
case "$IMG" in *@sha256:*) echo "PASS: admitted, image rewritten to digest: $IMG";; *) echo "FAIL: not pinned to a digest: $IMG"; exit 1;; esac

for case in "unsigned unsigned" "untrusted untrusted"; do
  set -- $case
  echo "== 6b. $1 image: must be REJECTED"
  if OUT=$(pod "$1" "$2" | kubectl apply -f - 2>&1); then
    echo "FAIL: $1 image was admitted"; exit 1
  fi
  echo "Kyverno said: $OUT"
  echo "$OUT" | grep -q "verify-image-signature" || { echo "FAIL: rejected, but not by the signature policy"; exit 1; }
  # Guard against a false pass: the rejection must be about the signature,
  # not a timeout or a registry/network error inside the policy.
  if echo "$OUT" | grep -qiE "timeout|deadline exceeded|connection refused|no such host|i/o timeout"; then
    echo "FAIL: rejected for an infrastructure reason, not a signature reason"; exit 1
  fi
  echo "$OUT" | grep -qiE "signature|verif|trust" || { echo "FAIL: rejection does not mention signature verification"; exit 1; }
  echo "PASS: $1 image rejected by verify-image-signature (signature reason)"
done
echo "ALL SIGNATURE CHECKS PASSED"

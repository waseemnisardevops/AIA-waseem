################################################################################
# Kyverno ClusterPolicy: verify image signatures at admission (R6)
#
# Only images signed by the approved pipeline may run. Kyverno checks the Notation
# (Notary v2) signature stored next to the image in the registry against the trust
# anchor below, rejects anything unsigned or signed by another key, and rewrites
# the image tag to its digest so the tag cannot be swapped after verification.
#
# This is a TEMPLATE, not applied as-is. Two values are inputs:
#   __TRUST_ANCHOR_CERT__   PEM public certificate of the signing key.
#                           Production: the Key Vault signing certificate (public part).
#                           CI: a throwaway test certificate.
#   kslacr*.azurecr.io/*    Registry pattern to verify. CI substitutes a local registry.
# Applies to namespaces labelled  ksl.io/verify-signatures: "true".
# Rendered by: policy/kyverno/tests/test-verify-images.sh
################################################################################
apiVersion: kyverno.io/v1
kind: ClusterPolicy
metadata:
  name: verify-image-signature
  annotations:
    policies.kyverno.io/title: Verify image signatures (Notation)
    policies.kyverno.io/category: Supply Chain Security
    policies.kyverno.io/severity: high
    policies.kyverno.io/description: >-
      Pods may only run images signed by the approved pipeline. Satisfies R6.
spec:
  validationFailureAction: Enforce
  background: false
  webhookTimeoutSeconds: 30
  failurePolicy: Fail
  rules:
    - name: verify-notation-signature
      match:
        any:
          - resources:
              kinds:
                - Pod
              namespaceSelector:
                matchLabels:
                  ksl.io/verify-signatures: "true"
      verifyImages:
        - type: Notary
          imageReferences:
            - "kslacr*.azurecr.io/*"
          attestors:
            - count: 1
              entries:
                - certificates:
                    cert: |-
__TRUST_ANCHOR_CERT__

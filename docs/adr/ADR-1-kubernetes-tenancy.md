# ADR-1: Kubernetes Tenancy Model

**Status:** Accepted  
**Date:** 2025-07  
**Deciders:** Platform Architect, Platform Engineering Lead, Security Lead

---

## Context

Kestrel Life has eight business units (BUs) deploying ~300 services. The platform team has six engineers. The requirement (R11) is that the design must be operable by a team of this size. Each BU currently builds its own clusters by hand and they differ in configuration (current state). The goal is a standard, governed platform that BU teams adopt.

The key question is: how many AKS clusters do we run, and how is tenant isolation enforced?

---

## Options Considered

### Option A: Cluster per BU
- **Description:** One AKS cluster per BU, two regions = 7 BUs × 2 = 14 clusters on Azure (plus the China BU cluster = 15 total).
- **Pros:** Hard blast radius boundary; BUs cannot affect each other at the control plane level; simplifies compliance scoping.
- **Cons:** 15 clusters for 6 engineers to patch, upgrade (every ~4 months), monitor, and secure is not operationally viable (R11); each cluster carries a base cost (~3 system nodes + load balancer + monitoring overhead); no economy of scale; certificate, DNS, and policy management multiplied across 15.

### Option B: Shared cluster per region, namespace per BU
- **Description:** 2 AKS clusters on Azure (one per region), 1 on Alibaba. Namespaces provide BU isolation. Kyverno, RBAC, and NetworkPolicy enforce boundaries.
- **Pros:** 3 clusters for 6 engineers to operate; economies of scale; single policy enforcement point; central compliance view; faster BU onboarding (create namespace + RBAC, not a new cluster).
- **Cons:** Shared control plane — a cluster-admin misconfiguration or a node-level vulnerability affects all BUs; noisy neighbour risk (mitigated by ResourceQuota).

### Option C: Cluster per environment (dev, staging, prod) shared across all BUs
- **Description:** 3 clusters total (dev, staging, prod) globally.
- **Pros:** Fewest clusters to operate.
- **Cons:** Dev/prod isolation weaker than BU isolation; a BU's staging workload could starve another BU's staging resources; compliance scoping harder (evidence per BU is R7).

---

## Decision

**Option B: Shared cluster per region, namespace per BU.**

Two AKS clusters on Azure (Southeast Asia primary, East Asia DR) plus one ACK cluster on Alibaba Cloud (China BU — mandated by R10 data sovereignty).

Isolation is enforced at the namespace level through:
- **Kubernetes RBAC:** BU developers get read-only access (`view`) to their own namespace, which cannot read Secrets. They deploy through Git and Argo CD, not `kubectl`, and see nothing in other namespaces.
- **Kubernetes NetworkPolicy:** pods in a BU namespace accept traffic only from the same namespace, so another BU's pods cannot connect in. Enforced on AKS by Azure network policy. Platform services (Argo CD, Kyverno, monitoring) are in dedicated system namespaces.
- **ResourceQuota + LimitRange:** per namespace, preventing CPU/memory starvation.

These four controls are the **BU onboarding kit** in `deploy/platform/bu-onboarding/`, applied per BU from `deploy/platform/bus/<bu>/`, together with the BU's Argo CD project (`deploy/gitops/`). The kind job applies the kit and tests it (`deploy/platform/test-bu-onboarding.sh`): read-only access, no Secrets, no other namespaces, and pods over the per-container maximum or the BU's total quota are rejected. Network policy enforcement is not tested in kind.
- **Dedicated node pools (optional):** any BU with a regulatory or performance requirement that justifies it may request a dedicated node pool via the exception process (R8). The China BU already has its own cluster by necessity.

---

## Consequences

- **Positive:** 3 clusters to operate; consistent policy; central compliance view per BU (R7) via namespace labels.
- **Negative:** Shared control plane is a softer boundary than cluster-per-BU. Mitigated by Kyverno, Defender for Containers, and pod security standards.
- **Risk:** A cluster upgrade affecting all BUs simultaneously. Mitigated by blue-green node pool upgrades and change windows coordinated with BU teams.

---

## What Would Change This Decision

- A regulatory requirement (e.g., MAS TRM, specific jurisdiction) explicitly mandating physical cluster isolation for a BU.
- Growth beyond what a 6-engineer team can operate on shared clusters (revisit at 12 BUs or if BU count doubles).
- A security incident attributable to namespace boundary weakness — at that point, the risk/cost balance shifts toward cluster-per-BU.

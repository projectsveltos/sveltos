---
title: Introduction to Sveltos Architecture
description: Overview of Sveltos components, their roles, which ones are optional, and how the two deployment modes differ in terms of managed-cluster RBAC.
tags:
    - Kubernetes
    - Architecture
    - Components
authors:
    - Gianluca Mardente
    - Eleni Grosdouli
---

# Introduction to Sveltos Architecture

Sveltos is a set of [Kubernetes controllers](https://kubernetes.io/docs/concepts/architecture/controller/#:~:text=In%20Kubernetes%2C%20controllers%20are%20control,closer%20to%20the%20desired%20state.) that all run in a single **management cluster**. They deploy and manage add-ons across a fleet of **managed clusters**. This page describes what each component does, which ones can be removed (no mandatory ones), and how the two [deployment modes](../../getting_started/install/install.md#installation-modes) (agent, agentless) differ in the permissions they require on managed clusters.

## Entry Point

Sveltos has no separate API server. The Kubernetes API of the management cluster is the only entry point. All Sveltos resources like `ClusterProfile`, `Classifier`, `EventTrigger`, `SveltosCluster`, and the rest are Kubernetes custom resources. Users interact with them using `kubectl`, Helm, or any GitOps controller pointed at the management cluster. Standard Kubernetes RBAC controls who can read and write Sveltos resources.

## Cluster Discovery and Registration

Sveltos supports several ways to bring a cluster under management: providing a kubeconfig `Secret`, using cloud workload identity (AWS IRSA, GKE Workload Identity, Azure Workload Identity) or a generic OIDC identity provider, pull mode for clusters not reachable from the management cluster, and automatic discovery of Cluster API `Cluster` objects. See [Register a Cluster](../../register/register-cluster.md) for details on each approach.

Profiles target clusters by **label selectors**. A `ClusterProfile` does not name specific clusters; it declares which labels a cluster must carry. When a cluster is registered and its labels match an existing profile, Sveltos begins managing it immediately with no further configuration.

## Core Reconciliation Loop

The central reconciliation loop is what drives all add-on deployments.

```mermaid
flowchart TD
    U([User / GitOps]) -- "creates/updates" --> CP[ClusterProfile or Profile]
    CP -- "label selector match" --> AC[addon-controller]
    AC -- "creates one per matching cluster" --> CS[ClusterSummary]
    CS -- "deploys features in order" --> FH["Feature handlers\n(Helm, raw YAML, Kustomize, …)"]
    FH -- "push mode" --> MC[Managed Cluster]
    FH -- "pull mode: writes ConfigurationGroup" --> AG[sveltos-applier in managed cluster]
    AG -- "applies to" --> MC
    MC -- "drift detected" --> DD[drift-detection-manager]
    DD -- "signals" --> CS
```

**Step by step:**

1. A user (or a GitOps controller) creates or updates a `ClusterProfile` in the management cluster.
1. The **addon-controller** finds all clusters whose labels match the `clusterSelector` and creates or updates one `ClusterSummary` per matching cluster.
1. The `ClusterSummary` reconciler deploys each declared feature, including Helm charts, raw YAML, and Kustomize packages, in the order defined by the profile. A failure on one feature stops further features for that cluster until the next reconciliation cycle.
1. The deployed resource list is recorded in a `ClusterConfiguration`, which serves as the source of truth for what Sveltos owns on each cluster.
1. When `syncMode` is `ContinuousWithDriftDetection`, the **drift-detection-manager** watches every resource Sveltos deployed. If anything is changed externally, it signals the `ClusterSummary` reconciler to reapply the desired state.

The **addon-controller** continuously monitors the system using efficient event-driven watchers, minimizing CPU overhead by only acting when state changes occur.

## Management Cluster Components

### Core Controllers

![Sveltos Controllers](../../assets/architecture-controllers.png)

These controllers are **always** deployed and **cannot** be disabled. `event-manager` and `healthcheck-manager` rely on `sveltos-agent` to detect events and evaluate health: when [sveltos-agent is disabled](#disabling-sveltos-agent) they have nothing to process.

| Component | Helm key | Purpose |
|---|---|---|
| **addon-controller** | `addonController` | Watches `ClusterProfile` and `Profile` resources; creates one `ClusterSummary` per matching cluster; deploys Helm charts, raw YAML, Kustomize, Carvel ytt, and Jsonnet. The main add-on deployment engine. |
| **classifier-manager** | `classifierManager` | Evaluates `Classifier` rules (Kubernetes version, deployed resources) against each cluster and applies the matching labels. Also, the component responsible for bootstrapping `sveltos-agent` (or `sveltos-applier` in pull mode) in every managed cluster. |
| **event-manager** | `eventManager` | Implements the event-driven add-on workflow. Deploys `EventSource` instances to managed clusters, collects `EventReport` results, and creates new `ClusterProfile` instances when events fire. |
| **sveltoscluster-manager** | `scManager` | Monitors connectivity to every registered cluster (both `SveltosCluster` and [Cluster API](https://cluster-api.sigs.k8s.io/) `Cluster`). Periodically connects to each cluster, updates its heartbeat, and runs user-defined readiness and liveness checks. |
| **healthcheck-manager** | `hcManager` | Manages `ClusterHealthCheck` resources; deploys `HealthCheck` instances to managed clusters; collects `HealthCheckReport` results; sends notifications to Slack, Teams, and similar channels. |

### Optional Components

These components can be disabled when not needed.

| Component | Helm key | Default | Purpose | When to disable |
|---|---|---|---|---|
| **access-manager** | `accessManager.enabled` | `true` | 1. Processes `RoleRequest` resources — grants permissions to tenant admins inside managed clusters. 2. Handles `AccessRequest` resources and generates short-lived kubeconfigs for in-cluster agents to call back to the management cluster. | Safe to disable when not using multi-tenancy (`RoleRequest`). |
| **shard-controller** | `shardController.enabled` | `true` | Enables horizontal scaling. When a managed cluster carries the `sharding.projectsveltos.io/key` annotation, the shard controller automatically deploys a dedicated set of Sveltos controllers for that shard. When the annotation is removed, it tears the shard down. | Safe to disable when managing a small enough fleet that a single controller set is sufficient. |
| **techsupport-controller** | `techsupportController.enabled` | `true` | Manages `TechSupport` resources; collects logs, events, and resource state from management and managed clusters. | Safe to disable when not using `TechSupport` resources. |
| **mcp-server** | `mcpServer.enabled` | `true` | Exposes a Model Context Protocol (MCP) server so AI tools can inspect and manage the Sveltos fleet. | Safe to disable when not integrating with AI tooling. Part of the Enterprise offering. |
| **sveltos-agent** | `agent.enabled` | `true` | Evaluates `Classifier`, `EventSource`, `HealthCheck` and `Reloader` instances in each managed cluster and reports the results. See [Disabling sveltos-agent](#disabling-sveltos-agent). | Safe to disable when none of `Classifier`, event-driven add-ons, `HealthCheck`/`ClusterHealthCheck`, `healthMonitoring` or `reloader` is used. |
| **clusterInventory** | `clusterInventory.enabled` | `false` | Bridges the [Kubernetes Cluster Inventory API](https://github.com/kubernetes-sigs/cluster-inventory-api) to Sveltos by watching `ClusterProfile` objects (`multicluster.x-k8s.io`) and creating the corresponding `SveltosCluster` and kubeconfig `Secret`. | Enable only when integrating with a cluster inventory provider that implements the Cluster Inventory API. |

### Disabling sveltos-agent

`sveltos-agent` is deployed by `classifier-manager`, which cannot be disabled. When `agent.enabled` is set to `false`, `classifier-manager`, `addon-controller` and `shard-controller` are all started with the matching option, so that:

1. `classifier-manager` does not deploy `sveltos-agent` and does not deploy any `Classifier` instance to the managed clusters. In every managed cluster it only installs the `DebuggingConfiguration` and `ResourceSummary` CRDs, which are consumed by components other than `sveltos-agent`. The CRDs consumed only by `sveltos-agent` (`Classifier`, `EventSource`, `HealthCheck`, `Reloader` and their reports) are not installed.
1. `addon-controller` ignores `spec.healthMonitoring` and `spec.reloader` of `ClusterProfile` and `Profile`. The profile is still deployed. For `healthMonitoring`, a Warning event with reason `SveltosAgentDisabled` is added to the `ClusterSummary`; the `HealthCheck` and `ClusterHealthCheck` instances previously created for it are removed. Existing `Reloader` instances are removed too.
1. `shard-controller` passes the option to the `addon-controller` and `classifier-manager` it deploys for a shard, and does not create `event-manager` and `healthcheck-manager` for that shard.

**Helm configuration.** With the Helm chart, set `agent.enabled` to `false`:

```bash
$ helm install projectsveltos projectsveltos/projectsveltos -n projectsveltos --create-namespace \
  --set agent.enabled=false
```

or, in a values file:

```yaml
agent:
  enabled: false
```

The chart starts `classifier-manager`, `addon-controller` and `shard-controller` with `--disable-sveltos-agent=true` and does not deploy `event-manager` and `healthcheck-manager`. No other value needs to change. The option works in every mode, so it can be combined with `agent.managementCluster=true`. To disable it on an existing installation, run `helm upgrade` with the same value.

The following features need `sveltos-agent` and have **no effect** while it is disabled: `Classifier`, `EventSource` and `EventTrigger`, `HealthCheck` and `ClusterHealthCheck`, `healthMonitoring`, `reloader`. Drift detection (`syncMode: ContinuousWithDriftDetection`) does not need `sveltos-agent` and keeps working, and so does `ManagementClusterClassifier`.

!!!note
    - Turning the option on does not remove a `sveltos-agent` that is already running, the CRDs it needed, or the `event-manager` and `healthcheck-manager` Deployments already created for a shard. Remove them manually. The `HealthCheck`, `ClusterHealthCheck` and `Reloader` instances created for a profile are removed by `addon-controller` the next time the profile is reconciled.
    - In [pull mode](../../register/register_cluster_pull_mode.md) `sveltos-applier` is still deployed and upgraded, as pull mode needs it.

### Installation Jobs

Two Jobs run at **install** and **upgrade** time. They are not long-running controllers.

| Job | Purpose |
|---|---|
| **crd-manager** | Installs and upgrades all Sveltos CRDs before the controllers start. Runs as a pre-upgrade Helm hook. |
| **register-mgmt-cluster** | Registers the management cluster itself as a `SveltosCluster` in the `mgmt` namespace so add-ons can be deployed to the management cluster just like any other cluster. |

## Agents

Two agents handle work that requires direct access to the managed cluster's API server: evaluating classification rules, detecting events, checking health, and detecting configuration drift. Where these agents run is the key difference between the two deployment modes.

| Agent | Purpose |
|---|---|
| **sveltos-agent** | Evaluates `Classifier`, `EventSource`, and `HealthCheck` rules against the resources in a cluster. Writes `ClassifierReport`, `EventReport`, `HealthCheckReport`, and `ReloaderReport` results. It can be [disabled](#disabling-sveltos-agent). |
| **drift-detection-manager** | Watches the resources that Sveltos deployed to a cluster. When any of those resources is modified externally, it signals the management cluster to reconcile. Deployed only for clusters that have at least one profile with `syncMode: ContinuousWithDriftDetection`. |

## Deployment Modes

Sveltos ships in two modes that differ only in where the agents run.

### Mode 1: Local Agent Mode (Manifest)

```bash
$ helm install projectsveltos projectsveltos/projectsveltos -n projectsveltos --create-namespace
```

The agents run **inside each managed cluster**. The Classifier-manager deploys the `sveltos-agent` as a `Deployment` in the `projectsveltos` namespace on every managed cluster. The Addon-controller deploys the `drift-detection-manager` to managed clusters that have at least one profile using `ContinuousWithDriftDetection`.

```
Management cluster                     Managed cluster
─────────────────────────────────      ─────────────────────────────────────────
addon-controller                       projectsveltos namespace:
classifier-manager  ──deploys──►         sveltos-agent (Deployment)
event-manager                            drift-detection-manager (if needed)
healthcheck-manager                      Sveltos CRDs
sveltoscluster-manager                   ClassifierReports, EventReports, …
access-manager
```

**RBAC is created in each managed cluster by Sveltos:**

- `Namespace`: `projectsveltos`
- `ServiceAccount`: `sveltos-agent-manager` in the `projectsveltos` namespace
- `ClusterRole` `sveltos-agent-manager-role`:
    - `get`, `list`, `watch` on `*.*` is needed to evaluate Classifier, EventSource, and HealthCheck rules against arbitrary resource types
    - `create`, `delete`, `get`, `list`, `patch`, `update`, `watch` on `ClassifierReport`, `EventReport`, `HealthCheckReport`, `ReloaderReport`
    - `get`, `list`, `patch`, `update`, `watch` on `Classifier`, `EventSource`, `HealthCheck`, `Reloader`
    - `create`, `patch`, `update` on `Events`
- `ClusterRoleBinding`: Binds the ClusterRole to the ServiceAccount
- When `syncMode: ContinuousWithDriftDetection`: A separate `drift-detection-manager` Deployment, ServiceAccount, and ClusterRole are also created (read access on tracked resources, write on `ResourceSummary`)

The management cluster needs a kubeconfig for each managed cluster (stored as a `Secret`, referenced by `SveltosCluster`) so the controllers can connect outbound to deploy agents, collect reports, and push add-ons.


### Mode 2: Centralized Agent Mode (Manifest)

```bash
$ helm install projectsveltos projectsveltos/projectsveltos -n projectsveltos --create-namespace \
  --set agent.managementCluster=true
```

The agents run in the **management cluster**, one `Deployment` per managed cluster. Sveltos leaves **no footprint** on managed clusters.

With a large fleet, [Agent Grouping](../../getting_started/install/agentless_agent_grouping.md) (Enterprise) lets one agent serve several clusters. With Helm, it is enabled by setting `agent-clusters-per-instance` on `classifier-manager` and `addon-controller`: see [Enabling Agent Grouping](../../getting_started/install/agentless_agent_grouping.md#helm).

```
Management cluster
──────────────────────────────────────────────────────────────────────────
addon-controller
classifier-manager
event-manager
healthcheck-manager
sveltoscluster-manager
access-manager

Per-managed-cluster Deployments (**running in the management cluster**):
  sveltos-agent-<cluster>            ──► connects to managed cluster API
  drift-detection-manager-<cluster>  ──► connects to managed cluster API (if needed)
```

**RBAC in managed clusters:** None. Sveltos creates no `ServiceAccount`, `ClusterRole`, or `Deployment` in managed clusters. The only requirement is that the kubeconfig for each managed cluster — stored as a `Secret` in the management cluster and referenced by `SveltosCluster` — grants the permissions Sveltos needs. The exception is [`RoleRequest`](../../features/multi-tenancy-sharing-cluster.md): it creates a `ServiceAccount`, with the `Role`/`ClusterRole` and bindings it references, in the managed clusters it selects.

The kubeconfig must allow:

- `get`, `list`, `watch` on `*.*` for the sveltos-agent to evaluate classification, event, and health-check rules
- Read access on resources being drift-detected for drift-detection-manager
- Sufficient permissions for addon-controller to deploy (create, update, delete) the add-ons defined in profiles

**Scoping deployment permissions**

The deployment permissions are not fixed. They are exactly the permissions needed to create, update, and delete whatever a `ClusterProfile` declares. There is no need to grant cluster-admin. Follow a least-privilege approach.

For example, a `ClusterProfile` that installs the `podinfo` Helm chart into the `podinfo` namespace looks like the following YAML output.

```yaml
apiVersion: config.projectsveltos.io/v1beta1
kind: ClusterProfile
metadata:
  name: podinfo
spec:
  clusterSelector:
    matchLabels:
      env: fv
  helmCharts:
  - repositoryURL:    https://stefanprodan.github.io/podinfo
    repositoryName:   podinfo
    chartName:        podinfo/podinfo
    chartVersion:     6.14.0
    releaseName:      podinfo-latest
    releaseNamespace: podinfo
    helmChartAction:  Install
    options:
      installOptions:
        createNamespace: false
```

It requires only the following RBAC on the **managed** cluster to perform the deployment.

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: sa-deployer
  namespace: podinfo
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: sa-deployer-role
  namespace: podinfo
rules:
- apiGroups: ["apps"]
  resources: ["deployments"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: ["autoscaling"]
  resources: ["horizontalpodautoscalers"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: [""]
  resources: ["services"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: ["networking.k8s.io"]
  resources: ["ingresses"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: [""]
  resources: ["secrets"]   # Helm stores release state in Secrets
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: [""]
  resources: ["pods"]      # Helm test pods
  verbs: ["get", "list", "watch", "create", "patch", "delete"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: sa-deployer-binding
  namespace: podinfo
subjects:
- kind: ServiceAccount
  name: sa-deployer
  namespace: podinfo
roleRef:
  kind: Role
  name: sa-deployer-role
  apiGroup: rbac.authorization.k8s.io
```

The kubeconfig stored in the management cluster is generated for the `sa-deployer` ServiceAccount. Sveltos uses it to connect to the managed cluster with exactly those permissions. Nothing more.

### Mode Comparison

| Aspect | Mode 1 (Local Agent) | Mode 2 (Centralized Agent) |
|---|---|---|
| Where agents run | Inside each managed cluster | Inside the management cluster |
| Managed cluster footprint | `projectsveltos` namespace, ServiceAccount, ClusterRole, Deployments | None |
| RBAC in managed cluster | ClusterRole with `get/list/watch *.*` plus write on Sveltos report CRDs | Not applicable. Permissions come via the provided kubeconfig |
| Outbound connection | Management cluster connects to managed cluster API servers | Management cluster connects to managed cluster API servers |
| access-manager needed | Yes for `RoleRequest`; only for `AccessRequest` in report-push mode | Only if using `RoleRequest` |
| Resource consumption | Agent pods run in managed clusters (small footprint, good for edge) | Agent pods run in management cluster (resource usage centralized). [Agent Grouping](../../getting_started/install/agentless_agent_grouping.md) (Enterprise) lets one agent pod serve several clusters |
| Good for | Environments where managed-cluster API is reachable and a small in-cluster footprint is acceptable | Environments where managed clusters must remain untouched, or where centralising agent resource usage is preferred |

!!! note "Pull Mode"
    The Pull mode is orthogonal to Mode 1 and Mode 2. When a `SveltosCluster` sets the `spec.pullMode: true`, the `sveltos-applier` is deployed in the managed cluster and **initiates outbound connections** to the management cluster to fetch configurations. This is designed for clusters behind firewalls or in restricted networks where the management cluster cannot reach the managed cluster's API server. See [Registration Pull Mode](../../register/register_cluster_pull_mode.md) for more details.

## Next Steps

Continue with the [CRDs](../architecture/custom_resource_definitions.md) sections.

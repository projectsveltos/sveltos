---
title: Custom Resource Ownership
description: Understanding ownership relationships between Sveltos Custom Resources
tags:
    - Kubernetes
    - CustomResources
    - Architecture
authors:
    - Sveltos Contributors
---

# Custom Resource Ownership

## Overview

Understanding ownership relationships between Custom Resources (CRs) is crucial for working with Sveltos internals. This document provides comprehensive information about which CRs create, own, and manage other resources within the Sveltos ecosystem.


---

## Core Ownership Relationships

### ClusterProfile/Profile → ClusterSummary

The most fundamental ownership relationship in Sveltos.

```mermaid
graph LR
    A[ClusterProfile/Profile] -->|creates & owns| B[ClusterSummary]
    B -->|manages deployment to| C[Managed Cluster]
```

**Owner**: `ClusterProfile` (cluster-scoped) or `Profile` (namespace-scoped)

**Owned Resource**: `ClusterSummary`

**Controller**: `addon-controller`

**API Version**: `config.projectsveltos.io/v1beta1`

#### When Created

- A cluster can match only existing ClusterProfile/Profile instances
- One ClusterSummary is created per matching cluster per ClusterProfile/Profile

#### When Deleted

- The parent ClusterProfile/Profile is deleted (cascade deletion via ownerReferences)
- `stopMatchingBehavior` is set to `WithdrawPolicies` (this is the default behavior) and cluster stops matching

When a ClusterProfile/Profile is created, `stopMatchingBehavior` can be left to default (`WithdrawPolicies`) or set to `LeavePolicies`. This field indicates what Sveltos does when a ClusterSummary is deleted.

#### Relationship with Other CRs

- ClusterProfile/Profile owns ClusterSummary instances
- ClusterSummary references the cluster (SveltosCluster or CAPI Cluster)
- ClusterSummary deploys resources to managed clusters

#### Example

```yaml
apiVersion: config.projectsveltos.io/v1beta1
kind: ClusterSummary
metadata:
  name: deploy-kyverno-default-cluster1
  namespace: default
  ownerReferences:
  - apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    name: deploy-kyverno
    controller: true
spec:
  clusterName: cluster1
  clusterNamespace: default
  clusterType: Sveltos
```

---

### EventSource → EventReport

Event detection and reporting relationship.

#### Flow Overview

EventTrigger references an EventSource. EventTrigger has a cluster selector that dictates in which cluster the EventSource will be deployed. Once the EventSource is deployed in a cluster, sveltos-agent decides which resources are a match and creates an EventReport. The EventReport then gets copied to the control cluster and used by EventTrigger to create one or more ClusterProfiles (so to deploy new addons/resources).

```mermaid
graph TB
    A[EventSource<br/>Management Cluster] -->|watches for events| B[sveltos-agent<br/>Managed Cluster]
    B -->|creates| C[EventReport<br/>Management Cluster]
    C -->|contains event data| D[event-manager]
```

**Owner**: `EventSource` (conceptual ownership)

**Created By**: `sveltos-agent` (running in managed cluster)

**Resource**: `EventReport`

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- The `sveltos-agent` in a managed cluster detects a resource matching the `EventSource` criteria
- Lua script or CEL expression in EventSource evaluates to `true`
- Event occurs (resource created/updated/deleted)

#### When Deleted

When an EventTrigger is deleted:
1. Referenced EventSource instance is removed from all clusters matching the EventTrigger
2. EventReports are deleted as consequence of EventSource being removed
3. ClusterProfiles created by EventTrigger are also removed

#### Relationship with Other CRs

- EventSource defines what to watch for
- sveltos-agent creates EventReport instances
- EventTrigger consumes EventReports

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: EventReport
metadata:
  name: cluster1-sveltos-service-default-my-service
  namespace: default
spec:
  clusterName: cluster1
  clusterNamespace: default
  clusterType: Sveltos
  eventSourceName: sveltos-service
  matchingResources:
  - apiVersion: v1
    kind: Service
    name: my-service
    namespace: default
```

---

### EventTrigger → Dynamic ClusterProfile

Event-driven automatic ClusterProfile creation.

```mermaid
graph TB
    A[EventReport] -->|consumed by| B[event-manager]
    C[EventTrigger] -->|references| A
    B -->|creates| D[Dynamic ClusterProfile]
    B -->|creates| E[ConfigMap<br/>projectsveltos namespace]
    D -->|owns| F[ClusterSummary]
    D -->|references| E
```

**Owner**: `EventTrigger`

**Owned Resources**: 
- Dynamically created `ClusterProfile` (named with pattern `sveltos-*`)
- `ConfigMap` in `projectsveltos` namespace (instantiated template)

**Controller**: `event-manager`

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- An `EventReport` matches the `eventSourceName` in EventTrigger
- The `event-manager` processes the EventReport
- Template instantiation succeeds

#### When Deleted

- The parent `EventTrigger` is deleted
- The corresponding `EventReport` is removed
- Event no longer exists in the managed cluster

#### Relationship with Other CRs

- EventTrigger consumes EventReports
- EventTrigger creates and owns dynamic ClusterProfiles
- EventTrigger creates and owns ConfigMaps with instantiated templates
- Dynamic ClusterProfiles follow the same lifecycle as regular ClusterProfiles

#### Example

```yaml
apiVersion: config.projectsveltos.io/v1beta1
kind: ClusterProfile
metadata:
  name: sveltos-8ric1wghsf04cu8i1387
  ownerReferences:
  - apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventTrigger
    name: create-network-policy
    controller: true
  labels:
    projectsveltos.io/event-trigger-name: create-network-policy
spec:
  clusterSelector:
    matchLabels:
      env: production
  policyRefs:
  - name: sveltos-evykjze69n3bz3gavzw4
    namespace: projectsveltos
    kind: ConfigMap
```

---

### Classifier → ClassifierReport

Dynamic cluster classification and reporting.

```mermaid
graph TB
    A[Classifier] -->|evaluates| B[Managed Cluster<br/>Runtime State]
    B -->|sveltos-agent| C[ClassifierReport]
    C -->|contains evaluation| D[classifier-manager]
    D -->|modifies labels| E[SveltosCluster/CAPI Cluster]
```

**Owner**: `Classifier` (conceptual ownership)

**Created By**: `sveltos-agent` (running in managed cluster)

**Resource**: `ClassifierReport`

**Modifies**: Labels on `SveltosCluster` or CAPI `Cluster` resources

**Controller**: `classifier-manager`

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- Classifier is deployed and sveltos-agent evaluates cluster state
- ClassifierReport is created by sveltos-agent to report evaluation results

#### When Deleted

- Classifier is deleted
- Cluster is unregistered from Sveltos

#### Relationship with Other CRs

- Classifier defines classification logic (Lua/CEL scripts)
- sveltos-agent creates ClassifierReports with evaluation results
- classifier-manager reads ClassifierReports and updates cluster labels
- Updated labels influence ClusterProfile/Profile matching

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: Classifier
metadata:
  name: postgresql-clusters
spec:
  classifierLabels:
  - key: postgres
    value: present
  deployedResourceConstraints:
  - resourceSelectors:
    - kind: StatefulSet
      group: apps
      version: v1
      labelFilters:
      - key: app
        operation: Equal
        value: postgresql
```

More examples can be found [here](../features/labels_management/#classifier-automatically-manage-cluster-labels-and-add-ons).

#### Classification Flow

The diagram above compresses several reconciliation steps into a single arrow. This is the actual sequence, end to end.

```mermaid
sequenceDiagram
    participant User
    participant CM as classifier-manager<br/>(management cluster)
    participant MC as Managed Cluster
    participant SA as sveltos-agent<br/>(in Managed Cluster)

    User->>CM: create Classifier
    CM->>MC: deploy CRDs (Classifier, ClassifierReport, ...)
    CM->>MC: deploy sveltos-agent
    Note over CM,MC: deployment is a declarative apply,<br/>so an already-running agent is left untouched
    CM->>MC: deploy Classifier instance
    SA->>MC: watch resources matching<br/>spec.deployedResourceConstraints.resourceSelectors
    SA->>MC: watch cluster Kubernetes version<br/>for spec.kubernetesVersionConstraints

    loop on every watched create/update/delete, and on version change
        SA->>SA: evaluate Classifier rules against current cluster state
        SA->>MC: create or update ClassifierReport with the result
    end

    CM->>MC: collect ClassifierReport
    CM->>CM: updateLabelsOnCluster:<br/>ask keymanager which labels this Classifier may set
    CM->>CM: apply the SveltosCluster/CAPI Cluster labels<br/>this Classifier is authorized to manage
```

The agent watches two independent trigger classes:

- **Resource events**: `spec.deployedResourceConstraints.resourceSelectors` names the Group/Version/Kind (plus optional label/field filters) of the resources the agent watches inside the managed cluster. Any create, update, or delete of a matching resource re-runs the evaluation.
- **Kubernetes version changes**: `spec.kubernetesVersionConstraints` matches against the managed cluster's own Kubernetes version, so a cluster upgrade re-runs the evaluation too.

A managed cluster can be targeted by more than one Classifier, and two Classifiers can both try to set the same label key. `classifier-manager` resolves this through `keymanager`, which tracks which Classifier currently owns each label key on each cluster; `updateLabelsOnCluster` only writes a label if `keymanager` confirms this Classifier is allowed to manage it, and `removeLabelsFromCluster` only clears a label the Classifier itself owns. This is the same conflict resolution `ManagementClusterClassifier` uses, described in [Classify Clusters from Management Cluster Resources](../features/mgmt_cluster_classification.md).

---

### ClusterSet/Set → Cluster Selection

Dynamic cluster selection for high availability and failover.

```mermaid
graph TB
    A[ClusterSet/Set] -->|selects clusters from| B[Cluster Pool]
    B -->|based on maxReplicas| C[Selected Clusters]
    C -->|influences| D[ClusterProfile Deployment]
```

**Owner**: `ClusterSet` (cluster-scoped) or `Set` (namespace-scoped)

**Influences**: ClusterProfile/Profile deployment decisions

**Controller**: `sc-manager`

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Used

- ClusterProfile references a ClusterSet in `clusterRefs`
- Multiple clusters match the selector
- `maxReplicas` determines how many clusters receive deployments

#### Relationship with Other CRs

- Does not own clusters but affects deployment targeting
- ClusterProfile/Profile references ClusterSet for dynamic selection
- Ensures high availability through controlled replica distribution

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: ClusterSet
metadata:
  name: production-clusters
spec:
  clusterSelector:
    matchLabels:
      env: production
  maxReplicas: 3
```

---

### ClusterHealthCheck → Health Monitoring

Health monitoring and notification triggering.

```mermaid
graph TB
    A[ClusterHealthCheck] -->|references| HC[HealthCheck]
    A -->|monitors| B[Cluster Health State]
    B -->|evaluates| C{Healthy?}
    C -->|No| D[Trigger Notifications<br/>Slack/Teams/Discord/etc]
    C -->|Yes| E[Continue Monitoring]
```

**Owner**: `ClusterHealthCheck`

**References**: `HealthCheck` resources (optional)

**Triggers**: External notifications (not Kubernetes resources)

**Controller**: `healthcheck-manager`

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- Continuously for matching clusters
- When cluster state changes
- According to configured health check criteria

#### Relationship with Other CRs

- ClusterHealthCheck can reference HealthCheck CRs for custom logic
- Monitors SveltosCluster or CAPI Cluster health
- Triggers external notifications (Slack, Teams, Discord, etc.)

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: ClusterHealthCheck
metadata:
  name: production-health
spec:
  clusterSelector:
    matchLabels:
      env: production
  livenessChecks:
  - name: custom-health-check
    type: HealthCheck
    livenessSourceRef:
      apiVersion: lib.projectsveltos.io/v1alpha1
      kind: HealthCheck
      name: pod-crashloop-check
  notifications:
  - name: slack-alert
    type: Slack
    notificationRef:
      apiVersion: v1
      kind: Secret
      name: slack-webhook
      namespace: default
```

---

### HealthCheck → Custom Health Logic

Defines custom health check evaluation logic.

```mermaid
graph TB
    A[HealthCheck] -->|defines Lua logic| B[Health Evaluation]
    C[ClusterHealthCheck] -->|references| A
    B -->|evaluates resources in| D[Managed Clusters]
```

**Owner**: Standalone CR (user-created)

**Referenced By**: `ClusterHealthCheck`

**Controller**: `healthcheck-manager`

**API Version**: `lib.projectsveltos.io/v1alpha1`

#### When Created

- Manually created by users to define custom health monitoring logic

#### Relationship with Other CRs

- ClusterHealthCheck instances reference HealthCheck CRs via `livenessSourceRef`
- Contains Lua evaluation scripts that determine resource health status
- Can check Pods, Deployments, or any Kubernetes resource

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1alpha1
kind: HealthCheck
metadata:
  name: pod-crashloop-check
spec:
  group: ""
  version: v1
  kind: Pod
  script: |
    function evaluate()
      hs = {}
      hs.status = "Healthy"
      if obj.status.containerStatuses then
        for _, containerStatus in ipairs(obj.status.containerStatuses) do
          if containerStatus.state.waiting and 
             containerStatus.state.waiting.reason == "CrashLoopBackOff" then
            hs.status = "Degraded"
            hs.message = obj.metadata.namespace .. "/" .. obj.metadata.name
          end
        end
      end
      return hs
    end
```

---

### SveltosCluster → Cluster Registration

Represents clusters registered with Sveltos (non-CAPI clusters).

```mermaid
graph TB
    A[User/Admin] -->|creates| B[SveltosCluster]
    C[Classifier] -->|modifies labels| B
    D[ClusterProfile/Profile] -->|selects via labels| B
    B -->|references kubeconfig| E[Secret]
```

**Owner**: User/Administrator

**Modified By**: `Classifier` (labels)

**Referenced By**: ClusterProfile/Profile (via labels)

**Controller**: `sc-manager` (SveltosCluster manager)

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- Manually created when registering a cluster with Sveltos
- Created via `sveltosctl register cluster` command
- Alternative to CAPI Cluster for non-CAPI environments (e.g., GKE, EKS, AKS)

#### When Labels Modified

- Classifier adds/removes labels based on runtime state evaluation
- Manual label updates by administrators

#### Relationship with Other CRs

- ClusterProfile/Profile selects clusters via labels
- Classifier modifies labels dynamically
- ClusterHealthCheck monitors cluster health
- ClusterSummary is created for matching SveltosClusters

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: SveltosCluster
metadata:
  name: production-cluster-01
  namespace: clusters
  labels:
    env: production
    region: us-east
spec:
  kubeconfigSecretRef:
    name: production-cluster-01-kubeconfig
    namespace: clusters
```

---

### RoleRequest → ServiceAccount and RBAC Resources

Multi-tenancy RBAC provisioning.

```mermaid
graph TB
    A[RoleRequest] -->|creates in| B[Managed Clusters]
    B -->|deploys| F[ServiceAccount]
    B -->|deploys| C[Role / ClusterRole]
    B -->|deploys| D[RoleBinding / ClusterRoleBinding]
    D -->|binds| C
    D -->|to| F
```

**Owner**: `RoleRequest`

**Created Resources**: a `ServiceAccount` representing the tenant admin, the `Role`/`ClusterRole` instances found in the referenced ConfigMaps/Secrets, and the `RoleBinding`/`ClusterRoleBinding` instances binding them to the ServiceAccount, in managed clusters

**Controller**: `access-manager`

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- Clusters match the `clusterSelector` in RoleRequest
- The ServiceAccount is created in `managedClusterServiceAccountNamespace`, in the Sveltos namespace if not set. A namespace chosen by the RoleRequest must already exist: it is never created. The namespace Sveltos runs in is created when missing
- Role/ClusterRole and bindings are deployed to each matching cluster
- Permissions are granted to the ServiceAccount

#### When Deleted

- RoleRequest is deleted
- Cluster stops matching the selector
- The ServiceAccount, the Roles/ClusterRoles and the bindings are removed from the cluster. The namespace is left untouched

#### Relationship with Other CRs

- RoleRequest selects clusters similar to ClusterProfile
- Deploys a ServiceAccount and RBAC resources to matched clusters
- Used for multi-tenancy scenarios: ClusterProfile, Profile, EventSource, EventTrigger and HealthCheck of a tenant admin are deployed/evaluated as that ServiceAccount
- All RoleRequests granting permissions to the same tenant admin in the same cluster share one ServiceAccount, so they must agree on its namespace

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: RoleRequest
metadata:
  name: tenant-admin-permissions
spec:
  clusterSelector:
    matchLabels:
      tenant: team-alpha
  serviceAccountName: team-alpha-admin
  serviceAccountNamespace: team-alpha
  managedClusterServiceAccountNamespace: team-alpha-tools
  roleRefs:
  - name: tenant-admin
    namespace: team-alpha
    kind: ConfigMap
```

---

### Reloader → Automatic Rolling Updates

Configures automatic rolling updates when ConfigMaps/Secrets change.

```mermaid
graph TB
    A[ClusterProfile/Profile] -->|sets reloader: true| B[ClusterSummary]
    B -->|monitors| C[ConfigMaps/Secrets]
    C -->|when changed| D[Triggers Rolling Restart]
    D -->|affects| E[Deployments/StatefulSets/DaemonSets]
```

**Configured In**: ClusterProfile/Profile spec

**Controller**: `addon-controller`

**API Version**: Part of ClusterProfile/Profile spec

#### When Active

- `reloader: true` is set in ClusterProfile/Profile
- Sveltos monitors ConfigMaps/Secrets mounted by workloads
- Changes trigger automatic rolling restarts

#### Relationship with Other CRs

- Configured as part of ClusterProfile/Profile
- Affects Deployments, StatefulSets, and DaemonSets in managed clusters
- Ensures workloads use latest configuration

#### Example

```yaml
apiVersion: config.projectsveltos.io/v1beta1
kind: ClusterProfile
metadata:
  name: app-with-reloader
spec:
  clusterSelector:
    matchLabels:
      env: production
  reloader: true
  policyRefs:
  - name: app-config
    namespace: default
    kind: ConfigMap
```

---

### ResourceSummary → Deployment Status Tracking

Internal status tracking for deployed resources.

**Owner**: ClusterSummary (internal)

**Created By**: `addon-controller`

**Controller**: `addon-controller`

**API Version**: `lib.projectsveltos.io/v1alpha1`

#### Purpose

- Internal resource used by Sveltos for tracking deployment status
- Contains information about resources deployed to managed clusters
- Not typically interacted with directly by users

#### Relationship with Other CRs

- Created and managed internally by addon-controller
- Associated with ClusterSummary instances
- Tracks deployment state and resources

---

### DebuggingConfiguration → Debug Settings

Configures debugging and logging levels for Sveltos components.

**Owner**: Standalone CR (user-created)

**Controller**: Multiple (affects all Sveltos components)

**API Version**: `lib.projectsveltos.io/v1beta1`

#### When Created

- Manually created to configure debugging for Sveltos components
- Affects logging levels and verbosity

#### Relationship with Other CRs

- Does not own or create other resources
- Configures operational behavior of Sveltos controllers
- Useful for troubleshooting and diagnostics

#### Example

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: DebuggingConfiguration
metadata:
  name: debug-config
spec:
  configuration:
  - component: AddonManager
    logLevel: LogLevelDebug
  - component: Classifier
    logLevel: LogLevelInfo
```
---

## Summary

Key ownership patterns:

1. **ClusterProfile/Profile** → **ClusterSummary** (core deployment)
2. **EventTrigger** → **Dynamic ClusterProfile + ConfigMap** (event-driven)
3. **sveltos-agent** → **EventReport** (event detection)
4. **sveltos-agent** → **ClassifierReport** (classification reporting)
5. **ClusterHealthCheck** → **HealthCheck** (custom health logic)
6. **Classifier** → **SveltosCluster/CAPI Cluster labels** (dynamic classification)
7. **RoleRequest** → **RBAC Resources** (multi-tenancy)

For additional help, consult the [Sveltos documentation](https://projectsveltos.github.io/sveltos/) or reach out on the [Sveltos Slack channel](https://join.slack.com/t/projectsveltos/shared_invite/).

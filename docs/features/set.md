---
title: Sveltos ClusterSet/Set
description: Sveltos' ClusterSet lets you manage groups of clusters and automatically deploy your applications to healthy ones. If a cluster fails, Sveltos automatically picks another to keep things running smoothly.
tags:
    - Kubernetes
    - Sveltos
    - add-ons
    - dynamic deployment
    - failover
    - high availability
authors:
    - Gianluca Mardente
---

## ClusterSet and Set

Sveltos offers two resources, `ClusterSet` and `Set`, to manage groups of clusters and dynamically select a subset of those clusters for deployments based on specific criteria.
This enables automated deployments and failover across healthy clusters in your environment.

### Key Capabilities

1. Selection: Choose clusters using a defined clusterSelector (e.g., label matching).
2. Capping: Limit the number of selected clusters with maxReplicas.
3. Failover: If a selected cluster becomes unavailable, Sveltos automatically picks another healthy one from the matching pool to maintain the desired number of active clusters (up to the maxReplicas limit).

### Referencing ClusterSet/Set in a ClusterProfile/Profile
A ClusterProfile or Profile can reference a ClusterSet or Set by specifying its name in the __spec.setRefs__ field (see [ClusterProfile](../addons/clusterprofile.md#specsetrefs) and [Profile](../addons/profile.md#specsetrefs)): a ClusterProfile references ClusterSets, a Profile references Sets. The add-ons defined in the profile will only be deployed to the currently selected clusters within the referenced set.

The add-ons defined in the ClusterProfile/Profile will be deployed only to the currently selected clusters within the referenced ClusterSet/Set.
This enables dynamic deployment management based on the available and healthy clusters in the set.

This feature is particularly useful for scenarios where you want to implement active/passive failover: create a ClusterSet/Set with maxReplicas: 1 and have it match two clusters in the clusterSelector.
This ensures only one cluster is active at a time. If the active cluster goes down, the backup cluster will be automatically selected for deployments.

### Active/Passive Failover Example

This scenario demonstrates active/passive failover with a ClusterSet.

![Cluster Failover](../assets/clusterset.gif)

#### Register Clusters:

We have two Civo clusters registered with Sveltos, all labeled `env:prod`.

```
$ kubectl get sveltoscluster -A --show-labels
NAMESPACE  NAME    READY  VERSION    LABELS
civo    cluster1  true  v1.29.2+k3s1  env=prod
civo    cluster2  true  v1.28.7+k3s1  env=prod
```

#### Create a ClusterSet

A ClusterSet named __prod__ is created with `clusterSelector` to match all prod clusters and `maxReplicas: 1` to ensure only one cluster is active at a time.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: ClusterSet
    metadata:
      name: prod
    spec:
      clusterSelector:
        matchLabels:
          env: prod
      maxReplicas: 1
    ```

#### Sveltos Detects Matching Clusters
Sveltos identifies both clusters as matches (`status.matchingClusterRefs`) and selects one (e.g., cluster2) as the active cluster (`status.selectedClusterRefs`).

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: ClusterSet
    metadata:
      name: prod
    spec:
      clusterSelector:
        matchLabels:
          env: prod
      maxReplicas: 1
    status:
      matchingClusterRefs:
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster1
        namespace: civo
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster2
        namespace: civo
      namespace: civo
      selectedClusterRefs:
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster2
        namespace: civo
    ```

#### Deploy a ClusterProfile
A ClusterProfile named kyverno is deployed referencing the prod ClusterSet.

!!! example ""
    ```yaml
    ---
    apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    metadata:
      name: kyverno
    spec:
      helmCharts:
      - chartName: kyverno/kyverno
        chartVersion: v3.3.3
        helmChartAction: Install
        releaseName: kyverno-latest
        releaseNamespace: kyverno
        repositoryName: kyverno
        repositoryURL: https://kyverno.github.io/kyverno/
      setRefs:
      - prod # name of the ClusterSet
    ```

#### Sveltos Deploys Kyverno
Sveltos deploys the Kyverno charts specified in the ClusterProfile onto the cluster selected by the ClusterSet (e.g., civo/cluster3).

!!! example ""
    ```yaml
    ---
    apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    metadata:
      name: kyverno
    spec:
      helmCharts:
      - chartName: kyverno/kyverno
        chartVersion: v3.3.3
        helmChartAction: Install
        releaseName: kyverno-latest
        releaseNamespace: kyverno
        repositoryName: kyverno
        repositoryURL: https://kyverno.github.io/kyverno/
      setRefs:
      - prod
    status:
      matchingClusters:
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster2
        namespace: civo
    ```

```
$ sveltosctl show addons
┌───────────────┬────────────────────────┬───────────┬───────────┬────────────────┬─────────┬──────────────────────┐
│    CLUSTER    │        PROFILES        │    KIND   │ NAMESPACE │      NAME      │ VERSION │         TIME         │
├───────────────┼────────────────────────┼───────────┼───────────┼────────────────┼─────────┼──────────────────────┤
│ civo/cluster2 │ ClusterProfile/kyverno │ HelmChart │ kyverno   │ kyverno-latest │ 3.0.1   │ 2024-03-13T09:19:06Z │
└───────────────┴────────────────────────┴───────────┴───────────┴────────────────┴─────────┴──────────────────────┘
```

#### Selected Cluster Becomes Unhealthy

If the cluster selected by `ClusterSet` instance becomes unhealthy, Sveltos detects that and ClusterSet selects another healthy cluster out of the matching ones.

In this example, __cluster2__ was deleted.

Sveltos detected that and marked the cluster as not ready

```
$ kubectl get sveltoscluster -A
NAMESPACE NAME   READY VERSION
civo    cluster1 true  v1.29.2+k3s1
civo    cluster2       v1.28.7+k3s1
```

#### ClusterSet Selects New Cluster

The ClusterSet automatically picks another healthy cluster from the matching ones (e.g., __cluster1__) as the new active cluster.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: ClusterSet
    metadata:
      name: prod
    spec:
      clusterSelector:
        matchLabels:
          env: prod
      maxReplicas: 1
    status:
      matchingClusterRefs:
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster1
        namespace: civo
      selectedClusterRefs:
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster1
        namespace: civo
    ```

#### ClusterProfile Re-deploys Add-ons

The ClusterProfile reacts to the change and re-deploys its add-ons (Kyverno in this case) to the newly selected cluster (civo/cluster1).

!!! example ""
    ```yaml
    ---
    apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    metadata:
      name: kyverno
    spec:
      helmCharts:
      - chartName: kyverno/kyverno
        chartVersion: v3.3.3
        helmChartAction: Install
        releaseName: kyverno-latest
        releaseNamespace: kyverno
        repositoryName: kyverno
        repositoryURL: https://kyverno.github.io/kyverno/
      setRefs:
      - prod
    status:
      matchingClusters:
      - apiVersion: lib.projectsveltos.io/v1beta1
        kind: SveltosCluster
        name: cluster1
        namespace: civo
    ```

```
$ sveltosctl show addons
┌───────────────┬────────────────────────┬───────────┬───────────┬────────────────┬─────────┬──────────────────────┐
│    CLUSTER    │        PROFILES        │    KIND   │ NAMESPACE │      NAME      │ VERSION │         TIME         │
├───────────────┼────────────────────────┼───────────┼───────────┼────────────────┼─────────┼──────────────────────┤
│ civo/cluster1 │ ClusterProfile/kyverno │ HelmChart │ kyverno   │ kyverno-latest │ 3.0.1   │ 2024-03-13T09:27:46Z │
└───────────────┴────────────────────────┴───────────┴───────────┴────────────────┴─────────┴──────────────────────┘
```

## How Quickly a Cluster Is Declared Down

A ClusterSet or Set only selects clusters whose connection from the management cluster is healthy. Sveltos verifies the connection to every SveltosCluster periodically. A cluster is declared down, and the ClusterSet selects another one, after __consecutiveFailureThreshold__ consecutive failed checks:

__time to detect a failure = connectionCheckInterval x consecutiveFailureThreshold__

Both are fields of the SveltosCluster spec (see also [Readiness and Liveness Cluster Checks](../register/readiness_liveness_checks.md)).

| Field | Default | Description |
|---|---|---|
| `spec.connectionCheckInterval` | `1m` | How often Sveltos verifies the connection to the cluster. The minimum value is `5s`. |
| `spec.consecutiveFailureThreshold` | `3` | Number of consecutive failed checks before the connection is reported as down in `status.connectionStatus`. |

With the defaults, an unreachable cluster is declared down after about three minutes. To fail over faster, lower the interval and the threshold on the clusters of the set. For instance, a check every 5 seconds with a threshold of 2 detects a failure in about 10 seconds:

```yaml
apiVersion: lib.projectsveltos.io/v1beta1
kind: SveltosCluster
metadata:
  name: cluster1
  namespace: civo
  labels:
    env: prod
spec:
  connectionCheckInterval: 5s
  consecutiveFailureThreshold: 2
```

!!! note
    A shorter interval means more requests to the managed cluster API server, and a lower threshold makes a short network glitch enough to trigger a failover. Choose values that fit how quickly you need to react and how stable the connection to your clusters is.

!!! note
    When a cluster is declared down, `status.connectionStatus` is set to `Down`. `status.ready` is not changed.
    A cluster whose connection is down is not selected by a ClusterSet or Set.
    A ClusterProfile or Profile that selects clusters by label keeps matching it, so the add-ons already deployed there are not removed.
    A ClusterProfile or Profile that references the set follows the set: its add-ons are deployed to the newly selected cluster, and removed from the cluster that is not selected anymore once Sveltos can reach it again.

## Summary

ClusterSet and Set in Sveltos provide a powerful mechanism for managing cluster deployments and enabling automated failover for high availability in your applications.

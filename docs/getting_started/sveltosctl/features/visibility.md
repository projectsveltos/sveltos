---
title: Sveltos Visibility
description: sveltosctl is the command line client for Sveltos. sveltosctl nicely displays add-ons deployed in each Kubernetes cluster by Sveltos.
tags:
    - Kubernetes
    - add-ons
    - helm
    - clusterapi
    - multi-tenancy
authors:
    - Gianluca Mardente
---

## Sveltoctl Visibility

**sveltosctl** nicely displays the add-ons deployed in every Sveltos managed Kubernetes cluster.

### Output Format

The *show* commands that display resources, Helm charts or profiles format them the same way:

- A resource is identified by the columns `KIND`, `NAMESPACE` and `NAME`. The kind is in the form Kind.group (just Kind for resources in the core group), for instance `Pod`, `Deployment.apps` or `ClusterPolicy.kyverno.io`. A Helm chart (release) has kind `HelmChart`;
- A profile is displayed as `ClusterProfile/name` or `Profile/name`. When a table has a `PROFILE` column, it comes right after `CLUSTER`;
- A column that does not apply, or whose value is empty, displays `-`. For instance the namespace of a cluster scoped resource;
- Times are in RFC3339, in UTC.

### show addons
*show addons* can be used to display a list of Kubernetes add-ons deployed in each clusters by Sveltos.

The displayed information are:

- The CAPI/Sveltos Cluster in the form namespace/name;
- The (Cluster)Profiles that caused the resource/helm chart to be deployed in the cluster, in the form kind/name;
- Resource/helm chart information: kind, namespace, name and, for a helm chart, version;
- Time resource/helm chart was deployed;
- Whether it is deployed in the managed cluster or in the management cluster (deployment type, when displayed).

```
$ sveltosctl show addons
┌─────────────────────────────────────┬────────────────────────────────┬───────────┬───────────┬────────────────┬─────────┬──────────────────────┬─────────────────┐
│               CLUSTER               │            PROFILES            │    KIND   │ NAMESPACE │      NAME      │ VERSION │         TIME         │ DEPLOYMENT TYPE │
├─────────────────────────────────────┼────────────────────────────────┼───────────┼───────────┼────────────────┼─────────┼──────────────────────┼─────────────────┤
│ default/sveltos-management-workload │ ClusterProfile/clusterprofile1 │ HelmChart │ kyverno   │ kyverno-latest │ v2.5.0  │ 2022-09-30T18:48:45Z │ Managed cluster │
│ default/sveltos-management-workload │ ClusterProfile/clusterprofile2 │ Pod       │ default   │ nginx          │ -       │ 2022-09-30T20:41:05Z │ Managed cluster │
└─────────────────────────────────────┴────────────────────────────────┴───────────┴───────────┴────────────────┴─────────┴──────────────────────┴─────────────────┘
```

show addons command allows filtering by:

- clusters' namespace
- clusters' name
- ClusterProfile/Profile, in the form kind/name
- resource type (Helm releases only, or Kubernetes resources only)

```
$ sveltosctl show addons --help
Usage:
  sveltosctl show addons [options] [--namespace=<name>] [--cluster=<name>] [--profile=<name>] [--helm-charts] [--resources] [--verbose]

     --namespace=<name>      Show Kubernetes addons deployed in clusters in this namespace.
                             If not specified all namespaces are considered.
     --cluster=<name>        Show Kubernetes addons deployed in cluster with name.
                             If not specified all cluster names are considered.
     --profile=<kind/name>   Show Kubernetes addons deployed because of this clusterprofile/profile.
                             If not specified all clusterprofiles/profiles are considered.
     --helm-charts           Show helm charts only.
     --resources             Show resources only.
```

### show resources

Using Projectsveltos can facilitate the display of information about resources in managed clusters.

Checkout the [observability section](../../../observability/display_resources.md) for more details.

```bash
$ sveltosctl show resources --kind=pod --namespace=nginx
┌─────────────────────────────┬──────┬───────────┬───────────────────────────────────┬───────────────────┐
│           CLUSTER           │ KIND │ NAMESPACE │                NAME               │      MESSAGE      │
├─────────────────────────────┼──────┼───────────┼───────────────────────────────────┼───────────────────┤
│ default/clusterapi-workload │ Pod  │ nginx     │ nginx-deployment-85996f8dbd-7tctq │ Deployment: nginx │
│ default/clusterapi-workload │ Pod  │ nginx     │ nginx-deployment-85996f8dbd-tz4gd │ Deployment: nginx │
│ gke/pre-production          │ Pod  │ nginx     │ nginx-deployment-c4f7848dc-6jtwg  │ Deployment: nginx │
│ gke/pre-production          │ Pod  │ nginx     │ nginx-deployment-c4f7848dc-trllk  │ Deployment: nginx │
│ gke/production              │ Pod  │ nginx     │ nginx-deployment-676cf9b46d-k84pb │ Deployment: nginx │
│ gke/production              │ Pod  │ nginx     │ nginx-deployment-676cf9b46d-mmbl4 │ Deployment: nginx │
└─────────────────────────────┴──────┴───────────┴───────────────────────────────────┴───────────────────┘
```

### show usage

*show usage* displays below information:

- Which clusters are currently a match for a ClusterProfile;
- For ConfigMap/Secret list of clusters where their content is currently deployed.


Such information is useful to see what clusters would be affected by a change before making such a change.

```
$ sveltosctl show usage
┌────────────────┬───────────┬──────────────────────────┬─────────────────────────────────────┐
│      KIND      │ NAMESPACE │           NAME           │               CLUSTERS              │
├────────────────┼───────────┼──────────────────────────┼─────────────────────────────────────┤
│ ClusterProfile │ -         │ kyverno                  │ default/sveltos-management-workload │
│ ConfigMap      │ default   │ kyverno-disallow-gateway │ default/sveltos-management-workload │
└────────────────┴───────────┴──────────────────────────┴─────────────────────────────────────┘
```

### show classifier-labels

*show classifier-labels* displays labels that `Classifier` and `ManagementClusterClassifier` instances are actively managing on each cluster, along with the name of the instance that owns each label.

The displayed information are:

- The CAPI/Sveltos Cluster in the form namespace/name;
- Label key and value;
- The name of the `Classifier` or `ManagementClusterClassifier` instance managing the label;
- The type (`Classifier` or `ManagementClusterClassifier`).

```bash
$ sveltosctl show classifier-labels
+-----------------------------+-------------+------------+-------------------------+----------------------------+
|           CLUSTER           |     KEY     |   VALUE    |      CLASSIFIER/MCC     |           TYPE             |
+-----------------------------+-------------+------------+-------------------------+----------------------------+
| capi-clusters/prod-eu1      | env         | production | tag-production-clusters | ManagementClusterClassifier|
| capi-clusters/prod-eu1      | cost-centre | platform   | tag-production-clusters | ManagementClusterClassifier|
| capi-clusters/staging-eu1   | gatekeeper  | v3-10      | deploy-gatekeeper-3-10  | Classifier                 |
+-----------------------------+-------------+------------+-------------------------+----------------------------+
```

*show classifier-labels* allows filtering by:

- clusters' namespace
- clusters' name

Pass `--warnings` to display only label conflicts, where two instances are competing to own the same label key on the same cluster:

```bash
$ sveltosctl show classifier-labels --warnings
+-----------------------------+------+------------------+------------+----------------------------------------------+
|           CLUSTER           | KEY  |    WANTED BY     |    TYPE    |                   CONFLICT                   |
+-----------------------------+------+------------------+------------+----------------------------------------------+
| capi-clusters/prod-eu1      | env  | other-classifier | Classifier | label already managed by tag-production-...  |
+-----------------------------+------+------------------+------------+----------------------------------------------+
```

### show admin-rbac

*show admin-rbac* can be used to display permissions granted to tenant admins in each managed clusters by the platform admin.

If we have two clusters, a ClusterAPI powered one and a SveltosCluster, both matching label selector
```env=internal``` and we post [RoleRequests](https://raw.githubusercontent.com/projectsveltos/access-manager/main/examples/shared_access.yaml), we get:

```
$ sveltosctl show admin-rbac
+---------------------------------------------+-------+----------------+------------+-----------+----------------+-------+
|                   CLUSTER                   | ADMIN |   NAMESPACE    | API GROUPS | RESOURCES | RESOURCE NAMES | VERBS |
+---------------------------------------------+-------+----------------+------------+-----------+----------------+-------+
| Cluster:default/sveltos-management-workload | eng   | build          | *          | *         | *              | *     |
| Cluster:default/sveltos-management-workload | eng   | ci-cd          | *          | *         | *              | *     |
| Cluster:default/sveltos-management-workload | hr    | human-resource | *          | *         | *              | *     |
| SveltosCluster:gke/prod-cluster             | eng   | build          | *          | *         | *              | *     |
| SveltosCluster:gke/prod-cluster             | eng   | ci-cd          | *          | *         | *              | *     |
| SveltosCluster:gke/prod-cluster             | hr    | human-resource | *          | *         | *              | *     |
+---------------------------------------------+-------+----------------+------------+-----------+----------------+-------+
```

### show helm-updates

*show helm-updates* displays, for every Helm release Sveltos manages in a cluster, whether a newer version or a newer same-minor patch is currently published upstream, based on addon-controller's periodic check (see [Detecting Newer Helm Chart Versions](../../../addons/helm_charts.md#detecting-newer-helm-chart-versions)).

The displayed information are:

- The CAPI/Sveltos Cluster in the form namespace/name;
- Release namespace;
- Release name;
- Currently deployed version;
- Newer version, if one is published upstream;
- Newer same-minor patch version, if one is published upstream.

```bash
$ sveltosctl show helm-updates --namespace=default --cluster=clusterapi-workload
┌─────────────────────────────┬──────────────┬──────────────┬─────────────────┬───────────────┬─────────────────────┐
│           CLUSTER           │  NAMESPACE   │     NAME     │ CURRENT VERSION │ NEWER VERSION │ NEWER PATCH VERSION │
├─────────────────────────────┼──────────────┼──────────────┼─────────────────┼───────────────┼─────────────────────┤
│ default/clusterapi-workload │ nats         │ nats         │ 1.2.9           │ 2.14.2        │ 1.2.11              │
│ default/clusterapi-workload │ prometheus   │ prometheus   │ 26.0.0          │ 29.18.0       │ 26.0.1              │
│ default/clusterapi-workload │ grafana      │ grafana      │ 11.3.6          │ 12.8.0        │ 11.3.8              │
│ default/clusterapi-workload │ cert-manager │ cert-manager │ v1.19.4         │ 1.21.0        │ 1.19.6              │
└─────────────────────────────┴──────────────┴──────────────┴─────────────────┴───────────────┴─────────────────────┘
```

A release with no entry in NEWER VERSION or NEWER PATCH VERSION is confirmed up to date as of the last check; a release Sveltos hasn't checked yet simply doesn't appear.

*show helm-updates* allows filtering by:

- clusters' namespace
- clusters' name
- clusters' type (`Capi` or `Sveltos`)

```
$ sveltosctl show helm-updates --help
Usage:
  sveltosctl show helm-updates [options] [--namespace=<name>] [--cluster=<name>] [--cluster-type=<type>] [--verbose]

     --namespace=<name>      Show outdated helm charts deployed in clusters in this namespace.
                             If not specified all namespaces are considered.
     --cluster=<name>        Show outdated helm charts deployed in cluster with name.
                             If not specified all cluster names are considered.
     --cluster-type=<type>   Show outdated helm charts deployed in cluster with this type
                          (Capi or Sveltos). If not specified all cluster types are considered.
```

### show drift-history

*show drift-history* displays the resources that drifted from the configuration Sveltos deployed, and when each drift was detected. Drift is only detected for profiles with `syncMode` set to `ContinuousWithDriftDetection` (see [Configuration Drift](../../../features/configuration_drift.md#which-resources-drifted)).

The displayed information are:

- The CAPI/Sveltos Cluster in the form namespace/name;
- The (Cluster)Profile in the form kind/name;
- The feature that deployed the resource (`Helm`, `Resources` or `Kustomize`);
- The kind of the drifted resource, in the form Kind.group (just Kind for resources in the core group);
- The namespace and name of the drifted resource;
- When the latest drift of the resource was detected. Times are RFC3339, in UTC;
- The Helm release that deployed the resource (only for the `Helm` feature).

```bash
$ sveltosctl show drift-history --namespace=civo --cluster=civo-cluster1
┌────────────────────┬───────────────────────────────────┬───────────┬─────────────────┬───────────────┬──────────────────────────────────┬──────────────────────┬───────────────────────┐
│      CLUSTER       │              PROFILE              │  FEATURE  │      KIND       │   NAMESPACE   │               NAME               │       DETECTED       │     HELM RELEASE      │
├────────────────────┼───────────────────────────────────┼───────────┼─────────────────┼───────────────┼──────────────────────────────────┼──────────────────────┼───────────────────────┤
│ civo/civo-cluster1 │ ClusterProfile/civo-baseline-app  │ Resources │ ConfigMap       │ demo-app      │ app-config                       │ 2026-10-10T10:58:56Z │ -                     │
│ civo/civo-cluster1 │ ClusterProfile/civo-nginx-ingress │ Helm      │ ServiceAccount  │ ingress-nginx │ ingress-nginx-ingress            │ 2026-10-10T10:58:56Z │ ingress-nginx/ingress │
│ civo/civo-cluster1 │ ClusterProfile/civo-nginx-ingress │ Helm      │ Deployment.apps │ ingress-nginx │ ingress-nginx-ingress-controller │ 2026-10-10T10:28:36Z │ ingress-nginx/ingress │
└────────────────────┴───────────────────────────────────┴───────────┴─────────────────┴───────────────┴──────────────────────────────────┴──────────────────────┴───────────────────────┘
```

For each feature, the most recently drifted resources are displayed first. A resource that drifts again is displayed once, with the time of its latest drift. Sveltos keeps at most 20 resources for each feature, dropping the oldest ones.

When a drift was detected but the resources that changed were not reported, the KIND column displays `(not reported)`. When the latest drift involved more resources than could be reported, a note below the table says the list is incomplete.

*show drift-history* allows filtering by:

- clusters' namespace
- clusters' name
- clusters' type (`Capi` or `Sveltos`)
- profile name
- feature (`Helm`, `Resources` or `Kustomize`)

```
$ sveltosctl show drift-history --help
Usage:
  sveltosctl show drift-history [options] [--namespace=<name>] [--cluster=<name>] [--cluster-type=<type>] [--profile=<name>] [--feature=<name>] [--verbose]

     --namespace=<name>      Show drift history of clusters in this namespace.
                             If not specified all namespaces are considered.
     --cluster=<name>        Show drift history of cluster with name.
                             If not specified all cluster names are considered.
     --cluster-type=<type>   Show drift history of clusters with this type
                             (Capi or Sveltos). If not specified all cluster types are considered.
     --profile=<name>        Show drift history of resources deployed by the (Cluster)Profile with this name.
                             If not specified all profiles are considered.
     --feature=<name>        Show drift history of resources deployed by this feature
                             (Helm, Resources or Kustomize). If not specified all features are considered.
```

### show unhealthy-resources

*show unhealthy-resources* displays the resources that [health monitoring](../../../features/health_monitoring.md) found not healthy. Health monitoring is enabled with `spec.healthMonitoring` in a ClusterProfile or Profile.

The displayed information are:

- The CAPI/Sveltos Cluster in the form namespace/name;
- The (Cluster)Profile that owns the HealthCheck that reported the resource, in the form kind/name. When no profile owns the HealthCheck, the HealthCheck is displayed instead, in the form HealthCheck/name;
- The kind of the resource, in the form Kind.group (just Kind for resources in the core group);
- The namespace and name of the resource;
- The status of the resource (`Degraded`, `Progressing` or `Suspended`);
- Why the resource is not healthy.

```bash
$ sveltosctl show unhealthy-resources --namespace=civo --cluster=civo-cluster1
┌────────────────────┬───────────────────────────────────┬───────────────────────┬───────────────┬──────────────────────────┬─────────────┬──────────────────────────────────────────────────────────────────────┐
│      CLUSTER       │              PROFILE              │         KIND          │   NAMESPACE   │           NAME           │   STATUS    │                               MESSAGE                                │
├────────────────────┼───────────────────────────────────┼───────────────────────┼───────────────┼──────────────────────────┼─────────────┼──────────────────────────────────────────────────────────────────────┤
│ civo/civo-cluster1 │ ClusterProfile/civo-nginx-ingress │ Deployment.apps       │ ingress-nginx │ ingress-nginx-controller │ Degraded    │ Deployment "ingress-nginx-controller" exceeded its progress deadline │
│ civo/civo-cluster1 │ ClusterProfile/civo-baseline-app  │ Job.batch             │ demo-app      │ db-migrate               │ Degraded    │ Job failed: BackoffLimitExceeded                                     │
│ civo/civo-cluster1 │ ClusterProfile/civo-baseline-app  │ PersistentVolumeClaim │ demo-app      │ data                     │ Progressing │ PersistentVolumeClaim is not bound yet                               │
│ civo/civo-cluster1 │ HealthCheck/crashloop-pods        │ Pod                   │ demo-app      │ worker-7d9f6             │ Degraded    │ container worker is in CrashLoopBackOff                              │
└────────────────────┴───────────────────────────────────┴───────────────────────┴───────────────┴──────────────────────────┴─────────────┴──────────────────────────────────────────────────────────────────────┘
Note: civo/civo-cluster2: no unhealthy resources.
```

The resources owned by a profile are displayed first, the worst status first. The ones no profile owns follow.

Only the resources that are not healthy are displayed. When nothing is displayed for a cluster, a note below the table says why, so that an empty table is never mistaken for a healthy cluster:

- health monitoring is not enabled;
- health monitoring is enabled but no health report has been received yet;
- there are no unhealthy resources.

*show unhealthy-resources* allows filtering by:

- clusters' namespace
- clusters' name
- clusters' type (`Capi` or `Sveltos`)
- profile name. Only the resources reported through that profile are displayed, and the ones no profile owns are not. The note under the table, if any, is about that profile.

```
$ sveltosctl show unhealthy-resources --help
Usage:
  sveltosctl show unhealthy-resources [options] [--namespace=<name>] [--cluster=<name>] [--cluster-type=<type>] [--profile=<name>] [--verbose]

     --namespace=<name>      Show unhealthy resources of clusters in this namespace.
                             If not specified all namespaces are considered.
     --cluster=<name>        Show unhealthy resources of cluster with name.
                             If not specified all cluster names are considered.
     --cluster-type=<type>   Show unhealthy resources of clusters with this type
                             (Capi or Sveltos). If not specified all cluster types are considered.
     --profile=<name>        Show only the unhealthy resources reported through the (Cluster)Profile with this name.
                             Resources no profile owns are not displayed. If not specified all profiles are considered.
```

### show pending-features

When a cluster is [paused](../../../register/features/pausing.md), Sveltos does not deploy to it: a change to a ClusterProfile or Profile, or to a ConfigMap or Secret it references, waits until the cluster is resumed. *show pending-features* displays what is waiting, so you can see what will be deployed once the cluster is resumed.

The displayed information are:

- The CAPI/Sveltos Cluster in the form namespace/name;
- The (Cluster)Profile that has the change, in the form kind/name;
- The feature with the change (`Helm`, `Resources` or `Kustomize`);
- Why the feature has pending changes (`ConfigurationChanged`, `NotDeployed`, `PendingRemoval` or `EvaluationFailed`);
- The kind, namespace and name of the item that changed. A Helm chart has kind `HelmChart`, and its namespace and name are the ones of the release. The kind is in the form Kind.group (just Kind for resources in the core group);
- What happened to the item (`Added`, `Removed` or `Changed`), with more details between parentheses when there are any. For a Helm chart these are the version and whether the values or the patches changed.

```bash
$ sveltosctl show pending-features --namespace=civo --cluster=civo-cluster1
┌────────────────────┬───────────────────────────────────┬───────────┬──────────────────────┬───────────┬───────────────┬─────────────────┬─────────────────────────────────────────────────────┐
│      CLUSTER       │              PROFILE              │  FEATURE  │        REASON        │    KIND   │   NAMESPACE   │       NAME      │                        CHANGE                       │
├────────────────────┼───────────────────────────────────┼───────────┼──────────────────────┼───────────┼───────────────┼─────────────────┼─────────────────────────────────────────────────────┤
│ civo/civo-cluster1 │ ClusterProfile/civo-nginx-ingress │ Helm      │ ConfigurationChanged │ HelmChart │ ingress-nginx │ ingress         │ Changed (version: 4.11.2 -> 4.11.3; values changed) │
│ civo/civo-cluster1 │ ClusterProfile/civo-baseline-app  │ Resources │ ConfigurationChanged │ ConfigMap │ demo-app      │ app-config      │ Changed                                             │
│ civo/civo-cluster1 │ ClusterProfile/civo-baseline-app  │ Resources │ ConfigurationChanged │ Secret    │ demo-app      │ app-credentials │ Added                                               │
│ civo/civo-cluster1 │ ClusterProfile/civo-cleanup       │ Helm      │ PendingRemoval       │ HelmChart │ kyverno       │ kyverno         │ Removed                                             │
└────────────────────┴───────────────────────────────────┴───────────┴──────────────────────┴───────────┴───────────────┴─────────────────┴─────────────────────────────────────────────────────┘
```

There is one row for each item. When a change cannot be attributed to an item, the feature is displayed on a single row: the KIND, NAMESPACE and NAME cells display `-` and the CHANGE cell explains why. For instance when the change is in the settings of the profile, or in content fetched from a remote URL.

Only the clusters with pending features are displayed. When nothing is pending, a note below the table says so. A note also tells when a feature has more changed items than Sveltos reports (50 for each feature), so that an incomplete list is never mistaken for a complete one.

!!! note
    Pending features are reported only while the cluster is paused. After the cluster is resumed Sveltos deploys the changes and the list is empty. See [Pause Cluster](../../../register/features/pausing.md#see-what-is-pending) for how Sveltos evaluates them.

*show pending-features* allows filtering by:

- clusters' namespace
- clusters' name
- clusters' type (`Capi` or `Sveltos`)
- profile name

```
$ sveltosctl show pending-features --help
Usage:
  sveltosctl show pending-features [options] [--namespace=<name>] [--cluster=<name>] [--cluster-type=<type>] [--profile=<name>] [--verbose]

     --namespace=<name>      Show pending features of clusters in this namespace.
                             If not specified all namespaces are considered.
     --cluster=<name>        Show pending features of cluster with name.
                             If not specified all cluster names are considered.
     --cluster-type=<type>   Show pending features of clusters with this type
                             (Capi or Sveltos). If not specified all cluster types are considered.
     --profile=<name>        Show only the pending features of the (Cluster)Profile with this name.
                             If not specified all profiles are considered.
```

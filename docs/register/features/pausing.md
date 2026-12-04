---
title: Pause Cluster
description: Learn how to temporarily halt all Sveltos updates to a cluster using the SveltosCluster.Spec.Paused field. This is useful for maintenance, troubleshooting, and gaining granular control over deployments. tags
tags:
    - Kubernetes
    - add-ons
    - helm
    - clusterapi
    - multi-tenancy
authors:
    - Gianluca Mardente
---

To temporarily halt all updates and deployments to a specific cluster, use the __SveltosCluster.Spec.Paused__ field. When set to `true`, it instructs Sveltos to pause **all** operations for that cluster.

What does this mean? No new add-ons, applications, or configurations will be deployed, and any existing ones managed by Sveltos will not be updated, even if their corresponding ClusterProfile or Profile is changed.

This feature is particularly useful for:

- **Maintenance**: Pausing a cluster while you perform manual updates or troubleshoot issues.

- **Troubleshooting**: Temporarily stopping Sveltos from applying changes to a cluster that is experiencing problems.

- **Control**: Gaining fine-grained control over when a cluster receives updates, which is important in environments where changes must be carefully coordinated.

To resume operations, set the __SveltosCluster.Spec.Paused__ back to `false` or delete the field. Sveltos will resume its reconciliation loop and apply any pending changes.

## See What Is Pending

While a cluster is paused, nothing is deployed to it, and nothing is written to it. Sveltos still evaluates, for each ClusterSummary of the cluster, which features have changes waiting to be deployed, and reports them in __Status.PendingFeatures__. A ClusterSummary is the object Sveltos creates for each ClusterProfile or Profile matching a cluster.

```bash
$ kubectl get clustersummary -n civo
NAME                                         AGE   PENDING
civo-nginx-ingress-capi-civo-cluster1        12d   Helm
civo-baseline-app-capi-civo-cluster1         12d   Resources
```

The __PENDING__ column lists the features with changes waiting to be deployed. Each entry of __Status.PendingFeatures__ has:

- `featureID`: the feature, `Helm`, `Resources` or `Kustomize`;
- `reason`: why the feature has pending changes. `ConfigurationChanged`: the feature is deployed, but its configuration is now different. `NotDeployed`: the feature is configured, but it was never successfully deployed. `PendingRemoval`: the feature is deployed, but the profile does not configure it anymore, so it will be removed. `EvaluationFailed`: Sveltos could not establish whether the feature has pending changes, and `message` contains the error;
- `items`: what changed, when Sveltos can establish it. Each item has a `kind`, a `namespace`, a `name` and a `change` (`Added`, `Removed` or `Changed`), with a `detail` when there is one;
- `itemsTruncated`: set to `true` when more than 50 items changed. Only the first 50 are reported;
- `message`: set when `items` does not tell the whole story.

!!! example "ClusterSummary status with pending features"
    ```yaml
    status:
      pendingFeatures:
      - featureID: Helm
        reason: ConfigurationChanged
        items:
        - kind: HelmChart
          namespace: ingress-nginx
          name: ingress
          change: Changed
          detail: 'version: 4.11.2 -> 4.11.3; values changed'
      - featureID: Resources
        reason: ConfigurationChanged
        items:
        - kind: ConfigMap
          namespace: demo-app
          name: app-config
          change: Changed
    ```

What Sveltos reports as items:

- **Helm**: the charts added, removed or changed. For a changed chart the detail tells whether the version, the values or the patches changed;
- **Resources and Kustomize**: the referenced ConfigMaps, Secrets and sources, and the `templateResourceRefs`, added, removed or changed. A referenced resource is reported as a whole: which part of it changed is not reported.

When the change is not in a referenced resource, `items` is empty and `message` says so. This happens when the change is in the settings of the profile (for instance `syncMode`, `tier` or `patches`), or in content fetched from a remote URL. The same happens for a feature deployed by an older version of Sveltos: what changed is not known until the feature is deployed again.

`sveltosctl show pending-features` displays the same information as a table, for any cluster and profile (see [show pending-features](../../getting_started/sveltosctl/features/visibility.md#show-pending-features)).

A few things to know:

- Pending features are evaluated each time the ClusterSummary is reconciled, so they reflect the state at that moment.
- They are only reported while reconciliation is suspended. When the cluster is resumed Sveltos deploys the changes and clears the list.
- When a ClusterProfile or Profile sets `maxUpdate`, Sveltos updates the clusters that are not paused first. The ClusterSummaries of paused clusters are updated last, once the ClusterSummaries of the other clusters are provisioned, and they do not use one of the `maxUpdate` slots.

---
title: Kubernetes multi-tenancy - Sharing Cluster
description: Projectsveltos extends the functionality of Cluster API with a solution for managing the installation, configuration & deletion of kubernetes cluster add-ons.
tags:
    - Kubernetes
    - add-ons
    - helm
    - clusterapi
    - multitenancy
authors:
    - Gianluca Mardente
---

## Introduction to Multitenancy

With Sveltos, a management cluster is used to manage add-ons in tens of clusters. When managing tens of clusters, **multitenancy** plays an important role.

### Common forms of multitenancy

1. Share a cluster between multiple teams within an organization, each of whom may operate one or more workloads. These workloads frequently need to communicate with each other, and with other workloads located on the same or different clusters;
2. One (or more) cluster(s) fully reserved for an organization.

#### Defined Roles

1. **Platform admin**: Is the admin with the cluster-admin access to all the managed clusters;
2. **Tenant admin**: Is the admin with access to the clusters/namespaces assigned to them by the platform admin. Tenant admin manages applications for a tenant.

#### Sveltos Solution

1. **Platform admin** onboards tenant admins and easily define what each tenant can do in which clusters;
2. **Tenant admin** manage tenant applications from a single place, the management cluster.

## Sveltos RoleRequest CRD

`RoleRequest` is the CRD introduced by Sveltos to allow platform admins to grant permissions to various tenant admins.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: RoleRequest
    metadata:
      name: full-access
    spec:
      serviceAccountName: "eng"
      serviceAccountNamespace: "default"
      clusterSelector:
        matchLabels:
          dep: eng
      roleRefs:
      - name: full-access
        namespace: default
        kind: ConfigMap
    ```

Based on the above YAML definition, we specify the below fields:

- `serviceAccountName`: The service account the permission will be applied to;
- `serviceAccountNamespace`: The namespace the service account has been deployed in the **management cluster**
- `clusterSelector`: This is a Kubernetes label selector. Sveltos uses the label to detect all the clusters where permissions need to be granted;
- `roleRefs`: References ConfigMaps/Secrets each containing one or more Kubernetes [ClusterRoles/Roles](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) defining the permissions to be granted;
- `managedClusterServiceAccountNamespace` (optional): The namespace, in each matching **managed cluster**, where the ServiceAccount representing the tenant admin is created. If not set, the Sveltos namespace is used: the namespace Sveltos is deployed in, `projectsveltos` by default. See [below](#serviceaccount-namespace-in-the-managed-cluster).

An example of a ConfigMap containing a ClusterRole granting definition with full edit permissions can be found below.

!!! example ""
    ```yaml
    ---
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: full-access
      namespace: default
    data:
      role.yaml: |
        apiVersion: rbac.authorization.k8s.io/v1
        kind: ClusterRole
        metadata:
          name: eng-full-access
        rules:
        - apiGroups: ["*"]
          resources: ["*"]
          verbs: ["*"]
    ```

### ServiceAccount namespace in the managed cluster

For each tenant admin and each matching managed cluster, Sveltos creates a ServiceAccount named `<namespace>--<name>` after the tenant admin ServiceAccount in the management cluster. The Roles/ClusterRoles referenced by the `RoleRequest` are bound to it. By default the ServiceAccount is created in the Sveltos namespace (`projectsveltos` unless Sveltos is deployed in another namespace). Set `managedClusterServiceAccountNamespace` to create it in a namespace of your choice, for instance one owned by the tenant.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: RoleRequest
    metadata:
      name: full-access
    spec:
      serviceAccountName: "eng"
      serviceAccountNamespace: "default"
      managedClusterServiceAccountNamespace: "eng-tools"
      clusterSelector:
        matchLabels:
          dep: eng
      roleRefs:
      - name: full-access
        namespace: default
        kind: ConfigMap
    ```

The ClusterProfiles, Profiles, EventSources, EventTriggers and HealthChecks of the tenant admin do not change: they keep the [labels](#example-clusterprofile-definition) naming the ServiceAccount in the **management cluster**. Sveltos finds the namespace of the ServiceAccount in the managed cluster on its own, in clusters in push mode (with or without agents in the managed cluster) and in clusters in pull mode.

The following rules apply:

1. **A namespace you choose must exist.** Sveltos never creates a namespace set in `managedClusterServiceAccountNamespace`. If it is missing, the `RoleRequest` reports `Failed` for that cluster, with a message naming the namespace, and Sveltos keeps trying. The `RoleRequest` is deployed as soon as the namespace is created. The namespace Sveltos runs in, used when the field is not set, is created by Sveltos when missing;
1. **One namespace for each tenant admin in a cluster.** All the `RoleRequest` instances granting permissions to the same tenant admin in the same cluster share one ServiceAccount, so they must agree on its namespace. The first one deployed in the cluster decides. Any other asking for a different namespace reports `Failed` for that cluster only, with a message saying which `RoleRequest` already decided, and nothing is deployed for it there. It is deployed once the first one is removed from the cluster;
1. **Changing the namespace moves the ServiceAccount.** If the `RoleRequest` is the only one granting permissions to the tenant admin in the cluster, Sveltos creates the ServiceAccount in the new namespace, points the RoleBindings/ClusterRoleBindings to it, then removes the one in the old namespace;
1. **The namespace is never removed.** When the `RoleRequest` is deleted, or a cluster stops matching its `clusterSelector`, Sveltos removes the ServiceAccount, the Roles/ClusterRoles and the bindings it deployed from the cluster. The namespace is left untouched. If the cluster matches again, everything is deployed again.

#### EventTriggers

The same applies to an EventTrigger with the ServiceAccount labels. It reads the ConfigMaps, Secrets and Flux sources referenced by `configMapGenerator`, `secretGenerator`, `policyRefs` and `valuesFrom` while impersonating the ServiceAccount.

The ConfigMaps/Secrets the EventTrigger instantiates are created in the Sveltos namespace, unless __spec.instantiatedResourceNamespace__ is set. In that case they are created impersonating the ServiceAccount, in the namespace of choice, and the ServiceAccount needs no permission in the Sveltos namespace. See [Generators](../events/generators.md#namespace-of-the-generated-resource) for the permissions needed.

### Permissions the tenant admin needs

The Roles referenced by a `RoleRequest` define what the tenant admin can do in the managed cluster. When the tenant admin creates a ClusterProfile or Profile to deploy resources in a namespace, Sveltos first checks that the namespace exists. So include `get` on `namespaces` in the permissions granted, for instance:

!!! example ""
    ```yaml
    rules:
    - apiGroups: [""]
      resources: ["namespaces"]
      verbs: ["get"]
    ```

Which other resources the tenant admin needs depends on what its profiles deploy.

![Multitenancy in action](../assets/multi_tenancy.gif)

## More Examples

More examples can be found [here](https://github.com/projectsveltos/access-manager/tree/main/examples "Kubernetes multitenancy examples").

### Example - ClusterProfile Definition

After a tenant is onboarded by the platform admin, the service account created in the step above can use a ClusterProfiles and Sveltos will take care of deploying the defined resources to all matching clusters.

Sveltos expects the following labels to be set on each ClusterProfile.

```yaml
projectsveltos.io/serviceaccount-name: <service account name>
projectsveltos.io/serviceaccount-namespace: <service account defined namespace>
```

The labels follow these rules:

1. A ClusterProfile/Profile with none of the two labels is a platform admin one. Sveltos does not impersonate any ServiceAccount;
1. As soon as one of the two labels is present, both must be set to a non-empty value. Sveltos never reads an empty value as "no tenant". If only one label is set, or a value is empty, Sveltos does not deploy or remove anything and reports the problem in the `FailureMessage` of the ClusterSummary. Any resource already deployed is left untouched and the finalizer is kept, so the labels can be fixed. Remove both labels or set both;
1. A `Profile` is namespaced and must use a ServiceAccount in its own namespace. If `projectsveltos.io/serviceaccount-namespace` is different from the Profile namespace, Sveltos reports the problem in the `FailureMessage` of the ClusterSummary and does nothing. A `ClusterProfile` can use a ServiceAccount from any namespace;
1. Changes to the labels are always propagated to the ClusterSummaries, including when `syncMode` is `OneTime`. Adding, changing or removing a label takes effect immediately: removing both labels turns the profile into a platform admin one.

If:

1. Each tenant admin is a ServiceAccount in the management cluster;
1. [Kyverno](https://kyverno.io) is deployed in the management cluster;

Sveltos suggests using the below Kyverno ClusterPolicy, which will take care of adding proper labels to each ClusterProfile at creation time.

!!! example ""
    ```yaml
    ---
    apiVersion: kyverno.io/v1
    kind: ClusterPolicy
    metadata:
      name: add-labels
      annotations:
        policies.kyverno.io/title: Add Labels
        policies.kyverno.io/description: >-
          Adds projectsveltos.io/admin-name label on each ClusterProfile
          created by tenant admin. It assumes each tenant admin is
          represented in the management cluster by a ServiceAccount.
    spec:
      background: false
      rules:
      - exclude:
          any:
          - clusterRoles:
            - cluster-admin
        match:
          all:
          - resources:
              kinds:
              - ClusterProfile
        mutate:
          patchStrategicMerge:
            metadata:
              labels:
                +(projectsveltos.io/serviceaccount-name): '{{serviceAccountName}}'
                +(projectsveltos.io/serviceaccount-namespace): '{{serviceAccountNamespace}}'
        name: add-labels
      validationFailureAction: enforce
    ```

### Referenced resources are read as the ServiceAccount

When a ClusterProfile/Profile carries the ServiceAccount labels, Sveltos reads the resources it references **in the management cluster** impersonating that ServiceAccount. Kubernetes RBAC in the management cluster decides what a tenant can reference. This applies to:

- ConfigMaps and Secrets referenced by `policyRefs`, `kustomizationRefs`, `valuesFrom` and `patchesFrom`, and to the Secrets holding credentials (Helm registry credentials, signature and provenance verification keys, authentication for remote URLs);
- Flux sources (GitRepository, OCIRepository, Bucket) referenced by `policyRefs` and `kustomizationRefs`;
- resources referenced by `templateResourceRefs`;
- resources referenced by the `preDeployChecks`, `validateHealths` and `preDeleteChecks`.

Everything else, for instance the Cluster the profile is deployed to, is read with Sveltos own permissions.

The ServiceAccount needs permission to `get` each resource it references. This is different from the `RoleRequest` above, which grants permissions in the **managed clusters**. If the permission is missing, the deployment fails and the error is reported in the ClusterSummary.

For instance, the ServiceAccount `foo` in the `default` namespace can reference the ConfigMaps and Secrets in the `default` namespace with the following Role and RoleBinding, created in the management cluster.

!!! example ""
    ```yaml
    ---
    apiVersion: rbac.authorization.k8s.io/v1
    kind: Role
    metadata:
      name: foo-read-references
      namespace: default
    rules:
    - apiGroups: [""]
      resources: ["configmaps", "secrets"]
      verbs: ["get"]
    ---
    apiVersion: rbac.authorization.k8s.io/v1
    kind: RoleBinding
    metadata:
      name: foo-read-references
      namespace: default
    roleRef:
      apiGroup: rbac.authorization.k8s.io
      kind: Role
      name: foo-read-references
    subjects:
    - kind: ServiceAccount
      name: foo
      namespace: default
    ```

### Restrict a ClusterProfile to the clusters the ServiceAccount can access

A tenant admin may have access only to a subset of the clusters, and those clusters can be in any namespace. A `Profile` cannot be used (it only matches clusters in its own namespace), so the tenant admin needs a `ClusterProfile`. But the `clusterSelector` of a `ClusterProfile` could match a cluster the tenant admin has no access to.

Set __spec.restrictToAccessibleClusters__ to `true`. Sveltos first finds all the matching clusters as usual, then discards the ones the ServiceAccount named by the [labels](#example-clusterprofile-definition) is not allowed to `get`. The decision is taken by Kubernetes RBAC in the management cluster: the ServiceAccount is allowed when a Role/ClusterRole bound to it (or to a group it belongs to) grants `get` on the cluster.

For instance, the ServiceAccount `foo` in the `default` namespace can access only the SveltosClusters `cluster1` in the namespace `production` and `cluster2` in the namespace `staging`:

!!! example ""
    ```yaml
    ---
    apiVersion: rbac.authorization.k8s.io/v1
    kind: Role
    metadata:
      name: foo-get-clusters
      namespace: production
    rules:
    - apiGroups: ["lib.projectsveltos.io"]
      resources: ["sveltosclusters"]
      resourceNames: ["cluster1"]
      verbs: ["get"]
    ---
    apiVersion: rbac.authorization.k8s.io/v1
    kind: RoleBinding
    metadata:
      name: foo-get-clusters
      namespace: production
    roleRef:
      apiGroup: rbac.authorization.k8s.io
      kind: Role
      name: foo-get-clusters
    subjects:
    - kind: ServiceAccount
      name: foo
      namespace: default
    ```

    The same Role and RoleBinding, in the namespace `staging` and with `resourceNames: ["cluster2"]`, grant access to `cluster2`. For a Cluster API cluster, use `apiGroups: ["cluster.x-k8s.io"]` and `resources: ["clusters"]`.

!!! example ""
    ```yaml
    ---
    apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    metadata:
      name: deploy-kyverno
      labels:
        projectsveltos.io/serviceaccount-name: foo
        projectsveltos.io/serviceaccount-namespace: default
    spec:
      restrictToAccessibleClusters: true
      clusterSelector:
        matchLabels:
          env: production
      helmCharts:
      - repositoryURL:    https://kyverno.github.io/kyverno/
        repositoryName:   kyverno
        chartName:        kyverno/kyverno
        chartVersion:     v3.3.3
        releaseName:      kyverno-latest
        releaseNamespace: kyverno
        helmChartAction:  Install
    ```

Even if more clusters match `env=production`, Kyverno is deployed only in `cluster1` and `cluster2`. The clusters discarded are not listed in `status.matchingClusterRefs`.

The following rules apply:

1. The field is `false` by default, and works for `ClusterProfile`, `Profile`, `ClusterSet` and `Set`;
1. The restriction is applied to every cluster the profile would be deployed to, whatever the way it was found: `clusterSelector`, `clusterRefs`, `setRefs` and `dependsOn`;
1. A `ClusterSet`/`Set` with the field set to `true` (and the ServiceAccount labels) discards the clusters the ServiceAccount cannot get **before** selecting `maxReplicas` clusters. Otherwise it could select a cluster that the ClusterProfile referencing it then discards, leaving the tenant admin with fewer clusters than requested. A ClusterProfile/Profile referencing the (Cluster)Set and with the field set to `true` applies its own restriction as well, so a cluster is used only if both the ServiceAccount of the (Cluster)Set and the one of the profile can get it;
1. The ServiceAccount labels must both be set to a non empty value. If the field is `true` and they are not, no cluster is selected. A `Profile` and a `Set` must use a ServiceAccount in their own namespace, otherwise no cluster is selected;
1. Only the permission to `get` the cluster is verified. Use `resourceNames` to give access to specific clusters. The permission to `list` or `watch` the clusters is not enough, and not needed;
1. When Sveltos cannot verify the permissions (for instance the management cluster kube-apiserver is not reachable), nothing changes: the clusters currently matching are kept and Sveltos tries again;
1. This is independent of the `RoleRequest`: it decides which clusters match, while the `RoleRequest` grants permissions in the managed clusters. Both are needed to deploy.

#### Changes to RBAC are not detected immediately

Sveltos does not watch Roles, ClusterRoles and their bindings. A ClusterProfile/Profile/ClusterSet/Set with __restrictToAccessibleClusters__ set to `true` is evaluated again periodically, every 5 minutes by default (flag `--cluster-access-reevaluation-interval` of the addon-controller). The result of a permission check is cached for a fifth of that interval.

- If the ServiceAccount gets access to a new cluster, the cluster starts matching at the next evaluation;
- If the access is removed, the cluster stops matching at the next evaluation. Like any cluster that stops matching, the add-ons deployed by the ClusterProfile/Profile are removed from it.

#### Cost of the permission checks

Sveltos asks the management cluster kube-apiserver whether the ServiceAccount can get a cluster, one request for each matching cluster. A request takes less than a millisecond and does not depend on the number of rules in the Roles. What limits the speed is the rate limit of the addon-controller client for the management cluster (flags `--kube-api-qps` and `--kube-api-burst`, default 40 requests per second and a burst of 120), which is shared with everything else the addon-controller does in the management cluster.

The check runs when the ClusterProfile/Profile/ClusterSet/Set is reconciled, before the matching clusters are recorded and the ClusterSummaries are created. A larger number of matching clusters delays that reconciliation. The delay is paid on the first reconcile, and again when the cached results have expired:

| Matching clusters | Delay with the default limits |
|---|---|
| up to 100 | negligible (within the burst) |
| 200 | 2 to 5 seconds |
| 1,000 | about 25 seconds |
| 5,000 | about 2 minutes |

The delay is shorter if the burst is available, and longer if other requests are using the limit. Raise `--kube-api-qps` and `--kube-api-burst` to reduce it.

- Clusters not matching the selector, the references or the sets are never checked, so a narrow `clusterSelector` keeps the cost low;
- Objects using the same ServiceAccount share the checks. Several of them reconciled at the same time send one request for each cluster, not one each;
- At the default 5 minutes interval, 1,000 matching clusters use about 3 requests per second (8% of the default limit), and 5,000 about 17 requests per second (42%). With a very large number of matching clusters, the periodic evaluation may not finish within the interval: increase the interval with `--cluster-access-reevaluation-interval`, or give the tenant a narrower selector;
- The checks use the same limit as the other requests the addon-controller sends to the management cluster. An object matching thousands of clusters can use a large part of it while it is evaluated, and slow down the requests of other ClusterProfiles/Profiles. In that case raise the limit as described above.

#### Enforcing the field

Sveltos only evaluates the field: it does not stop a tenant admin from creating a ClusterProfile with the field set to `false`, or without the ServiceAccount labels. As for the labels, the platform admin enforces it, for instance with a Kyverno policy (similar to the one [above](#example-clusterprofile-definition)) that sets __restrictToAccessibleClusters__ to `true` in every ClusterProfile, Profile, ClusterSet and Set created by a tenant admin.

### Example - Tenant Cluster Reservation

In the example below, all clusters matching the Kubernetes label selector ***org=foo.io*** will be assigned to the service account with the name `foo`.

!!! example ""
    ```yaml
    ---
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: full-access
      namespace: default
    data:
      role.yaml: |
        apiVersion: rbac.authorization.k8s.io/v1
        kind: ClusterRole
        metadata:
          name: foo-full-access
        rules:
        - apiGroups: ["*"]
          resources: ["*"]
          verbs: ["*"]

    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: RoleRequest
    metadata:
      name: full-access
    spec:
      serviceAccountName: "foo"
      serviceAccountNamespace: "default"
      clusterSelector:
        matchLabels:
          org: foo.io
      roleRefs:
      - name: full-access
        namespace: default
        kind: ConfigMap
    ```

We can use of the [sveltosctl](https://github.com/projectsveltos/sveltosctl "Sveltos CLI") to check the permissions given to the service account `foo`. We expect the service account to have full access to the managed cluster with the label set to `env:production`

```bash
$ sveltosctl show admin-rbac
+-------------------------------+--------------+-----------+------------+-----------+----------------+-------+
|            CLUSTER            |    ADMIN     | NAMESPACE | API GROUPS | RESOURCES | RESOURCE NAMES | VERBS |
+-------------------------------+--------------+-----------+------------+-----------+----------------+-------+
| SveltosCluster:gke/production |     foo      | *         | *          | *         | *              | *     |
+-------------------------------+--------------+-----------+------------+-----------+----------------+-------+
```

As soon as the service account `foo` posts the below ClusterProfile, Sveltos will deploy Kyverno in any cluster matching the label selector set to ***org=foo.io***.

!!! example ""
    ```yaml
    ---
    apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    metadata:
      name: deploy-kyverno
      labels:
        projectsveltos.io/serviceaccount-name: foo
        projectsveltos.io/serviceaccount-namespace: default
    spec:
      clusterSelector:
        matchLabels:
          org: foo.io
      syncMode: Continuous
      helmCharts:
      - repositoryURL:    https://kyverno.github.io/kyverno/
        repositoryName:   kyverno
        chartName:        kyverno/kyverno
        chartVersion:     v3.3.3
        releaseName:      kyverno-latest
        releaseNamespace: kyverno
        helmChartAction:  Install
    ```

If the same service account tries to deploy Kyverno in a cluster not assigned to it, Sveltos will fail the deployment.

For instance, if the `ClusterProfile.Spec.ClusterSelector` is set to ***org=bar.io***, the deployment will fail.

!!! example ""
    ```yaml
    ---
    apiVersion: config.projectsveltos.io/v1beta1
    kind: ClusterProfile
    metadata:
      name: deploy-kyverno
      labels:
        projectsveltos.io/serviceaccount-name: foo
        projectsveltos.io/serviceaccount-namespace: default
    spec:
      clusterSelector:
        matchLabels:
          org: bar.io
      syncMode: Continuous
      helmCharts:
      - repositoryURL:    https://kyverno.github.io/kyverno/
        repositoryName:   kyverno
        chartName:        kyverno/kyverno
        chartVersion:     v3.3.3
        releaseName:      kyverno-latest
        releaseNamespace: kyverno
        helmChartAction:  Install
    ```

### Example - Share Cluster Between Tenants

In the below examples, all clusters matching the label selector ***env=internal***
are shared between two tenants:

1. Service Account ***eng*** is granted full access to namespaces ***foo-eng*** and ***foo-hr***
1. Service Account ***hr*** is granted full access to namespace ***bar-resource***

!!! example ""
    ```yaml
    # ConfigMap contains a Role which gives
    # full access to namespaces ci-cd and build
    ---
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: foo-shared-access
      namespace: default
    data:
      ci_cd_role.yaml: |
        apiVersion: rbac.authorization.k8s.io/v1
        kind: Role
        metadata:
          name: edit-role
          namespace: foo-eng
        rules:
        - apiGroups: ["*"]
          resources: ["*"]
          verbs: ["*"]
      build_role.yaml: |
        apiVersion: rbac.authorization.k8s.io/v1
        kind: Role
        metadata:
          name: edit-role
          namespace: foo-hr
        rules:
        - apiGroups: ["*"]
          resources: ["*"]
          verbs: ["*"]
    ---
    # RoleRequest gives the service account 'eng' access to namespaces
    # 'ci-cd' and 'build' in all clusters matching the label
    # selector env=internal
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: RoleRequest
    metadata:
      name: foo-access
    spec:
      serviceAccountName: "eng"
      serviceAccountNamespace: "default"
      clusterSelector:
        matchLabels:
          env: internal
      roleRefs:
      - name: foo-shared-access
        namespace: default
        kind: ConfigMap

    ---
    # ConfigMap contains a Role which gives
    # full access to the namespace human-resource
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: bar-shared-access
      namespace: default
    data:
      ci_cd_role.yaml: |
        apiVersion: rbac.authorization.k8s.io/v1
        kind: Role
        metadata:
          name: edit-role
          namespace: bar-resource
        rules:
        - apiGroups: ["*"]
          resources: ["*"]
          verbs: ["*"]
    ---
    # RoleRequest gives service account 'hr' access to the namespace
    # 'human-resource' in all clusters matching the label
    # selector env=internal
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: RoleRequest
    metadata:
      name: bar-access
    spec:
      serviceAccountName: "hr"
      serviceAccountNamespace: "default"
      clusterSelector:
        matchLabels:
          env: internal
      roleRefs:
      - name: bar-shared-access
        namespace: default
        kind: ConfigMap
    ```

### Display Tenant Admin Permissions

Sveltos heavily focuses on the visibility of the clusters. The [Sveltosctl](https://github.com/projectsveltos/sveltosctl "Sveltos CLI") can be used to display permissions granted to each tenant admin in each managed cluster.

If we have two clusters, a ClusterAPI powered and a SveltosCluster, both matching the label selector
```env=internal``` and we post the [RoleRequests](https://raw.githubusercontent.com/projectsveltos/access-manager/v0.4.0/examples/shared_access.yaml), we get the below output.

```bash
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

---
title: Event Driven Addon Distribution - Project Sveltos
description: Sveltos is an application designed to manage hundreds of clusters by providing declarative APIs to deploy Kubernetes add-ons across multiple clusters.
tags:
    - Kubernetes
    - add-ons
    - helm
    - clusterapi
    - multi-tenancy
    - Sveltos
    - event driven
authors:
    - Gianluca Mardente
---

## Introduction to Sveltos Event Framework

!!! note
    Events are detected by `sveltos-agent`. When `sveltos-agent` is [disabled](../overview/architecture/architecture.md#disabling-sveltos-agent), `EventSource` instances are not deployed to the managed clusters and no `EventTrigger` fires.

Sveltos supports an event-driven workflow:

1. Define what an event is;
1. Select the clusters to watch for such events;
1. Define the event trigger: which add-ons/applications to deploy when the events occur

By default, add-ons/applications are deployed in the same cluster where the events are detected. However, Sveltos also supports cross-clusters:

1. If an event happens in the cluster __foo__
1. Deploy the add-ons in the cluster __bar__

For more information, take a peek at [this](./examples/cross_cluster_configuration.md) link.

Cross-cluster deployment is also what makes it possible to react to a cluster being deleted from the **management** cluster itself, for instance to run a cleanup job there while the cluster's own API server may already be unreachable. See [Cleanup on Cluster Deletion](./examples/cluster_deletion_cleanup.md).

![Event Framework](../assets/events.png)

!!!tip
    Once Sveltos is deployed to the **management** cluster, it is automatically registered in the `mgmt` namespace with the name `mgmt`. Add-ons and applications can be deployed using the Sveltos EventFramework as soon as the appropriate Kubernetes labels are added to the cluster. For more details, see the [registration section](../register/register-cluster.md#register-management-cluster).

## EventSource

An _Event_ is a specific operation in the context of Kubernetes objects. To define an event, use the [EventSource](https://github.com/projectsveltos/libsveltos/blob/main/api/v1beta1/eventsource_type.go) Custom Resource Definition (CRD).

### Example: Create/Delete Service Event

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventSource
    metadata:
      name: sveltos-service
    spec:
      collectResources: true
      resourceSelectors:
      - group: ""
        version: "v1"
        kind: "Service"
        labelFilters:
        - key: sveltos
          operation: Equal
          value: fv
    ```

In the above YAML definition, an `EventSource` instance defines an __event__ as a creation/deletion of a *Service* with the label set to *sveltos: fv*.

### Example: Create/Delete Service Event using Lua

Sveltos supports custom events written in the [Lua](https://www.lua.org/) language.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventSource
    metadata:
      name: sveltos-service
    spec:
      collectResources: true
      resourceSelectors:
      - group: ""
        version: "v1"
        kind: "Service"
        evaluate: |
          function evaluate()
            hs = {}
            hs.matching = false
            hs.message = ""
            if obj.metadata.labels ~= nil then
              for key, value in pairs(obj.metadata.labels) do
                if key == "sveltos" then
                  if value == "fv" then
                    hs.matching = true
                  end
                end
              end
            end
            return hs
          end
    ```

In the above YAML definition, an `EventSource` instance defines an __event__ as a creation/deletion of a *Service* with the label set to *sveltos: fv* using a Lua script.

When providing Sveltos with a [Lua script](https://www.lua.org/), Sveltos expects the below format:

1. It must contain a function ```function evaluate()```. This is the function that is directly invoked and passed a Kubernetes resource (inside the function ```obj``` represents the passed in Kubernetes resource). Any field of the obj can be accessed, for instance *obj.metadata.labels* to access labels;
1. It must return a Lua table with the below fields:
      - ```matching```: it is a bool indicating whether the resource matches the EventSource instance;
      - ```message```: it is a string that can be set and Sveltos will print the value, if set.

### Example: Create/Delete Service Event using CEL

Sveltos supports custom events written in the [CEL](https://cel.dev) language.

!!! tip "Prefer CEL for performance"
    Sveltos compiles a CEL rule the first time it is processed and reuses the compiled program afterwards. CEL evaluation therefore performs significantly better than Lua. Use Lua when you need full scripting, and CEL when a short expression is enough.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventSource
    metadata:
      name: sveltos-service
    spec:
      collectResources: true
      resourceSelectors:
      - group: ""
        version: "v1"
        kind: "Service"
        evaluateCEL:
        - name: service_with_label_sveltos_fv
          rule: has(resource.metadata.labels) && has(resource.metadata.labels.sveltos) && resource.metadata.labels.sveltos == "fv"
    ```

In the above YAML definition, an `EventSource` instance defines an __event__ as a creation/deletion of a *Service* with the label set to *sveltos: fv* but with a CEL definition.

Multiple rules can be defined. A resource is a match if it matches at least one rule.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventSource
    metadata:
      name: sveltos-service
    spec:
      collectResources: true
      resourceSelectors:
      - group: ""
        version: "v1"
        kind: "Service"
        evaluateCEL:
        - name: service_with_label_sveltos_fv # Rule 1: Service has label sveltos: fv
          rule: has(resource.metadata.labels) && has(resource.metadata.labels.sveltos) && resource.metadata.labels.sveltos == "fv"
        - name: default_namespace_service # Rule 2: Service is in the 'default' namespace
          rule: resource.metadata.namespace == "default"
        - name: service_with_port_8080 # Rule 3: Service exposes port 8080
          rule: >
            has(resource.spec.ports) &&
            resource.spec.ports.exists(p, p.port == 8080)
    ```

## EventTrigger

[EventTrigger](https://raw.githubusercontent.com/projectsveltos/event-manager/refs/heads/main/api/v1beta1/eventtrigger_types.go) is the CRD introduced to define what add-ons to deploy when an event happens.

Each `EvenTrigger` instance:

1. References an [EventSource](./addon_event_deployment.md#eventsource) (which defines what the event is);
1. Has a _sourceClusterSelector_ selecting one or more managed clusters; [^1]
1. Contains a list of add-ons to deploy

![EventTrigger and EventSource in action](../assets/event_flow.gif)

The below `EventTrigger` references the `EventSource` *sveltos-service* defined previously. It references a `ConfigMap` that contains a *NetworkPolicy* expressed as a template.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventTrigger
    metadata:
      name: service-network-policy
    spec:
      sourceClusterSelector:
        matchLabels:
          env: fv
      eventSourceName: sveltos-service
      oneForEvent: true
      policyRefs:
      - name: network-policy
        namespace: default
        kind: ConfigMap
    ---
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: network-policy
      namespace: default
      annotations:
        projectsveltos.io/instantiate: ok # this annotation is what tells Sveltos to instantiate this ConfigMap
    data:
      networkpolicy.yaml: |
        kind: NetworkPolicy
        apiVersion: networking.k8s.io/v1
        metadata:
          name: front-{{ .Resource.metadata.name }}
          namespace: {{ .Resource.metadata.namespace }}
        spec:
          podSelector:
            matchLabels:
              {{ range $key, $value := .Resource.spec.selector }}
              {{ $key }}: {{ $value }}
              {{ end }}
          ingress:
            - from:
              - podSelector:
                  matchLabels:
                    app: internal
              ports:
                {{ range $port := .Resource.spec.ports }}
                - port: {{ $port.port }}
                {{ end }}
    ```

The __Resource__ in the above `ConfigMap` YAML definition refers to the specific Kubernetes resource within the **managed** cluster that generated the event (identified by the Service instance with the label `sveltos:fv`).

Additionally, the template can access information about the cluster where the event originated. To utilize the name of the managed cluster you can use `{{ .Cluster.metadata.name }}` in your template.

Anytime a *Service* with the label set to *sveltos:fv* is created in a managed cluster matching the sourceClusterSelector, a *NetworkPolicy* with an ingress definition is created.

For example, if the below *Service* is created in a **managed** cluster:

!!! example ""
    ```yaml
    ---
    apiVersion: v1
    kind: Service
    metadata:
      name: my-service
      labels:
        sveltos: fv
    spec:
      selector:
        app.kubernetes.io/name: MyApp
      ports:
        - protocol: TCP
          port: 80
          targetPort: 9376
    ```

A *NetworkPolicy* instance is instantiated from the `ConfigMap` content, using the information from *Service* (labels and ports) and it is created in the managed cluster.

!!! example ""
    ```yaml
    ---
    apiVersion: networking.k8s.io/v1
    kind: NetworkPolicy
    metadata:
      annotations:
        projectsveltos.io/hash: sha256:8e7e0a7848eef3f75aed25d1136631dd58bdb9761709a9c46153bb5d04d69e8b
      creationTimestamp: "2023-03-14T16:01:44Z"
      generation: 1
      labels:
        projectsveltos.io/reference-kind: ConfigMap
        projectsveltos.io/reference-name: sveltos-evykjze69n3bz3gavzw4
        projectsveltos.io/reference-namespace: projectsveltos
      name: front-my-service
      namespace: default
      ownerReferences:
      - apiVersion: config.projectsveltos.io/v1beta1
        kind: ClusterProfile
        name: sveltos-8ric1wghsf04cu8i1387
        uid: ca908a7b-e9a7-457b-a077-81400b59902f
      resourceVersion: "2312"
      uid: 410e8da6-dddc-4c34-9045-8c3967119ae9
    spec:
      ingress:
      - from:
        - podSelector:
            matchLabels:
              app: internal
        ports:
        - port: 80
          protocol: TCP
      podSelector:
        matchLabels:
          app.kubernetes.io/name: MyApp
      policyTypes:
      - Ingress
    status: {}
    ```

![Event driven add-ons deployment in action](../assets/event_driven_framework.gif)

In a nutshell, the below flow is executed.

1. The sveltos-agent in the **managed** cluster consumes the `EventSource` instances and detects when an event happens;
1. When an event occurs, it is reported to **management** cluster (along with resources, since EventSource *Spec.CollectResources* is set to true) in the form of __EventReport__;
1. The event-manager pod running in the **management** cluster, consumes the EventReport and:

      - creates a new `ConfigMap` in the *projectsveltos* namespace, whose content is derived from `ConfigMap` the `EventTrigger` instance references, and instantiated using information coming the resource in the managed cluster (Service instance with label sveltos:fv);

      - creates a `ClusterProfile`.

!!! note
    The field `EventSourceName` can be expressed as template and dynamically generate them using cluster information. This allows for easier management and reduces redundancy. Any cluster field can be used, for instance: `{{ .Cluster.metadata.name }}-{{ index .Cluster.metadata.labels "region" }}`.

### EventSource CollectResources Setting

The collectResources field in an EventSource (__default: false__) determines whether Kubernetes resources matching the EventSource should be collected and transmitted to the management cluster for template instantiation.

- When `collectResources` is `true`: templates can directly reference `.Resource` (with `oneForEvent: true`) or `.Resources` (with `oneForEvent: false`), which are full representations of the matched Kubernetes resources from the managed cluster.
- When `collectResources` is `false`: templates can access `.MatchingResource` (with `oneForEvent: true`) or `.MatchingResources` (with `oneForEvent: false`), a `corev1.ObjectReference` providing essential metadata — **apiVersion**, **kind**, **name**, **namespace** — without the complete resource details.

!!! note
    The variable name is **singular** (`.MatchingResource`, `.Resource`) when `oneForEvent: true`, and **plural** (`.MatchingResources`, `.Resources`) when `oneForEvent: false`. Using the wrong form will result in a template rendering error.

Based on the example above, the below EventReport instance can be found in the management cluster.

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventReport
    metadata:
      creationTimestamp: "2023-03-14T15:55:23Z"
      generation: 2
      labels:
        eventreport.projectsveltos.io/cluster-name: sveltos-management-workload
        eventreport.projectsveltos.io/cluster-type: capi
        projectsveltos.io/eventsource-name: sveltos-service
      name: capi--sveltos-service--sveltos-management-workload
      namespace: default
      resourceVersion: "7151"
      uid: 0b71c54c-7c0e-4478-b48e-0081e2432c58
    spec:
      clusterName: sveltos-management-workload
      clusterNamespace: default
      clusterType: Capi
      eventSourceName: sveltos-service
      matchingResources:
      - apiVersion: v1
        kind: Service
        name: my-service
        namespace: default
      resources: eyJhcGlWZXJzaW9uIjoidjEiLCJraW5kIjoiU2VydmljZSIsIm1ldGFkYXRhIjp7ImFubm90YXRpb25zIjp7Imt1YmVjdGwua3ViZXJuZXRlcy5pby9sYXN0LWFwcGxpZWQtY29uZmlndXJhdGlvbiI6IntcImFwaVZlcnNpb25cIjpcInYxXCIsXCJraW5kXCI6XCJTZXJ2aWNlXCIsXCJtZXRhZGF0YVwiOntcImFubm90YXRpb25zXCI6e30sXCJsYWJlbHNcIjp7XCJzdmVsdG9zXCI6XCJmdlwifSxcIm5hbWVcIjpcIm15LXNlcnZpY2VcIixcIm5hbWVzcGFjZVwiOlwiZGVmYXVsdFwifSxcInNwZWNcIjp7XCJwb3J0c1wiOlt7XCJwb3J0XCI6ODAsXCJwcm90b2NvbFwiOlwiVENQXCIsXCJ0YXJnZXRQb3J0XCI6OTM3Nn1dLFwic2VsZWN0b3JcIjp7XCJhcHAua3ViZXJuZXRlcy5pby9uYW1lXCI6XCJNeUFwcFwifX19XG4ifSwiY3JlYXRpb25UaW1lc3RhbXAiOiIyMDIzLTAzLTE0VDE2OjAxOjE0WiIsImxhYmVscyI6eyJzdmVsdG9zIjoiZnYifSwibWFuYWdlZEZpZWxkcyI6W3siYXBpVmVyc2lvbiI6InYxIiwiZmllbGRzVHlwZSI6IkZpZWxkc1YxIiwiZmllbGRzVjEiOnsiZjptZXRhZGF0YSI6eyJmOmFubm90YXRpb25zIjp7Ii4iOnt9LCJmOmt1YmVjdGwua3ViZXJuZXRlcy5pby9sYXN0LWFwcGxpZWQtY29uZmlndXJhdGlvbiI6e319LCJmOmxhYmVscyI6eyIuIjp7fSwiZjpzdmVsdG9zIjp7fX19LCJmOnNwZWMiOnsiZjppbnRlcm5hbFRyYWZmaWNQb2xpY3kiOnt9LCJmOnBvcnRzIjp7Ii4iOnt9LCJrOntcInBvcnRcIjo4MCxcInByb3RvY29sXCI6XCJUQ1BcIn0iOnsiLiI6e30sImY6cG9ydCI6e30sImY6cHJvdG9jb2wiOnt9LCJmOnRhcmdldFBvcnQiOnt9fX0sImY6c2VsZWN0b3IiOnt9LCJmOnNlc3Npb25BZmZpbml0eSI6e30sImY6dHlwZSI6e319fSwibWFuYWdlciI6Imt1YmVjdGwtY2xpZW50LXNpZGUtYXBwbHkiLCJvcGVyYXRpb24iOiJVcGRhdGUiLCJ0aW1lIjoiMjAyMy0wMy0xNFQxNjowMToxNFoifV0sIm5hbWUiOiJteS1zZXJ2aWNlIiwibmFtZXNwYWNlIjoiZGVmYXVsdCIsInJlc291cmNlVmVyc2lvbiI6IjIyNTIiLCJ1aWQiOiIzNDg2ODE1Yi1kZjk1LTRhMzAtYjBjMi01MGFlOGEyNmI4ZWIifSwic3BlYyI6eyJjbHVzdGVySVAiOiIxMC4yMjUuMTY2LjExMyIsImNsdXN0ZXJJUHMiOlsiMTAuMjI1LjE2Ni4xMTMiXSwiaW50ZXJuYWxUcmFmZmljUG9saWN5IjoiQ2x1c3RlciIsImlwRmFtaWxpZXMiOlsiSVB2NCJdLCJpcEZhbWlseVBvbGljeSI6IlNpbmdsZVN0YWNrIiwicG9ydHMiOlt7InBvcnQiOjgwLCJwcm90b2NvbCI6IlRDUCIsInRhcmdldFBvcnQiOjkzNzZ9XSwic2VsZWN0b3IiOnsiYXBwLmt1YmVybmV0ZXMuaW8vbmFtZSI6Ik15QXBwIn0sInNlc3Npb25BZmZpbml0eSI6Ik5vbmUiLCJ0eXBlIjoiQ2x1c3RlcklQIn0sInN0YXR1cyI6eyJsb2FkQmFsYW5jZXIiOnt9fX0KLS0t
    ```

The resources is a **base64** encoded representation of the *Service*.

### EventTrigger OneForEvent setting

The EventTrigger `OneForEvent` (false by default) field indicates whether to create one ClusterProfile for a Kubernetes resource matching the referenced EventSource, or one for all resources.

In the above example, if we create another Service in the managed cluster with the label set to *sveltos: fv*

```bash
$ kubectl get services -A --selector=sveltos=fv
NAMESPACE   NAME              TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)   AGE
default     another-service   ClusterIP   10.225.134.41    <none>        443/TCP   24m
default     my-service        ClusterIP   10.225.166.113   <none>        80/TCP    52m
```

two NetworkPolicies will be created, one per Service.

```bash
$ kubectl get networkpolicy -A
NAMESPACE   NAME                    POD-SELECTOR                          AGE
default     front-another-service   app.kubernetes.io/name=MyApp-secure   8m40s
default     front-my-service        app.kubernetes.io/name=MyApp          8m40s
```

The key distinction is **cardinality**: `oneForEvent: true` creates one `ClusterProfile` per matching resource; `oneForEvent: false` creates one `ClusterProfile` that covers all matching resources at once. Both modes support templating — with `oneForEvent: false` the template receives `.MatchingResources` (a slice) instead of a single `.MatchingResource`. See [Templating when oneForEvent is false](./templating_all_resources_together.md) for a full example using `range .MatchingResources`.

A simple use case for `oneForEvent: false` is deploying a fixed add-on (no per-resource templating needed) to any cluster where a certain event happened. For instance, installing Kyverno as soon as a matching resource is detected:

!!! example ""
    ```yaml
    ---
    apiVersion: lib.projectsveltos.io/v1beta1
    kind: EventTrigger
    metadata:
      name: service-network-policy
    spec:
      sourceClusterSelector:
        matchLabels:
          env: fv
      eventSourceName: <your eventSource name>
      oneForEvent: false
      helmCharts:
      - repositoryURL:    https://kyverno.github.io/kyverno/
        repositoryName:   kyverno
        chartName:        kyverno/kyverno
        chartVersion:     v3.3.3
        releaseName:      kyverno-latest
        releaseNamespace: kyverno
        helmChartAction:  Install
    ```

!!! warning
    `oneForEvent` is **immutable** — it cannot be changed after the `EventTrigger` is created. Delete and recreate the resource if you need to switch modes.

### Cleanup

!!! note
    Based on the example above, if a *Service* is deleted, the *NetworkPolicy* is removed automatically by Sveltos.

```bash
$ kubectl get services -A --selector=sveltos=fv
NAMESPACE   NAME              TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)   AGE
default     my-service        ClusterIP   10.225.166.113   <none>        80/TCP    54m
```

```bash
$ kubectl get networkpolicy -A
NAMESPACE   NAME                    POD-SELECTOR                          AGE
default     front-my-service        app.kubernetes.io/name=MyApp          10m40s
```

## Events and Multi-tenancy

If the below label is set on the `EventSource` instance by the tenant admin, Sveltos will make sure tenant admin can define events only looking at resources it has been [authorized to by platform admin](../features/multi-tenancy-sharing-cluster.md).

```
projectsveltos.io/admin-name: <admin>
```

Sveltos deploys the `EventSource` to the managed clusters and evaluates it there. It uses the ServiceAccount that the `RoleRequest` created for the tenant admin. The ServiceAccount is in the namespace set by `managedClusterServiceAccountNamespace`, which defaults to the Sveltos namespace. To indicate which namespace, Sveltos sets the annotation `projectsveltos.io/managed-cluster-serviceaccount-namespace` on the `EventSource` it deploys to the managed cluster. The annotation is not set when the ServiceAccount is in the Sveltos namespace.

When an `EventTrigger` instantiates templates or generates ConfigMaps/Secrets, Sveltos creates them in the management cluster. By default they are in the namespace Sveltos is deployed in (`projectsveltos` unless Sveltos is deployed elsewhere). The `EventTrigger` creates a `ClusterProfile` that references them. Sveltos reads them acting as the tenant admin, so the tenant admin needs `get`, `list` and `watch` on ConfigMaps in that namespace.

To avoid giving the tenant admin any permission in the Sveltos namespace, set `spec.instantiatedResourceNamespace` on the `EventTrigger` (it can be a template, for instance `{{ .Cluster.metadata.namespace }}`). Sveltos then creates the resources in that namespace, acting as the tenant admin, which needs `get`, `create` and `patch` on ConfigMaps/Secrets there. See [Generators](./generators.md#namespace-of-the-generated-resource).

Sveltos recommends using the below Kyverno ClusterPolicy, which will ensure adding the label defined to each `EventSource` during creation time.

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
          Adds projectsveltos.io/admin-name label on each EventSource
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
              - EventSource
              - EventTrigger
        mutate:
          patchStrategicMerge:
            metadata:
              labels:
                +(projectsveltos.io/serviceaccount-name): '{{serviceAccountName}}'
                +(projectsveltos.io/serviceaccount-namespace): '{{serviceAccountNamespace}}'
        name: add-labels
      validationFailureAction: enforce
    ```



[^1]: EventTrigger can also reference a [_ClusterSet_](../features/set.md) to select one or more managed clusters.

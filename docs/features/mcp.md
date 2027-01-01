---
title: Sveltos MCP Server - A Management Tool
description: The Sveltos Management Cluster Protocol (MCP) Server connects AI tools to your Sveltos-managed Kubernetes environment, enabling natural language analysis and automation for multi-cluster management.
tags:
    - MCP
    - Kubernetes
    - multi-cluster management
    - AI
    - automation
    - SRE
authors:
    - Gianluca Mardente
    - Eleni Grosdouli
---

# Sveltos MCP Server :material-crown:{ title="Enterprise" }

!!!video
    To learn more about the Sveltos MCP Server, check out the [Video](../assets/dashboard_mcp.mov)! 😊

Sveltos has an integrated Model Context Protocol (MCP) server that connects AI assistants and chatbots to the Sveltos management cluster. It provides a **structured**, **programmatic** interface that allows AI agents to interact with Sveltos using natural language. This enables powerful features such as automated troubleshooting, real-time cluster analysis, and streamlined operational tasks across all the clusters Sveltos manages.

!!!info "Enterprise Feature"
    You can test the **Sveltos MCP Server** directly from the Sveltos dashboard to verify your Sveltos installation and diagnose failures on a given cluster. To integrate the Sveltos MCP Server with AI Site Reliability Engineering (SRE) tools, contact us at [`support@projectsveltos.io`](mailto:support@projectsveltos.io) to discuss licensing options.

## How does it work?

The Sveltos MCP Server acts as a communication layer between AI agents and the Sveltos-managed infrastructure. Instead of an AI directly executing _kubectl_ commands on individual clusters, it sends requests to the MCP Server using the [MCP](https://modelcontextprotocol.io/docs/getting-started/intro). The server then translates these high-level requests into specific Sveltos tool calls.

The described process is not a simple command translation; it involves performing comprehensive checks on cluster statuses, the state of the Sveltos deployments, and the state of the Sveltos Custom Resources. Additionally, the server correlates the state of different resources that are tied to each other, providing a holistic view of the system's health. By consolidating these checks, the MCP Server provides a **single**, **unified** result to the AI, which can then present the findings to a user in a clear, conversational format.

This abstraction allows AI to perform complex operations, such as diagnosing deployment failures or comparing cluster configurations, with a single, high-level instruction, making Sveltos a powerful tool for automated, multi-cluster management.

## Key Capabilities

The Sveltos MCP Server empowers AI with the ability to:

- **Verify Installation Health**: The AI can instantly check the health of all Sveltos components on the management cluster and confirm that agents are correctly deployed — either in each managed cluster or running centrally in the management cluster in agentless mode. This is the best starting point when something looks wrong.

- **Analyze Cluster State**: The AI can read the operational status of all Sveltos-managed clusters, including the health of Sveltos agents and the state of deployed resources. It can list every managed cluster, filter by label selector (e.g. `env=production`), and get a single source of truth for your entire fleet.

- **Inspect Deployed Resources**: The AI can list all Kubernetes resources and Helm charts that Sveltos has successfully deployed on a given cluster, or instantly surface all deployment failures without having to inspect individual profiles one by one.

- **Automate Troubleshooting**: When a user reports an issue, the AI can use the MCP Server's tools to perform diagnostic checks automatically. For example, it can call the `analyze_profile_deployment` tool to investigate a deployment failure, identify the specific error, and provide a resolution plan. It can also list every ClusterProfile and Profile targeting a cluster with per-feature status (Helm, Resources, Kustomize) and pending dependencies.

- **Diagnose in One Call**: Instead of running the troubleshooting steps one after the other, the AI can call `diagnose_cluster` or `diagnose_profile`. `diagnose_cluster` checks that the cluster is ready and not paused, the Sveltos agents, every feature of every profile that is not yet Provisioned (with the message recorded in the status), the resources the profiles reference, the pending updates and, when they apply, pull mode and configuration drift. `diagnose_profile` checks a profile on all the clusters it matches and groups the clusters that fail the same way, so a failure on 200 clusters is one finding with a count and a few examples. Both return the findings, most severe first, each naming the tool that goes deeper, and a summary of what is healthy.

- **Read What Sveltos Reported**: When the status of a resource has no explanation, the AI can call `list_sveltos_events` to get the Kubernetes events Sveltos components recorded: failed feature deployments, failed health check notifications, failed event triggers, classifier failures and conflicts, clusters that became unreachable or recovered, and the stages of a ClusterPromotion. Identical events are grouped with a count, and the AI can limit the result to one object. Kubernetes keeps events for about one hour, so the tool reports recent failures only.

- **Deep-Dive into Helm and Kustomize**: The AI can retrieve detailed information about a specific Helm release — combining Sveltos metadata with the actual Helm state from the workload cluster (deployed, failed, pending-upgrade, user values) — or verify that every Flux source (GitRepository, OCIRepository, Bucket) and plain source (ConfigMap, Secret) referenced by Kustomize profiles exists and is ready. It can also list the Helm releases Sveltos manages on a cluster that have a newer version, or a newer patch, published upstream.

- **Trace Profile Dependencies**: The AI can walk the full `DependsOn` chain of a profile on a cluster and identify the root-cause node when a profile is stalled because a dependency is not yet provisioned.

- **Analyze Pull Mode Deployments**: For a cluster in [pull mode](../register/register_cluster_pull_mode.md) the management cluster does not connect to the managed cluster, so a deployment that does not complete has causes that do not show up as in push mode. The AI can check the heartbeat of the `sveltos-applier` and the failure it reported, and each ConfigurationGroup: still being prepared, not yet processed by the applier, or failed with a message. It can also tell which Helm releases the applier is asked to apply and which it skips because they did not change. It only reads the management cluster.

- **Report Configuration Drift**: The AI can answer which resources drifted, when, and whether Sveltos already corrected the drift, for a cluster, a profile or both. For a profile without a record it says why: drift detection is not enabled, or nothing drifted. See [Configuration Drift](configuration_drift.md#which-resources-drifted).

- **Explain Differences Between Clusters**: The `compare_managed_clusters` tool answers "why does cluster A differ from cluster B". It reports the cluster labels, Kubernetes version and mode (push or pull) that differ; the profiles deployed on only one cluster, with the reason the other cluster does not match; the profiles on both clusters with a different status or spec; the Helm releases that differ (chart version, values, status); the resources deployed on only one cluster or by a different profile; and the ConfigMaps and Secrets a profile references whose content differs (a line diff for a ConfigMap, only the names of the differing keys for a Secret, never the values). It reads only data of the management cluster, so it works the same for clusters in push and pull mode, and the content of referenced objects is read with the permissions of the user asking.

    Profiles are compared by their spec and the objects they reference, not by what templates produce. A profile with the same inputs that uses templates (a ConfigMap, Secret or Flux source with the `projectsveltos.io/template` annotation, a remote URL treated as a template, or templated kustomization values or paths) is reported as `SameInputs`, not as identical: templates are instantiated separately for each cluster, so what was deployed on each cluster might be different. For content fetched from a remote URL Sveltos records only a hash, and for a Flux source only a hash of its revision and annotations, so a difference there cannot be shown. When the hash of a feature was computed by a different version of Sveltos on each cluster, the profile is reported as `NotComparable` and its hashes are not compared. The objects a profile's templates read (`templateResourceRefs`) are reported with the profile.

- **Streamline Operations**: The server's tools enable AI to handle routine operational tasks, such as listing profiles whose updates are currently queued (and whether the hold is due to a suspended cluster or a `MaxUpdate` throttle), or previewing the changes that DryRun-mode profiles would apply before committing to live deployment. This frees up human operators to focus on more complex tasks.

- **Trace Event-Driven Deployments**: The AI can follow an event-driven deployment end-to-end — from EventSource detection on the managed cluster, through EventTrigger evaluation, to the creation and deployment of the resulting dynamic ClusterProfile — and identify exactly where the chain breaks, including surfacing the specific error when event-manager fails to instantiate a ClusterProfile from an EventReport, instead of leaving the user to infer it from a missing profile. It can also list all ClusterProfiles dynamically created by EventTriggers and map each back to its originating event.

- **Trace Classifier Pipelines**: The AI can trace either a `Classifier` or a `ManagementClusterClassifier` instance against a specific cluster by name alone, without needing to know which kind it is. For a `Classifier`, it reports whether the cluster currently matches, the agent report delivery phase, deployment status, and label ownership/conflicts. For a `ManagementClusterClassifier` (which evaluates resources on the management cluster itself rather than deploying anything to managed clusters), it reports cluster match, any reconcile failure (invalid Lua, resource collection errors), and the same label ownership/conflict detail. A separate fleet-wide tool lists every label currently being managed by any `Classifier` or `ManagementClusterClassifier` across all, or a filtered subset of, managed clusters, along with which instance owns each label and where two instances are conflicting over the same key, mirroring `sveltosctl show classifier-labels`.

- **Monitor Health Checks**: The AI can trace the full health-check pipeline for a cluster: validating that ClusterHealthCheck selectors match, confirming HealthCheck resource distribution, inspecting HealthCheckReports for resource-level results (Healthy, Degraded, Progressing), and reporting notification delivery status.

- **Manage Progressive Delivery**: The AI can list all ClusterPromotion pipelines with their current stage and whether any pipeline is blocked waiting for manual approval. It can also provide a detailed per-stage breakdown of a single pipeline — selector, trigger type, approval state, timing configuration, and runtime status — so it can explain exactly what is blocking a promotion.

## Available Tools

The AI picks the tool by the question being asked.

| Tool | Use it to |
|---|---|
| `installation_status` | Verify the health of the Sveltos components in the management cluster and of the Sveltos agents in the managed clusters. |
| `list_managed_clusters` | List the managed clusters with their readiness, whether they are paused or in pull mode, and the health of their agents. |
| `list_clusters_by_selector` | List the managed clusters that match a label selector. |
| `compare_managed_clusters` | Explain how two clusters differ: cluster facts, profiles on one cluster only (with the reason), Helm releases, resources and the referenced ConfigMaps and Secrets that differ. |
| `diagnose_cluster` | Check a cluster in one call and get the findings, most severe first. |
| `diagnose_profile` | Check a ClusterProfile or Profile on all the clusters it matches in one call. |
| `list_deployed_resources` | List the Kubernetes resources and Helm charts Sveltos deployed on a cluster. |
| `list_profiles_for_cluster` | List every ClusterProfile and Profile targeting a cluster, with the status of each feature and the pending dependencies. |
| `list_deployement_errors` | List what failed to deploy on a cluster. |
| `get_helm_release_details` | Get the details of one Helm release, combining the Sveltos data with the Helm state in the managed cluster. |
| `list_outdated_helm_charts` | List the Helm releases on a cluster that have a newer version published upstream. |
| `list_configuration_drift` | Get the configuration drift history recorded for a cluster, a profile or both: which resources drifted and when. |
| `get_cluster_health` | List the resources that [health monitoring](health_monitoring.md) reports as not healthy on a cluster, with the profile that owns each of them. |
| `list_sveltos_events` | List the Kubernetes events Sveltos recorded, such as failed deployments, failed notifications and unreachable clusters, grouped with a count. |
| `analyze_profile_deployment` | Analyze the deployment of a profile on a cluster. |
| `analyze_profile_cluster_match` | Explain why a cluster does or does not match a profile. |
| `analyze_profile_dependencies` | Trace the `DependsOn` chain of a profile and find the profile that blocks it. |
| `list_pending_profiles_for_cluster` | List the profiles whose update to a cluster is pending, because the cluster is suspended or because of a `MaxUpdate` throttle. |
| `analyze_kustomize_deployment` | Check that the sources referenced by Kustomize profiles exist and are ready. |
| `list_dryrun_changes_for_cluster` | Preview what profiles in DryRun mode would change. |
| `analyze_pull_mode_deployment` | Find out why a deployment to a cluster in pull mode does not complete. |
| `analyze_event_deployment_pipeline` | Trace an event-driven deployment from the EventSource to the deployed resources. |
| `list_triggered_profiles` | List the ClusterProfiles created by EventTriggers. |
| `analyze_healthcheck_pipeline` | Trace the health check pipeline of a cluster, up to the notifications. |
| `analyze_classifier_pipeline` | Find out why a cluster is not labeled as a Classifier or ManagementClusterClassifier expects. |
| `list_classifier_managed_labels` | List the labels managed by classifiers across the clusters, and the conflicts. |
| `list_cluster_promotions` | List the ClusterPromotion pipelines, and the ones that failed or wait for approval. |
| `analyze_cluster_promotion` | Analyze one ClusterPromotion pipeline stage by stage. |

## Integrated Dashboard Functionality

The [Sveltos dashboard](../getting_started/optional/dashboard.md) is designed to enhance users' troubleshooting experience by integrating a built-in Sveltos MCP client. The client connects directly to the Sveltos MCP server, providing powerful diagnostic capabilities right from the user interface.

The integrated client can:

- **Debug Sveltos Installation**: Instantly verify the health of the Sveltos installation on the **management** cluster. The client talks to the server, which runs comprehensive checks to ensure all Sveltos components are running correctly. It also verifies and checks the status of the Sveltos agents deployed across all the managed clusters. This ensures that every cluster is properly configured and communicating with the management cluster.

- **Diagnose Deployment Issues**: The dashboard can be used to pinpoint deployment problems on any Sveltos **managed** cluster. The MCP client sends a request to the server, which analyzes the state of Sveltos' resources and deployments, and returns a detailed report on any failures or inconsistencies.

[🎥 Dashboard MCP Video](../assets/dashboard_mcp.mov)

The seamless integration transforms the dashboard from a simple monitoring tool into a **proactive**, **powerful** debugging console, leveraging the full capabilities of the Sveltos MCP server to simplify multi-cluster management.

## Kubernetes Deployment Details

The Sveltos MCP Server is deployed in the _projectsveltos_ namespace.

- Deployment: _mcp-server_
- Service: _mcp-server_

The service type is _ClusterIP_, which means it is only accessible from within the cluster. If you need to expose the Sveltos MCP Server to external clients, you'll need to change the service type from ClusterIP to a different type, such as LoadBalancer or NodePort.

## Multi-Tenancy: Running Tools with the Caller's Permissions

By default every tool queries the Kubernetes API server with the ServiceAccount of the _mcp-server_ pod. A caller can then see everything that ServiceAccount can see, which is not what you want when several tenants share the management cluster.

Start the server with the `--use-bearer-token` argument to run the tools with the permissions of the caller instead. Every MCP request, including `initialize`, must then carry the caller's Kubernetes bearer token (ServiceAccount or OIDC):

```
-H "Authorization: Bearer <token>"
```

Without the argument the `Authorization` header is ignored and nothing changes.

| Argument | Default | Description |
|---|---|---|
| `--use-bearer-token` | `false` | Run the tools with the permissions of the caller's bearer token. |
| `--oidc-proxy-host` | | Host (`scheme://host:port`) of an authenticating proxy such as `kube-oidc-proxy` in front of the API server. The caller's token is sent there. Ignored unless `--use-bearer-token` is set. |
| `--oidc-proxy-ca-file` | | PEM CA bundle used to verify the proxy certificate. If empty, the system trust store is used. |
| `--oidc-proxy-api-server-host` | | Host header sent to the proxy (hostname or `hostname:port` of the API server), for load balancers that reject a foreign Host. |

### Setting the Arguments with the Helm Chart

With the Helm chart, pass the arguments in `mcpServer.controller.extraArgs`. Each key becomes `--<key>=<value>`:

```yaml
mcpServer:
  controller:
    extraArgs:
      use-bearer-token: true
      oidc-proxy-host: https://kube-oidc-proxy.example.com:443
      oidc-proxy-ca-file: /etc/oidc-proxy/ca.crt
      oidc-proxy-api-server-host: kubernetes.default.svc
    extraVolumes:
      - name: oidc-proxy-ca
        mountPath: /etc/oidc-proxy
        secret:
          secretName: oidc-proxy-ca
```

Only `use-bearer-token` is needed for ServiceAccount tokens. The `oidc-proxy-*` keys are for OIDC tokens sent through an authenticating proxy.

`oidc-proxy-ca-file` is a path inside the container. Create the Secret with the CA bundle in the namespace Sveltos is installed in and mount it with `extraVolumes`. Every entry needs a `mountPath` and either a `secret` or a `configMap` source.

Add these values to your values file and upgrade the release:

```bash
helm upgrade projectsveltos projectsveltos/projectsveltos -n projectsveltos -f values.yaml
```

When Sveltos is deployed from the manifest, add the same arguments to the _mcp-server_ Deployment instead.

When `--use-bearer-token` is set:

- A request without a token, or with a token the API server does not accept, gets `401`. The token is validated with a `SelfSubjectReview`, which needs Kubernetes 1.28 or later.
- Kubernetes RBAC decides what a caller sees: only what it could get with `kubectl`. A tool that needs something the caller cannot read reports the `forbidden` error.
- A session belongs to the user who created it. Another user presenting the same `Mcp-Session-Id` gets `403`.
- The license check does not use the caller's permissions, because the license Secret is not tenant data.

### What a Caller Sees of a Cluster

Tools that list clusters show only the clusters the caller can see. A caller who cannot list the clusters of all namespaces gets the clusters of the namespaces it can read.

A caller who can get a cluster (a SveltosCluster or a CAPI Cluster) sees everything Sveltos knows about that cluster: the deployments of the profiles targeting it, its configuration, reports and the ClusterProfiles an EventTrigger generated for it. This is the same rule the Sveltos dashboard applies. RBAC cannot express it, because a ClusterSummary has a generated name and the same kind describes the deployments of ClusterProfiles and Profiles. So this data is read with the _mcp-server_ ServiceAccount, only after the caller got the cluster with its own token, and limited to the namespace and labels of that cluster.

For the same reason, tools that look at a managed cluster read its kubeconfig Secret with the _mcp-server_ ServiceAccount. The caller needs to be able to get the cluster, not the Secret.

Some data stays on the caller's token: the definitions of Profiles, ClusterProfiles, EventTriggers and Classifiers. A caller who cannot read a Classifier or a ManagementClusterClassifier does not see its rows in `list_classifier_managed_labels`, and the tool says how many were left out.

The Sveltos installation checks (Sveltos Deployments, agent settings and groups) and the CAPI check use the _mcp-server_ ServiceAccount as well, because they do not describe tenant data. What they report about agents is limited to the clusters the caller can see.

### Trying It

Create a token for a ServiceAccount and add the header to each request:

```bash
TOKEN=$(kubectl create token <serviceaccount> -n <namespace>)

curl -X POST http://localhost:9000/mcp/ \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -H "MCP-Protocol-Version: 2025-06-18" \
  -H "Accept: application/json, text/event-stream" \
  -H "Mcp-Session-Id: <session id>" \
  -d '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_managed_clusters","arguments":{"name": ""}}}'
```

!!!warning
    The token travels in clear text from the client to the _mcp-server_ unless TLS terminates in front of it. Expose the service only over TLS when you use a bearer token.

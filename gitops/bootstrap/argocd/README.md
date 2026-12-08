# Argo CD Bootstrap

## Purpose

Argo CD is the GitOps controller for the Kubernetes SRE
platform. Helm bootstraps the controller; subsequent
workloads are declared in Git and reconciled by Argo CD.

This separates infrastructure bootstrap from application
deployment and reduces manual workload management.

The implementation follows production-oriented GitOps
practices within a cost-optimized, non-HA laboratory
environment.

## Deployment Profile

| Item | Configuration |
|---|---|
| Helm CLI | v4.3.2 |
| Helm chart | argo/argo-cd |
| Chart version | 10.20.4 |
| Argo CD server and CLI | v3.6.4 |
| Namespace | argocd |
| Helm release | argocd |
| Topology | Non-HA |
| Access | Private NodePort through management NGINX |
| HTTPS NodePort | 30443 |
| HTTP NodePort | 30080 |
| External application path | /argo/ |
| Authentication | Local administrator |
| Dex | Disabled |
| Redis HA | Disabled |
| Notifications controller | Disabled |
| Git reconciliation interval | 30 seconds |
| Reconciliation jitter | 10 seconds |
| Prometheus integration | Enabled |
| Metrics scrape interval | 30 seconds |

Versions are pinned for reproducibility rather than
presented as the latest available or free of vulnerabilities.

The HTTP NodePort is not intended for public access.

## Architecture

```mermaid
flowchart TD
    User[Administrator] -->|HTTPS 443| Gateway[NGINX Management Gateway]
    Gateway -->|Verified HTTPS 30443| Server[Argo CD API Server]

    Git[GitHub Repository] --> Repo[Repository Server]
    Repo --> Controller[Application Controller]

    Server --> Controller
    Controller --> API[Kubernetes API]
    API --> Workloads[Managed Workloads]

    AppSet[ApplicationSet Controller] --> API

    Server --> Redis
    Repo --> Redis
    Controller --> Redis

    Prometheus --> Controller
    Prometheus --> Server
    Prometheus --> Repo
    Prometheus --> AppSet

    Grafana --> Prometheus
```

### Component Responsibilities

| Component | Responsibility |
|---|---|
| API Server | User interface and CLI API |
| Application Controller | Desired-state comparison and reconciliation |
| Repository Server | Source retrieval and manifest generation |
| ApplicationSet Controller | Automated Application generation |
| Redis | Caching |
| Prometheus | Argo CD metrics collection |
| Grafana | GitOps metrics visualization |

The built-in Redis instance is non-HA.

No Kubernetes ingress controller or external Kubernetes
load balancer is required for this lab.

## Prerequisites

- Healthy Kubernetes cluster.
- Working management-node kubeconfig.
- Helm installed on the management node.
- Outbound connectivity to Helm repositories,
  container registries and GitHub.
- Private connectivity to the Kubernetes API and
  Argo CD HTTPS NodePort.
- Repository checkout on the management node.

Repository location:

```text
~/project/kubernetes-sre-platform
```

Run the following checks from the repository root:

```bash
kubectl get nodes
kubectl get --raw='/readyz'
helm version
```

## Installation and Upgrades

The adjacent values.yaml is the canonical Argo CD
bootstrap configuration.

Credentials must not be stored in this file.

Add the Helm repository:

```bash
helm repo add argo https://argoproj.github.io/argo-helm

helm repo update

helm show chart argo/argo-cd --version 10.20.4
```

### Bootstrap Dependency

The final Argo CD configuration includes ServiceMonitors
for Prometheus integration.

On a fresh cluster, Argo CD is bootstrapped before the
monitoring stack is deployed.

The Prometheus Operator ServiceMonitor CRD is therefore
not initially available.

The Helm chart conditionally renders ServiceMonitors
according to the available Kubernetes API capabilities.

After deploying the monitoring stack and its CRDs,
reapply the Argo CD Helm configuration to create the
metrics ServiceMonitors.

The complete fresh-cluster bootstrap sequence using
the final configuration has not been independently
validated.

### Helm Template Validation

```bash
helm template argocd argo/argo-cd \
  --version 10.20.4 \
  --namespace argocd \
  --values gitops/bootstrap/argocd/values.yaml
```

Review the generated resources before deployment.

Rendered Secret manifests must be treated as sensitive.
Do not commit rendered manifests containing credentials.

### Installation or Upgrade

```bash
helm upgrade --install argocd argo/argo-cd \
  --version 10.20.4 \
  --namespace argocd \
  --create-namespace \
  --values gitops/bootstrap/argocd/values.yaml \
  --wait \
  --timeout 5m
```

The original installation was performed incrementally,
followed by Helm upgrades to configure private NodePort
access, HTTPS routing, accelerated reconciliation
and monitoring integration.

The combined installation command represents the intended
repeatable bootstrap procedure rather than a fully
validated fresh-cluster rebuild.

## Resource Management

Explicit CPU and memory allocations are configured
for the available EC2 capacity.

| Component | CPU Request | CPU Limit | Memory Request | Memory Limit |
|---|---:|---:|---:|---:|
| Application Controller | 250m | 1000m | 256Mi | 768Mi |
| API Server | 100m | 500m | 128Mi | 256Mi |
| Repository Server | 100m | 1000m | 128Mi | 512Mi |
| ApplicationSet Controller | 50m | 250m | 64Mi | 256Mi |
| Redis | 50m | 250m | 64Mi | 256Mi |
| Redis Secret Initialization | 50m | 100m | 32Mi | 64Mi |

### Steady-State Resource Budget

The five primary running containers have the following
combined configured resource allocations:

| Resource | Requests | Limits |
|---|---:|---:|
| CPU | 550m | 3000m |
| Memory | 640Mi | 1920Mi |

These totals represent configured allocations, not
measurements of actual resource consumption.

Initialization Jobs and additional containers are excluded.

Dex, Redis HA and the notifications controller are
disabled to reduce the platform footprint.

## HTTPS Gateway Integration

Argo CD is exposed through the management-node
NGINX reverse proxy.

The external access URL follows this format:

```text
https://<management-public-ip>/argo/
```

The relevant Helm configuration includes:

```yaml
configs:
  cm:
    url: "https://<management-public-ip>/argo"

  params:
    server.insecure: false
    server.rootpath: "/argo"
    server.basehref: "/argo"
```

The placeholder above is illustrative. The deployed
values file must contain the actual current gateway IP
or hostname.

The NGINX configuration is maintained in:

```text
infrastructure/nginx/argocd.conf
```

NGINX preserves the application subpath when forwarding
requests to the Kubernetes NodePort.

Both worker nodes serve as upstream endpoints.

### Security Controls

- Restricted AWS security group access.
- Private Kubernetes NodePort connectivity.
- HTTPS frontend encryption.
- HTTPS backend encryption for Argo CD.
- Backend certificate verification.
- Native Argo CD authentication.
- Credentials excluded from Git.

The management gateway currently uses a self-signed
frontend TLS certificate.

The certificate must be trusted before entering
administrator credentials.

NGINX backend TLS verification remains enabled.

## Git Reconciliation Configuration

Argo CD periodically checks the Git repository for
desired-state changes.

The reconciliation interval was reduced to improve
responsiveness during the laboratory implementation.

```yaml
configs:
  cm:
    timeout.reconciliation: "30s"
    timeout.reconciliation.jitter: "10s"
```

### Reconciliation Behavior

| Parameter | Value |
|---|---|
| Base reconciliation interval | 30 seconds |
| Additional jitter | Up to 10 seconds |
| GitHub webhooks | Not configured |
| Synchronization mechanism | Outbound Git polling |

The configured interval does not guarantee that an entire
application deployment will finish within 30–40 seconds.

Deployment duration also depends on manifest generation,
controller processing, resource creation and application
readiness.

GitHub webhooks were intentionally not configured.

Outbound polling allows the management gateway to retain
restricted inbound access without accepting public
GitHub webhook requests.

### Validate Reconciliation Settings

```bash
kubectl get configmap argocd-cm -n argocd \
  -o yaml | grep -E 'timeout.reconciliation'
```

Inspect the application controller environment:

```bash
kubectl get statefulset argocd-application-controller \
  -n argocd -o json \
  | jq '.spec.template.spec.containers[]
    | .env[]?
    | select(.name | contains("RECONCILIATION"))'
```

The updated reconciliation configuration was validated
during implementation.

Subsequent Git changes were automatically detected and
deployed without requiring manual synchronization.

Exact reconciliation latency was not benchmarked.

## Installation Validation

```bash
helm list -n argocd

kubectl get pods,svc -n argocd

kubectl rollout status deployment/argocd-server \
  -n argocd
```

Verify the server configuration:

```bash
kubectl get configmap argocd-cmd-params-cm \
  -n argocd -o yaml \
  | grep -E 'server.rootpath|server.basehref|server.insecure'
```

Expected values:

```text
server.rootpath: /argo
server.basehref: /argo
server.insecure: false
```

The initial installation demonstrated five ready
running Argo CD Pods and a completed Redis Secret
initialization Job.

Both worker HTTPS NodePorts were tested successfully.

### Gateway Validation

Execute on the management node after setting PUBLIC_IP
to the current public IPv4 address:

```bash
PUBLIC_IP="<current-management-public-ip>"

curl -sS -o /dev/null \
  -w "HTTP Status: %{http_code}\n" \
  --cacert /etc/nginx/certs/platform.crt \
  --resolve "${PUBLIC_IP}:443:127.0.0.1" \
  "https://${PUBLIC_IP}/argo/"
```

Expected response:

```text
HTTP Status: 200
```

Successful HTTP 200 responses were observed during
implementation and subsequent EC2 recovery testing.

This validates local gateway routing and certificate
verification, not public network reachability or
authenticated API operations.

## CLI and Administrator Security

The official Linux AMD64 Argo CD CLI v3.6.4 is
installed on the management node.

Installation location:

```text
/usr/local/bin/argocd
```

Validate the client version:

```bash
argocd version --client
```

The binary version was verified during implementation.

Release checksum verification was not recorded.

Production installation procedures should include
release integrity verification.

### Private CLI Connectivity

The public management IP connection from the management
node initially timed out.

A private endpoint was used instead.

A local hosts-file mapping was configured:

```text
10.11.48.155 argocd-server.argocd.svc.cluster.local
```

This is a laboratory workaround and not a highly
available CLI endpoint.

The exact cause of the public connection timeout
was not established.

### Backend Certificate Trust

The public Argo CD backend certificate is stored at:

```text
/etc/nginx/certs/argocd-backend.crt
```

The certificate contains the internal Argo CD service
hostname in its Subject Alternative Name.

The CLI initially reported an unknown certificate
authority.

An insecure authentication prompt was accepted during
the initial troubleshooting session.

This was a documented security exception, not the
recommended operating procedure.

### Recommended CLI Trust Configuration

```bash
sudo cp /etc/nginx/certs/argocd-backend.crt \
  /usr/local/share/ca-certificates/argocd-backend.crt

sudo update-ca-certificates
```

Authenticate through the private endpoint:

```bash
argocd login argocd-server.argocd.svc.cluster.local:30443 \
  --username admin \
  --grpc-web \
  --grpc-web-root-path /argo \
  --insecure=false
```

Completion of warning-free CLI authentication was
not independently confirmed.

If certificate warnings occur, investigate certificate
identity and trust configuration before continuing.

Do not enter new credentials over an unverified
connection.

A replaced self-signed certificate must be updated
in the relevant trust configuration.

### Administrator Password Rotation

The administrator password was rotated interactively:

```bash
argocd account update-password
```

The command reported a successful password update.

The password itself is not maintained in Git or
Helm values.

Argo CD stores the administrator password hash in
its Kubernetes Secret.

The CLI also stores authentication tokens locally.

Never commit:

- Administrator passwords.
- Authentication tokens.
- Kubernetes Secret exports.
- Private TLS keys.
- Administrative kubeconfig files.

After confirming warning-free authentication with
the rotated password, remove the initial administrator
Secret if it remains present:

```bash
kubectl delete secret argocd-initial-admin-secret \
  -n argocd --ignore-not-found
```

Deletion of the initial administrator Secret was
not explicitly confirmed during implementation.

For production, prefer trusted certificates, SSO
and scoped RBAC.

Disable the built-in administrator only after an
alternative administrative access mechanism has
been validated.

## GitOps Operating Model

Application declarations are maintained under:

```text
gitops/applications/
```

Workload configuration is maintained under:

```text
gitops/workloads/
```

The GitHub repository is the source of truth for
Argo CD-managed workloads.

### Automated Synchronization

The monitoring Application uses:

```yaml
syncPolicy:
  automated:
    prune: true
    selfHeal: true
  syncOptions:
    - CreateNamespace=true
    - ServerSideApply=true
```

| Capability | Purpose |
|---|---|
| Automated sync | Apply desired Git changes |
| Self-healing | Correct live-state configuration drift |
| Pruning | Remove resources deleted from desired state |
| Namespace creation | Create the destination namespace |
| Server-side apply | Apply resources using Kubernetes field management |

The original demonstration workload was registered
through kubectl.

Argo CD subsequently created and reconciled the
application resources.

This represents one-time Application registration
rather than an app-of-apps deployment.

### Monitoring Application

The active monitoring Application is maintained at:

```text
gitops/applications/monitoring.yaml
```

It uses a multi-source configuration:

- Prometheus Community Helm repository.
- Pinned kube-prometheus-stack chart version 94.5.0.
- Project GitHub repository for custom Helm values.

The monitoring workload is deployed and reconciled
by Argo CD.

Argo CD itself remains bootstrapped and upgraded
through Helm.

These are deliberately separate deployment lifecycles.

## Validated GitOps Lifecycle

An NGINX demonstration application was deployed
to validate the GitOps operating model.

| Test | Observed Result |
|---|---|
| Initial deployment | Synced and Healthy, two ready replicas |
| Manual replica drift | Returned to two replicas after attempted scaling to four |
| Git-based scaling | Automatically reconciled from two to three replicas |
| Pruning | Service removed from Git and automatically deleted |
| Git revert | Service restored, as confirmed by operator |
| Teardown | Application and dedicated namespace removed |

The intermediate four-replica state was not captured
during the manual drift experiment.

The demonstration application has since been removed.

Git history retains its manifests and implementation
commits.

The demonstration used the default AppProject.
Production applications should use scoped AppProjects
with explicit repository and destination permissions.

### Reconciliation Boundaries

Not every Kubernetes resource associated with an
Argo CD-managed application is directly managed
by Argo CD.

| Resource | Responsible Controller |
|---|---|
| Git-declared Service | Argo CD |
| Deployment Pods | Kubernetes workload controllers |
| StatefulSet Pods | Kubernetes StatefulSet controller |
| Operator-generated monitoring Services | Prometheus Operator |

Operator reconciliation and Kubernetes workload
reconciliation are distinct from GitOps self-healing.

Application sync status and application health status
are also separate concepts.

An application can be Synced while still Progressing
or otherwise unhealthy.

## Prometheus Metrics Integration

Argo CD metrics are collected by the existing
Prometheus monitoring deployment.

No separate Prometheus instance is required.

Four Argo CD components are monitored using dedicated
metrics Services and ServiceMonitors.

### Metrics Endpoints

| Component | Metrics Service | Port |
|---|---|---:|
| Application Controller | argocd-application-controller-metrics | 8082 |
| API Server | argocd-server-metrics | 8083 |
| Repository Server | argocd-repo-server-metrics | 8084 |
| ApplicationSet Controller | argocd-applicationset-controller-metrics | 8080 |

All four metrics Services use the internal
ClusterIP service type.

No additional public NodePorts or AWS security
group rules were required.

Redis metrics were intentionally excluded to avoid
deploying an additional exporter container.

### Helm Configuration

Metrics and ServiceMonitor settings are enabled
for the four selected components.

The following structure is applied under controller,
server, repoServer and applicationSet:

```yaml
metrics:
  enabled: true

  serviceMonitor:
    enabled: true
    interval: 30s
```

The complete configuration is maintained in the
adjacent values.yaml.

Existing CPU and memory allocations were preserved.

### ServiceMonitor Template Validation

Local Helm rendering initially generated the metrics
Services without generating ServiceMonitor resources.

This occurred because the chart conditionally renders
ServiceMonitors based on available API capabilities.

The local template command was corrected by explicitly
providing the monitoring API version.

```bash
helm template argocd argo/argo-cd \
  --version 10.20.4 \
  --namespace argocd \
  --values gitops/bootstrap/argocd/values.yaml \
  --api-versions monitoring.coreos.com/v1 \
  | awk '
      /^---$/ {kind=""}
      /^kind: / {kind=$2}
      /^  name: / && kind=="ServiceMonitor" {
        print kind, $2
        kind=""
      }
    '
```

The expected ServiceMonitors are:

```text
ServiceMonitor argocd-application-controller
ServiceMonitor argocd-applicationset-controller
ServiceMonitor argocd-repo-server
ServiceMonitor argocd-server
```

Supplying the API capability during local rendering
does not install the corresponding CRD.

Verify that the CRD exists before attempting to
deploy ServiceMonitor resources.

```bash
kubectl get crd servicemonitors.monitoring.coreos.com
```

### Metrics Deployment Validation

```bash
kubectl get pods -n argocd

kubectl get svc -n argocd

kubectl get servicemonitors -n argocd
```

All four metrics Services and ServiceMonitors were
successfully deployed.

No additional exporter Pods were required.

### Prometheus Discovery

The monitoring Prometheus instance uses unrestricted
ServiceMonitor label and namespace selectors.

```yaml
serviceMonitorSelector: {}
serviceMonitorNamespaceSelector: {}
```

This allows discovery of the Argo CD ServiceMonitors
from the argocd namespace.

This broad discovery configuration is suitable for
the controlled lab environment.

Production and multi-tenant environments should
consider more restrictive discovery policies.

Verify the active selectors:

```bash
kubectl get prometheus -n monitoring -o json \
  | jq '.items[] | {
      serviceMonitorSelector: .spec.serviceMonitorSelector,
      serviceMonitorNamespaceSelector: .spec.serviceMonitorNamespaceSelector
    }'
```

### Prometheus Scrape Validation

```bash
kubectl get --raw \
  '/api/v1/namespaces/monitoring/services/http:monitoring-kube-prometheus-prometheus:9090/proxy/prometheus/api/v1/targets' \
  | jq '{
      total: (.data.activeTargets | length),
      up: ([.data.activeTargets[] |
        select(.health == "up")] | length),
      argocd: [
        .data.activeTargets[]
        | select(.scrapePool | contains("argocd"))
        | {scrapePool, health, lastError}
      ]
    }'
```

Recorded validation results:

| Metric | Result |
|---|---|
| Existing monitoring targets | 28 |
| Additional Argo CD targets | 4 |
| Total scrape targets | 32 |
| Healthy scrape targets | 32 |
| Failed scrape targets | 0 |

All four Argo CD metrics endpoints reported an UP
state without scrape errors.

These results represent a recorded validation snapshot,
not a continuous availability guarantee.

## Argo CD Application Observability

Prometheus collects application information through
the Argo CD Application Controller metrics endpoint.

### Application Information

```promql
argocd_app_info
```

### Application Health and Synchronization

```promql
sum by (name, sync_status, health_status) (
  argocd_app_info
)
```

### Healthy and Synchronized Applications

```promql
argocd_app_info{
  sync_status="Synced",
  health_status="Healthy"
}
```

### OutOfSync Applications

```promql
argocd_app_info{sync_status="OutOfSync"}
```

### Degraded Applications

```promql
argocd_app_info{health_status="Degraded"}
```

The application information metric uses labels
to describe application state.

A metric value of 1 represents the presence of
the corresponding information series.

It does not independently mean that the application
is healthy.

Application health and synchronization must be
interpreted using the corresponding labels.

The monitoring Application was successfully queried
with Synced and Healthy status labels.

## Grafana Dashboard Integration

An Argo CD dashboard was imported into the existing
Grafana deployment.

| Parameter | Value |
|---|---|
| Dashboard name | ArgoCD Overview V3 |
| Grafana dashboard ID | 24192 |
| Data source | Prometheus |
| Dashboard schema | Grafana Dashboard V2 |

The dashboard was imported and confirmed to display
collected Argo CD metrics.

Its exported JSON is version-controlled at:

```text
gitops/workloads/monitoring/dashboards/argocd-overview.json
```

Dashboard restoration instructions are documented
in the monitoring README.

Grafana persistence is disabled, so manually imported
dashboards may disappear when the Grafana Pod
is recreated.

Automatic provisioning of the custom dashboard
has not been implemented.

The exported dashboard may retain default variable
selections from its original author's environment.

Select the local Prometheus data source and the
appropriate application filters after restoration.

For general observability, avoid filtering exclusively
for healthy and synchronized applications, as this
can hide degraded or OutOfSync applications.

## Troubleshooting

### New Git Commit Not Detected

```bash
git ls-remote origin refs/heads/main

kubectl get applications -n argocd
```

Inspect the monitoring Application:

```bash
kubectl get application monitoring -n argocd -o json \
  | jq '{
      revisions: .status.sync.revisions,
      sync: .status.sync.status,
      health: .status.health.status,
      reconciledAt: .status.reconciledAt,
      phase: .status.operationState.phase
    }'
```

The monitoring Application uses multiple sources,
so the revisions array contains both the Helm chart
revision and the Git repository revision.

A Synced status can refer to an older Git commit.

Compare the latest Git revision with the revision
evaluated by Argo CD.

Verify reconciliation configuration:

```bash
kubectl get configmap argocd-cm -n argocd \
  -o yaml | grep -E 'timeout.reconciliation'
```

If reconciliation remains stale, inspect controller
and repository server logs:

```bash
kubectl logs -n argocd \
  statefulset/argocd-application-controller \
  --since=10m
```

```bash
kubectl logs -n argocd \
  deployment/argocd-repo-server \
  --since=10m
```

Check outbound Git connectivity before forcing
synchronization or restarting components.

### Gateway or Certificate Failures

Separate the following diagnostic areas:

- Network reachability.
- TLS certificate identity and trust.
- HTTP routing.
- Application authentication.

Validate NGINX:

```bash
sudo nginx -t

sudo systemctl is-active nginx
```

Use the local HTTPS gateway test and verify both
worker NodePorts.

Do not treat successful insecure authentication
as proof of certificate trust.

### ServiceMonitors Missing During Rendering

Confirm the ServiceMonitor API capability is supplied
during local Helm rendering.

Confirm that the Prometheus Operator CRDs are
installed in the running cluster.

Inspect generated manifests before modifying the
Helm values.

### Metrics Endpoints Not Discovered

Check the following:

```bash
kubectl get servicemonitors -n argocd

kubectl get svc -n argocd
```

Verify Prometheus ServiceMonitor selectors.

Inspect the scrape target list using scrape pool
names to identify Argo CD targets.

Resource creation and scrape discovery occur
asynchronously.

Allow reconciliation before introducing speculative
configuration changes.

Further monitoring troubleshooting is documented
in the monitoring troubleshooting runbook.

## EC2 Stop/Start Recovery

The EC2 instances were stopped between development
sessions to reduce AWS compute costs.

Following startup, the Kubernetes cluster retained
its private node IP addresses.

The management node received a different public
IPv4 address.

This required updates to:

- NGINX gateway server name.
- Frontend TLS certificate.
- Argo CD external URL.
- Monitoring application external URLs.

The Argo CD Helm release was upgraded using the
updated external URL.

Kubernetes workloads recovered following startup.

Argo CD application health and HTTPS gateway
accessibility were subsequently validated.

The public IP replacement remains a manual
operational procedure.

Recovery following a planned EC2 shutdown does
not establish high availability or disaster
recovery guarantees.

## Maintenance and Security Practices

- Pin Helm chart versions explicitly.
- Review Git diffs before applying changes.
- Validate Helm template rendering.
- Keep bootstrap lifecycle separate from GitOps
  application lifecycle.
- Validate deployed resources after Helm upgrades.
- Verify application revision, health and sync status.
- Keep credentials and TLS private keys outside Git.
- Use Git history for application configuration recovery.
- Avoid unnecessary manual synchronization and restarts.
- Preserve restricted AWS security group rules.
- Document unverified assumptions and recovery limitations.

Helm release rollback is separate from application
rollback through Git.

Neither operation guarantees recovery of persistent
application data or custom resource definitions.

## Known Limitations

The current implementation includes the following
architectural trade-offs:

- Non-HA Argo CD deployment.
- Single-replica Redis instance.
- Single management gateway.
- Static private worker addresses in NGINX.
- Self-signed TLS certificates.
- Local administrator authentication.
- Highly privileged administrative kubeconfig.
- Broad Prometheus ServiceMonitor discovery.
- Manually maintained public IP configuration.
- No automatic provisioning of the custom Grafana dashboard.
- No external notification integration.

A complete fresh-cluster rebuild using the final
configuration has not been validated.

Controller failover, backup restoration and disaster
recovery timing have not been independently tested.

## Future Improvements

Potential production-oriented enhancements include:

- Highly available Argo CD deployments.
- Highly available Redis.
- Scoped AppProjects and application permissions.
- SSO and fine-grained RBAC.
- Stable DNS-based gateway access.
- Trusted certificate authority integration.
- External secret management.
- Declarative Grafana dashboard provisioning.
- Automated incident notification integration.
- Backup and disaster recovery validation.
- Automated infrastructure recovery procedures.

Slack integration and centralized logging were
intentionally excluded from the final lab scope.

## Related Documentation

- [Monitoring and Observability](../../workloads/monitoring/README.md)
- [NGINX Management Gateway](../../../infrastructure/nginx/README.md)
- [GitOps Lifecycle Runbook](../../../docs/runbooks/gitops-lifecycle.md)
- [Argo CD Security Runbook](../../../docs/runbooks/argocd-security.md)
- [GitOps Troubleshooting](../../../docs/runbooks/gitops-troubleshooting.md)
- [Monitoring Troubleshooting](../../../docs/runbooks/monitoring-troubleshooting.md)

## References

- [Argo CD Documentation](https://argo-cd.readthedocs.io/)
- [Argo Helm Repository](https://github.com/argoproj/argo-helm)
- [Argo CD Releases](https://github.com/argoproj/argo-cd/releases)
- [Grafana Argo CD Dashboard](https://grafana.com/grafana/dashboards/24192/)

## Summary

The Argo CD implementation demonstrates declarative
application management, automated synchronization,
configuration drift correction, resource pruning,
secure dashboard access and GitOps observability.

The integration with Prometheus and Grafana extends
monitoring beyond Kubernetes infrastructure to the
GitOps control plane itself.

The platform applies production-oriented engineering
practices within a cost-optimized Kubernetes lab,
with explicit architectural trade-offs and a roadmap
toward production readiness.

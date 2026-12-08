# Kubernetes and GitOps Monitoring

This module deploys a resource-conscious observability stack for the Kubernetes SRE platform. It provides infrastructure metrics, Kubernetes workload visibility and Argo CD application monitoring through a centralized HTTPS gateway. It is a non-HA lab implementation, not a production-ready monitoring service.

## Architecture

```mermaid
flowchart LR
    Browser -->|HTTPS 443| Gateway[NGINX management node]
    Gateway -->|HTTP 30300| Grafana
    Gateway -->|HTTP 30090| Prometheus
    Gateway -->|HTTP 30093| Alertmanager
    Gateway -->|Verified HTTPS 30443| Argo[Argo CD]
    Git[Git repository] --> Argo
    Argo -->|Helm manifests| Operator[Prometheus Operator]
    Operator -->|Reconciles| Prometheus
    Operator -->|Reconciles| Alertmanager
    Prometheus -->|Scrapes| K8s[Kubernetes components and exporters]
    Prometheus -->|Scrapes| Metrics[Argo CD metrics services]
    Prometheus -->|Alerts| Alertmanager
    Grafana -->|Internal API| Prometheus
    Grafana -->|Internal API| Alertmanager
```

The gateway uses both worker private IPs as upstream endpoints. NodePort routing allows either worker to forward requests to the appropriate backend; this does not make the single-replica applications highly available.

## Components and deployment model

| Component | Purpose |
| --- | --- |
| Prometheus Operator | Reconciles monitoring custom resources and manages Prometheus and Alertmanager workloads |
| Prometheus | Scrapes metrics, stores time series and evaluates alerting rules |
| Grafana | Visualizes infrastructure and GitOps metrics |
| Alertmanager | Receives and manages alerts; external notifications are not configured |
| kube-state-metrics | Exposes Kubernetes object state |
| Node Exporter | Exposes host CPU, memory, filesystem and network metrics |
| ServiceMonitors | Describe service endpoints for Prometheus discovery |

The `kube-prometheus-stack` Helm chart is pinned to version `94.5.0`. Argo CD renders the chart using the Git-hosted values file and reconciles the generated resources into the `monitoring` namespace. Automated synchronization, pruning and self-healing are enabled. Server-side apply is enabled in the Application configuration.

| Repository path (relative to root) | Responsibility |
| --- | --- |
| `gitops/applications/monitoring.yaml` | Argo CD multi-source Application |
| `gitops/workloads/monitoring/values.yaml` | Monitoring configuration |
| `gitops/workloads/monitoring/dashboards/argocd-overview.json` | Version-controlled Grafana dashboard export |
| `gitops/bootstrap/argocd/values.yaml` | Argo CD bootstrap and metrics configuration |
| `infrastructure/nginx/argocd.conf` | Shared HTTPS gateway configuration |

## Resource profile

The cluster uses a single control plane and two workers, each with 4 GiB RAM. Monitoring is deliberately single-replica where applicable.

| Component | CPU request / limit | Memory request / limit |
| --- | --- | --- |
| Prometheus | 200m / 1000m | 512Mi / 1Gi |
| Grafana (main container) | 100m / 500m | 256Mi / 512Mi |
| Alertmanager | 50m / 200m | 64Mi / 128Mi |
| Prometheus Operator | 50m / 250m | 64Mi / 256Mi |
| kube-state-metrics | 50m / 200m | 64Mi / 128Mi |
| Node Exporter (per node) | 30m / 100m | 32Mi / 64Mi |

These are configured container budgets, not measured consumption or a complete accounting of sidecars, hooks and system overhead. Prometheus uses a 30-second scrape and evaluation interval, 24-hour time retention and a 2 GB retention-size setting. The retention-size setting is not a hard cap on total disk use. Alertmanager retention is 24 hours. Persistent storage is not configured for Prometheus, Grafana or Alertmanager; data may be lost on Pod replacement.

## Deployment and configuration changes

Prerequisites: a healthy cluster, working kubectl access, the existing Argo CD installation, and access to the pinned chart repository. Create the Grafana administrator Secret before the first monitoring sync on a fresh cluster. From a Bash shell with administrative Kubernetes access:

```bash
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
read -rsp 'Grafana administrator password: ' GRAFANA_PASSWORD; echo
if [ -n "$GRAFANA_PASSWORD" ]; then
  printf '%s' "$GRAFANA_PASSWORD" | kubectl create secret generic monitoring-grafana-admin \
    -n monitoring --from-literal=admin-user=admin \
    --from-file=admin-password=/dev/stdin
fi
unset GRAFANA_PASSWORD
```

The command is for initial provisioning, not rotation of an existing Secret. Do not commit credentials or Secret manifests containing credential values. Kubernetes Secrets are not inherently encrypted at rest; production deployments require appropriate encryption, access controls and secret lifecycle management.

From the repository root, render the chart before committing a change:

```bash
helm template monitoring prometheus-community/kube-prometheus-stack \
  --version 94.5.0 --namespace monitoring \
  --values gitops/workloads/monitoring/values.yaml \
  --include-crds > /tmp/monitoring-rendered.yaml
```

Rendered manifests may contain sensitive generated values; restrict access and do not commit them. Review the Git diff, commit and push the intended values changes. For initial Application registration, apply `gitops/applications/monitoring.yaml` using kubectl. For subsequent monitoring updates, Argo CD handles reconciliation; do not independently run `helm upgrade` against the GitOps-managed monitoring stack.

```bash
kubectl get application monitoring -n argocd -o json | jq '{
  revisions: .status.sync.revisions,
  sync: .status.sync.status,
  health: .status.health.status,
  phase: .status.operationState.phase
}'
kubectl get pods,svc -n monitoring
```

Confirm the Git revision as well as `Synced` and `Healthy` status.

## Dashboard access and security

Replace `<gateway-ip>` with the current management EC2 public IP.

| Dashboard URL | Backend NodePort | Authentication |
| --- | --- | --- |
| `https://<gateway-ip>/argo/` | 30443 | Argo CD native login |
| `https://<gateway-ip>/grafana/` | 30300 | Grafana native login |
| `https://<gateway-ip>/prometheus/` | 30090 | NGINX Basic Auth |
| `https://<gateway-ip>/alertmanager/` | 30093 | NGINX Basic Auth |

The management security group restricts incoming HTTPS to the trusted client IP. The cluster security group permits the dashboard NodePorts from the management security group, in addition to existing intra-cluster traffic rules. Auxiliary configuration-reloader NodePorts are not exposed through the gateway or explicitly opened to the management security group.

NGINX uses a self-signed frontend certificate with an IP SAN. Verify and trust that certificate before submitting credentials. Argo CD backend TLS verification is enabled; monitoring backends use private HTTP. Basic Auth protects the gateway routes, not direct access inside the cluster. Shared-origin routing is not an application isolation boundary.

Grafana references the manually provisioned `monitoring-grafana-admin` Secret using `admin-user` and `admin-password` keys. NGINX stores a bcrypt password hash in `/etc/nginx/.htpasswd` outside Git. Argo CD credentials are managed separately. The Secret and NGINX credentials must be provisioned again during a fresh infrastructure build.

The EC2 public IP can change after stop/start. Update the NGINX server name and the Argo CD, Prometheus, Grafana and Alertmanager external URLs, regenerate the frontend certificate with the new IP SAN, validate and reload NGINX, and apply the corresponding Helm/GitOps changes. Private upstream addresses must also be reviewed if nodes are replaced.

## Kubernetes metrics coverage

Control-plane components initially exposed metrics only on loopback. The lab was adjusted to allow scraping of controller-manager (10257), scheduler (10259), etcd metrics (2381) and kube-proxy (10249). Controller-manager and scheduler health probe addresses were adjusted alongside their bind addresses. The etcd client and peer TLS configuration was not changed. Grafana's ServiceMonitor uses `/grafana/metrics` to match its configured subpath.

The control-plane and kube-proxy changes were made operationally, outside the existing Ansible bootstrap. They must be reviewed after cluster rebuilds or upgrades. Private metrics endpoints, especially unauthenticated endpoints, require tighter network controls in a production environment.

## Argo CD metrics integration

The existing Argo CD Helm release (chart `10.20.4`) enables internal metrics Services and ServiceMonitors for four components:

| Component | Metrics port |
| --- | --- |
| Application Controller | 8082 |
| API Server | 8083 |
| Repository Server | 8084 |
| ApplicationSet Controller | 8080 |

Redis exporter metrics are deliberately excluded to conserve resources. No additional public ports or exporter workloads are required for these four endpoints.

Prometheus uses empty ServiceMonitor label and namespace selectors, allowing discovery across namespaces. This is convenient in a trusted lab; production installations should constrain discovery according to tenancy and security requirements.

For local Argo CD Helm template validation, pass `--api-versions monitoring.coreos.com/v1` so the chart renders the ServiceMonitors. Argo CD itself is bootstrapped and upgraded with Helm, separately from the monitoring Application.

## Operational validation

Query the Prometheus API through the Kubernetes API service proxy:

```bash
kubectl get --raw \
  '/api/v1/namespaces/monitoring/services/http:monitoring-kube-prometheus-prometheus:9090/proxy/prometheus/api/v1/targets' \
  | jq '{total: (.data.activeTargets | length),
         up: ([.data.activeTargets[] | select(.health == "up")] | length),
         unhealthy: [.data.activeTargets[] | select(.health != "up") |
           {scrapePool, health, lastError}]}'
```

Observed milestone results: 28/28 healthy targets before Argo CD integration, and 32/32 after integration, including all four Argo CD endpoints. These are point-in-time observations, not an availability guarantee.

Useful PromQL queries for Grafana Explore:

```promql
up
```

```promql
sum by (name, sync_status, health_status) (argocd_app_info)
```

```promql
argocd_app_info{sync_status="Synced",health_status="Healthy"}
```

```promql
100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)
```

```promql
sum(rate(apiserver_request_total{verb="LIST",resource="pods"}[2m]))
```

The application information metric has value 1 for an existing series; sync and health states are represented by labels. API request counters include other clients, not just kubectl. Short bursts may be smoothed by scrape and rate windows.

Grafana's Prometheus data source was verified using its health endpoint. Alertmanager connectivity was verified through Grafana's data source proxy (`/grafana/api/datasources/proxy/uid/alertmanager/api/v2/status`) after the generic health endpoint returned `plugin.unavailable`. The successful proxy response confirms API access; the exact plugin implementation was not independently audited.

## Grafana dashboard restoration

The imported **ArgoCD Overview V3** dashboard (Grafana catalog ID `24192`) was verified working and exported to `dashboards/argocd-overview.json`. The export uses the `dashboard.grafana.app/v2` resource schema. Automatic provisioning is not implemented for this custom dashboard.

To restore it after Grafana Pod replacement:

1. Open Grafana and navigate to Dashboards > New > Import.
2. Load dashboard ID `24192`, or use the saved JSON if supported by the import interface.
3. Select the existing Prometheus data source (UID `prometheus`).
4. Review dashboard variables and select the actual application (`monitoring`), namespace and cluster filters. The saved export may contain selections from the original author's environment.
5. Prefer All for health and sync filters so failures are not hidden. Confirm that panels populate.

Catalog: https://grafana.com/grafana/dashboards/24192/

## Limitations and future improvements

- Single-replica monitoring and a single management gateway; no HA guarantees.
- Ephemeral storage and manual restoration of the custom dashboard.
- Manually provisioned credentials and frontend certificate; no external secret manager or automated certificate rotation.
- Dynamic public IP requires configuration updates after stop/start.
- Broad intra-cluster access and private HTTP monitoring backends.
- Some metrics bind-address changes are not incorporated into bootstrap automation.
- Alertmanager is deployed, but Slack or other external notification delivery has not been configured or tested.
- Centralized logging (EFK or Fluent Bit/Loki) is outside the completed scope to conserve resources.

This implementation prioritizes reproducible configuration, observable reconciliation, practical troubleshooting and explicit resource and security trade-offs within a cost-constrained lab.

# Monitoring Troubleshooting Runbook

## Overview

This runbook documents monitoring-related incidents,
diagnostic procedures and recovery actions encountered
during the implementation of the Kubernetes SRE platform.

The objective is to demonstrate systematic troubleshooting,
evidence-based decision-making and operational recovery.

## Troubleshooting Methodology

The following approach is used when investigating incidents:

1. Identify the observed symptom.
2. Determine the affected components.
3. Collect logs, events and metrics.
4. Establish the probable root cause.
5. Apply the smallest necessary corrective change.
6. Validate recovery.
7. Document findings and preventive measures.

Configuration changes are reviewed before deployment.
Unnecessary restarts and speculative configuration changes
are avoided.

---

## Incident 1: Grafana Container OOMKilled

### Symptoms

During the initial monitoring deployment, the Grafana
Pod failed to achieve full container readiness.

The Grafana container experienced an OOMKilled termination
with exit code 137.

### Investigation

Inspect the Grafana Pod:

```bash
kubectl get pods -n monitoring
```

```bash
kubectl describe pod -n monitoring \
  -l app.kubernetes.io/name=grafana
```

Inspect previous container logs:

```bash
kubectl logs -n monitoring deployment/monitoring-grafana \
  -c grafana --previous
```

### Root Cause

The initial Grafana memory limit of 256Mi was insufficient
for the observed workload during initialization.

The container exceeded its configured memory limit and
was terminated.

### Resolution

Grafana resource allocation was updated in the
monitoring Helm values.

```yaml
resources:
  requests:
    cpu: 100m
    memory: 256Mi
  limits:
    cpu: 500m
    memory: 512Mi
```

The change was committed to Git and deployed through
Argo CD.

### Validation

```bash
kubectl rollout status deployment/monitoring-grafana \
  -n monitoring
```

```bash
kubectl get pods -n monitoring
```

The replacement Grafana Pod reached 3/3 container
readiness with zero restarts at the time of validation.

### Lessons Learned

- Resource limits must reflect observed workload behavior.
- Startup resource consumption can differ from steady-state
  consumption.
- Container readiness alone does not establish long-term
  resource stability.
- Resource tuning should be maintained declaratively.

---

## Incident 2: Argo CD Synchronization Failure
## During Admission Webhook Job Execution

### Symptoms

A monitoring configuration update encountered an
Argo CD synchronization failure involving an admission
webhook Job.

The reported error indicated that the admission creation
Job was missing during synchronization.

### Investigation

```bash
kubectl get application monitoring -n argocd -o json \
  | jq '.status.operationState'
```

```bash
kubectl get jobs -n monitoring
```

The Helm chart generates admission webhook Jobs using
Helm hook annotations and automatic cleanup settings.

The original Job TTL was 60 seconds.

### Probable Cause

A timing issue between Job cleanup and Argo CD
synchronization was suspected.

The exact controller timing sequence was not independently
proven.

### Resolution

The admission webhook Job TTL was increased to 600 seconds.

```yaml
prometheusOperator:
  admissionWebhooks:
    enabled: true
    patch:
      enabled: true
      ttlSecondsAfterFinished: 600
```

Helm template rendering was used to verify the generated
Job configuration before committing the change.

### Validation

The monitoring Application subsequently reached:

- Sync status: Synced
- Health status: Healthy
- Successful synchronization operation

### Lessons Learned

- Helm hook lifecycle behavior must be considered when
  deploying Helm charts through Argo CD.
- Automatic resource cleanup can interact with deployment
  reconciliation.
- A successful corrective action does not necessarily
  prove the original root cause.

---

## Incident 3: Kubernetes Control Plane Metrics Unreachable

### Symptoms

Following the initial monitoring deployment,
21 out of 28 Prometheus scrape targets were healthy.

Several Kubernetes control-plane metrics endpoints
reported connection failures.

### Affected Components

| Component | Metrics Port |
|---|---:|
| Kubernetes Controller Manager | 10257 |
| Kubernetes Scheduler | 10259 |
| etcd | 2381 |
| Kube Proxy | 10249 |

### Investigation

Inspect the Prometheus Targets page through the
authenticated management gateway.

Check the affected component configurations on the
control-plane node.

```bash
sudo grep -E 'bind-address|host:' \
  /etc/kubernetes/manifests/kube-controller-manager.yaml
```

```bash
sudo grep -E 'bind-address|host:' \
  /etc/kubernetes/manifests/kube-scheduler.yaml
```

```bash
sudo grep 'listen-metrics-urls' \
  /etc/kubernetes/manifests/etcd.yaml
```

Inspect the Kube Proxy configuration:

```bash
kubectl get configmap kube-proxy \
  -n kube-system -o yaml
```

### Root Cause

Several metrics endpoints were configured to listen
only on localhost.

Prometheus could not access those endpoints from
its Pod network.

### Resolution: Controller Manager and Scheduler

The metrics listener addresses were changed to the
control-plane private IP address.

Associated health probe host settings were updated
to match the listener configuration.

Static Pod manifests were backed up outside the
static manifest directory before modification.

Backup location:

```text
/etc/kubernetes/backups/
```

### Resolution: etcd

The etcd metrics listener was configured to accept
connections on localhost and the control-plane private IP.

The existing client and peer TLS configuration was
preserved.

### Resolution: Kube Proxy

The Kube Proxy configuration was updated to expose
its metrics listener:

```yaml
metricsBindAddress: "0.0.0.0:10249"
```

The configuration was backed up before modification.

The Kube Proxy DaemonSet was restarted to apply
the updated configuration.

```bash
kubectl rollout restart daemonset/kube-proxy \
  -n kube-system
```

```bash
kubectl rollout status daemonset/kube-proxy \
  -n kube-system
```

### Validation

```bash
kubectl get --raw='/readyz'
```

The API server remained healthy, and the affected
Prometheus targets became reachable.

### Security Considerations

The modified metrics endpoints are accessible within
the permitted private network.

Some metrics endpoints do not provide native
authentication.

AWS security group restrictions must therefore be
preserved.

These changes were performed operationally and are
not currently automated through Ansible.

Kubernetes upgrades or cluster reconstruction may
require the settings to be reapplied.

---

## Incident 4: Grafana Metrics Scrape Failure

### Symptoms

Grafana was running and accessible through NGINX,
but its Prometheus scrape target was unhealthy.

The scrape request was redirected toward the
external HTTPS gateway.

### Root Cause

Grafana was configured to operate under the
following application subpath:

```text
/grafana/
```

The ServiceMonitor was using the default metrics
path without the application subpath.

### Resolution

The Grafana ServiceMonitor configuration was updated:

```yaml
grafana:
  serviceMonitor:
    enabled: true
    path: /grafana/metrics
```

The configuration was validated through Helm template
rendering and deployed through Argo CD.

### Validation

Grafana metrics scraping recovered.

Following this correction and the control-plane
metrics adjustments, Prometheus reported:

```text
Total targets: 28
Healthy targets: 28
Unhealthy targets: 0
```

### Lessons Learned

- Reverse proxy subpaths can affect application
  metrics endpoints.
- Application availability does not guarantee
  monitoring endpoint availability.
- ServiceMonitor configurations must reflect
  application routing settings.

---

## Incident 5: Grafana Alertmanager Health Check
## Returned HTTP 500

### Symptoms

Grafana successfully queried its Prometheus data source.

However, the generic Alertmanager data source health
endpoint returned:

```json
{
  "statusCode": 500,
  "messageId": "plugin.unavailable",
  "message": "Plugin unavailable"
}
```

### Investigation

Inspect Grafana logs:

```bash
kubectl logs -n monitoring deployment/monitoring-grafana \
  -c grafana --since=15m
```

The logs showed repeated plugin-level errors.

No corresponding Alertmanager connection timeout
or connection refusal was established.

Alertmanager readiness had already been validated
through both worker NodePorts.

### Diagnosis

The generic data source health endpoint was not
a suitable connectivity test for the deployed
Alertmanager data source integration.

The error did not establish that Alertmanager
itself was unavailable.

### Validation Through the Data Source Proxy

The Alertmanager status API was queried through
Grafana's data source proxy.

```bash
PUBLIC_IP="<current-management-public-ip>"

curl -fsS \
  --user admin \
  --cacert /etc/nginx/certs/platform.crt \
  --resolve "${PUBLIC_IP}:443:127.0.0.1" \
  "https://${PUBLIC_IP}/grafana/api/datasources/proxy/uid/alertmanager/api/v2/status" \
  | jq '{cluster, versionInfo, uptime}'
```

The request returned Alertmanager version information,
cluster status and uptime.

### Result

Actual communication between Grafana and Alertmanager
was successfully validated.

No additional plugins, Pod restarts or Helm configuration
changes were required.

### Lessons Learned

- A failed health-check endpoint does not necessarily
  indicate a failed service.
- Validate the underlying application API directly.
- Avoid introducing unnecessary corrective changes
  when the failure is specific to the diagnostic method.

---

## Incident 6: Argo CD Metrics ServiceMonitors
## Missing During Helm Rendering

### Symptoms

After enabling Argo CD metrics configuration,
local Helm rendering generated four metrics Services
but no ServiceMonitor resources.

### Investigation

The pinned Helm chart configuration confirmed that
ServiceMonitor creation was enabled.

The initial local rendering command did not explicitly
include the Prometheus Operator API capabilities.

### Root Cause

ServiceMonitor rendering was conditional on the
availability of the monitoring API group.

Local Helm rendering did not automatically discover
the installed Kubernetes API capabilities.

### Resolution

Supply the monitoring API version during rendering:

```bash
helm template argocd argo/argo-cd \
  --version 10.20.4 \
  --namespace argocd \
  --values gitops/bootstrap/argocd/values.yaml \
  --api-versions monitoring.coreos.com/v1 \
  > /tmp/argocd-rendered.yaml
```

### Validation

Four ServiceMonitors were successfully rendered:

- argocd-application-controller
- argocd-applicationset-controller
- argocd-repo-server
- argocd-server

The Helm configuration was subsequently deployed.

### Lessons Learned

- Local Helm rendering does not always reproduce
  live cluster API capabilities.
- Custom resource availability can affect conditional
  chart rendering.
- Validate generated manifests before deployment.

---

## Incident 7: Argo CD Metrics Initially Missing
## From Prometheus Targets

### Symptoms

Following the Argo CD Helm upgrade, four metrics
Services and four ServiceMonitors existed.

However, the initial Prometheus target query
returned no matching Argo CD targets.

### Investigation

Inspect Prometheus ServiceMonitor selectors:

```bash
kubectl get prometheus -n monitoring -o json \
  | jq '.items[] | {
      serviceMonitorSelector: .spec.serviceMonitorSelector,
      serviceMonitorNamespaceSelector: .spec.serviceMonitorNamespaceSelector
    }'
```

Both selectors were configured as empty objects,
allowing ServiceMonitor discovery across namespaces.

### Resolution

Prometheus target discovery was checked again using
the scrape pool names instead of namespace labels.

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

### Validation

All four Argo CD metrics endpoints were discovered.

```text
Total targets: 32
Healthy targets: 32
Unhealthy targets: 0
```

The following PromQL query also returned application
information successfully:

```promql
argocd_app_info{sync_status="Synced",health_status="Healthy"}
```

### Diagnosis

The initial empty result may have resulted from
discovery propagation delay or the original filtering
method.

No persistent configuration failure was established.

### Lessons Learned

- Resource creation and metrics discovery are separate
  asynchronous operations.
- Verify selectors before modifying configuration.
- Allow reconciliation to occur before introducing
  unnecessary changes.

---

## Operational Recovery: EC2 Stop/Start Cycle

### Scenario

The EC2 instances were stopped between development
sessions to reduce AWS compute costs.

Following startup, the management node received
a different public IPv4 address.

The Kubernetes nodes retained their private IP addresses.

### Impact

The following configuration required updating:

- NGINX server name.
- Argo CD external URL.
- Grafana root URL.
- Prometheus external URL.
- Alertmanager external URL.
- Frontend TLS certificate.

### Recovery Procedure

1. Verify Kubernetes node and Pod readiness.
2. Verify API server health.
3. Verify Argo CD Application health.
4. Retrieve the current management public IP.
5. Update the affected configuration files.
6. Regenerate the frontend TLS certificate.
7. Validate and reload NGINX.
8. Apply the Argo CD Helm configuration.
9. Commit monitoring URL changes through GitOps.
10. Validate dashboard endpoints.

### Endpoint Validation

| Dashboard | Expected Unauthenticated HTTP Status |
|---|---:|
| Argo CD | 200 |
| Grafana | 302 |
| Prometheus | 401 |
| Alertmanager | 401 |

The 401 responses are expected because Prometheus
and Alertmanager are protected by NGINX Basic
Authentication.

All four endpoint responses were successfully verified
using TLS certificate validation.

Authenticated browser access must be checked separately.

### Lessons Learned

- Ephemeral public IP addresses increase operational
  maintenance.
- Certificate identity must match the access endpoint.
- Stable DNS and trusted certificates would simplify
  production operations.
- Recovery after a planned shutdown does not establish
  high availability.

---

## Reconciliation and Self-Healing

The platform contains multiple independent
reconciliation mechanisms.

| Resource | Responsible Controller |
|---|---|
| Grafana Service | Argo CD |
| Monitoring Helm resources | Argo CD |
| alertmanager-operated Service | Prometheus Operator |
| prometheus-operated Service | Prometheus Operator |
| Deployment Pods | Kubernetes workload controllers |
| StatefulSet Pods | Kubernetes StatefulSet controller |

### Operator-Managed Service Deletion

During an operational experiment, the following
Service was manually deleted:

```text
alertmanager-operated
```

The Service did not immediately reappear.

Operator logs did not contain an explicit reconciliation
failure.

The Service was subsequently confirmed to be present
again during later cluster health validation.

The exact recovery trigger and recovery duration
were not established.

This experiment should not be presented as a verified
Argo CD automatic self-healing demonstration because
the Service is generated by the Prometheus Operator.

### Argo CD Self-Healing Demonstration

A directly managed Service, such as
monitoring-grafana, is a more appropriate resource
for demonstrating Argo CD self-healing.

Example lab procedure:

```bash
kubectl get svc monitoring-grafana -n monitoring -w
```

From a separate terminal:

```bash
kubectl delete svc monitoring-grafana -n monitoring
```

Expected behavior:

- Argo CD detects the missing desired resource.
- Automated synchronization recreates the Service.
- The configured NodePort is preserved.
- The Application returns to Synced and Healthy.

The ClusterIP may change during recreation.

This operation temporarily interrupts Grafana access
and should only be performed in a controlled lab
or an approved maintenance window.

No exact recovery-time guarantee is implied.

---

## Operational Health Checklist

### Kubernetes Health

```bash
kubectl get nodes
kubectl get pods -A
kubectl get --raw='/readyz'
```

### GitOps Health

```bash
kubectl get applications -n argocd
```

```bash
kubectl get application monitoring -n argocd -o json \
  | jq '{
      revisions: .status.sync.revisions,
      sync: .status.sync.status,
      health: .status.health.status,
      phase: .status.operationState.phase
    }'
```

### Monitoring Resources

```bash
kubectl get pods -n monitoring
kubectl get svc -n monitoring
kubectl get servicemonitors -A
kubectl get prometheusrules -n monitoring
```

### Gateway Health

```bash
sudo nginx -t
sudo systemctl is-active nginx
```

### Resource Pressure

```bash
kubectl describe nodes
```

```bash
kubectl get events -A \
  --sort-by='.lastTimestamp'
```

Use Grafana and Prometheus for historical CPU,
memory, disk and workload utilization analysis.

The Kubernetes metrics-server API is not required
for Prometheus-based resource monitoring.

---

## Known Limitations

- Single-replica monitoring components.
- Ephemeral monitoring storage.
- No external incident notification integration.
- No centralized logging platform.
- Manual custom Grafana dashboard restoration.
- Manually provisioned credentials.
- Operational control-plane metrics configuration.
- Limited EC2 compute and storage capacity.

Historical Kube State Metrics restarts were observed,
but their root cause was not independently investigated.

Successful Grafana administrator password authentication
was validated following credential rotation. Explicit
rejection of the previous password was not recorded.

These limitations are retained as documented
improvement opportunities rather than presented as
completed capabilities.

## Summary

The monitoring implementation demonstrates practical
incident investigation, Kubernetes troubleshooting,
GitOps-based configuration management, metrics
validation and operational recovery.

The final recorded monitoring validation confirmed
32 out of 32 healthy Prometheus scrape targets.

The platform applies production-oriented SRE practices
within a cost-optimized, non-HA laboratory environment.

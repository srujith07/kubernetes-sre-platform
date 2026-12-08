# Kubernetes SRE Platform — Architecture

## 1. Executive Overview

The Kubernetes SRE Platform is a self-managed Kubernetes
environment deployed on AWS EC2 using infrastructure
automation, GitOps, centralized dashboard access and
observability.

The project demonstrates practical Site Reliability
Engineering and DevOps capabilities through infrastructure
provisioning, configuration management, declarative
deployments, monitoring, troubleshooting and operational
recovery.

The platform applies production-oriented engineering
practices within a cost-optimized Kubernetes lab, with
explicit architectural trade-offs and a roadmap toward
production readiness.

## 2. Engineering Objectives

- Automate Kubernetes cluster configuration using Ansible.
- Maintain consistent infrastructure configuration.
- Implement secure administrative connectivity.
- Deploy workloads using GitOps principles.
- Detect and reconcile configuration drift.
- Monitor Kubernetes infrastructure and GitOps components.
- Visualize operational metrics through Grafana.
- Investigate and document infrastructure failures.
- Validate recovery following planned infrastructure shutdown.
- Maintain a resource-conscious AWS deployment.

## 3. Technology Stack

| Technology | Responsibility |
|---|---|
| AWS EC2 | Compute infrastructure |
| AWS VPC | Network infrastructure |
| AWS IAM Identity Center | AWS administrative access |
| AWS Security Groups | Network access control |
| Ubuntu 24.04 | Operating system |
| Ansible | Infrastructure configuration automation |
| Bash | Infrastructure discovery and operational scripting |
| containerd | Container runtime |
| kubeadm | Kubernetes cluster bootstrap |
| Kubernetes | Container orchestration |
| Calico | Container networking |
| Helm | Kubernetes package management |
| Argo CD | GitOps reconciliation |
| GitHub | Version control and desired-state configuration |
| NGINX | Centralized HTTPS management gateway |
| Prometheus | Metrics collection and alert evaluation |
| Grafana | Metrics visualization |
| Alertmanager | Alert aggregation and management |
| Node Exporter | Infrastructure metrics |
| Kube State Metrics | Kubernetes object state metrics |

## 4. High-Level Architecture

```mermaid
flowchart TD
    Admin[Administrator]
    GitHub[GitHub Repository]

    Admin -->|Restricted SSH| Management
    Admin -->|HTTPS 443| NGINX

    subgraph AWS[AWS VPC - eu-west-1]

        subgraph ManagementNode[Management EC2]
            Management[Administrative Tools]
            Ansible[Ansible]
            NGINX[NGINX HTTPS Gateway]
            CLI[kubectl and Helm]
        end

        subgraph Kubernetes[Kubernetes Cluster]
            CP[Control Plane]
            W1[Worker 01]
            W2[Worker 02]

            CP --- W1
            CP --- W2

            ArgoCD[Argo CD]
            Prometheus[Prometheus]
            Grafana[Grafana]
            Alertmanager[Alertmanager]
            Exporters[Metrics Exporters]
        end

        Ansible -->|SSH| CP
        Ansible -->|SSH| W1
        Ansible -->|SSH| W2

        CLI -->|Kubernetes API 6443| CP

        NGINX -->|Private NodePorts| W1
        NGINX -->|Private NodePorts| W2

        W1 --> ArgoCD
        W2 --> ArgoCD

        W1 --> Prometheus
        W2 --> Prometheus

        W1 --> Grafana
        W2 --> Grafana

        W1 --> Alertmanager
        W2 --> Alertmanager

        ArgoCD -->|Reconciliation| CP
        Prometheus -->|Metrics Scraping| ArgoCD
        Prometheus -->|Metrics Scraping| Exporters
        Prometheus -->|Metrics Scraping| CP

        Grafana --> Prometheus
        Grafana --> Alertmanager

        Prometheus -->|Alerts| Alertmanager
    end

    ArgoCD -->|Outbound Git Polling| GitHub
```

This diagram represents logical connectivity and component
responsibilities rather than fixed Pod placement.

Kubernetes schedules workloads according to available
resources and scheduling constraints.

## 5. AWS Infrastructure

### Compute Topology

| Node | Instance Type | vCPU | RAM |
|---|---|---:|---:|
| Management | t3.small | 2 | 2 GiB |
| Control Plane | t3.medium | 2 | 4 GiB |
| Worker 01 | t3.medium | 2 | 4 GiB |
| Worker 02 | t3.medium | 2 | 4 GiB |
| Total | Four instances | 8 | 14 GiB |

The Kubernetes cluster consists of three nodes.

The management node operates independently of Kubernetes.

The cluster therefore has 12 GiB of nominal instance
memory before operating system and Kubernetes overhead.

Actual schedulable workload capacity is lower.

### Network Topology

| Parameter | Configuration |
|---|---|
| AWS region | eu-west-1 |
| Deployment topology | Single Availability Zone |
| VPC CIDR | 10.11.0.0/16 |
| Subnet CIDR | 10.11.48.0/24 |
| Kubernetes Pod CIDR | 192.168.0.0/16 |
| Kubernetes Service CIDR | 10.96.0.0/12 |
| Internet connectivity | Internet Gateway |
| Container networking | Calico |

### Private Node Addresses

| Node | Private IP |
|---|---|
| Management | 10.11.48.158 |
| Control Plane | 10.11.48.25 |
| Worker 01 | 10.11.48.155 |
| Worker 02 | 10.11.48.74 |

These addresses describe the deployed laboratory
environment.

They are not guaranteed to remain unchanged following
instance replacement or infrastructure recreation.

### AWS Architecture Decisions

A dedicated management node separates administrative
operations from Kubernetes workloads.

AWS Security Groups restrict administrative connectivity
and access to dashboard NodePorts.

A single Availability Zone and non-HA control plane
were selected to reduce cost and deployment complexity.

The infrastructure uses a public subnet with restricted
security group access rather than a production-style
multi-tier private subnet architecture.

The public management IP is dynamically allocated and
can change following EC2 stop/start cycles.

## 6. Administrative Access and Security

```mermaid
flowchart LR
    Admin[Administrator]
    AWS[AWS IAM Identity Center]
    Management[Management Node]
    Cluster[Kubernetes Nodes]

    Admin --> AWS
    Admin -->|Restricted SSH| Management
    Management -->|AWS CLI SSO| AWS
    Management -->|Verified SSH Host Keys| Cluster
    Management -->|Kubernetes API| Cluster
```

AWS administrative access uses IAM Identity Center
and an AWS CLI SSO profile.

The EC2 discovery workflow uses limited read-only
permissions for infrastructure inspection.

SSH connectivity is established using a dedicated
private key.

Host key verification is performed before using
discovered infrastructure for Ansible operations.

The administrative kubeconfig is maintained on
the management node.

This kubeconfig is highly privileged and must
be protected accordingly.

Credentials, authentication tokens, private keys,
kubeconfigs and generated inventories must not be
committed to the public repository.

Production implementations should use more granular
access controls, audited administrative access and
short-lived credentials where applicable.

## 7. Infrastructure Automation

Ansible provides repeatable Kubernetes infrastructure
configuration.

AWS EC2 discovery and SSH host key verification are
performed before executing the configuration workflow.

### Automation Workflow

```mermaid
flowchart TD
    Start[AWS EC2 Discovery]
    Start --> Validate[Validate Infrastructure Topology]
    Validate --> HostKeys[Verify SSH Host Keys]
    HostKeys --> Inventory[Generate Ansible Inventory]
    Inventory --> Preflight[Connectivity and Topology Checks]

    Preflight --> Hostnames[Configure Hostnames]
    Hostnames --> Prerequisites[Configure OS Prerequisites]
    Prerequisites --> Runtime[Install and Configure containerd]
    Runtime --> Kubernetes[Install Kubernetes Packages]
    Kubernetes --> ControlPlane[Bootstrap Control Plane]
    ControlPlane --> Kubeconfig[Retrieve Administrative Kubeconfig]
    Kubeconfig --> Calico[Deploy Calico Networking]
    Calico --> Workers[Join Worker Nodes]
    Workers --> Health[Validate Kubernetes Node Readiness]
```

### Automation Responsibilities

- Infrastructure discovery.
- Inventory generation.
- Host key verification.
- Hostname configuration.
- Swap configuration.
- Kernel module configuration.
- Kubernetes sysctl configuration.
- Container runtime installation.
- Kubernetes package installation.
- Control-plane initialization.
- Administrative kubeconfig retrieval.
- Calico networking deployment.
- Worker node registration.
- Kubernetes readiness validation.

### Automation Characteristics

The implementation includes:

- Explicit package versions.
- Configuration consistency checks.
- Conditional bootstrap operations.
- Protected bootstrap token handling.
- SSH host identity verification.
- Fail-fast behavior.
- Existing-state detection.
- Idempotency-oriented task design.

Ansible check-mode execution and repeated execution
against the existing cluster completed without
configuration changes or failed tasks.

This validates the observed existing-state idempotency
behavior.

It does not establish that every fresh deployment,
partial failure or infrastructure expansion scenario
has been fully validated.

AWS infrastructure creation and all security group
configuration are not automated end to end.

## 8. Kubernetes Architecture

### Software Versions

| Component | Version Used |
|---|---|
| Kubernetes | v1.36.7 |
| containerd | 2.2.1 |
| Calico | v3.33.1 |
| Helm CLI | v4.3.2 |
| Argo CD | v3.6.4 |
| Argo CD Helm chart | 10.20.4 |
| kube-prometheus-stack | 94.5.0 |

These versions describe the implemented laboratory
environment and are pinned for configuration
reproducibility.

They are not presented as the latest available or
free of security vulnerabilities.

### Control Plane

The control-plane node hosts the Kubernetes control
plane components:

- Kubernetes API server.
- Controller Manager.
- Scheduler.
- etcd.

The control plane is not highly available.

A control-plane or etcd failure can prevent normal
cluster management and reconciliation.

### Worker Nodes

Two worker nodes provide application scheduling capacity.

The worker nodes host infrastructure and platform
workloads including Argo CD and monitoring components,
subject to Kubernetes scheduling decisions.

Two workers provide multiple network entry points
and scheduling flexibility but do not guarantee
application high availability.

### Container Runtime

containerd provides the Kubernetes container runtime.

Systemd cgroup configuration is used to align the
runtime configuration with Kubernetes requirements.

### Container Networking

Calico provides Pod networking and Kubernetes network
policy capabilities.

The implementation uses a VXLAN-based Calico networking
configuration with cross-subnet encapsulation behavior.

EC2 source/destination check settings were adjusted
for the Kubernetes nodes.

Cross-node Pod communication and DNS resolution
were validated during implementation.

Detailed networking incidents are maintained in the
existing troubleshooting runbooks.

## 9. GitOps Architecture

Argo CD separates desired application state from
the running Kubernetes environment.

Helm is used to bootstrap and upgrade Argo CD itself.

Argo CD subsequently manages declared workloads using
Git-based configuration.

```mermaid
flowchart LR
    Engineer[Engineer]
    Git[GitHub Repository]
    Repo[Argo CD Repository Server]
    Controller[Application Controller]
    API[Kubernetes API]
    Workload[Managed Resources]

    Engineer -->|Commit and Push| Git
    Repo -->|Retrieve Source| Git
    Controller -->|Request Manifests| Repo
    Controller -->|Compare and Apply| API
    API --> Workload
    Workload -->|Observed State| Controller
```

### GitOps Capabilities

- Automated synchronization.
- Declarative application configuration.
- Self-healing of managed resources.
- Automated resource pruning.
- Git-based configuration rollback.
- Application sync and health visibility.

### Reconciliation Configuration

| Parameter | Configuration |
|---|---|
| Git reconciliation interval | 30 seconds |
| Additional jitter | Up to 10 seconds |
| GitHub webhooks | Not configured |
| Automated synchronization | Enabled for monitoring |
| Self-healing | Enabled for monitoring |
| Automated pruning | Enabled for monitoring |

The reconciliation interval was reduced to improve
responsiveness during the lab implementation.

It does not guarantee completion of application
deployment within a fixed time.

### Validated Lifecycle

A temporary NGINX demonstration application was
used to validate GitOps behavior.

The exercises included:

- Initial deployment.
- Manual configuration drift correction.
- Git-based replica scaling.
- Automated Service pruning.
- Service restoration through Git revert.
- Application teardown.

The intermediate replica count during the manual
drift experiment was not independently captured.

The demonstration workload was removed after testing.

The monitoring Application remains the active
GitOps-managed workload.

### Reconciliation Boundaries

| Resource | Responsible Controller |
|---|---|
| Git-declared resources | Argo CD |
| Deployment Pods | Kubernetes workload controllers |
| StatefulSet Pods | Kubernetes StatefulSet controller |
| Operator-generated monitoring resources | Prometheus Operator |

These reconciliation mechanisms operate independently.

GitOps self-healing must not be confused with
Kubernetes workload recovery or operator reconciliation.

## 10. Centralized HTTPS Management Gateway

The NGINX gateway runs on the dedicated management
node outside Kubernetes.

It provides a single HTTPS access endpoint for
the platform dashboards.

```mermaid
flowchart TD
    Browser[Administrator Browser]
    Browser -->|HTTPS 443| NGINX[NGINX Gateway]

    NGINX -->|Verified HTTPS 30443| ArgoCD[Argo CD]
    NGINX -->|Private HTTP 30300| Grafana[Grafana]
    NGINX -->|Private HTTP 30090| Prometheus[Prometheus]
    NGINX -->|Private HTTP 30093| Alertmanager[Alertmanager]
```

### Dashboard Routing

| Application | URL Path | NodePort | Authentication |
|---|---|---:|---|
| Argo CD | /argo/ | 30443 | Native |
| Grafana | /grafana/ | 30300 | Native |
| Prometheus | /prometheus/ | 30090 | NGINX Basic Auth |
| Alertmanager | /alertmanager/ | 30093 | NGINX Basic Auth |

The gateway uses both worker nodes as upstream
network endpoints.

Kubernetes Service routing forwards requests to
the selected backend application Pods.

### TLS Configuration

Frontend HTTPS uses a self-signed certificate
containing the management public IP address.

Argo CD backend connections also use HTTPS with
certificate identity and trust verification.

Monitoring backend connections currently use
private HTTP.

This is an explicit architectural trade-off.

The monitoring routes do not provide end-to-end
TLS encryption.

### Network Access

The management Security Group restricts inbound
administrative SSH and HTTPS connectivity.

The Kubernetes Security Group permits the
required dashboard NodePorts from the management
Security Group.

Existing cluster-internal networking rules are
preserved.

Gateway authentication protects external requests
passing through NGINX.

It does not prevent direct access from permitted
internal cluster network sources.

### Gateway Limitations

- Single management gateway.
- Static worker upstream addresses.
- Self-signed certificates.
- Dynamic public IPv4 address.
- Shared browser origin.
- Private HTTP monitoring backends.
- Limited gateway authorization capabilities.
- No independently measured failover behavior.

The gateway architecture prioritizes cost and
operational simplicity rather than high availability.

## 11. Monitoring and Observability Architecture

The monitoring stack is deployed using the
kube-prometheus-stack Helm chart through Argo CD.

```mermaid
flowchart TD
    subgraph Sources[Metrics Sources]
        API[Kubernetes API Server]
        Scheduler[Kubernetes Scheduler]
        Controller[Kubernetes Controller Manager]
        Etcd[etcd]
        Proxy[Kube Proxy]
        Node[Node Exporter]
        KSM[Kube State Metrics]
        Argo[Argo CD Metrics]
        Monitoring[Monitoring Component Metrics]
    end

    API --> Prometheus
    Scheduler --> Prometheus
    Controller --> Prometheus
    Etcd --> Prometheus
    Proxy --> Prometheus
    Node --> Prometheus
    KSM --> Prometheus
    Argo --> Prometheus
    Monitoring --> Prometheus

    Operator[Prometheus Operator] --> Prometheus
    Operator --> Alertmanager

    Grafana -->|PromQL Queries| Prometheus
    Grafana -->|Alert Status| Alertmanager

    Prometheus -->|Evaluated Alerts| Alertmanager
```

The arrows from metrics sources represent metrics
collection relationships.

Prometheus retrieves metrics by scraping the
configured endpoints.

### Monitoring Components

| Component | Deployment Model |
|---|---|
| Prometheus | Single replica |
| Grafana | Single replica |
| Alertmanager | Single replica |
| Prometheus Operator | Single replica |
| Kube State Metrics | Single replica |
| Node Exporter | DaemonSet |

### Monitoring Configuration

| Parameter | Value |
|---|---|
| Namespace | monitoring |
| Helm chart | kube-prometheus-stack |
| Chart version | 94.5.0 |
| Deployment mechanism | Argo CD |
| Scrape interval | 30 seconds |
| Evaluation interval | 30 seconds |
| Prometheus retention | 24 hours |
| Retention size setting | 2 GB |
| Persistent storage | Not configured |
| Availability profile | Non-HA |

The retention size setting is not a guarantee of
maximum total filesystem usage.

### Control-Plane Metrics

Several Kubernetes components initially exposed
metrics only through localhost.

The relevant control-plane metrics listeners and
associated health probes were adjusted to support
Prometheus scraping.

Kube Proxy metrics were enabled through its
configuration.

These operational changes are not currently
integrated into the Ansible provisioning workflow.

A fresh cluster deployment or Kubernetes upgrade
may require the changes to be reapplied.

### Recorded Monitoring Results

| Validation Stage | Healthy Targets |
|---|---:|
| Initial partial monitoring deployment | 21/28 |
| Kubernetes monitoring corrections | 28/28 |
| Argo CD metrics integration | 32/32 |

The final recorded validation confirmed all
32 scrape targets in an UP state.

This represents a point-in-time validation,
not a continuous availability guarantee.

## 12. Argo CD Observability

Argo CD metrics are collected using dedicated
ClusterIP Services and Prometheus ServiceMonitors.

| Component | Metrics Port |
|---|---:|
| Application Controller | 8082 |
| API Server | 8083 |
| Repository Server | 8084 |
| ApplicationSet Controller | 8080 |

All four metrics endpoints were successfully
discovered and scraped by Prometheus.

Redis exporter deployment was intentionally
excluded to conserve resources.

Application information is available through
the following PromQL metric:

```promql
argocd_app_info
```

Application health and synchronization can be
visualized using:

```promql
sum by (name, sync_status, health_status) (
  argocd_app_info
)
```

The ArgoCD Overview V3 Grafana dashboard
was imported using dashboard ID 24192.

Its JSON definition is maintained in Git.

Custom dashboard automatic provisioning has
not been implemented.

Manual dashboard restoration may be required
following Grafana Pod recreation.

## 13. Resource Management and Capacity Planning

The platform uses explicit resource requests
and limits for primary Argo CD and monitoring
containers.

This supports resource-aware scheduling and
reduces uncontrolled resource consumption.

### Primary Monitoring Container Allocations

| Component | CPU Request | Memory Request | Memory Limit |
|---|---:|---:|---:|
| Prometheus | 200m | 512Mi | 1Gi |
| Grafana | 100m | 256Mi | 512Mi |
| Alertmanager | 50m | 64Mi | 128Mi |
| Prometheus Operator | 50m | 64Mi | 256Mi |
| Kube State Metrics | 50m | 64Mi | 128Mi |
| Node Exporter per node | 30m | 32Mi | 64Mi |

These allocations do not include every sidecar,
initialization container or admission Job.

Configured requests and limits are not measurements
of actual resource consumption.

Grafana resource limits were increased following
an observed OOMKilled incident.

### Capacity Planning Approach

Prometheus and Grafana provide visibility into:

- Node CPU utilization.
- Node memory utilization.
- Filesystem utilization.
- Pod resource consumption.
- Kubernetes API request activity.
- Component availability.
- Container restart behavior.

A full Elasticsearch, Fluentd and Kibana stack
was intentionally excluded from the final scope.

This decision reduces infrastructure footprint
and avoids introducing a substantial additional
workload without a corresponding application
logging requirement.

The cluster still produces infrastructure logs.

Centralized logging remains a potential future
enhancement rather than an implemented capability.

No formal EFK capacity benchmark was conducted.

## 14. Credential Management

The repository contains configuration and
credential references rather than actual
administrator passwords.

| Credential | Storage Location |
|---|---|
| AWS authentication | AWS CLI SSO session |
| SSH private key | Protected management-node filesystem |
| Kubernetes administrative access | Protected kubeconfig |
| Argo CD administrator password hash | Kubernetes Secret |
| Grafana administrator credentials | Dedicated Kubernetes Secret |
| NGINX Basic Auth password hashes | Protected htpasswd file |
| Frontend TLS private key | Protected NGINX certificate directory |

Grafana uses the dedicated Secret:

```text
monitoring-grafana-admin
```

The monitoring Helm configuration references
the Secret without storing actual credentials
in Git.

NGINX authentication credentials are maintained
outside the repository:

```text
/etc/nginx/.htpasswd
```

Kubernetes Secret base64 encoding does not
provide encryption by itself.

External secret management and encryption
at rest are future improvement areas.

## 15. Operational Recovery

AWS instances were stopped between development
sessions to reduce compute costs.

Following startup, the Kubernetes cluster
recovered without requiring Kubernetes
reinstallation or an Ansible rerun.

The management public IPv4 address changed,
requiring coordinated updates to:

- NGINX gateway configuration.
- Frontend TLS certificate.
- Argo CD external URL.
- Grafana root URL.
- Prometheus external URL.
- Alertmanager external URL.

### Recovery Workflow

```mermaid
flowchart TD
    Start[Start EC2 Instances]
    Start --> Cluster[Validate Kubernetes Health]
    Cluster --> IP[Identify Current Public IP]
    IP --> Config[Update Gateway and Application URLs]
    Config --> TLS[Regenerate Frontend Certificate]
    TLS --> NGINX[Validate and Reload NGINX]
    NGINX --> Argo[Upgrade Argo CD Helm Configuration]
    Argo --> GitOps[Commit Monitoring Configuration]
    GitOps --> Sync[Verify GitOps Reconciliation]
    Sync --> Access[Validate Dashboard Endpoints]
    Access --> Git[Commit Remaining Configuration]
```

The recovery procedure was successfully exercised
during project implementation.

The exact recovery duration was not benchmarked.

This demonstrates planned shutdown and startup
recovery, not disaster recovery or high availability.

## 16. Reliability and Troubleshooting Evidence

The implementation encountered and investigated
several practical operational issues.

| Incident | Corrective Action or Finding |
|---|---|
| Worker join failure | Restored required cluster-internal network access |
| Cross-node networking failure | Corrected EC2 source/destination check configuration |
| Grafana OOMKilled | Increased container memory allocation |
| Admission webhook synchronization failure | Increased Job TTL; timing cause suspected |
| Control-plane metrics unavailable | Updated metrics listener configuration |
| Grafana metrics scrape failure | Corrected ServiceMonitor application subpath |
| Alertmanager health-check HTTP 500 | Validated connectivity through the actual API proxy |
| Missing ServiceMonitors during Helm rendering | Supplied monitoring API capabilities |
| Initial Argo CD scrape targets missing | Rechecked discovery and verified all targets |
| Public IP change after restart | Updated external URLs and frontend certificate |

Detailed diagnostic commands, validation evidence
and recovery procedures are documented in the
corresponding runbooks.

Confirmed findings are distinguished from suspected
causes and unverified assumptions.

## 17. Architecture Decision Records

| Decision | Rationale | Trade-off |
|---|---|---|
| Self-managed Kubernetes | Demonstrate cluster administration and troubleshooting | Greater operational responsibility |
| Ansible configuration | Repeatable infrastructure configuration | Additional automation maintenance |
| Dedicated management node | Separate administrative operations from workloads | Additional EC2 instance |
| Single control plane | Reduce infrastructure cost | No control-plane HA |
| Two worker nodes | Validate multi-node networking and scheduling | Limited workload capacity |
| Helm bootstrap for Argo CD | Separate bootstrap and workload lifecycle | Bootstrap upgrades remain operational tasks |
| Argo CD GitOps | Declarative workload reconciliation | Additional controller overhead |
| NGINX gateway | Avoid dedicated load balancer cost | Single gateway failure point |
| Path-based routing | Centralize dashboard access | Shared browser origin |
| Self-signed certificates | Avoid domain and certificate infrastructure | Manual client trust |
| Prometheus and Grafana | Infrastructure and GitOps visibility | Additional resource consumption |
| Ephemeral monitoring storage | Reduce storage complexity | Metrics and dashboard data loss risk |
| Short metrics retention | Limit storage consumption | Limited historical analysis |
| No Redis exporter | Conserve compute resources | Reduced Redis-specific observability |
| No EFK | Avoid additional logging infrastructure overhead | No centralized log aggregation |
| No Slack integration | Limit final project scope | No external incident notifications |

These decisions reflect the intended laboratory
scope and available infrastructure capacity.

They should be reassessed for production workloads.

## 18. Validation Summary

| Capability | Recorded Result |
|---|---|
| Kubernetes node readiness | 3/3 Ready |
| Cross-node Pod connectivity | Validated |
| Kubernetes DNS resolution | Validated |
| Existing-state Ansible idempotency | Validated |
| GitOps automated synchronization | Validated |
| Git-based scaling | Validated |
| Resource pruning | Validated |
| Git revert recovery | Validated |
| Configuration drift correction | Observed |
| HTTPS gateway routing | Four routes validated |
| Monitoring scrape health | 32/32 UP |
| Argo CD metrics endpoints | 4/4 UP |
| Grafana Prometheus connectivity | Validated |
| Grafana Alertmanager API connectivity | Validated |
| Argo CD Grafana dashboard | Imported and confirmed working |
| Planned EC2 stop/start recovery | Validated |

These results describe recorded laboratory tests.

They do not represent a production SLA, availability
guarantee or comprehensive security assessment.

## 19. Known Limitations

The current architecture intentionally retains
the following limitations:

- Single Availability Zone.
- Single control-plane node.
- Non-HA platform services.
- Single management gateway.
- Limited EC2 compute and storage resources.
- Static worker upstream addresses.
- Dynamic public IPv4 address.
- Self-signed TLS certificates.
- Private HTTP monitoring backend traffic.
- Ephemeral monitoring storage.
- Manually provisioned credentials.
- Manual restoration of custom Grafana dashboards.
- Operational control-plane metrics configuration.
- Broad ServiceMonitor discovery policies.
- Highly privileged administrative kubeconfig.
- No centralized logging.
- No external alert notification integration.
- No validated backup restoration procedure.
- No validated full disaster recovery procedure.
- No independently validated fresh rebuild using
  the final complete configuration.

## 20. Production Readiness Roadmap

The architecture can be extended in stages
according to workload requirements.

### Infrastructure and Availability

- Multi-AZ infrastructure.
- Highly available Kubernetes control plane.
- Automated AWS infrastructure provisioning.
- Private workload subnets.
- Stable DNS-based access.
- Managed or highly available load balancing.

### Security

- Trusted certificate issuance and renewal.
- End-to-end encrypted backend connections.
- Centralized identity management.
- Scoped Kubernetes and Argo CD RBAC.
- External secret management.
- Kubernetes Secret encryption at rest.
- Explicit network policies.
- Audited administrative access.

### Observability

- Persistent metrics storage.
- Highly available monitoring components.
- Longer metrics retention.
- Declarative Grafana dashboard provisioning.
- Centralized logging with Fluent Bit and Loki.
- External alert notification integrations.
- Service-level indicators and objectives.

### Operational Reliability

- Automated infrastructure recovery.
- Backup and restoration validation.
- Controlled failure injection.
- Capacity and performance benchmarking.
- Disaster recovery exercises.
- Measured recovery objectives.

These are future enhancements and are not
presented as completed project capabilities.

## 21. Related Documentation

### Infrastructure

- [AWS Network Setup](../infrastructure/aws/network-setup.md)
- [IAM Setup](../infrastructure/aws/iam-setup.md)
- [Management Node](../infrastructure/aws/management-node.md)
- [AWS CLI and SSH Setup](../infrastructure/aws/cli-and-ssh-setup.md)
- [Ansible Automation](../ansible/README.md)

### Platform

- [NGINX Gateway](../infrastructure/nginx/README.md)
- [Argo CD Bootstrap](../gitops/bootstrap/argocd/README.md)
- [Monitoring and Observability](../gitops/workloads/monitoring/README.md)

### Operational Runbooks

- [Cluster Health Checks](../runbooks/cluster-health-check.md)
- [Calico Troubleshooting](../runbooks/calico-network-troubleshooting.md)
- [GitOps Lifecycle](runbooks/gitops-lifecycle.md)
- [GitOps Troubleshooting](runbooks/gitops-troubleshooting.md)
- [Argo CD Security](runbooks/argocd-security.md)
- [Monitoring Troubleshooting](runbooks/monitoring-troubleshooting.md)

## 22. Conclusion

The Kubernetes SRE Platform demonstrates practical
infrastructure automation, Kubernetes administration,
GitOps deployment, secure dashboard access,
centralized metrics observability and operational
troubleshooting.

The project prioritizes engineering depth,
configuration consistency, evidence-based validation
and documented architectural decisions rather than
unnecessary technology accumulation.

It represents a cost-optimized, self-managed
Kubernetes laboratory that applies production-oriented
engineering practices with transparent limitations
and a clear roadmap toward production readiness.

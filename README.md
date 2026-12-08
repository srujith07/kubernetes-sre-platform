# Kubernetes SRE Platform

![AWS](https://img.shields.io/badge/AWS-EC2-FF9900?logo=amazonwebservices&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.36.7-326CE5?logo=kubernetes&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-Automation-EE0000?logo=ansible&logoColor=white)
![Argo CD](https://img.shields.io/badge/Argo_CD-GitOps-EF7B4D?logo=argo&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-Monitoring-E6522C?logo=prometheus&logoColor=white)
![Grafana](https://img.shields.io/badge/Grafana-Observability-F46800?logo=grafana&logoColor=white)
![NGINX](https://img.shields.io/badge/NGINX-HTTPS_Gateway-009639?logo=nginx&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-blue)

## Overview

A self-managed Kubernetes platform on AWS demonstrating infrastructure
automation, Kubernetes administration, GitOps, centralized HTTPS access,
observability, operational troubleshooting and infrastructure recovery.

The project applies production-oriented engineering practices within a
cost-optimized Kubernetes lab, with explicit architectural trade-offs
and a roadmap toward production readiness.

Rather than focusing solely on installing tools, the project emphasizes
configuration consistency, declarative operations, failure investigation,
validated recovery and documented engineering decisions.

## Project Highlights

| Capability | Implementation |
|---|---|
| Infrastructure automation | Modular Ansible playbooks and dynamic EC2 discovery |
| Secure provisioning | SSH fingerprint verification and restricted AWS permissions |
| Kubernetes | Self-managed three-node kubeadm cluster |
| GitOps | Argo CD automated synchronization, self-healing and pruning |
| Management gateway | Centralized HTTPS access to four dashboards |
| Observability | Prometheus, Grafana and Alertmanager |
| GitOps monitoring | Four Argo CD metrics endpoints |
| Monitoring validation | 32/32 Prometheus scrape targets UP |
| Operational recovery | Validated EC2 stop/start recovery |
| Troubleshooting | Documented infrastructure and monitoring incidents |
| Documentation | Architecture, deployment guides and operational runbooks |

## Architecture

```mermaid
flowchart TD
    Engineer[Administrator / SRE Engineer]
    GitHub[GitHub Repository]

    Engineer -->|Restricted SSH| Management
    Engineer -->|HTTPS 443| Gateway

    subgraph AWS[AWS eu-west-1]
        subgraph VPC[Custom VPC]

            subgraph MGMT[Management EC2]
                Management[Administrative Tools]
                Ansible[Ansible]
                CLI[kubectl / Helm / Argo CD CLI]
                Gateway[NGINX HTTPS Gateway]
            end

            subgraph K8S[Kubernetes Cluster]
                CP[Control Plane]
                W1[Worker 01]
                W2[Worker 02]

                CP --- W1
                CP --- W2

                subgraph Platform[Platform Workloads]
                    Argo[Argo CD]
                    Prometheus[Prometheus]
                    Grafana[Grafana]
                    Alertmanager[Alertmanager]
                    Exporters[Metrics Exporters]
                end
            end

            Ansible -->|Private SSH| CP
            Ansible -->|Private SSH| W1
            Ansible -->|Private SSH| W2

            CLI -->|Kubernetes API 6443| CP

            Gateway -->|Private NodePorts| W1
            Gateway -->|Private NodePorts| W2

            W1 --- Platform
            W2 --- Platform

            Argo -->|Reconcile Desired State| CP
            Prometheus -->|Scrape Metrics| CP
            Prometheus -->|Scrape Metrics| Exporters
            Prometheus -->|Scrape Metrics| Argo

            Grafana -->|PromQL| Prometheus
            Grafana -->|Alert Status| Alertmanager
            Prometheus -->|Evaluated Alerts| Alertmanager

        end
    end

    Management -->|EC2 Discovery| EC2API[AWS EC2 API]
    Management -->|Git Push| GitHub
    Argo -->|Outbound Git Polling| GitHub
```

The management node separates administrative operations and dashboard
access from Kubernetes workloads.

Kubernetes API access, SSH and dashboard NodePort connectivity use
private VPC networking.

The diagram represents logical connectivity rather than fixed Pod
placement or guaranteed high availability.

For detailed component relationships and architecture decisions, see
the [Architecture Document](docs/architecture.md).

## Technology Stack

| Layer | Technology |
|---|---|
| Cloud infrastructure | AWS EC2, VPC, Security Groups |
| Cloud authentication | AWS IAM Identity Center |
| Operating system | Ubuntu 24.04 LTS |
| Infrastructure automation | Ansible and Bash |
| Container runtime | containerd 2.2.1 |
| Container orchestration | Kubernetes v1.36.7 |
| Cluster bootstrap | kubeadm |
| Container networking | Calico v3.33.1 |
| Package management | Helm v4.3.2 |
| GitOps | Argo CD v3.6.4 |
| Version control | Git and GitHub |
| Reverse proxy | NGINX |
| Metrics collection | Prometheus |
| Visualization | Grafana |
| Alert management | Alertmanager |
| Infrastructure metrics | Node Exporter |
| Kubernetes state metrics | Kube State Metrics |

Software versions are pinned for reproducibility. They are not presented
as the latest available or free of security vulnerabilities.

## Infrastructure Topology

The platform consists of four EC2 instances deployed in a custom VPC
within the AWS Ireland region.

| Node | Instance Type | vCPU | RAM | Responsibility |
|---|---|---:|---:|---|
| Management | t3.small | 2 | 2 GiB | Automation and administrative gateway |
| Control Plane | t3.medium | 2 | 4 GiB | Kubernetes control plane |
| Worker 01 | t3.medium | 2 | 4 GiB | Workload execution |
| Worker 02 | t3.medium | 2 | 4 GiB | Workload execution |
| Total | Four instances | 8 | 14 GiB | Complete platform |

The Kubernetes cluster has 12 GiB of nominal instance memory.
Actual schedulable capacity is lower due to operating system,
Kubernetes and platform overhead.

### Network Configuration

| Parameter | Value |
|---|---|
| AWS region | eu-west-1 |
| Availability Zones | Single AZ |
| VPC CIDR | 10.11.0.0/16 |
| Subnet CIDR | 10.11.48.0/24 |
| Pod CIDR | 192.168.0.0/16 |
| Service CIDR | 10.96.0.0/12 |
| CNI | Calico |
| Control-plane architecture | Single control plane |
| Dashboard entry point | Dedicated management-node NGINX |

AWS infrastructure resources were created manually. Kubernetes node
configuration is automated through Ansible.

The single-AZ and non-HA design reduces infrastructure costs and
operational complexity for the lab.

## Infrastructure Automation

Ansible automates Kubernetes configuration using dynamically
discovered EC2 instances.

The automation workflow validates infrastructure prerequisites before
applying configuration changes.

```mermaid
flowchart TD
    A[Provision AWS Resources]
    A --> B[Discover Tagged EC2 Instances]
    B --> C[Validate Topology and Network Prerequisites]
    C --> D[Verify SSH Host Fingerprints]
    D --> E[Generate Ansible Inventory]
    E --> F[Configure Hostnames and OS Prerequisites]
    F --> G[Install containerd and Kubernetes Packages]
    G --> H[Initialize Control Plane]
    H --> I[Retrieve Administrative Kubeconfig]
    I --> J[Deploy Calico Networking]
    J --> K[Join Worker Nodes]
    K --> L[Validate Kubernetes Node Readiness]
```

### Automation Features

- Dynamic EC2 discovery using infrastructure tags.
- Infrastructure topology and duplicate-address validation.
- SSH host fingerprint verification against EC2 console output.
- Generated Ansible inventory.
- Modular configuration playbooks.
- Explicit Kubernetes and container runtime versions.
- Conditional control-plane initialization.
- Temporary worker bootstrap tokens.
- Restricted logging of sensitive operations.
- Existing-state detection and idempotency-oriented task design.
- Fail-fast prerequisite validation.

The provisioning workflow avoids hardcoded instance addresses.

The NGINX gateway uses explicit worker addresses as a separate
documented laboratory trade-off.

### Execution

From the management node, after configuring AWS SSO and SSH
prerequisites:

```bash
cd ansible

./scripts/verify-host-keys.sh && \
  ansible-playbook -i inventory.ini site.yml
```

### Idempotency Validation

Repeated execution against the existing Kubernetes cluster reported:

```text
Configuration changes: 0
Failed tasks:          0
Unreachable hosts:    0
```

Ansible check-mode execution was also successfully performed.

These results demonstrate existing-state idempotency for the tested
environment, rather than a guarantee covering every deployment or
failure scenario.

A complete fresh automated rebuild and worker expansion still
require independent validation.

See the [Ansible Documentation](ansible/README.md).

## Kubernetes Administration

The Kubernetes cluster was bootstrapped using kubeadm and
configured with containerd and Calico networking.

Operational validation included:

- Control-plane readiness.
- Worker node registration.
- Kubernetes API health.
- Cross-node Pod connectivity.
- Kubernetes DNS resolution.
- Container runtime configuration.
- Cluster networking troubleshooting.
- Node and workload recovery following EC2 restart.

The platform uses a single control-plane node and does not
claim control-plane high availability.

## GitOps with Argo CD

Argo CD is bootstrapped through a pinned Helm chart.

Subsequent workloads use declarative Application definitions and
Git as their desired-state source.

```mermaid
flowchart LR
    Engineer -->|Commit and Push| GitHub
    GitHub -->|Desired Configuration| ArgoCD
    ArgoCD -->|Compare and Reconcile| Kubernetes
    Kubernetes -->|Observed State| ArgoCD
```

### GitOps Configuration

| Parameter | Value |
|---|---|
| Argo CD Helm chart | 10.20.4 |
| Argo CD version | v3.6.4 |
| Deployment profile | Non-HA |
| Git reconciliation interval | 30 seconds |
| Reconciliation jitter | Up to 10 seconds |
| GitHub webhooks | Not configured |
| Automated synchronization | Enabled |
| Self-healing | Enabled |
| Automated pruning | Enabled |

The accelerated Git polling interval improves responsiveness
during laboratory operations.

It does not guarantee that application deployments finish
within 30–40 seconds.

### Validated GitOps Lifecycle

A disposable NGINX application was used to demonstrate GitOps
deployment and recovery.

| Test | Recorded Result |
|---|---|
| Initial deployment | Synced and Healthy; two ready replicas |
| Manual replica drift | Return to desired replica count reported |
| Git-based scaling | Automatically reconciled to three replicas |
| Automated pruning | Service removed following Git change |
| Git revert recovery | Service recreation confirmed |
| Application teardown | Application and dedicated namespace removed |

The intermediate four-replica state was not captured during the
manual drift experiment.

The demonstration workload was removed following validation.

The monitoring stack remains the active GitOps-managed application.

Argo CD sync status and application health status are treated as
separate operational signals.

See the [Argo CD Bootstrap Guide](gitops/bootstrap/argocd/README.md)
and [GitOps Lifecycle Runbook](docs/runbooks/gitops-lifecycle.md).

## Centralized HTTPS Management Gateway

NGINX runs on the dedicated management node and provides a
centralized HTTPS entry point for platform dashboards.

```mermaid
flowchart TD
    Browser[Administrator Browser]
    Browser -->|HTTPS 443| NGINX[Management NGINX]

    NGINX -->|Verified HTTPS 30443| Argo[Argo CD]
    NGINX -->|Private HTTP 30300| Grafana
    NGINX -->|Private HTTP 30090| Prometheus
    NGINX -->|Private HTTP 30093| Alertmanager
```

### Dashboard Access

| Application | URL Path | NodePort | Authentication |
|---|---|---:|---|
| Argo CD | /argo/ | 30443 | Native |
| Grafana | /grafana/ | 30300 | Native |
| Prometheus | /prometheus/ | 30090 | NGINX Basic Auth |
| Alertmanager | /alertmanager/ | 30093 | NGINX Basic Auth |

All four dashboard routes are implemented and have been validated.

The gateway uses both worker nodes as upstream network entry points.

Application NodePorts are intended for private connectivity rather
than direct public access.

The frontend uses a self-signed TLS certificate.

Argo CD backend connections use verified HTTPS. Monitoring backend
connections use private HTTP as an explicit laboratory trade-off.

Path-based routing does not provide application origin isolation.

### Security Controls

- Restricted administrative SSH and HTTPS access.
- Private dashboard NodePort connectivity.
- Verified Argo CD backend TLS.
- Native Argo CD and Grafana authentication.
- NGINX Basic Authentication for Prometheus and Alertmanager.
- Disabled Grafana anonymous authentication.
- Disabled Grafana user self-registration.
- Passwords and private keys excluded from Git.
- Dedicated Kubernetes Secret for Grafana administrator credentials.

Client certificate trust must be established before transmitting
administrator credentials.

For implementation details, see the
[NGINX Gateway Documentation](infrastructure/nginx/README.md).

## Monitoring and Observability

The monitoring stack is deployed through Argo CD using the
kube-prometheus-stack Helm chart.

```mermaid
flowchart TD
    Nodes[Node Exporter]
    KSM[Kube State Metrics]
    ControlPlane[Kubernetes Control Plane]
    ArgoCD[Argo CD Metrics]
    Components[Monitoring Components]

    Prometheus -->|Scrape| Nodes
    Prometheus -->|Scrape| KSM
    Prometheus -->|Scrape| ControlPlane
    Prometheus -->|Scrape| ArgoCD
    Prometheus -->|Scrape| Components

    Operator[Prometheus Operator] --> Prometheus
    Operator --> Alertmanager

    Grafana -->|Query Metrics| Prometheus
    Grafana -->|Query Alert Status| Alertmanager
    Prometheus -->|Evaluated Alerts| Alertmanager
```

### Monitoring Components

| Component | Purpose |
|---|---|
| Prometheus | Metrics collection and alert evaluation |
| Grafana | Metrics visualization |
| Alertmanager | Alert aggregation and management |
| Prometheus Operator | Monitoring resource reconciliation |
| Node Exporter | Node-level metrics |
| Kube State Metrics | Kubernetes object state metrics |

### Monitoring Configuration

| Parameter | Value |
|---|---|
| Helm chart | kube-prometheus-stack |
| Chart version | 94.5.0 |
| Deployment mechanism | Argo CD |
| Namespace | monitoring |
| Scrape interval | 30 seconds |
| Evaluation interval | 30 seconds |
| Prometheus retention | 24 hours |
| Retention size setting | 2 GB |
| Persistent storage | Not configured |
| Deployment profile | Non-HA |

Explicit CPU and memory requests and limits are configured to
accommodate the available EC2 resources.

### Monitoring Validation

| Validation Stage | Healthy Targets |
|---|---:|
| Initial deployment | 21/28 |
| Following monitoring corrections | 28/28 |
| Following Argo CD integration | 32/32 |

Final recorded Prometheus target validation:

```json
{
  "total": 32,
  "up": 32,
  "unhealthy": 0
}
```

The initial monitoring deployment exposed configuration issues
in several Kubernetes metrics endpoints.

These were investigated and corrected through controlled
configuration changes.

The final result represents a recorded validation snapshot,
not a continuous availability guarantee.

See the [Monitoring Documentation](gitops/workloads/monitoring/README.md).

## Argo CD Observability

The existing Prometheus instance collects metrics from four
Argo CD components.

| Component | Metrics Port | Recorded Status |
|---|---:|---|
| Application Controller | 8082 | UP |
| API Server | 8083 | UP |
| Repository Server | 8084 | UP |
| ApplicationSet Controller | 8080 | UP |

Dedicated ClusterIP Services and Prometheus ServiceMonitors
provide metrics discovery and collection.

No additional EC2 instances, public ports or Redis exporter
containers were required.

Application-level observability includes synchronization
status, health status and GitOps component metrics.

Example PromQL query:

```promql
sum by (name, sync_status, health_status) (
  argocd_app_info
)
```

### Grafana Dashboards

The platform provides Kubernetes dashboards covering:

- Cluster resource utilization.
- Node CPU and memory utilization.
- Namespace and Pod resource consumption.
- Kubernetes API server activity.
- Prometheus monitoring statistics.

An additional Argo CD dashboard was imported and validated.

| Parameter | Value |
|---|---|
| Dashboard | ArgoCD Overview V3 |
| Grafana dashboard ID | 24192 |
| Data source | Prometheus |
| JSON schema | Grafana Dashboard V2 |

The dashboard definition is version-controlled:

[Argo CD Dashboard JSON](gitops/workloads/monitoring/dashboards/argocd-overview.json)

Grafana persistence is disabled. Manually imported dashboards may
require restoration following Pod recreation.

Automatic provisioning of the custom Argo CD dashboard has not
been implemented.

## Troubleshooting and Engineering Experience

The platform was developed through iterative implementation,
failure investigation and operational validation.

| Incident | Investigation and Resolution |
|---|---|
| Worker join failure | Restored the required cluster security group self-reference |
| Cross-node networking and DNS failure | Corrected EC2 source/destination check configuration and validated connectivity |
| Node naming inconsistency | Configured hostnames before kubeadm initialization |
| Grafana OOMKilled | Increased the container memory allocation and validated readiness |
| Admission webhook synchronization failure | Increased Job TTL; cleanup timing was the suspected cause |
| Control-plane metrics unreachable | Updated metrics listener configuration |
| Grafana metrics scrape failure | Corrected the ServiceMonitor application subpath |
| Alertmanager data source HTTP 500 | Validated the actual Alertmanager API through Grafana's data source proxy |
| Missing Helm ServiceMonitor resources | Supplied monitoring API capabilities during local Helm rendering |
| Initial Argo CD metrics discovery failure | Rechecked discovery and confirmed all four scrape targets |
| Public IP change following EC2 restart | Updated application URLs, regenerated TLS certificate and validated gateway access |

The associated runbooks distinguish confirmed root causes,
probable explanations and unverified assumptions.

Corrective changes were reviewed and validated before being
introduced into the deployed configuration.

The project emphasizes evidence-based troubleshooting rather
than unnecessary restarts or speculative configuration changes.

## Operational Recovery

The EC2 instances were stopped between development sessions
to reduce AWS compute costs.

Following startup, the Kubernetes cluster recovered without
requiring an Ansible rerun or Kubernetes reinstallation.

The management node received a different public IPv4 address.

Recovery required coordinated updates to:

- NGINX server configuration.
- Frontend TLS certificate.
- Argo CD external URL.
- Prometheus external URL.
- Grafana root URL.
- Alertmanager external URL.

Kubernetes health, application synchronization and HTTPS
gateway endpoints were subsequently validated.

This demonstrates recovery following a planned infrastructure
shutdown, not high availability or disaster recovery guarantees.

Exact recovery duration was not benchmarked.

## Security and Operational Practices

The platform incorporates the following engineering practices:

- AWS IAM Identity Center authentication.
- Scoped read-only EC2 discovery permissions.
- SSH host identity verification.
- Protected administrative kubeconfig.
- Restricted AWS security group rules.
- Explicit software version pinning.
- Git diff review before configuration deployment.
- Helm template validation.
- Declarative workload configuration.
- Interactive administrator password rotation.
- Credential references rather than credential values in Git.
- Operational troubleshooting documentation.
- Explicit CPU and memory resource allocations.

The management shell also supports persistent kubectl Bash
completion and an optional kubectl alias with completion.

The administrative kubeconfig remains highly privileged.

Warning-free Argo CD CLI authentication and removal of the
initial administrator Secret were not independently confirmed.

Kubernetes Secrets, private keys, passwords and authentication
tokens must remain outside the public Git repository.

## Repository Structure

```text
kubernetes-sre-platform/
├── README.md
├── LICENSE
│
├── infrastructure/
│   ├── aws/
│   │   ├── network-setup.md
│   │   ├── iam-setup.md
│   │   ├── cli-and-ssh-setup.md
│   │   └── management-node.md
│   └── nginx/
│       ├── argocd.conf
│       └── README.md
│
├── ansible/
│   ├── README.md
│   ├── site.yml
│   ├── group_vars/
│   ├── scripts/
│   └── playbooks/
│
├── gitops/
│   ├── bootstrap/
│   │   └── argocd/
│   │       ├── values.yaml
│   │       └── README.md
│   ├── applications/
│   │   └── monitoring.yaml
│   └── workloads/
│       └── monitoring/
│           ├── values.yaml
│           ├── README.md
│           └── dashboards/
│               └── argocd-overview.json
│
├── docs/
│   ├── architecture.md
│   └── runbooks/
│       ├── argocd-security.md
│       ├── gitops-lifecycle.md
│       ├── gitops-troubleshooting.md
│       └── monitoring-troubleshooting.md
│
└── runbooks/
    ├── bestpractices.md
    ├── calico-network-troubleshooting.md
    ├── cluster-health-check.md
    └── issue.md
```

Generated inventories and sensitive operational files are
excluded from this structure.

## Documentation

### Architecture and Infrastructure

| Document | Description |
|---|---|
| [Platform Architecture](docs/architecture.md) | End-to-end architecture and engineering decisions |
| [AWS Network Setup](infrastructure/aws/network-setup.md) | VPC, EC2 and network controls |
| [IAM Setup](infrastructure/aws/iam-setup.md) | AWS authentication and permissions |
| [AWS CLI and SSH](infrastructure/aws/cli-and-ssh-setup.md) | Administrative access configuration |
| [Management Node](infrastructure/aws/management-node.md) | Management tooling and operational setup |
| [Ansible Automation](ansible/README.md) | Kubernetes provisioning workflow |

### Platform Services

| Document | Description |
|---|---|
| [Argo CD Bootstrap](gitops/bootstrap/argocd/README.md) | GitOps deployment and metrics integration |
| [NGINX Gateway](infrastructure/nginx/README.md) | Centralized HTTPS dashboard access |
| [Monitoring and Observability](gitops/workloads/monitoring/README.md) | Prometheus, Grafana and Alertmanager |

### Operational Runbooks

| Document | Description |
|---|---|
| [Infrastructure Incidents](runbooks/issue.md) | Infrastructure troubleshooting history |
| [Operational Practices](runbooks/bestpractices.md) | Reliability and security practices |
| [Cluster Health Checks](runbooks/cluster-health-check.md) | Kubernetes readiness validation |
| [Calico Troubleshooting](runbooks/calico-network-troubleshooting.md) | Container networking diagnostics |
| [GitOps Lifecycle](docs/runbooks/gitops-lifecycle.md) | Synchronization, pruning and recovery |
| [Argo CD Security](docs/runbooks/argocd-security.md) | Credential rotation and certificate trust |
| [GitOps Troubleshooting](docs/runbooks/gitops-troubleshooting.md) | GitOps operational diagnostics |
| [Monitoring Troubleshooting](docs/runbooks/monitoring-troubleshooting.md) | Monitoring incidents and recovery procedures |

## Validation Summary

| Capability | Recorded Result |
|---|---|
| Kubernetes cluster readiness | 3/3 nodes Ready |
| Cross-node Pod communication | Validated |
| Kubernetes DNS resolution | Validated |
| Existing-state Ansible idempotency | Zero changes and zero failures |
| GitOps automated synchronization | Validated |
| Git-based workload scaling | Validated |
| GitOps pruning | Validated |
| Git revert recovery | Validated |
| Configuration drift correction | Observed |
| HTTPS gateway routing | Four application routes |
| Prometheus scrape targets | 32/32 UP |
| Argo CD metrics endpoints | 4/4 UP |
| Grafana Prometheus data source | Validated |
| Grafana Alertmanager API connectivity | Validated |
| Argo CD Grafana dashboard | Imported and working |
| Planned EC2 stop/start recovery | Validated |

These results represent recorded laboratory validation rather
than a production SLA or comprehensive security assessment.

## Architectural Trade-offs

The platform deliberately balances operational realism,
engineering objectives and AWS infrastructure costs.

| Decision | Rationale | Trade-off |
|---|---|---|
| Self-managed Kubernetes | Demonstrate cluster administration | Increased operational responsibility |
| Single Availability Zone | Reduce cost and complexity | No AZ-level resilience |
| Single control plane | Minimize infrastructure footprint | No control-plane HA |
| Dedicated management node | Separate administrative operations | Additional EC2 instance |
| NGINX gateway | Avoid dedicated load balancer cost | Single gateway failure point |
| Self-signed TLS | Simplify laboratory certificate setup | Manual client trust |
| Private HTTP monitoring backends | Reduce certificate management overhead | No end-to-end TLS |
| Ephemeral monitoring storage | Reduce storage complexity | Monitoring data loss risk |
| Short metrics retention | Limit disk consumption | Limited historical analysis |
| No Redis exporter | Conserve resources | Reduced Redis-specific metrics |
| No EFK stack | Avoid unnecessary resource overhead | No centralized logging |
| No Slack integration | Limit final project scope | No external incident notifications |

The decision to exclude EFK was based on the laboratory scope,
additional resource requirements and cost considerations.

It does not represent a measured EFK capacity benchmark.

The Kubernetes infrastructure continues to generate logs,
which can be inspected using existing Kubernetes and host
administration tools.

## Project Status

**Completed within the defined laboratory scope.**

- [x] AWS infrastructure and centralized management.
- [x] Dynamic EC2 discovery and SSH verification.
- [x] Modular Kubernetes automation.
- [x] Kubernetes cluster readiness validation.
- [x] Cross-node networking and DNS validation.
- [x] Existing-state Ansible idempotency testing.
- [x] Helm and Argo CD bootstrap.
- [x] GitOps lifecycle demonstration.
- [x] Centralized HTTPS management gateway.
- [x] Administrator credential rotation.
- [x] Prometheus, Grafana and Alertmanager deployment.
- [x] Kubernetes control-plane metrics integration.
- [x] Argo CD metrics integration.
- [x] Prometheus scrape target validation.
- [x] Argo CD Grafana dashboard integration.
- [x] Dashboard JSON version control.
- [x] Planned infrastructure shutdown and startup recovery.
- [x] Architecture and operational documentation.

Additional infrastructure and observability tools are intentionally
excluded from the completed project scope.

## Production Readiness Roadmap

The following enhancements remain outside the completed
laboratory implementation.

### Infrastructure and Availability

- Infrastructure as Code for AWS resource provisioning.
- Multi-AZ infrastructure.
- Highly available Kubernetes control plane.
- Highly available Argo CD and monitoring components.
- Private workload subnets.
- Stable DNS-based gateway access.
- Managed or highly available load balancing.

### Security

- Trusted certificate issuance and automated renewal.
- End-to-end backend TLS.
- Centralized identity management and SSO.
- Fine-grained Kubernetes and Argo CD RBAC.
- External secret management.
- Kubernetes Secret encryption at rest.
- Explicit network policies.
- Root-owned gateway configuration deployment.

### Observability

- Persistent Prometheus and Grafana storage.
- Declarative custom dashboard provisioning.
- Longer metrics retention.
- Lightweight centralized logging using Fluent Bit and Loki.
- External alert notification integrations.
- Service-level indicators and objectives.

### Operational Reliability

- Automated control-plane metrics configuration.
- Complete fresh-cluster rebuild validation.
- Worker expansion testing.
- Backup and restoration validation.
- Controlled failure injection.
- Capacity and performance benchmarking.
- Disaster recovery exercises.
- Measured recovery objectives.

These are future engineering improvements, not claims of
implemented production capabilities.

## Project Objective

Demonstrate the ability to design, automate, administer, secure,
observe, troubleshoot and recover Kubernetes infrastructure.

The project prioritizes practical engineering depth, reproducible
configuration, operational evidence and transparent architectural
trade-offs rather than technology accumulation.

## License

[MIT License](LICENSE)

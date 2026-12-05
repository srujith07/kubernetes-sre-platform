# Kubernetes SRE Platform

## Project Overview

A production-inspired, self-managed Kubernetes infrastructure
platform on AWS, focusing on infrastructure automation, GitOps,
observability, automated alerting, centralized logging and
incident response.

The project demonstrates practical Site Reliability Engineering
(SRE) and DevOps practices through the design, deployment,
operation and troubleshooting of Kubernetes infrastructure.

The platform is designed with an emphasis on security,
reproducibility, maintainability and operational reliability.

**Current status (2026-12-05):** Three-node Kubernetes cluster rebuilt and validated. All nodes are Ready, internal DNS and cross-node Pod connectivity passed, and the worker registration playbook passed an existing-cluster idempotency test. GitOps and observability are planned next.

## Architecture

```mermaid
flowchart TD
    USER[SRE Engineer] -->|Restricted Public SSH| MGMT

    subgraph AWS["AWS Infrastructure"]
        subgraph VPC["Custom VPC"]
            MGMT["Management Node<br/>Ansible · AWS CLI · Git"]

            subgraph K8S["Kubernetes Cluster"]
                CP[controlplane]
                W1[worker-01]
                W2[worker-02]

                CP --- W1
                CP --- W2
            end

            MGMT -->|Private SSH| CP
            MGMT -->|Private SSH| W1
            MGMT -->|Private SSH| W2
            MGMT -->|Permitted Private API Path| CP
        end
    end

    MGMT -->|Infrastructure Discovery| API[AWS EC2 API]
    MGMT <-->|Version Control| GIT[GitHub]
```

Infrastructure administration is centralized on a dedicated
management EC2 instance, separate from the Kubernetes cluster.

Kubernetes nodes are managed through private VPC connectivity
without exposing the Kubernetes API directly to the internet.
Direct public SSH to cluster nodes has been removed. The
management security group is the sole configured external
administrative SSH entry point. Direct kubectl and Helm
access from the management node is still planned; kubectl
currently runs on the control plane through Ansible.

## Infrastructure Overview

| Component | Configuration |
|---|---|
| Cloud Provider | AWS |
| Region | eu-west-1 (Ireland) |
| Network | Custom VPC |
| Management Node | 1 × t3.small |
| Control Plane | 1 × t3.medium |
| Worker Nodes | 2 × t3.medium |
| Operating System | Ubuntu 24.04 LTS |
| Kubernetes Provisioning | kubeadm and Ansible |
| Container Runtime | containerd |
| Container Networking | Calico |
| AWS Authentication | IAM Identity Center |
| Infrastructure Access | SSH and private IP communication |

## Technology Stack

| Technology | Purpose | Status |
|---|---|---|
| AWS EC2 and VPC | Cloud infrastructure | Implemented |
| IAM Identity Center | Temporary AWS authentication | Implemented |
| Ansible | Infrastructure automation | Implemented |
| Bash and jq | Infrastructure discovery and inventory generation | Implemented |
| Kubernetes | Container orchestration | Implemented and validated |
| containerd | Container runtime | Implemented |
| Calico | Kubernetes networking | Implemented and validated |
| Git and GitHub | Version control | Implemented |
| Helm | Kubernetes package management | Planned |
| Argo CD | GitOps and continuous delivery | Planned |
| Prometheus | Metrics collection and monitoring | Planned |
| Grafana | Observability dashboards | Planned |
| Alertmanager | Alert routing and management | Planned |
| Slack | Incident notifications | Planned |
| Elasticsearch | Centralized log storage | Planned |
| Fluentd | Log collection and forwarding | Planned |
| Kibana | Log visualization and investigation | Planned |

## Infrastructure Automation

Infrastructure discovery and configuration are automated
using AWS CLI, Bash, jq and Ansible.

### Automated Provisioning Workflow

```mermaid
flowchart TD
    A[Provision EC2 Instances] --> B[Discover Instances Using AWS Tags]
    B --> C[Validate Network Prerequisites]
    C --> D[Verify SSH Host Fingerprints]
    D --> E[Generate Ansible Inventory]
    E --> F[Configure Hostnames and Hosts Resolution]
    F --> G[Configure OS Prerequisites]
    G --> H[Install Containerd]
    H --> I[Install Kubernetes Components]
    I --> J[Initialize Control Plane]
    J --> K[Configure Kubeconfig]
    K --> L[Deploy Calico]
    L --> P[Validate Worker API Connectivity]
    P --> Q[Identify Uninitialized Workers]
    Q --> M[Conditionally Generate Token and Join Workers]
    M --> R[Validate Worker Readiness]
    R --> N[Validate Cluster Health and DNS]
```

Individual provisioning stages are implemented through
modular Ansible playbooks.

AWS infrastructure is currently provisioned manually,
while node discovery and system configuration are automated.

### Key Automation Features

- Tag-based EC2 instance discovery.
- Dynamic private IP inventory generation.
- Automated SSH host fingerprint verification.
- Duplicate hostname and IP address validation.
- AWS source/destination check validation.
- Dynamic hostname configuration.
- Jinja2-based /etc/hosts generation.
- Configuration-driven service restart handlers.
- Safety assertions and conditional task execution.
- Bounded worker-to-control-plane TCP 6443 connectivity checks.
- Dynamic grouping of workers requiring registration.
- Temporary Kubernetes worker registration tokens generated only when required.
- Registration error handling without exposing bootstrap credentials.
- Readiness checks for every expected worker.
- Sensitive output protection.
- Reusable provisioning playbooks.

Individual instance IDs, hostnames and IP addresses are
not hardcoded in the provisioning automation.

### Worker Registration and Expansion

The worker playbook checks local kubelet configuration and API
connectivity before registration. It creates a 15-minute bootstrap
token only when at least one worker requires registration, then
validates readiness for every expected worker.

An execution against the existing healthy cluster completed with
zero changes, zero failures and zero unreachable hosts. Token
creation and registration were skipped on initialized nodes.

Additional workers can be discovered by their AWS tags without
hardcoded inventory changes. The intended expansion procedure
includes hostname configuration, prerequisite installation and
conditional registration. Fresh worker expansion and deliberate
connectivity failure tests remain pending. Local kubelet.conf
existence is an initialization indicator, not proof of valid
cluster membership; the readiness check helps detect discrepancies.

See [Ansible Automation](ansible/README.md) for the full procedure.

## Security Practices

The platform incorporates the following security practices:

- Custom VPC and dedicated security groups.
- Restricted public SSH access to the management node only.
- No direct public SSH or Kubernetes API access to cluster nodes.
- Self-referencing cluster security group for internal node traffic.
- Private IP-based Kubernetes administration.
- Security group referencing.
- SSH host fingerprint verification against AWS console output.
- SSH host key checking enabled.
- Restricted private key permissions.
- Temporary AWS SSO credentials.
- Least-privilege AWS discovery permissions.
- Restricted Kubernetes administrator credential permissions.
- Sensitive files excluded from version control.
- Separation of management and workload infrastructure.

No permanent AWS access keys are required for the implemented
infrastructure discovery workflow.

## Project Progress

### Phase 1: AWS Infrastructure

- [x] Create custom VPC and subnet
- [x] Configure internet gateway and routing
- [x] Configure security groups
- [x] Provision Kubernetes EC2 instances
- [x] Configure IAM Identity Center
- [x] Establish dedicated management infrastructure
- [x] Standardize EC2 resource tagging
- [x] Configure private network administration
- [x] Remove direct public SSH access to Kubernetes nodes

### Phase 2: Infrastructure Automation and Kubernetes

- [x] Automate EC2 discovery
- [x] Automate SSH host fingerprint verification
- [x] Generate Ansible inventory dynamically
- [x] Validate Ansible connectivity
- [x] Automate hostnames and /etc/hosts configuration
- [x] Configure OS prerequisites
- [x] Install and configure containerd
- [x] Install Kubernetes components
- [x] Initialize Kubernetes control plane
- [x] Configure control-plane kubeconfig
- [x] Deploy Calico on rebuilt cluster
- [x] Join worker nodes to rebuilt cluster
- [x] Validate three-node cluster readiness
- [x] Validate internal DNS resolution
- [x] Validate bidirectional cross-node Pod communication
- [x] Implement worker API connectivity prechecks
- [x] Implement conditional bootstrap token generation
- [x] Validate existing-cluster worker playbook idempotency
- [ ] Centralize component versions and enforce package version pinning
- [ ] Implement master orchestration playbook
- [ ] Test fresh worker expansion and deliberate connectivity failure

### Phase 3: GitOps

- [ ] Configure Helm and kubectl on management node
- [ ] Deploy Argo CD
- [ ] Configure GitOps application delivery
- [ ] Implement application synchronization
- [ ] Test configuration drift detection
- [ ] Validate automated reconciliation and recovery

### Phase 4: Monitoring and Alerting

- [ ] Deploy Prometheus
- [ ] Configure Grafana dashboards
- [ ] Configure Alertmanager
- [ ] Integrate Slack notifications
- [ ] Configure Kubernetes infrastructure alerts
- [ ] Monitor Argo CD application synchronization
- [ ] Test alert generation and notification delivery

### Phase 5: Centralized Logging

- [ ] Deploy Elasticsearch
- [ ] Configure Fluentd log collection
- [ ] Deploy Kibana
- [ ] Validate centralized Kubernetes logs
- [ ] Investigate simulated incidents using logs

### Phase 6: Reliability and Incident Response

- [ ] Simulate application failures
- [ ] Simulate infrastructure failures
- [ ] Validate monitoring and alerting
- [ ] Test application recovery
- [ ] Document incident response procedures
- [ ] Validate end-to-end infrastructure reproducibility

## Cluster Validation

Observed on 2026-12-05 following the cluster rebuild:

| Check | Result |
|---|---|
| Kubernetes nodes | 3/3 Ready |
| System Pods | 23/23 Running and Ready |
| Container restarts | 0 |
| Calico node agents | 3/3 Running |
| CoreDNS replicas | 2/2 Running |
| DNS resolution from both workers | Passed |
| Bidirectional cross-node Pod connectivity | Passed; 0% packet loss in each direction (4 packets each) |
| Worker API connectivity prechecks | Passed |
| Existing-cluster worker playbook | 0 changes, 0 failures, 0 unreachable |

Recorded component versions: Kubernetes v1.36.7, Calico v3.33.1,
containerd 2.2.1 (previously validated), Ansible Core 2.16.3.
These are observed versions, not a fully enforced package lock.

See the [Cluster Health Check Runbook](runbooks/cluster-health-check.md)
for commands and detailed validation results. These checks are a
point-in-time functional validation, not continuous monitoring or
an availability guarantee.

## Troubleshooting and Engineering Experience

### Incident 1: Cross-Node Networking and DNS Failure

During the initial Kubernetes deployment, pod-to-pod
communication across nodes and internal DNS resolution failed.

Investigation identified AWS source/destination checks as
incompatible with the selected Calico cross-subnet networking
configuration in the deployed single-subnet topology.

Disabling source/destination checks on Kubernetes EC2 instances
resolved the issue.

Preventive validation was subsequently incorporated into
the infrastructure discovery automation.

### Incident 2: Centralized Management Architecture

The initial management approach depended on configuring
individual workstations with AWS CLI, Ansible, SSH keys,
inventory files and Kubernetes access.

SSH tunnelling was evaluated as an alternative for private
Kubernetes API access. Local port forwarding was established,
but end-to-end API connectivity was not successfully validated.

A dedicated management EC2 instance was introduced to reduce
workstation dependencies and centralize infrastructure
administration.

### Incident 3: Worker Registration Failure

During the rebuilt cluster deployment, both workers failed to
register. Ansible SSH connectivity was healthy, but TCP checks
from the workers to the control-plane API on port 6443 timed out.

Investigation identified a missing self-referencing inbound rule
on the Kubernetes security group. The API port was permitted from
the management security group, but not from the workers themselves.
Restoring the internal rule resolved the registration failure
without opening additional public ports or resetting the cluster.

Preventive improvement: the worker registration playbook now checks
API connectivity before joining, conditionally creates temporary
bootstrap tokens and validates worker readiness. Existing-cluster
idempotency was successfully tested; the new registration and
failure paths still require controlled testing.

Detailed incident analysis: [Issue 12](runbooks/issue.md).

### Engineering Improvement: Infrastructure Rebuild

The initial Kubernetes nodes used automatically generated
EC2 hostnames.

Instead of renaming initialized Kubernetes nodes and risking
node identity inconsistencies, the Kubernetes infrastructure
was recreated before application deployment.

The provisioning workflow was improved to include:

- Standardized resource tagging.
- Dynamic private IP discovery.
- Automated inventory generation.
- Hostname configuration before Kubernetes initialization.
- Dynamic /etc/hosts configuration.
- Network prerequisite validation.

Existing Ansible playbooks were reused on the replacement
infrastructure.

This demonstrates the importance of provisioning order,
repeatable automation and controlled infrastructure changes.

## Repository Structure

```text
kubernetes-sre-platform/
├── README.md
├── LICENSE
├── infrastructure/
│   └── aws/
│       ├── network-setup.md
│       ├── iam-setup.md
│       ├── cli-and-ssh-setup.md
│       └── management-node.md
├── ansible/
│   ├── README.md
│   ├── scripts/
│   │   └── verify-host-keys.sh
│   └── playbooks/
│       ├── hostnames.yml
│       ├── prerequisites.yml
│       ├── containerd.yml
│       ├── kubernetes.yml
│       ├── control-plane.yml
│       ├── kubeconfig.yml
│       ├── calico.yml
│       └── workers.yml
└── runbooks/
    ├── issue.md
    ├── cluster-health-check.md
    └── bestpractices.md
```

Additional GitOps and observability directories will be
introduced as their implementations progress.

Generated inventory files and sensitive credentials are
intentionally excluded from version control.

## Documentation

| Document | Description |
|---|---|
| [AWS Network Setup](infrastructure/aws/network-setup.md) | VPC, networking, security groups and EC2 configuration |
| [Management Node](infrastructure/aws/management-node.md) | Centralized management architecture |
| [IAM Setup](infrastructure/aws/iam-setup.md) | AWS authentication and permission configuration |
| [AWS CLI and SSH](infrastructure/aws/cli-and-ssh-setup.md) | AWS CLI and secure SSH setup |
| [Ansible Automation](ansible/README.md) | Detailed Kubernetes provisioning workflow |
| [Troubleshooting Runbook](runbooks/issue.md) | Infrastructure troubleshooting and incident investigation |
| [Cluster Health Check](runbooks/cluster-health-check.md) | Node readiness, system health, DNS and cross-node network validation |
| [Best Practices](runbooks/bestpractices.md) | Operational and security practices |

## Production Considerations

This project is a cost-conscious, production-inspired
SRE learning environment.

It is not intended to represent a fully hardened,
highly available production deployment.

Current limitations include:

- Single availability zone.
- Single Kubernetes control-plane node.
- Public subnet deployment.
- Single management instance.
- Interactive AWS SSO authentication.
- Reused SSH credentials.
- Unrestricted outbound security group traffic.
- Shared Kubernetes security group with broad internal traffic permissions.
- Public IPv4 addresses and restricted management-node public SSH.
- Package versions not fully pinned.
- Worker expansion and deliberate failure paths not yet tested.
- Observability and GitOps components not yet deployed.
- Manual AWS infrastructure provisioning.
- Individual execution of provisioning playbooks.

Future architectural improvements include:

- Terraform-based infrastructure provisioning.
- Private subnets.
- Multi-AZ infrastructure.
- Highly available Kubernetes control plane.
- Dedicated management-to-cluster credentials.
- Centralized access auditing.
- Least-privilege Kubernetes RBAC.
- Centralized component version management and exact package pinning.
- Fully automated provisioning and validation.
- Granular security groups and Kubernetes NetworkPolicies.
- Automated infrastructure drift detection.
- Disaster recovery and backup strategies.

## Project Objective

Demonstrate practical Site Reliability Engineering skills
through:

- Infrastructure design and automation.
- Secure infrastructure administration.
- Kubernetes cluster provisioning and operations.
- GitOps-based application delivery.
- Metrics-based monitoring and alerting.
- Centralized logging and troubleshooting.
- Incident investigation and recovery.
- Reproducible infrastructure configuration.
- Operational documentation.

The project prioritizes understanding engineering decisions,
validating implementations and documenting real operational
experience rather than simply installing tools.

## Project Status

Actively under development.

AWS infrastructure, centralized management automation and
Kubernetes provisioning are implemented. The rebuilt three-node
cluster passed functional health and network validation. Preventive
worker connectivity checks and existing-cluster idempotency
are validated.

Next: centralize component versions, implement the master
provisioning playbook, configure kubectl and Helm on the management
node, and bootstrap Argo CD.

GitOps, observability, centralized logging and incident
response implementations are upcoming milestones.

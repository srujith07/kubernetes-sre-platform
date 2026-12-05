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

## Architecture

```mermaid
flowchart TD
    USER[SRE Engineer] -->|Secure SSH| MGMT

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
            MGMT -->|Private Kubernetes API| CP
        end
    end

    MGMT -->|Infrastructure Discovery| API[AWS EC2 API]
    MGMT <-->|Version Control| GIT[GitHub]
```

Infrastructure administration is centralized on a dedicated
management EC2 instance, separate from the Kubernetes cluster.

Kubernetes nodes are managed through private VPC connectivity
without exposing the Kubernetes API directly to the internet.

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
| Kubernetes | Container orchestration | Rebuild in progress |
| containerd | Container runtime | Implemented |
| Calico | Kubernetes networking | Rebuild validation pending |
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
    L --> M[Join Worker Nodes]
    M --> N[Validate Cluster Health and DNS]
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
- Temporary Kubernetes worker registration tokens.
- Sensitive output protection.
- Reusable provisioning playbooks.

Individual instance IDs, hostnames and IP addresses are
not hardcoded in the provisioning automation.

## Security Practices

The platform incorporates the following security practices:

- Custom VPC and dedicated security groups.
- Restricted public SSH access.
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
- [ ] Deploy Calico on rebuilt cluster
- [ ] Join worker nodes to rebuilt cluster
- [ ] Validate three-node cluster readiness
- [ ] Validate internal DNS resolution
- [ ] Implement master orchestration playbook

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
- Fully automated provisioning and validation.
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

AWS infrastructure and centralized management automation
are implemented. Kubernetes cluster rebuild and validation
are currently in progress.

GitOps, observability, centralized logging and incident
response implementations are upcoming milestones.

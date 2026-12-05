# AWS Infrastructure Setup

## 1. Overview

A custom AWS network environment hosts a self-managed,
three-node Kubernetes cluster provisioned using kubeadm
and Ansible.

A dedicated management EC2 instance provides centralized
infrastructure administration and platform deployment.

The architecture focuses on secure administrative access,
network segmentation, automated infrastructure discovery
and reproducible Kubernetes provisioning.

The Kubernetes cluster has successfully passed node readiness,
system component health, DNS resolution and bidirectional
cross-node Pod communication tests.

## 2. Network Configuration

| Resource | Configuration |
|---|---|
| Region | eu-west-1 (Ireland) |
| VPC | sre-platform-vpc |
| VPC CIDR | 10.11.0.0/16 |
| Public Subnet | sre-public-subnet-01 |
| Subnet CIDR | 10.11.48.0/24 |
| Internet Gateway | sre-platform-igw |
| Route Table | sre-public-rt |
| Kubernetes Security Group | sre-k8s-cluster-sg |
| Management Security Group | sre-management-sg |

## 3. Network Architecture

```mermaid
flowchart TD
    A[SRE Workstation]

    subgraph VPC["sre-platform-vpc - 10.11.0.0/16"]

        IGW[Internet Gateway]
        RT[Public Route Table]

        subgraph SUBNET["Public Subnet - 10.11.48.0/24"]

            subgraph MSG["sre-management-sg"]
                M[sre-management-node]
            end

            subgraph KSG["sre-k8s-cluster-sg"]
                CP[controlplane]
                W1[worker-01]
                W2[worker-02]

                CP <-->|Internal Traffic| W1
                CP <-->|Internal Traffic| W2
                W1 <-->|Internal Traffic| W2
            end

            M -->|Private SSH 22| CP
            M -->|Private SSH 22| W1
            M -->|Private SSH 22| W2
            M -->|Private API 6443| CP
        end

        IGW --- RT
        RT --- SUBNET
    end

    A -->|Restricted SSH 22| IGW
    IGW --> M
```

### Administrative Access Flow

```mermaid
flowchart LR
    A[SRE Workstation]
    B[Management Node]
    C[Kubernetes Nodes]

    A -->|Restricted Public SSH| B
    B -->|Private SSH and Kubernetes API| C
```

Administrative access to Kubernetes nodes is centralized
through the dedicated management instance.

Direct public SSH access to Kubernetes nodes is not
permitted by the configured Kubernetes security group.

## 4. Routing

| Destination | Target |
|---|---|
| 10.11.0.0/16 | Local |
| 0.0.0.0/0 | Internet Gateway |

The public subnet is explicitly associated with the custom
route table.

Communication between the management node and Kubernetes
nodes uses private IPv4 addresses within the VPC.

Public IPv4 addresses are retained for outbound internet
connectivity, including operating system package downloads
and container image retrieval.

A NAT Gateway is not required in the current architecture.

The presence of a public IP address does not automatically
permit unsolicited inbound connections. Inbound access
remains controlled by the associated security groups.

## 5. Security Group Configuration

### 5.1 Management Security Group

Name: `sre-management-sg`

Associated resource:

- sre-management-node

#### Inbound Rules

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | Trusted administrator public IP /32 | SSH access to management node |

#### Outbound Rules

| Protocol | Port | Destination |
|---|---|---|
| All | All | 0.0.0.0/0 |

The management node is the centralized administrative
entry point for the Kubernetes infrastructure.

SSH access is restricted to trusted administrator
public IP addresses.

### 5.2 Kubernetes Security Group

Name: `sre-k8s-cluster-sg`

Associated resources:

- controlplane
- worker-01
- worker-02

#### Inbound Rules

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | sre-management-sg | Ansible and SSH administration |
| TCP | 6443 | sre-management-sg | Kubernetes API administration |
| All | All | sre-k8s-cluster-sg | Internal Kubernetes node communication |

#### Outbound Rules

| Protocol | Port | Destination |
|---|---|---|
| All | All | 0.0.0.0/0 |

Direct public SSH access is no longer configured in
the Kubernetes security group.

The Kubernetes API server is not exposed directly
to the public internet.

Because all three Kubernetes nodes share the same security
group, the management API rule applies to all three nodes,
although only the control plane requires port 6443.

### 5.3 Security Group Referencing

Security group references authorize communication based
on security group membership rather than hardcoded
instance IP addresses.

This allows the management instance to be replaced without
modifying the Kubernetes security group rules, provided the
replacement instance uses the same management security group.

The Kubernetes security group contains a self-referencing
inbound rule.

Attaching multiple instances to the same security group
does not automatically authorize traffic between them.

The self-referencing rule explicitly permits internal
communication among the Kubernetes nodes.

### 5.4 Internal Cluster Communication

Kubernetes requires communication between the control plane
and worker nodes for cluster registration, node management,
networking and workload execution.

Important ports include:

| Protocol | Port | Purpose |
|---|---|---|
| TCP | 6443 | Kubernetes API server |
| TCP | 10250 | Kubelet API |
| TCP | 2379-2380 | etcd communication |
| TCP | 5473 | Calico Typha |
| UDP | 4789 | Calico VXLAN |

These ports have different source and destination
requirements in a granular security architecture.

The current lab uses a shared Kubernetes security group
with a self-referencing rule to simplify internal
cluster communication.

The selected Calico cross-subnet VXLAN configuration
also permits unencapsulated Pod traffic within the
same subnet.

Restricting infrastructure ports alone would therefore
not necessarily account for all application Pod traffic.

The broad internal rule is an intentional design choice
for the current lab.

It does not represent a fully least-privilege
production network architecture.

### 5.5 Network Access Matrix

| Source | Destination | Traffic | Access |
|---|---|---|---|
| Trusted workstation | Management node | TCP 22 | Allowed |
| Management node | Kubernetes nodes | TCP 22 | Allowed |
| Management node | Kubernetes security group | TCP 6443 | Allowed |
| Kubernetes nodes | Other Kubernetes nodes | Internal traffic | Allowed |
| Public internet | Kubernetes nodes | Direct SSH | Not permitted |
| Public internet | Kubernetes API | TCP 6443 | Not permitted |
| Public internet | Management node | Unauthorized inbound traffic | Not permitted |

These access decisions describe the configured security
group rules. Application authentication, authorization
and operating system controls remain separate requirements.

## 6. EC2 Configuration

| Node | Instance Type | Memory | Responsibility |
|---|---|---|---|
| controlplane | t3.medium | 4 GiB | Kubernetes control plane |
| worker-01 | t3.medium | 4 GiB | Kubernetes workloads |
| worker-02 | t3.medium | 4 GiB | Kubernetes workloads |
| sre-management-node | t3.small | 2 GiB | Infrastructure administration |

### Common Configuration

- Operating system: Ubuntu 24.04 LTS.
- Public IPv4 assignment: Enabled.
- Custom VPC and subnet.
- SSH key-based authentication.
- Role-specific security group assignment.

### Kubernetes Nodes

- Storage: 20 GiB per instance.
- One control-plane node.
- Two worker nodes.
- Kubernetes provisioned using Ansible and kubeadm.
- Containerd used as the container runtime.
- Calico used as the container network interface.
- Hostnames configured before Kubernetes initialization.

The management node is not a member of the
Kubernetes cluster.

## 7. Resource Tagging Standard

| Tag | Control Plane | Worker 01 | Worker 02 | Management |
|---|---|---|---|---|
| Name | controlplane | worker-01 | worker-02 | sre-management-node |
| Project | kubernetes-sre-platform | kubernetes-sre-platform | kubernetes-sre-platform | kubernetes-sre-platform |
| Role | control-plane | worker | worker | management |
| ManagedBy | ansible | ansible | ansible | Not assigned |

Resource tags support automated instance discovery and
Ansible inventory generation.

The discovery automation uses:

- Project tag to identify project resources.
- Role tag to identify Kubernetes node responsibilities.
- Name tag to determine inventory names and Linux hostnames.

Instance IDs and IP addresses are dynamically retrieved
through the AWS EC2 API.

Individual node names, instance IDs and IP addresses
are not hardcoded in provisioning playbooks.

Management infrastructure is excluded from Kubernetes
node discovery.

Unique Name tags are required for Kubernetes nodes.
The discovery script validates uniqueness before
generating the inventory.

### Future Worker Expansion

Additional worker nodes should follow the existing
tagging convention.

Example:

| Tag | Value |
|---|---|
| Name | worker-03 |
| Project | kubernetes-sre-platform |
| Role | worker |
| ManagedBy | ansible |

New workers must use the appropriate Kubernetes
security group and networking configuration.

The automated discovery script is designed to include
additional workers without requiring hardcoded inventory
changes.

The complete worker expansion workflow has not yet been
validated with an additional EC2 instance.

## 8. Source/Destination Check Configuration

AWS enables source/destination checks on EC2 instances
by default.

For the Calico networking configuration used in this
project, these checks must be disabled on Kubernetes nodes.

| Node | Source/Destination Check |
|---|---|
| controlplane | Disabled |
| worker-01 | Disabled |
| worker-02 | Disabled |
| sre-management-node | Enabled |

### Configuration Procedure

1. Open the AWS EC2 console.
2. Select a Kubernetes instance.
3. Navigate to Actions > Networking.
4. Select Change source/destination check.
5. Disable the check and save.
6. Repeat for all Kubernetes nodes.

### Technical Reason

Calico uses cross-subnet VXLAN encapsulation in the
selected networking configuration.

Pod traffic between nodes within the same subnet can
travel without VXLAN encapsulation.

AWS source/destination checks can reject forwarded
traffic whose source or destination is not the EC2
instance's own IP address.

This previously caused cross-node Pod communication
and Kubernetes DNS resolution failures.

Disabling source/destination checks resolved the issue.

The automated infrastructure discovery script validates
this configuration before generating the Ansible inventory.

The management node retains source/destination checking
because it does not forward Kubernetes Pod traffic.

## 9. Kubernetes Network Addressing

| Network | CIDR |
|---|---|
| AWS VPC | 10.11.0.0/16 |
| EC2 Subnet | 10.11.48.0/24 |
| Kubernetes Pod Network | 192.168.0.0/16 |
| Kubernetes Service Network | 10.96.0.0/12 |

Non-overlapping network ranges are used to prevent
address conflicts between infrastructure, Pods and
Kubernetes Services.

Kubernetes Pod IP addresses are dynamically allocated
by the container network interface.

Diagnostic Pod IP addresses must not be reused as
static infrastructure configuration.

## 10. Network Prerequisite Automation

### 10.1 Automated Infrastructure Discovery

Script location:

`ansible/scripts/verify-host-keys.sh`

The discovery script validates:

- Running Kubernetes instances.
- Required resource tags.
- Unique node names.
- Unique private IP addresses.
- Disabled source/destination checks.
- Trusted ED25519 SSH host fingerprints.

The Ansible inventory is generated only after successful
host verification.

### 10.2 Worker API Connectivity Validation

Playbook location:

`ansible/playbooks/workers.yml`

The worker registration playbook validates TCP connectivity
from each worker to the control-plane API server before
attempting Kubernetes registration.

The control-plane private IP address is dynamically
retrieved from Ansible inventory.

| Parameter | Configuration |
|---|---|
| Destination | Control-plane private IP |
| Protocol | TCP |
| Port | 6443 |
| Connection Timeout | 5 seconds |
| Overall Wait Timeout | 15 seconds |

The Ansible wait_for module provides bounded connectivity
validation and a meaningful error message if the API
endpoint is unreachable.

The playbook also:

- Detects locally initialized workers.
- Groups workers requiring registration dynamically.
- Generates bootstrap tokens only when required.
- Protects sensitive bootstrap credentials.
- Validates the readiness of expected worker nodes.

The updated playbook successfully passed an execution
against the existing healthy cluster.

Observed results:

- Worker API connectivity checks passed.
- Bootstrap token generation was skipped.
- Existing worker registration was skipped.
- Both worker nodes passed readiness validation.
- Zero configuration changes.
- Zero failures.

The fresh worker registration path and deliberate
connectivity failure path remain to be tested.

## 11. Network Incident History

### 11.1 Calico Cross-Node Communication Failure

During the initial cluster deployment, cross-node Pod
communication and Kubernetes DNS resolution failed.

The issue was associated with AWS source/destination
checks and the selected Calico networking mode.

Resolution:

- Disabled source/destination checks on Kubernetes nodes.
- Validated cross-node Pod communication.
- Validated Kubernetes DNS resolution.
- Added source/destination validation to the discovery script.

The rebuilt cluster subsequently passed DNS and
bidirectional Pod connectivity tests.

### 11.2 Kubernetes Worker Registration Failure

During provisioning of the recreated Kubernetes cluster,
both workers failed during kubeadm join.

TCP connectivity tests confirmed that workers could not
reach the control-plane API server on port 6443.

Root cause:

The Kubernetes security group was missing its
self-referencing inbound rule.

Although TCP port 6443 was permitted from the management
security group, the worker nodes were not authorized
as traffic sources.

Resolution:

- Restored the self-referencing Kubernetes security
  group rule.
- Retained separate management and Kubernetes
  security groups.
- Successfully registered both worker nodes.
- Validated node readiness and functional networking.
- Added preventive API connectivity validation to
  the worker registration playbook.

No additional public inbound access was required.

Detailed incident analysis:

[Infrastructure Incident Runbook](../../runbooks/issue.md)

## 12. Network and Cluster Validation

Validation date: 2026-12-05

The recreated Kubernetes cluster successfully passed
the following checks.

| Validation | Observed Result |
|---|---|
| Management-to-node Ansible connectivity | 3/3 Successful |
| Kubernetes node readiness | 3/3 Ready |
| System Pods | 23/23 Running and Ready |
| Container restarts | 0 |
| Calico node agents | 3/3 Running |
| CoreDNS replicas | 2/2 Running |
| kube-proxy | 3/3 Running |
| Worker-to-API connectivity precheck | Successful |
| DNS resolution from worker-01 | Successful |
| DNS resolution from worker-02 | Successful |
| Bidirectional cross-node Pod communication | Successful |
| Worker playbook idempotency test | Passed |

### Recorded Network Test Results

| Direction | Packets Sent | Packets Received | Packet Loss | Average RTT |
|---|---:|---:|---:|---:|
| worker-01 to worker-02 | 4 | 4 | 0% | 0.563 ms |
| worker-02 to worker-01 | 4 | 4 | 0% | 0.744 ms |

The recorded latency measurements represent a small
diagnostic sample, not a network performance benchmark
or service-level objective.

The complete operational validation procedure is documented
in the following runbook:

[Cluster Health Check Runbook](../../runbooks/cluster-health-check.md)

## 13. Architectural Decisions

### Custom VPC

Provides control over network isolation, routing,
address allocation and security groups.

### Public Subnet

Selected to balance infrastructure costs and operational
simplicity without requiring a NAT Gateway.

### Dedicated Management Node

Centralizes infrastructure administration and reduces
dependency on individual workstations.

### Separate Security Groups

Provides network segmentation between management
infrastructure and Kubernetes nodes.

### Restricted Administrative Access

Direct public SSH access to Kubernetes nodes has been
removed from the configured Kubernetes security group.

Infrastructure administration is performed through the
dedicated management node.

### Tag-Based Infrastructure Discovery

Enables reproducible configuration without manually
maintaining instance IDs and IP addresses.

### Private Network Administration

Ansible communication uses private VPC connectivity.

Private Kubernetes API access is permitted from the
management security group for subsequent Helm and
kubectl configuration.

### Internal Cluster Communication

The self-referencing Kubernetes security group rule
supports internal cluster communication without exposing
all ports to the public internet.

### Preventive Network Validation

Worker-to-control-plane connectivity is checked before
Kubernetes worker registration.

This converts an observed infrastructure incident into
a preventive automation control.

## 14. Current Limitations

This architecture is designed as a cost-conscious,
production-inspired SRE lab.

Current limitations include:

- Single availability zone.
- Single Kubernetes control-plane node.
- Public subnet deployment.
- Public IPv4 addresses assigned to EC2 instances.
- Public SSH entry point on the management node,
  restricted to trusted administrator IP addresses.
- Unrestricted outbound security group rules.
- Shared security group for all Kubernetes nodes.
- Broad internal node-to-node traffic permissions.
- Kubernetes API access rule applies to the shared
  cluster security group rather than exclusively to
  the control plane.
- Single management instance.
- Manual AWS infrastructure provisioning.
- Automated security group drift detection is not
  implemented.
- Additional worker expansion has not yet been tested.

## 15. Future Improvements

- Infrastructure provisioning through Terraform.
- Private subnet deployment.
- Multi-availability-zone architecture.
- Highly available Kubernetes control plane.
- Separate control-plane and worker security groups.
- More granular internal network traffic restrictions.
- Kubernetes NetworkPolicies for workload segmentation.
- AWS Systems Manager or private administrative access.
- Centralized access auditing.
- More restrictive outbound network rules.
- Automated security group configuration validation.
- Infrastructure configuration drift detection.
- Automated worker expansion testing.
- Automated post-deployment network health checks.
- Prometheus-based continuous infrastructure monitoring.

## 16. Related Documentation

- [Project Overview](../../README.md)
- [Management Node Architecture](management-node.md)
- [IAM Setup](iam-setup.md)
- [AWS CLI and SSH Setup](cli-and-ssh-setup.md)
- [Ansible Automation](../../ansible/README.md)
- [Cluster Health Check Runbook](../../runbooks/cluster-health-check.md)
- [Infrastructure Incident Runbook](../../runbooks/issue.md)
- [Engineering Best Practices](../../runbooks/bestpractices.md)

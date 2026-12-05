# AWS Infrastructure Setup

## 1. Overview

A custom AWS network environment hosts a self-managed,
three-node Kubernetes cluster provisioned using kubeadm
and Ansible.

A dedicated management EC2 instance provides centralized
infrastructure administration and platform deployment.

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
    A[SRE Workstation] -->|SSH 22| IGW

    subgraph VPC["sre-platform-vpc - 10.11.0.0/16"]
        IGW[Internet Gateway]
        RT[Public Route Table]
        IGW --- RT

        subgraph SUBNET["Public Subnet - 10.11.48.0/24"]

            subgraph MSG["Management Security Group"]
                M[sre-management-node]
            end

            subgraph KSG["Kubernetes Security Group"]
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

        RT --- SUBNET
    end
```

## 4. Routing

| Destination | Target |
|---|---|
| 10.11.0.0/16 | Local |
| 0.0.0.0/0 | Internet Gateway |

The public subnet is explicitly associated with the custom
route table.

Communication between the management node and Kubernetes
nodes uses private IPv4 addresses within the VPC.

## 5. Security Group Configuration

### 5.1 Management Security Group

Name: `sre-management-sg`

#### Inbound Rules

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | Trusted administrator public IP | SSH access |

#### Outbound Rules

| Protocol | Port | Destination |
|---|---|---|
| All | All | 0.0.0.0/0 |

### 5.2 Kubernetes Security Group

Name: `sre-k8s-cluster-sg`

#### Inbound Rules

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | Trusted administrator public IP | Existing direct SSH access |
| All | All | sre-k8s-cluster-sg | Internal cluster communication |
| TCP | 22 | sre-management-sg | Ansible administration |
| TCP | 6443 | sre-management-sg | Kubernetes API access |

#### Outbound Rules

| Protocol | Port | Destination |
|---|---|---|
| All | All | 0.0.0.0/0 |

### 5.3 Security Group Referencing

Security group references are used to authorize communication
between the management node and Kubernetes nodes.

This avoids hardcoding management instance IP addresses into
security group rules.

The Kubernetes API server is not exposed directly to the
public internet.

Direct public SSH access to Kubernetes nodes is retained
temporarily and is planned for removal after centralized
management access is fully validated.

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
- Calico used as the container network interface.

The management node is not a member of the Kubernetes cluster.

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

Individual node names, instance IDs and IP addresses are
not hardcoded in provisioning playbooks.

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

This previously caused cross-node pod communication
and Kubernetes DNS resolution failures.

Disabling source/destination checks resolved the issue.

The automated infrastructure discovery script validates
this configuration before generating the Ansible inventory.

## 9. Kubernetes Network Addressing

| Network | CIDR |
|---|---|
| AWS VPC | 10.11.0.0/16 |
| EC2 Subnet | 10.11.48.0/24 |
| Kubernetes Pod Network | 192.168.0.0/16 |
| Kubernetes Service Network | 10.96.0.0/12 |

Non-overlapping network ranges are used to prevent
address conflicts between infrastructure, pods and services.

## 10. Architectural Decisions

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

### Tag-Based Infrastructure Discovery

Enables reproducible configuration without manually
maintaining instance IDs and IP addresses.

### Private Network Administration

Ansible and Kubernetes management traffic use private
VPC connectivity rather than public instance addresses.

## 11. Current Limitations

This architecture is designed as a cost-conscious,
production-inspired SRE lab.

Current limitations include:

- Single availability zone.
- Single Kubernetes control-plane node.
- Public subnet deployment.
- Existing direct public SSH access to Kubernetes nodes.
- Unrestricted outbound security group rules.
- Shared security group for all Kubernetes nodes.
- Single management instance.
- Manual AWS infrastructure provisioning.

## 12. Future Improvements

- Infrastructure provisioning through Terraform.
- Private subnet deployment.
- Multi-availability-zone architecture.
- Highly available Kubernetes control plane.
- Separate control-plane and worker security groups.
- Removal of direct public SSH access to Kubernetes nodes.
- Centralized access auditing.
- More restrictive outbound network rules.

## 13. Related Documentation

- [Management Node Architecture](management-node.md)
- [IAM Setup](iam-setup.md)
- [AWS CLI and SSH Setup](cli-and-ssh-setup.md)
- [Ansible Automation](../../ansible/README.md)

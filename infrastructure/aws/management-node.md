# Centralized SRE Management Node

## 1. Overview

A dedicated EC2 management node provides a centralized environment
for managing the Kubernetes infrastructure and deploying platform
components.

Initially, infrastructure management was performed from local
workstations. This required configuring AWS CLI, Ansible, SSH keys,
inventory files and Kubernetes access separately on each machine.

To eliminate workstation dependencies, a dedicated management
node was introduced.

## 2. Architecture Decision

The management node separates infrastructure administration from
Kubernetes workload execution.

```mermaid
flowchart TD
    A[SRE Workstation] -->|SSH TCP 22| B[SRE Management Node]
    B -->|Private SSH TCP 22| C[Control Plane]
    B -->|Private SSH TCP 22| D[Worker 01]
    B -->|Private SSH TCP 22| E[Worker 02]
    B -->|Private API TCP 6443| C
    B -->|AWS API| F[AWS EC2]
    B -->|Git HTTPS| G[GitHub]
```

### Benefits

- Centralized management tools and configuration.
- Consistent automation environment across workstations.
- Private IP-based communication with Kubernetes nodes.
- No requirement to expose the Kubernetes API publicly.
- Separation of management and workload infrastructure.
- Reduced dependency on individual workstations.
- Simplified infrastructure recovery and administration.

## 3. EC2 Configuration

| Parameter | Configuration |
|---|---|
| Instance Name | sre-management-node |
| Instance Type | t3.small |
| Memory | 2 GiB |
| Operating System | Ubuntu 24.04 LTS |
| Region | eu-west-1 |
| VPC | sre-platform-vpc |
| Subnet | sre-public-subnet-01 |
| Security Group | sre-management-sg |
| Public IPv4 | Enabled |
| Kubernetes Membership | None |
| Source/Destination Check | Enabled |

The management node operates independently of the Kubernetes cluster.

## 4. Resource Tagging

| Key | Value |
|---|---|
| Name | sre-management-node |
| Project | kubernetes-sre-platform |
| Role | management |

Role-based tagging allows automation to distinguish management
infrastructure from Kubernetes nodes.

## 5. Network Security

A dedicated security group was created for the management node
to enforce network segmentation.

### Management Security Group

Security group: `sre-management-sg`

| Direction | Protocol | Port | Source/Destination |
|---|---|---|---|
| Inbound | TCP | 22 | Trusted workstation public IP |
| Outbound | All | All | 0.0.0.0/0 |

### Kubernetes Security Group

Security group: `sre-k8s-cluster-sg`

The following additional inbound rules enable private communication
from the management node.

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | sre-management-sg | Ansible administration |
| TCP | 6443 | sre-management-sg | Kubernetes API access |

Security group references are used instead of hardcoded source IP
addresses.

This allows the management instance to be replaced without modifying
the Kubernetes security group rules, provided the same security
group is attached.

## 6. IAM and AWS Authentication

AWS CLI authentication uses the existing IAM Identity Center
configuration.

| Component | Configuration |
|---|---|
| IAM Identity Center User | sre-admin |
| Group | SRE-Engineers |
| Permission Set | SRE-EC2-ReadOnly |
| AWS CLI Profile | sre |
| Region | eu-west-1 |

The existing read-only permissions are reused for:

- EC2 instance discovery.
- Resource tag retrieval.
- Private IP address discovery.
- EC2 console output retrieval.
- SSH host fingerprint verification.

No permanent AWS access keys are required.

Configure authentication on the management node using:

```bash
aws configure sso --use-device-code
```

Validate the authenticated identity:

```bash
aws sts get-caller-identity --profile sre
```

## 7. Management Tools

| Tool | Purpose | Status |
|---|---|---|
| Git | Repository management | Installed |
| Ansible | Infrastructure automation | Installed |
| AWS CLI v2 | AWS resource discovery | Installed |
| jq | JSON processing | Installed |
| curl | Downloads and API testing | Installed |
| unzip | Archive extraction | Installed |
| Helm | Platform component deployment | Planned |
| kubectl | Kubernetes administration | Planned |

### Install Supporting Packages

```bash
sudo apt update
sudo apt install -y ansible git curl unzip jq
```

### Clone the Repository

```bash
mkdir -p ~/project
cd ~/project
git clone https://github.com/srujith07/kubernetes-sre-platform.git
```

## 8. Automated Infrastructure Discovery

Script location:

`ansible/scripts/verify-host-keys.sh`

The discovery script performs the following operations:

1. Discovers running EC2 instances using project and role tags.
2. Excludes the dedicated management instance.
3. Retrieves node names and private IP addresses.
4. Validates unique hostnames and IP addresses.
5. Validates AWS source/destination check configuration.
6. Retrieves trusted SSH fingerprints from EC2 console output.
7. Compares trusted fingerprints with live ED25519 host keys.
8. Registers verified host keys in the SSH known_hosts file.
9. Generates the Ansible inventory after successful verification.

Execute the script:

```bash
cd ~/project/kubernetes-sre-platform/ansible
./scripts/verify-host-keys.sh
```

The generated inventory is excluded from version control.

No EC2 instance IDs, individual node names or IP addresses are
hardcoded in the discovery script.

## 9. SSH Authentication

The management node authenticates to Kubernetes instances using
SSH private key authentication.

Current private key location:

`~/.ssh/project.pem`

Restrict private key permissions:

```bash
chmod 400 ~/.ssh/project.pem
```

Validate Ansible connectivity:

```bash
ansible all -i inventory.ini -m ping
```

SSH host key checking remains enabled.

Private keys, generated inventory files and AWS credentials must
never be committed to GitHub.

## 10. Infrastructure Validation

The following operations were successfully validated:

- AWS SSO authentication from the management node.
- Private network connectivity to the Kubernetes API port.
- Tag-based EC2 instance discovery.
- SSH fingerprint verification for all three Kubernetes nodes.
- Automated inventory generation.
- Ansible connectivity to all three Kubernetes nodes.
- Automated hostname configuration.
- Dynamic /etc/hosts configuration.

## 11. Current Security Limitations

This environment is a cost-conscious, production-inspired
implementation rather than a fully hardened enterprise environment.

Current limitations include:

- Management instance is deployed in a public subnet.
- SSH access requires trusted source IP restrictions.
- Existing SSH key material is reused.
- Interactive SSO authentication requires periodic renewal.
- Outbound security group traffic is unrestricted.
- Kubernetes nodes retain their existing public SSH access rules.
- The management node is a single point of failure for centralized
  administrative access.

## 12. Future Improvements

- Dedicated management-to-cluster SSH credentials.
- Removal of direct public SSH access to Kubernetes nodes.
- Least-privilege EC2 IAM role for unattended discovery automation.
- Private subnet deployment for management infrastructure.
- AWS Systems Manager Session Manager integration.
- Centralized administrative access auditing.
- Restricted outbound network policies.
- Infrastructure provisioning through Terraform.
- Least-privilege Kubernetes RBAC for administrative access.

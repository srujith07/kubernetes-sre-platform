# Ansible Infrastructure Automation

## 1. Overview

Ansible automates the configuration and deployment of a
three-node Kubernetes cluster hosted on AWS EC2.

The automation focuses on:

- Secure infrastructure administration.
- Dynamic infrastructure discovery.
- Reproducibility and idempotency.
- Centralized configuration management.
- Minimal manual intervention.
- Maintainable and reusable playbooks.

## 2. Management Architecture

Infrastructure automation is executed from a dedicated
EC2 management node rather than individual workstations.

```mermaid
flowchart TD
    A[SRE Workstation] -->|SSH| B[sre-management-node]
    B -->|AWS API| C[EC2 Instance Discovery]
    C --> D[SSH Fingerprint Verification]
    D --> E[Dynamic Ansible Inventory]
    E --> F[Ansible Playbooks]
    F --> G[controlplane]
    F --> H[worker-01]
    F --> I[worker-02]
```

| Component | Configuration |
|---|---|
| Ansible Control Node | sre-management-node |
| Control Node OS | Ubuntu 24.04 LTS |
| Managed Nodes | Three Ubuntu EC2 instances |
| Communication | Private IPv4 addresses |
| Authentication | SSH key-based authentication |
| AWS Authentication | IAM Identity Center |
| AWS Credentials | Temporary SSO credentials |
| AWS CLI Profile | sre |

The management node is not part of the Kubernetes cluster.

## 3. Management Node Prerequisites

### Install Supporting Packages

```bash
sudo apt update
sudo apt install -y ansible git curl unzip jq
```

### Verify Ansible Installation

```bash
ansible --version
```

### Verify Required Collections

```bash
ansible-galaxy collection list | grep -E 'community.general|ansible.posix'
```

Required collections:

- community.general
- ansible.posix

### AWS Authentication

AWS CLI v2 must be installed and configured using the
existing IAM Identity Center permission set.

```bash
aws configure sso --use-device-code
```

Validate authentication:

```bash
aws sts get-caller-identity --profile sre
```

Renew expired SSO authentication when required:

```bash
aws sso login --profile sre --use-device-code
```

## 4. Repository Structure

```text
ansible/
├── README.md
├── scripts/
│   └── verify-host-keys.sh
└── playbooks/
    ├── hostnames.yml
    ├── prerequisites.yml
    ├── containerd.yml
    ├── kubernetes.yml
    ├── control-plane.yml
    ├── kubeconfig.yml
    ├── calico.yml
    └── workers.yml
```

The inventory.ini file is generated dynamically and
excluded from version control.

## 5. Automated Infrastructure Discovery

EC2 instances are discovered using AWS resource tags.

| Tag | Purpose |
|---|---|
| Project | Identifies project infrastructure |
| Role | Identifies control-plane and worker nodes |
| Name | Determines inventory names and Linux hostnames |

The discovery script performs the following operations:

1. Discovers running Kubernetes EC2 instances.
2. Excludes management infrastructure.
3. Retrieves private IP addresses.
4. Validates unique node names and IP addresses.
5. Validates source/destination check configuration.
6. Retrieves trusted SSH fingerprints from AWS console output.
7. Compares trusted fingerprints with live ED25519 host keys.
8. Registers verified keys in known_hosts.
9. Generates the Ansible inventory.

### Execute Discovery

```bash
cd ~/project/kubernetes-sre-platform/ansible

./scripts/verify-host-keys.sh
```

### Inspect Generated Inventory

```bash
cat inventory.ini
```

No individual node IP addresses, instance IDs or hostnames
are hardcoded in the discovery script.

The inventory is generated only after successful SSH
fingerprint verification.

## 6. SSH Authentication

The management node uses SSH private key authentication
to communicate with Kubernetes nodes.

Expected private key location:

```text
~/.ssh/project.pem
```

Restrict private key permissions:

```bash
chmod 400 ~/.ssh/project.pem
```

SSH host key checking remains enabled.

Existing host key conflicts require manual investigation
before proceeding.

Private keys, AWS credentials, kubeconfig files and generated
inventory files must never be committed to version control.

## 7. Connectivity Validation

```bash
ansible all -i inventory.ini -m ping
```

Expected results:

| Node | Connectivity |
|---|---|
| controlplane | SUCCESS |
| worker-01 | SUCCESS |
| worker-02 | SUCCESS |

Successful Ansible ping responses validate SSH authentication
and remote Python module execution.

## 8. Kubernetes Provisioning Workflow

Execute the following playbooks in sequence from the
ansible directory.

### Step 1: Configure Node Hostnames

```bash
ansible-playbook -i inventory.ini playbooks/hostnames.yml
```

Responsibilities:

- Configure Linux hostnames using inventory names.
- Preserve hostnames across reboots using cloud-init settings.
- Dynamically generate /etc/hosts entries.
- Prevent unsafe renaming of initialized Kubernetes nodes.

The /etc/hosts configuration is generated using Jinja2,
inventory groups and host variables.

Validate:

```bash
ansible all -i inventory.ini -m command -a "hostname"

ansible all -i inventory.ini -m command -a "cat /etc/hosts"
```

Hostname configuration must occur before Kubernetes
initialization.

### Step 2: Configure OS Prerequisites

```bash
ansible-playbook -i inventory.ini playbooks/prerequisites.yml
```

Responsibilities:

- Disable swap.
- Configure persistent swap settings.
- Load required kernel modules.
- Configure kernel networking parameters.

### Step 3: Install Container Runtime

```bash
ansible-playbook -i inventory.ini playbooks/containerd.yml
```

Responsibilities:

- Install containerd.
- Generate container runtime configuration.
- Enable systemd cgroups.
- Restart containerd when configuration changes.

Validate:

```bash
ansible all -i inventory.ini -m command -a "systemctl is-active containerd"
```

### Step 4: Install Kubernetes Components

```bash
ansible-playbook -i inventory.ini playbooks/kubernetes.yml
```

Responsibilities:

- Configure the Kubernetes package repository.
- Install kubeadm, kubelet and kubectl.
- Hold Kubernetes packages to prevent unintended upgrades.

Validate:

```bash
ansible all -i inventory.ini -m command -a "kubeadm version -o short"
```

### Step 5: Initialize Control Plane

```bash
ansible-playbook -i inventory.ini playbooks/control-plane.yml
```

Responsibilities:

- Initialize Kubernetes using kubeadm.
- Dynamically retrieve the control-plane private IP.
- Configure pod and service network ranges.
- Configure the containerd CRI socket.
- Protect sensitive initialization output.

The playbook uses a file existence condition to prevent
unnecessary repeated initialization.

### Step 6: Configure Kubeconfig

```bash
ansible-playbook -i inventory.ini playbooks/kubeconfig.yml
```

Responsibilities:

- Configure kubectl access on the control-plane node.
- Apply restricted permissions to administrator credentials.

Validate:

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl get nodes -o wide"
```

The control-plane node may remain NotReady until the
container network interface is configured.

### Step 7: Install Calico Networking

```bash
ansible-playbook -i inventory.ini playbooks/calico.yml
```

Responsibilities:

- Install the Calico operator.
- Apply the Calico networking configuration.
- Configure Kubernetes pod networking.

AWS source/destination checks must be disabled on all
Kubernetes EC2 instances for the selected Calico
cross-subnet networking configuration.

### Step 8: Join Worker Nodes

```bash
ansible-playbook -i inventory.ini playbooks/workers.yml
```

Responsibilities:

- Generate a temporary kubeadm join token.
- Retrieve worker registration information.
- Join worker nodes to the Kubernetes cluster.
- Protect sensitive token output.
- Prevent unnecessary repeated node registration.

## 9. Cluster Health Validation

### Verify Node Readiness

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl get nodes -o wide"
```

Expected node names and status:

| Node | Expected Status |
|---|---|
| controlplane | Ready |
| worker-01 | Ready |
| worker-02 | Ready |

### Verify System Pods

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl get pods -A -o wide"
```

Verify the readiness of:

- Kubernetes API server.
- etcd.
- Controller manager.
- Scheduler.
- kube-proxy.
- CoreDNS.
- Calico networking components.

### Validate Kubernetes DNS

Create a temporary diagnostic pod:

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl run dns-test --image=busybox:1.36 --restart=Never -- sleep 3600"
```

Wait for pod readiness:

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl wait --for=condition=Ready pod/dns-test --timeout=120s"
```

Test internal service resolution:

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl exec dns-test -- nslookup kubernetes.default.svc.cluster.local"
```

Expected DNS server:

```text
10.96.0.10
```

Expected Kubernetes service address:

```text
10.96.0.1
```

Remove the temporary diagnostic workload:

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl delete pod dns-test"
```

Successful DNS resolution provides a functional check
of internal service discovery and pod networking.

## 10. Component Versions

| Component | Version |
|---|---|
| Ubuntu | 24.04 LTS |
| Ansible Core | 2.16.3 |
| Kubernetes | v1.36.7 |
| Containerd | 2.2.1 (previously validated) |
| Calico | v3.33.1 |
| jq | 1.7 |
| Git | 2.43.0 |

Kubeadm initialization and Calico manifests use specified
versions.

Package version holds prevent unintended Kubernetes upgrades.

Exact package version pinning during installation remains
a future reproducibility improvement.

## 11. Kubernetes Network Configuration

| Network | CIDR |
|---|---|
| AWS VPC | 10.11.0.0/16 |
| AWS Subnet | 10.11.48.0/24 |
| Kubernetes Pod Network | 192.168.0.0/16 |
| Kubernetes Service Network | 10.96.0.0/12 |

Non-overlapping CIDR ranges are used to avoid
network addressing conflicts.

## 12. Automation Practices

- Modular playbooks for maintainability.
- Dynamic inventory generation using AWS resource tags.
- Private IP-based infrastructure management.
- Native Ansible modules instead of unnecessary shell commands.
- Jinja2 templating for dynamic configuration.
- Conditional task execution.
- Configuration-driven service restart handlers.
- Safety assertions for sensitive configuration changes.
- Temporary Kubernetes join tokens.
- Sensitive output protection using no_log.
- Restricted credential file permissions.
- SSH host fingerprint verification.

## 13. Infrastructure Rebuild

The initial Kubernetes cluster was replaced with fresh
EC2 instances to improve the provisioning workflow and
configure meaningful hostnames before initialization.

The following improvements were introduced:

- Centralized management infrastructure.
- Standardized EC2 resource tagging.
- Automated private IP discovery.
- Automated inventory generation.
- Hostname configuration before Kubernetes initialization.
- Dynamic /etc/hosts configuration.
- Source/destination check validation.

Existing provisioning playbooks were reused on the
replacement infrastructure.

This validates the reuse of automation across different
EC2 instances without manually updating node IP addresses.

## 14. Current Deployment Progress

- [x] Configure centralized management node
- [x] Configure AWS SSO authentication
- [x] Discover EC2 instances dynamically
- [x] Verify SSH host fingerprints
- [x] Generate Ansible inventory
- [x] Validate Ansible connectivity
- [x] Configure hostnames and /etc/hosts
- [x] Configure Kubernetes prerequisites
- [x] Install and configure containerd
- [x] Install Kubernetes components
- [x] Initialize Kubernetes control plane
- [x] Configure kubeconfig
- [ ] Install Calico on rebuilt cluster
- [ ] Join worker nodes to rebuilt cluster
- [ ] Validate three-node cluster readiness
- [ ] Validate Kubernetes DNS resolution

## 15. Current Limitations and Future Improvements

- Interactive AWS SSO authentication requires renewal.
- Existing SSH key material is reused.
- Ansible and supporting package versions are not fully pinned.
- Playbooks are currently executed individually.
- Fully automated end-to-end provisioning is not yet implemented.
- Kubernetes administrator access requires further RBAC refinement.
- Management node failure requires manual recovery.

Planned improvements include:

- Master orchestration playbook.
- Ansible collection requirements file.
- Centralized version variables.
- Dedicated management-to-cluster SSH credentials.
- Automated post-deployment health validation.
- Terraform-based AWS infrastructure provisioning.

## 16. Next Milestones

- Complete Kubernetes cluster rebuild and validation.
- Configure Helm and kubectl on the management node.
- Deploy Argo CD.
- Implement GitOps application delivery.
- Deploy Prometheus, Grafana and Alertmanager.
- Integrate Slack alert notifications.
- Implement centralized logging using the EFK stack.
- Document incident response and troubleshooting scenarios.

## 17. Related Documentation

- [AWS Network Setup](../infrastructure/aws/network-setup.md)
- [Management Node Architecture](../infrastructure/aws/management-node.md)
- [IAM Setup](../infrastructure/aws/iam-setup.md)
- [Troubleshooting Runbook](../runbooks/issue.md)
- [Best Practices](../runbooks/bestpractices.md)

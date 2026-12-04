# Ansible Infrastructure Automation

## Overview

Ansible is used to automate the configuration and deployment of a three-node Kubernetes cluster hosted on AWS EC2, focusing on secure, reproducible and maintainable infrastructure automation.

## Environment

- Control node: Ubuntu 24.04 workstation
- Managed nodes: Three Ubuntu EC2 instances
- Authentication: SSH key-based authentication
- AWS API access: IAM Identity Center with temporary credentials

## Installation

```bash
sudo apt update
sudo apt install ansible -y
ansible --version
```

## Security and Automation

- Secure SSH authentication using private keys.
- Dynamic EC2 discovery using AWS resource tags.
- Automated SSH host key verification against trusted AWS console fingerprints.
- Duplicate host key registration prevention.
- SSH host key checking remains enabled.
- Environment-specific inventory and credentials excluded from version control.
- Least-privilege AWS access using temporary SSO credentials.

## Connectivity Validation

```bash
ansible all -i inventory.ini -m ping
```

Successfully validated Ansible connectivity and Python module execution across all three managed nodes.

| Node | Connectivity |
|---|---|
| master | SUCCESS |
| worker1 | SUCCESS |
| worker2 | SUCCESS |

## Repository Structure

```text
ansible/
├── README.md
├── scripts/
│   └── verify-host-keys.sh
└── playbooks/
    ├── prerequisites.yml
    ├── containerd.yml
    ├── kubernetes.yml
    ├── control-plane.yml
    ├── kubeconfig.yml
    └── calico.yml
```

The local inventory.ini file is excluded from version control.

## Kubernetes Deployment Automation

| Playbook | Purpose | Status |
|---|---|---|
| prerequisites.yml | Swap, kernel modules and networking parameters | Completed |
| containerd.yml | Container runtime installation and systemd cgroup configuration | Completed |
| kubernetes.yml | Kubernetes repository, package installation and version holds | Completed |
| control-plane.yml | Control-plane initialization using kubeadm | Completed |
| kubeconfig.yml | Configure kubectl access | Completed |
| calico.yml | Calico CNI installation | Applied; health verification pending |

## Component Versions

| Component | Version |
|---|---|
| Ubuntu | 24.04 LTS |
| Ansible Core | 2.21.5 |
| Kubernetes | v1.36.7 |
| Containerd | 2.2.1 |
| Calico | v3.33.1 |

## Kubernetes Network Configuration

| Network | CIDR |
|---|---|
| AWS VPC | 10.11.0.0/16 |
| AWS Subnet | 10.11.48.0/24 |
| Kubernetes Pod Network | 192.168.0.0/16 |
| Kubernetes Service Network | 10.96.0.0/12 |

## Automation Practices

- Modular Ansible playbooks for maintainability.
- Native Ansible modules instead of unnecessary shell commands.
- Conditional task execution to avoid unnecessary changes.
- Handlers for configuration-driven service restarts.
- Kubernetes package version holds to prevent unintended upgrades.
- Sensitive kubeadm initialization output protected using no_log.
- Restricted permissions for Kubernetes administrator credentials.

## Deployment Progress

- [x] Configure secure SSH access
- [x] Validate Ansible connectivity
- [x] Configure Kubernetes prerequisites
- [x] Install and configure containerd
- [x] Install Kubernetes components
- [x] Initialize Kubernetes control plane
- [x] Configure kubeconfig
- [x] Apply Calico networking manifests
- [ ] Verify Calico networking health
- [ ] Automate worker node registration
- [ ] Validate three-node Kubernetes cluster health

## Next Milestone

Complete worker node registration and validate the Kubernetes cluster before implementing Argo CD, Prometheus, Grafana, Alertmanager, Slack notifications and centralized logging using the EFK stack.

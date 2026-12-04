# Ansible Infrastructure Automation

## Overview

Ansible is used to automate the configuration and deployment of a three-node Kubernetes cluster hosted on AWS EC2.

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
- Idempotent registration of verified SSH host keys.
- SSH host key checking remains enabled.
- Environment-specific inventory and credentials excluded from version control.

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

## Next Milestone

Automate Kubernetes cluster provisioning using Ansible and kubeadm.

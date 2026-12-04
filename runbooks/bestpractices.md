# DevOps and SRE Best Practices

## Overview

This document records the security, infrastructure automation, reliability and operational best practices implemented throughout the Kubernetes SRE platform project.

## 1. AWS Networking and Infrastructure

| Practice | Implementation |
|---|---|
| Network isolation | Created a dedicated custom VPC instead of using the default VPC |
| Network segmentation | Configured a dedicated subnet |
| Explicit routing | Created a custom route table and subnet association |
| Restricted SSH access | Allowed SSH only from the administrator's IP address |
| Internal communication | Used a self-referencing security group |
| Resource tagging | Applied project tags for automated EC2 discovery |
| CIDR planning | Used non-overlapping VPC, Pod and Service networks |

## 2. Identity and Access Management

| Practice | Implementation |
|---|---|
| Root account protection | Enabled MFA and avoided permanent root access keys |
| Centralized identity management | Configured AWS IAM Identity Center |
| Group-based access | Created the SRE-Engineers group |
| Principle of least privilege | Created a restricted EC2 permission set |
| Temporary credentials | Configured AWS CLI authentication through SSO |
| Regional access restriction | Restricted AWS API permissions to eu-west-1 |
| Limited session duration | Configured one-hour permission set sessions |

### Benefits

Reduces unnecessary privileges, credential exposure and the security risks associated with routine root account usage.

## 3. SSH Security

- Restricted private key permissions using chmod 400.
- Maintained SSH host key verification.
- Retrieved trusted host fingerprints through the authenticated AWS API.
- Verified live ED25519 fingerprints before registering host keys.
- Automated trusted host key registration.
- Prevented duplicate host key registration.
- Aborted automation when fingerprint mismatches or conflicting keys were detected.

### Benefits

Reduces the risk of server impersonation and man-in-the-middle attacks while enabling secure infrastructure automation.

## 4. Infrastructure Automation

| Practice | Implementation |
|---|---|
| Configuration management | Used Ansible to provision Kubernetes nodes |
| Modular automation | Separated infrastructure configuration into individual playbooks |
| Dynamic resource discovery | Retrieved EC2 instance details using AWS resource tags |
| Idempotency | Used declarative Ansible modules and conditional execution where appropriate |
| Event-driven configuration | Used Ansible handlers to restart containerd when configuration changed |
| Fail-closed security | Aborted SSH verification when trusted fingerprints could not be validated |
| Dependency management | Replaced deprecated Ansible modules with supported alternatives |

## 5. Kubernetes Administration

- Used kubeadm for automated cluster initialization.
- Maintained consistent Kubernetes versions across all nodes.
- Configured Kubernetes package version holds to prevent unintended upgrades.
- Configured containerd with the systemd cgroup driver.
- Persisted kernel modules and networking parameters across reboots.
- Used private IP addresses for control-plane communication.
- Protected administrator kubeconfig with restricted file permissions.
- Generated short-lived worker bootstrap tokens dynamically.
- Protected sensitive Ansible task output using no_log.
- Used Calico for container networking.

## 6. Version Control and Secrets Management

- Maintained infrastructure automation in GitHub.
- Used descriptive commit messages.
- Organized configuration files into dedicated directories.
- Excluded private Ansible inventory files using .gitignore.
- Excluded private keys and credential files from version control.
- Reviewed staged changes before committing.
- Maintained documentation alongside implementation.
- Avoided hardcoding EC2 IP addresses and credentials in reusable scripts.

## 7. Reliability and Troubleshooting

- Validated infrastructure after each implementation stage.
- Verified Ansible connectivity before provisioning.
- Verified container runtime configuration before initializing Kubernetes.
- Validated Kubernetes node readiness and system Pod health.
- Tested internal DNS resolution.
- Tested cross-node Pod connectivity.
- Investigated root causes before changing configurations.
- Repeated failed tests after implementing fixes.
- Documented incidents, resolutions and lessons learned in runbooks.

## 8. Production Architecture Considerations

The current platform is a production-inspired personal infrastructure project. Some architectural decisions were made to balance cost, complexity and learning objectives.

| Current Implementation | Production Improvement |
|---|---|
| Public subnet with restricted access | Private subnets with controlled outbound connectivity |
| Single Availability Zone | Multi-AZ infrastructure |
| Single control-plane node | Highly available control plane |
| Manual EC2 provisioning | Terraform-based Infrastructure as Code |
| Shared cluster security group | Granular, role-specific network rules |
| EC2 console-based SSH verification | Centralized SSH certificate authority |
| Shared management and workload account | Separate AWS management and workload accounts |
| Region-restricted EC2 read permissions | Further resource-level restrictions where supported |

## 9. Planned Best Practices

- GitOps-based continuous delivery using Argo CD.
- Automated configuration drift detection and reconciliation.
- Centralized monitoring using Prometheus and Grafana.
- Severity-based alert routing using Alertmanager.
- Slack incident notifications.
- Centralized logging using Elasticsearch, Fluentd and Kibana.
- Kubernetes resource requests and limits.
- Network policies and workload-level access controls.
- Incident simulation and recovery validation.

These practices will be documented as implemented once their configuration and functionality have been validated.

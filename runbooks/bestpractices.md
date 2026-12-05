# DevOps and SRE Best Practices

## 1. Overview

This document records the security, infrastructure automation,
reliability and operational best practices implemented
throughout the Kubernetes SRE platform project.

The implementation emphasizes:

- Security by design.
- Infrastructure reproducibility.
- Operational reliability.
- Separation of responsibilities.
- Maintainable automation.
- Continuous improvement through troubleshooting.
- Documentation-driven infrastructure management.

The platform is a production-inspired learning environment
with architectural decisions that balance security,
operational complexity and infrastructure costs.

---

## 2. AWS Networking and Infrastructure

| Practice | Implementation |
|---|---|
| Network isolation | Dedicated custom VPC instead of the default VPC |
| Explicit network addressing | Dedicated subnet with planned CIDR allocation |
| Explicit routing | Custom route table and subnet association |
| Restricted SSH access | SSH restricted to trusted administrator public IP addresses |
| Internal cluster communication | Self-referencing Kubernetes security group |
| Network segmentation | Separate management and Kubernetes security groups |
| Security group referencing | Management access authorized using security group references |
| Private network communication | Ansible communicates with Kubernetes nodes using private IP addresses |
| API server protection | Kubernetes API port is not exposed directly to the public internet |
| Resource tagging | Standardized Name, Project, Role and ManagedBy tags for Kubernetes nodes |
| CIDR planning | Non-overlapping VPC, Pod and Service networks |
| Cloud and CNI compatibility | Source/destination checks disabled for the selected Calico networking configuration |

### Benefits

- Reduces unnecessary network exposure.
- Separates management and workload infrastructure.
- Avoids hardcoded source IP addresses in internal
  security group rules.
- Supports infrastructure replacement.
- Reduces potential lateral movement.
- Prevents known cloud networking compatibility issues.

---

## 3. Centralized Management Architecture

A dedicated management EC2 instance provides a consistent
environment for infrastructure administration.

```mermaid
flowchart TD
    A[SRE Workstation] -->|Secure SSH| B[Management Node]

    B --> C[AWS CLI]
    B --> D[Ansible]
    B --> E[Git]

    C --> F[AWS EC2 API]
    D -->|Private SSH| G[Kubernetes Nodes]
    E <-->|Version Control| H[GitHub]
```

### Implemented Practices

- Management tools are separated from Kubernetes workload nodes.
- Infrastructure administration is centralized.
- Kubernetes nodes are accessed using private IPv4 addresses.
- Management and Kubernetes infrastructure use separate
  security groups.
- Inventory and automation configuration remain centralized.
- The management node is not a Kubernetes cluster member.

### Engineering Rationale

The original workstation-based approach required repeated
configuration of AWS CLI, Ansible, SSH keys and inventory
files across different machines.

A dedicated management instance reduces configuration
differences and improves operational consistency.

Temporary SSH tunnelling was evaluated but was not selected
as the primary management architecture.

### Current Limitations

- The management node is a single point of failure for
  centralized administrative access.
- Authorized SSH credentials are still required from
  administrator workstations.
- Existing SSH key material is reused.
- The management node resides in a public subnet.

---

## 4. Identity and Access Management

| Practice | Implementation |
|---|---|
| Root account protection | MFA enabled and permanent root access keys avoided |
| Centralized identity management | AWS IAM Identity Center |
| Group-based access | SRE-Engineers group |
| Principle of least privilege | Restricted EC2 discovery permission set |
| Temporary credentials | AWS CLI authentication through SSO |
| Regional access restriction | AWS API permissions restricted to eu-west-1 |
| Limited session duration | One-hour permission set sessions |
| Headless authentication | SSO device-code authentication on the management node |
| Credential reuse prevention | No permanent AWS access keys required for discovery automation |

### AWS Permission Scope

The infrastructure discovery workflow requires:

- ec2:DescribeInstances
- ec2:GetConsoleOutput

The automation does not require permissions to create,
modify or terminate EC2 instances.

### Benefits

- Reduces unnecessary AWS privileges.
- Avoids permanent AWS credential storage.
- Reduces routine root account usage.
- Supports centralized authentication.
- Limits the potential impact of exposed temporary credentials.

### Future Improvements

- Separate human and machine identities.
- Dedicated EC2 IAM role for unattended automation.
- Resource-level permission restrictions where supported.
- Centralized administrative access auditing.

---

## 5. SSH Security

### Implemented Practices

- Restricted private key permissions using chmod 400.
- Maintained SSH host key verification.
- Retrieved trusted host fingerprints through the
  authenticated AWS API.
- Verified live ED25519 fingerprints before registering
  host keys.
- Automated trusted host key registration.
- Prevented duplicate host key registration.
- Aborted automation when fingerprint mismatches or
  conflicting keys were detected.
- Enforced strict SSH host key checking in the
  generated Ansible inventory.
- Used private IP addresses for management-to-cluster
  SSH communication.

### Authentication and Trust

| Security Mechanism | Responsibility |
|---|---|
| SSH host key verification | Establish the remote server's identity |
| SSH private key authentication | Authenticate the connecting user |
| AWS security groups | Restrict network-level access |
| IAM Identity Center | Authenticate AWS API requests |

Network reachability does not establish server identity.

Being inside the same VPC does not eliminate the need
for SSH host key verification.

### Security Principle

Never disable SSH host key verification simply to
resolve connectivity failures.

Existing host key conflicts must be investigated
before replacing trusted entries.

### Current Limitations

- Existing SSH private key material is reused between
  management and Kubernetes infrastructure.
- The management node's initially accepted host
  fingerprint requires independent verification.
- Direct public SSH access to Kubernetes nodes has
  not yet been removed.

---

## 6. Dynamic Infrastructure Discovery

The infrastructure discovery script uses AWS resource
tags rather than manually maintained instance addresses.

### Resource Tag Responsibilities

| Tag | Responsibility |
|---|---|
| Project | Identifies infrastructure belonging to the project |
| Role | Identifies control-plane, worker and management responsibilities |
| Name | Determines inventory names and Linux hostnames |
| ManagedBy | Identifies the configuration management tool |

### Implemented Validation Controls

The discovery script validates:

- Running Kubernetes EC2 instances.
- Exactly one control-plane instance.
- At least one worker instance.
- Unique node names.
- Unique private IP addresses.
- Valid hostname formats.
- Disabled source/destination checks.
- Availability of trusted SSH fingerprints.
- Matching trusted and live SSH fingerprints.
- Existing known_hosts consistency.

### Dynamic Inventory Generation

The inventory is generated only after successful
host fingerprint verification.

The generation process uses:

- jq for structured JSON processing.
- Bash functions for centralized error handling.
- Restrictive default file permissions.
- Temporary inventory files.
- Cleanup traps.
- File replacement after successful verification.

### Benefits

- Eliminates manual inventory updates when instances change.
- Reduces environment-specific configuration.
- Supports replacement infrastructure.
- Prevents duplicate inventory identities.
- Avoids generating a new inventory from unverified nodes.

### Important Distinction

AWS infrastructure provisioning remains manual.

Infrastructure discovery and configuration are automated,
but the complete infrastructure lifecycle is not yet
implemented as Infrastructure as Code.

---

## 7. Infrastructure Automation

| Practice | Implementation |
|---|---|
| Configuration management | Ansible-based Kubernetes provisioning |
| Modular automation | Individual playbooks for each infrastructure responsibility |
| Dynamic resource discovery | AWS CLI and resource tags |
| Dynamic inventory | Automatically generated private IP inventory |
| Idempotency | Declarative modules and conditional execution where appropriate |
| Event-driven configuration | Ansible handlers restart containerd when configuration changes |
| Fail-closed verification | Automation aborts when SSH fingerprints cannot be validated |
| Safety assertions | Prevent unsafe hostname changes on initialized Kubernetes nodes |
| Dynamic templating | Jinja2-based /etc/hosts configuration |
| Dependency management | Explicit installation of required package dependencies |
| Sensitive output protection | no_log for kubeadm initialization and worker registration tasks |
| Error propagation | any_errors_fatal in hostname configuration |
| Maintainability | Reusable playbooks without hardcoded individual node addresses |

### Automation Principles

- Prefer native Ansible modules over unnecessary
  shell commands.
- Use variables instead of environment-specific
  hardcoded values.
- Use inventory as the source of truth for node identity.
- Use handlers for configuration-driven service restarts.
- Validate infrastructure prerequisites before provisioning.
- Protect sensitive command output.
- Stop automation when critical safety conditions fail.
- Review existing automation before rewriting it.

### Idempotency

Infrastructure automation should support repeated
execution without unnecessary configuration changes.

Where appropriate, declarative modules, file existence
checks and conditional task execution are used.

Full end-to-end idempotency testing across every
playbook remains a future improvement.

---

## 8. Hostname and Node Identity Management

Kubernetes node identities are established during
cluster initialization and worker registration.

Hostname configuration must therefore occur before
kubeadm init and kubeadm join.

### Implemented Practices

- Derive Linux hostnames from Ansible inventory names.
- Derive inventory names from EC2 Name tags.
- Dynamically generate /etc/hosts using Jinja2.
- Preserve hostnames across reboots using cloud-init settings.
- Prevent cloud-init from overwriting managed hosts entries.
- Use safety assertions to prevent unsafe node renaming.

### Naming Standard

| Node | Hostname |
|---|---|
| Management | sre-management-node |
| Control Plane | controlplane |
| Worker 1 | worker-01 |
| Worker 2 | worker-02 |

### Engineering Lesson

Hostname configuration was initially introduced
after Kubernetes initialization.

Rather than forcing unsafe identity changes on
registered Kubernetes nodes, the infrastructure
was replaced and the provisioning sequence corrected.

This established hostname configuration as an
explicit provisioning prerequisite.

---

## 9. Kubernetes Administration

### Implemented Practices

- Use kubeadm for automated cluster initialization.
- Maintain consistent Kubernetes versions across nodes.
- Hold Kubernetes packages to prevent unintended upgrades.
- Configure containerd with the systemd cgroup driver.
- Persist required kernel modules across reboots.
- Persist required networking parameters.
- Disable swap for the selected Kubernetes configuration.
- Use private IPv4 addresses for control-plane communication.
- Protect administrator kubeconfig with restricted permissions.
- Generate short-lived worker bootstrap tokens dynamically.
- Protect sensitive Ansible task output using no_log.
- Configure node hostnames before Kubernetes initialization.

### Provisioning Workflow

```mermaid
flowchart TD
    A[Discover EC2 Instances] --> B[Verify SSH Host Keys]
    B --> C[Generate Inventory]
    C --> D[Configure Hostnames]
    D --> E[Configure OS Prerequisites]
    E --> F[Install Containerd]
    F --> G[Install Kubernetes Components]
    G --> H[Initialize Control Plane]
    H --> I[Configure Kubeconfig]
    I --> J[Install Calico]
    J --> K[Join Workers]
    K --> L[Validate Cluster]
```

### Version Management

| Practice | Current Status |
|---|---|
| Explicit kubeadm initialization version | Implemented |
| Consistent Kubernetes versions across nodes | Validated |
| Kubernetes package version holds | Implemented |
| Version-specific Calico manifests | Implemented |
| Exact package version pinning | Planned |
| Ansible collection version pinning | Planned |
| Helm chart version pinning | Planned |

Package version holds prevent unintended upgrades
but do not guarantee that fresh installations
retrieve identical package versions.

---

## 10. Version Control and Secrets Management

### Implemented Practices

- Maintain infrastructure automation in GitHub.
- Use descriptive and logically scoped commit messages.
- Separate automation, infrastructure documentation
  and troubleshooting runbooks.
- Exclude generated Ansible inventory files.
- Exclude private keys and credential files.
- Review staged changes before committing.
- Maintain documentation alongside implementation.
- Avoid hardcoded instance addresses and credentials.
- Commit automation changes after functional validation.
- Distinguish implemented features from planned improvements.

### Commit Conventions

| Prefix | Purpose |
|---|---|
| feat | New automation or platform functionality |
| fix | Correction of implementation defects |
| docs | Documentation changes |
| refactor | Structural improvements without intentional behavior changes |
| chore | Supporting maintenance activities |
| test | Automated validation and testing |

Example:

```text
feat(ansible): automate node hostnames and dynamic hosts resolution
```

### Review Before Commit

```bash
git status

git diff

git diff --cached --stat

git diff --cached
```

Stage only the intended files.

Avoid blindly staging the entire working directory
when infrastructure credentials or generated files
may be present.

### Sensitive Data

The following must never be committed:

- SSH private keys.
- AWS access credentials.
- AWS SSO cached tokens.
- Kubernetes administrator kubeconfig files.
- Kubernetes bootstrap tokens.
- GitHub authentication tokens.
- Slack webhook URLs.
- Application secrets.
- Generated private inventory files.

Excluding sensitive files through .gitignore is
a preventive control, not a complete secrets
management solution.

Files already tracked by Git require separate
remediation if sensitive information is exposed.

---

## 11. Reliability and Troubleshooting

The project follows a layered troubleshooting approach.

```mermaid
flowchart TD
    A[Identify Symptoms] --> B[Collect Evidence]
    B --> C[Isolate Failing Layer]
    C --> D[Investigate Root Cause]
    D --> E[Apply Controlled Correction]
    E --> F[Repeat Failed Test]
    F --> G[Document Findings]
    G --> H[Automate Preventive Controls]
```

### Implemented Practices

- Validate infrastructure after each implementation stage.
- Verify Ansible connectivity before provisioning.
- Verify container runtime availability.
- Validate Kubernetes node readiness.
- Inspect system Pod health.
- Test internal DNS resolution.
- Test cross-node Pod connectivity.
- Inspect AWS networking configuration.
- Investigate root causes before changing configurations.
- Repeat failed tests after implementing corrections.
- Remove temporary diagnostic workloads after testing.
- Record incidents and lessons learned in runbooks.

Cluster networking and DNS checks were successfully
validated on the initial cluster.

Equivalent validation remains pending on the
replacement cluster.

### Diagnostic Principles

A successful status indicator does not necessarily
prove functional service availability.

Examples:

| Status Indicator | Additional Validation |
|---|---|
| EC2 instance running | Network and SSH connectivity |
| SSH port reachable | Host identity and user authentication |
| Ansible ping successful | Application-specific configuration validation |
| Kubernetes node Ready | Pod networking and DNS |
| System Pods Running | Functional service communication |
| Local SSH tunnel listening | End-to-end destination connectivity |
| Command exit code 0 | Inspect warnings and verify resulting state |

### Connection Timeouts

Use bounded timeouts to avoid indefinite diagnostic
operations.

Examples:

```bash
nc -vz -w 5 <destination> <port>
```

```bash
curl --connect-timeout 5 --max-time 10 <url>
```

```bash
ssh-keyscan -T 5 -t ed25519 <instance-ip>
```

The output of ssh-keyscan must be independently
verified before the retrieved host key is trusted.

---

## 12. Incident Management and Continuous Improvement

Infrastructure incidents are documented with
technical evidence and operational context.

Each incident record should include:

- Affected component.
- Symptoms and impact.
- Diagnostic procedures.
- Root cause, when confirmed.
- Resolution or mitigation.
- Post-resolution validation.
- Preventive actions.
- Lessons learned.

### Incident Classification

| Classification | Meaning |
|---|---|
| Resolved | Corrective action validated |
| Mitigated | Operational impact addressed through an alternative approach |
| Investigating | Root cause or corrective action remains uncertain |
| Preventive action | Control introduced to reduce recurrence |

An architectural mitigation should not be presented
as a confirmed root cause resolution.

### Examples From This Project

| Issue | Engineering Improvement |
|---|---|
| SSH host verification failure | Automated trusted fingerprint registration |
| Multiple SSH key types | Algorithm-specific fingerprint comparison |
| Missing containerd directory | Explicit filesystem prerequisite management |
| Calico networking failure | Automated source/destination check validation |
| Workstation dependency | Dedicated management infrastructure |
| SSH tunnel connectivity failure | Private VPC-based management access |
| Late hostname configuration | Hostname provisioning before Kubernetes initialization |
| Incomplete kubeadm reset cleanup | Replacement of disposable infrastructure and planned teardown improvements |
| Git author identity failure | Explicit management environment prerequisites |

Troubleshooting experience should improve future
automation rather than remain only a historical record.

See [Infrastructure Issues and Resolutions](issue.md)
for detailed incident analysis.

---

## 13. Infrastructure Lifecycle Management

Infrastructure replacement was performed before
application deployment to improve the provisioning
workflow.

### Implemented Practices

- Retain reusable network infrastructure.
- Retain version-controlled provisioning automation.
- Replace disposable Kubernetes compute instances
  when appropriate.
- Rediscover replacement instances dynamically.
- Revalidate SSH host identities.
- Regenerate environment-specific inventory.
- Reuse existing provisioning playbooks.
- Configure node identities before cluster initialization.

### Production Considerations

Infrastructure replacement in production requires
additional safeguards:

- Workload impact assessment.
- Persistent data protection.
- Configuration and etcd backups.
- Availability planning.
- Controlled workload migration.
- Rollback procedures.
- Post-replacement validation.

The replacement performed in this project occurred
before application workloads were deployed.

A complete automated teardown and recovery
workflow remains a future improvement.

---

## 14. Production Architecture Considerations

The current architecture balances learning
objectives, security and infrastructure costs.

| Current Implementation | Potential Production Improvement |
|---|---|
| Public subnet with restricted access | Private subnets with controlled outbound connectivity |
| Single Availability Zone | Multi-AZ infrastructure |
| Single control-plane node | Highly available control plane |
| Single management node | Resilient management infrastructure or managed automation runners |
| Manual EC2 provisioning | Terraform-based Infrastructure as Code |
| Shared Kubernetes security group | Granular, role-specific network rules |
| Unrestricted outbound rules | Restricted outbound connectivity |
| Direct public SSH access to Kubernetes nodes | Management-only administrative access |
| EC2 console-based SSH verification | Centralized SSH certificate authority |
| Reused SSH credentials | Separate credentials and automated rotation |
| Interactive AWS SSO | Dedicated machine identity for unattended automation |
| Shared AWS account | Separate management and workload accounts where appropriate |
| Region-restricted EC2 read permissions | Further resource-level restrictions where supported |
| Administrator kubeconfig | Least-privilege Kubernetes RBAC |
| Individual playbook execution | Automated orchestration and validation |
| Partial version pinning | Reproducible dependency and package version management |
| Manual recovery procedures | Tested backup and disaster recovery automation |

These improvements are architectural options rather
than universal requirements for every production system.

Their suitability depends on organizational security,
availability, operational and cost requirements.

---

## 15. Planned GitOps Best Practices

- Use Helm charts for platform component deployment.
- Pin Helm chart versions.
- Store non-sensitive Helm values in Git.
- Use Argo CD for declarative application delivery.
- Use Git as the source of truth for desired application state.
- Detect configuration drift automatically.
- Validate synchronization and reconciliation behavior.
- Define controlled application recovery procedures.
- Separate platform configuration from application configuration.
- Avoid manually modifying GitOps-managed resources
  without an appropriate operational reason.

These practices will be marked as implemented only
after deployment and functional validation.

---

## 16. Planned Observability Best Practices

### Monitoring

- Prometheus-based metrics collection.
- Grafana dashboards for operational visibility.
- Kubernetes infrastructure monitoring.
- Application health monitoring.
- Resource utilization monitoring.
- Argo CD application synchronization monitoring.

### Alerting

- Severity-based Alertmanager routing.
- Slack incident notifications.
- Meaningful alert descriptions.
- Sustained-condition alerts to reduce transient noise.
- Alert validation through controlled failure scenarios.
- Runbook references for actionable alerts.

### Centralized Logging

- Elasticsearch for centralized log storage.
- Fluentd for log collection and forwarding.
- Kibana for log exploration.
- Kubernetes metadata enrichment.
- Controlled log retention.
- Resource allocation appropriate to cluster capacity.

All observability components remain planned until
successfully deployed and validated.

---

## 17. Planned Reliability Improvements

- Kubernetes resource requests and limits.
- Readiness and liveness probes.
- Network policies and workload-level access controls.
- Automated post-deployment health checks.
- Master Ansible orchestration playbook.
- Ansible dependency requirements file.
- Exact software and chart version pinning.
- Infrastructure provisioning through Terraform.
- Least-privilege Kubernetes access.
- Backup and restore validation.
- Incident simulation and recovery testing.
- Service Level Indicators (SLIs).
- Service Level Objectives (SLOs).
- End-to-end infrastructure reproducibility testing.

---

## 18. Operational Principles

The following principles guide the development
of the Kubernetes SRE platform:

1. Understand the requirement before selecting a tool.
2. Keep the architecture as simple as requirements allow.
3. Apply least privilege wherever practical.
4. Treat security as an infrastructure prerequisite.
5. Avoid hardcoded environment-specific values.
6. Automate repetitive and error-prone operations.
7. Validate functionality after configuration changes.
8. Investigate failures using technical evidence.
9. Convert recurring failures into preventive controls.
10. Maintain documentation alongside implementation.
11. Prefer reusable automation over manual configuration.
12. Distinguish implemented capabilities from planned features.
13. Avoid unnecessary architectural complexity.
14. Treat infrastructure replacement as a controlled operation.
15. Prioritize reliability and maintainability over tool count.

---

## 19. Related Documentation

- [Project Overview](../README.md)
- [AWS Network Setup](../infrastructure/aws/network-setup.md)
- [Management Node Architecture](../infrastructure/aws/management-node.md)
- [IAM Setup](../infrastructure/aws/iam-setup.md)
- [AWS CLI and SSH Automation](../infrastructure/aws/cli-and-ssh-setup.md)
- [Ansible Infrastructure Automation](../ansible/README.md)
- [Infrastructure Issues and Resolutions](issue.md)

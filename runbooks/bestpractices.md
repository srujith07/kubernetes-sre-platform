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
    B --> I[kubectl]
    I -->|Private HTTPS TCP 6443| J[Kubernetes API]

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
- kubectl is installed at the matching cluster version and held.
- Direct authenticated Kubernetes API access over the private network
  has been validated from the management node.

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
- Direct public SSH access to Kubernetes nodes has been removed.
  Management-node SSH access remains restricted to trusted source IPs.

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
| Error propagation | any_errors_fatal across provisioning plays |
| Orchestration | site.yml imports eight modular playbooks in dependency order |
| Centralized configuration | group_vars/all.yml defines versions, network ranges and timeouts |
| Package safety | Exact package versions, holds and mismatch assertions |
| Readiness validation | API readiness, runtime service and socket, Calico agents and expected nodes |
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

The complete master playbook has passed a dry run and actual
execution against the existing healthy three-node cluster.

| Node | Dry-run OK | Actual OK | Actual changed | Actual failed |
|---|---:|---:|---:|---:|
| controlplane | 73 | 76 | 0 | 0 |
| worker-01 | 45 | 46 | 0 | 0 |
| worker-02 | 45 | 46 | 0 | 0 |
| Total | 163 | 168 | 0 | 0 |

Both runs reported zero unreachable hosts and zero changes.
This demonstrates existing-cluster idempotency for the tested state,
not universal idempotency or a validated fresh deployment.
APT cache refreshes can legitimately report changes on later runs.

### Master Provisioning and Failure Handling

From the ansible directory, after preparing AWS infrastructure
and authenticating to AWS:

```bash
./scripts/verify-host-keys.sh && ansible-playbook -i inventory.ini site.yml
```

The discovery command must succeed before orchestration starts.
The master playbook validates topology and SSH connectivity,
imports the eight playbooks, waits for expected nodes to become
Ready and displays node and system Pod status.

For an existing cluster, review the syntax and dry-run results
before applying changes:

```bash
ansible-playbook -i inventory.ini site.yml --syntax-check
ansible-playbook -i inventory.ini site.yml --check
```

Check mode is not a full simulation: read-only validation tasks
may execute against live state, and some tasks are skipped.
A fresh cluster may fail check mode because prerequisite resources
do not yet exist. Fail-fast execution stops subsequent work but
does not roll back changes already made. Do not limit the master
playbook to a single worker; its plays depend on the control plane.

Fresh master-playbook provisioning, additional worker expansion
and deliberate failure paths remain untested. Functional DNS and
cross-node networking checks remain separate runbook procedures.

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
- Install exact Kubernetes and containerd package versions and hold
  them to prevent unintended upgrades.
- Reject mismatched installed package versions before installation.
- Validate installed package versions, containerd service state and
  CRI socket existence. Socket existence alone does not prove CRI health.
- Configure containerd with the systemd cgroup driver.
- Persist required kernel modules across reboots.
- Persist required networking parameters.
- Disable swap for the selected Kubernetes configuration.
- Use private IPv4 addresses for control-plane communication.
- Protect administrator kubeconfig with restricted permissions.
- Validate control-plane API readiness and configured kubectl access.
- Validate Calico installation state, node image version and DaemonSet readiness.
- Check worker API connectivity before generating bootstrap credentials.
- Validate that active swap is disabled after applying prerequisites.
- Generate short-lived worker bootstrap tokens dynamically.
- Protect sensitive Ansible task output using no_log.
- Configure node hostnames before Kubernetes initialization.

### Provisioning Workflow

```mermaid
flowchart TD
    A[Discover EC2 Instances] --> B[Verify SSH Host Keys]
    B --> C[Generate Inventory]
    C --> P[Validate Inventory and SSH]
    P --> D[Configure Hostnames]
    D --> E[Configure OS Prerequisites]
    E --> F[Install Containerd]
    F --> G[Install Kubernetes Components]
    G --> H[Initialize Control Plane]
    H --> I[Configure Kubeconfig]
    I --> J[Install Calico]
    J --> K[Join Workers]
    K --> L[Validate Expected Node Readiness]
    L --> M[Review System Pods and Run Functional Checks]
```

### Version Management

| Practice | Current Status |
|---|---|
| Explicit kubeadm initialization version | Implemented |
| Consistent Kubernetes versions across nodes | Validated |
| Kubernetes package version holds | Implemented |
| Version-specific Calico manifests | Implemented |
| Exact Kubernetes and containerd package version pinning | Implemented and validated on existing cluster |
| Containerd package hold | Implemented |
| Centralized version variables | Implemented |
| Management-node kubectl package pin and hold | Implemented |
| Ansible collection version pinning | Planned |
| Helm chart version pinning | Planned |

The shared configuration is maintained in `ansible/group_vars/all.yml`.

| Component | Validated version | Exact APT package version |
|---|---|---|
| Kubernetes (kubeadm, kubelet, kubectl) | v1.36.7 | 1.36.7-1.1 |
| Containerd | 2.2.1 | 2.2.1-0ubuntu1~24.04.4 |
| Calico node image | v3.33.1 | Not applicable |

The management-node kubectl package is separately installed at
1.36.7-1.1 and held. Exact package selection improves reproducibility,
but repository retention and transitive dependencies are not guaranteed.
Package holds and version assertions are safety controls, not a
substitute for a controlled upgrade procedure and compatibility testing.
Calico validation checks its installation state, node image and agent
readiness; it does not reconcile all configuration or component versions.

### Secure Kubernetes Administration

The management node uses the existing verified Ansible SSH connection
to retrieve the control-plane user's kubeconfig via `ansible.builtin.fetch`.
The local `~/.kube` directory is restricted to mode `0700` and its
`config` file to `0600`. The credential remains outside the Git repository.

Direct `kubectl get nodes -o wide` and `kubectl get pods -A` queries
from the management node succeeded over the private API endpoint.
All three nodes and 23 system Pods were Ready, with zero restarts.
TLS verification must remain enabled; never bypass certificate checks
to resolve connectivity problems. The direct `/readyz` response was not
included in the recorded management-node output; the control-plane
readiness check passed during master orchestration.

The current kubeconfig grants administrator privileges. Dedicated
least-privilege Kubernetes identities, credential rotation and access
auditing remain future improvements. AWS SSO permissions do not limit
Kubernetes privileges granted by this kubeconfig.
See [Management Node Architecture](../infrastructure/aws/management-node.md)
for installation and credential transfer procedures.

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

Cluster networking and DNS checks were successfully validated on
the rebuilt cluster, including DNS resolution from both workers
and bidirectional cross-node Pod connectivity with zero packet loss
in the recorded four-packet tests in each direction. These are
functional diagnostics, not performance benchmarks or SLOs.

The master playbook validates expected node readiness and displays
Pod status; it does not automatically assert every Pod is healthy or
execute the functional networking tests. See the
[Cluster Health Check Runbook](cluster-health-check.md).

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
| Worker registration blocked by missing security group self-reference | Bounded worker-to-API prechecks and conditional token generation |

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
| Management-only cluster SSH access | Independently managed credentials and centralized access auditing |
| EC2 console-based SSH verification | Centralized SSH certificate authority |
| Reused SSH credentials | Separate credentials and automated rotation |
| Interactive AWS SSO | Dedicated machine identity for unattended automation |
| Shared AWS account | Separate management and workload accounts where appropriate |
| Region-restricted EC2 read permissions | Further resource-level restrictions where supported |
| Administrator kubeconfig | Least-privilege Kubernetes RBAC |
| Master playbook validated on existing cluster | Tested fresh provisioning, failure recovery and functional health automation |
| Exact Kubernetes and containerd package pinning | Pin supporting dependencies and retain verified artifacts |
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
- Automated functional post-deployment health checks beyond existing node readiness checks.
- Fresh master-playbook provisioning and deliberate failure-path validation.
- Additional worker expansion testing.
- Ansible dependency requirements file and collection version pinning.
- Supporting software and Helm chart version pinning.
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
- [Cluster Health Check Runbook](cluster-health-check.md)

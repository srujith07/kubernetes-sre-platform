# Ansible Infrastructure Automation

## 1. Overview

Ansible automates the configuration and deployment of a
three-node Kubernetes cluster hosted on AWS EC2.

The rebuilt cluster is operational and has passed node readiness,
system component health, DNS and bidirectional cross-node Pod
communication checks. The revised worker registration playbook
has also passed an existing-cluster idempotency test.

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

Administrative SSH access is centralized through the management
node. Direct public SSH access to Kubernetes nodes has been removed.

The management security group permits SSH from trusted administrator
public IP addresses. The Kubernetes security group permits private
SSH and API access from the management security group and internal
cluster traffic through a self-referencing rule.

Direct kubectl and Helm access from the management node is planned.
Currently, kubectl commands are executed on the control plane through
Ansible.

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
9. Generates the Ansible inventory after all hosts are verified.

The script expects exactly one control-plane instance and at least
one worker. Unexpected SSH host key conflicts abort discovery rather
than silently trusting a changed identity.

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

On an initialized node, the safety assertion permits execution only
when its existing hostname matches the inventory hostname. This
allows the managed /etc/hosts block to be refreshed during worker
expansion without renaming existing Kubernetes nodes.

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

- Check for existing /etc/kubernetes/kubelet.conf on each worker.
- Validate TCP connectivity to the dynamically discovered control-plane API.
- Identify uninitialized workers in a temporary Ansible group.
- Generate a temporary kubeadm join token only when required.
- Join only workers requiring registration.
- Protect sensitive token output using no_log.
- Report registration failures without exposing bootstrap credentials.
- Wait for every expected worker to become Ready.

#### Preventive Connectivity Validation

| Parameter | Configuration |
|---|---|
| API endpoint | Control-plane private IP from inventory |
| API port | TCP 6443 |
| Connection timeout | 5 seconds |
| Overall connectivity wait timeout | 15 seconds |
| Bootstrap token TTL | 15 minutes |
| Readiness timeout | 180 seconds per worker |

The precheck addresses the worker registration incident caused by a
missing self-referencing Kubernetes security group rule. Ansible SSH
connectivity alone does not establish worker-to-API connectivity.

#### Conditional Registration and Idempotency

```mermaid
flowchart TD
    A[Check kubelet configuration] --> B[Validate API connectivity]
    B --> C{Any workers require registration?}
    C -->|Yes| D[Generate temporary join command]
    D --> E[Join pending workers only]
    C -->|No| F[Skip token and join]
    E --> G[Validate expected worker readiness]
    F --> G
```

The temporary workers_pending_join group exists only during playbook
execution and does not modify inventory.ini.

On 2026-12-05, the revised playbook was executed against the existing
healthy cluster.

| Validation | Observed result |
|---|---|
| Worker API connectivity | Passed on both workers |
| Bootstrap token generation | Skipped |
| Existing worker registration | Skipped |
| Worker readiness | Passed for both workers |
| Changed tasks | 0 on all hosts |
| Unreachable hosts | 0 |
| Failed tasks | 0 |

This validates the existing-cluster execution path. Fresh registration
and deliberate connectivity failure paths have not yet been tested
with the revised playbook.

The presence of kubelet.conf is a local initialization indicator,
not proof of valid cluster membership. The readiness check helps
identify discrepancies; stale credential recovery remains manual.

## 9. Cluster Health Validation

### Verify Node Readiness

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl wait --for=condition=Ready nodes --all --timeout=180s"
```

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

### Validate Cross-Node Networking

Use temporary diagnostic Pods scheduled on different workers to
validate DNS and direct Pod-to-Pod communication in both directions.
The detailed procedure, including placement and cleanup commands,
is maintained in the [Cluster Health Check Runbook](../runbooks/cluster-health-check.md).

### Observed Cluster Health

Validation date: 2026-12-05

| Validation | Observed result |
|---|---|
| Node readiness | 3/3 Ready |
| System Pods | 23/23 Running and Ready |
| Container restarts | 0 |
| Calico node agents | 3/3 Running |
| CoreDNS replicas | 2/2 Running |
| kube-proxy | 3/3 Running |
| DNS resolution from both workers | Successful |
| Cross-node Pod communication | Successful in both directions |

| Direction | Packets sent | Packets received | Packet loss | Average RTT |
|---|---:|---:|---:|---:|
| worker-01 to worker-02 | 4 | 4 | 0% | 0.563 ms |
| worker-02 to worker-01 | 4 | 4 | 0% | 0.744 ms |

These measurements are a small functional diagnostic sample, not a
performance benchmark or service-level objective.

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
- Bounded worker API connectivity checks using wait_for.
- Dynamic grouping using group_by.
- Conditional bootstrap token generation.
- Registration error handling using block and rescue.
- Inventory-driven readiness validation using loops.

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

The rebuilt cluster passed readiness and functional networking
validation. A missing security group self-reference was corrected
without resetting the cluster. Preventive connectivity checks were
then introduced and validated on the existing cluster.

### Future Worker Expansion

The following is the intended workflow for adding a fresh worker,
for example worker-03. It has not yet been tested end to end.

1. Launch an EC2 instance using the existing Kubernetes VPC, subnet,
   security group, compatible OS and authorized SSH credentials.
2. Disable source/destination checking on the new Kubernetes instance.
3. Apply the required tags:

| Tag | Example value |
|---|---|
| Name | worker-03 |
| Project | kubernetes-sre-platform |
| Role | worker |
| ManagedBy | ansible |

4. Regenerate inventory and verify connectivity from the ansible directory:

```bash
./scripts/verify-host-keys.sh
ansible all -i inventory.ini -m ping
```

5. Configure hostnames across the inventory to refresh the managed
   /etc/hosts block on existing nodes as well as the new worker:

```bash
ansible-playbook -i inventory.ini playbooks/hostnames.yml
```

6. Prepare only the new worker:

```bash
ansible-playbook -i inventory.ini playbooks/prerequisites.yml --limit worker-03
ansible-playbook -i inventory.ini playbooks/containerd.yml --limit worker-03
ansible-playbook -i inventory.ini playbooks/kubernetes.yml --limit worker-03
```

Before joining, verify that the installed Kubernetes version is
compatible with the existing control plane. Exact package version
pinning is not yet implemented; a later repository update could
otherwise install a different patch version.

7. Run worker registration without limiting the playbook to the new
   worker, because it also needs the control-plane host for token
   generation and readiness validation:

```bash
ansible-playbook -i inventory.ini playbooks/workers.yml
```

8. Validate node readiness, Calico and kube-proxy DaemonSet coverage,
   DNS and bidirectional Pod connectivity using the health runbook.

Existing workers are expected to skip registration. Their managed
/etc/hosts entries may change during hostname configuration. Normal
DaemonSet reconciliation should install the required node-level
components on the new worker without reinstalling Calico.

Do not rerun control-plane initialization or reset existing workers
as part of ordinary worker expansion.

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
- [x] Install Calico on rebuilt cluster
- [x] Join worker nodes to rebuilt cluster
- [x] Remove direct public SSH access to Kubernetes nodes
- [x] Validate three-node cluster readiness
- [x] Validate Kubernetes DNS resolution
- [x] Validate bidirectional cross-node Pod communication
- [x] Implement worker API connectivity prechecks
- [x] Implement conditional bootstrap token generation
- [x] Validate revised worker playbook on existing cluster
- [ ] Test revised playbook with a fresh worker
- [ ] Test deliberate worker API connectivity failure
- [ ] Create master provisioning playbook
- [ ] Configure kubectl on management node
- [ ] Install Helm on management node

## 15. Current Limitations and Future Improvements

- Interactive AWS SSO authentication requires renewal.
- Existing SSH key material is reused.
- Ansible and supporting package versions are not fully pinned.
- Playbooks are currently executed individually.
- Fully automated end-to-end provisioning is not yet implemented.
- Kubernetes administrator access requires further RBAC refinement.
- Management node failure requires manual recovery.
- Worker initialization detection relies on local kubelet configuration.
- Revised worker registration and failure paths remain untested.
- Additional worker expansion has not yet been validated end to end.
- Broad self-referencing cluster security group and unrestricted egress
  remain intentional lab limitations.

Planned improvements include:

- Master orchestration playbook.
- Ansible collection requirements file.
- Centralized version variables.
- Dedicated management-to-cluster SSH credentials.
- Automated post-deployment health validation.
- Terraform-based AWS infrastructure provisioning.
- Automated worker expansion validation.
- Automated security group configuration drift detection.
- Controlled testing of worker connectivity failure and recovery.

## 16. Next Milestones

- Align the main project README with the validated cluster state.
- Create a master provisioning playbook and validate orchestration.
- Centralize component versions and improve installation reproducibility.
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
- [Cluster Health Check Runbook](../runbooks/cluster-health-check.md)
- [Project Overview](../README.md)

# Ansible Infrastructure Automation

## 1. Overview

Ansible automates the configuration and deployment of a
three-node Kubernetes cluster hosted on AWS EC2.

The rebuilt cluster is operational and has passed node readiness,
system component health, DNS and bidirectional cross-node Pod
communication checks. The revised worker registration playbook
has also passed an existing-cluster idempotency test.
The complete master provisioning playbook subsequently passed a dry
run and actual execution with zero changes and zero failures. Direct
kubectl access from the management node is operational.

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
    E --> F[Master site.yml and modular playbooks]
    V[group_vars/all.yml] --> F
    B -->|Private Kubernetes API| G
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

Direct kubectl access from the management node is validated. Helm
installation remains planned. Ansible can also execute kubectl on
the control plane when required by provisioning playbooks.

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
├── group_vars/
│   └── all.yml
├── site.yml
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

The master playbook now orchestrates the eight modular provisioning
playbooks in dependency order. From the ansible directory, after
preparing AWS infrastructure and authenticating with SSO, execute:

```bash
./scripts/verify-host-keys.sh && ansible-playbook -i inventory.ini site.yml
```

The conditional shell operator prevents execution with a stale inventory
if discovery fails. The master validates inventory topology and SSH
connectivity, imports the playbooks using import_playbook, and checks
readiness of every expected node before displaying node and Pod status.

Inspect the workflow before execution:

```bash
ansible-playbook -i inventory.ini site.yml --syntax-check
ansible-playbook -i inventory.ini site.yml --list-tasks
ansible-playbook -i inventory.ini site.yml --check
```

Check mode is validated on the existing cluster only. On fresh hosts,
later checks depend on resources that check mode does not create.
The workflow does not provide automatic rollback.

The individual stages below remain available for targeted provisioning
and troubleshooting.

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
- Verify active swap is disabled after actual execution.
- Abort subsequent provisioning on critical task failures.

### Step 3: Install Container Runtime

```bash
ansible-playbook -i inventory.ini playbooks/containerd.yml
```

Responsibilities:

- Install the exact centrally configured containerd package version.
- Reject existing package version mismatches before installation.
- Hold the package against routine upgrades.
- Generate container runtime configuration.
- Enable systemd cgroups.
- Restart containerd when configuration changes.
- Flush notified handlers before validating the installed version,
  active service and CRI socket.

Socket existence does not independently establish CRI API health.
Runtime configuration changes may trigger a restart; the playbook
is not a rolling maintenance procedure.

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
- Install exact versions of kubeadm, kubelet and kubectl from shared variables.
- Assert installed versions before and after installation.
- Reject mismatches instead of automatically upgrading or downgrading.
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
unnecessary repeated initialization. It consumes centralized version,
CIDR, API port and CRI socket settings, and uses the inventory private
IP as the API advertise address. TCP connectivity and authenticated
/readyz checks validate API availability. Existing cluster settings
are not migrated automatically when variables change.

### Step 6: Configure Kubeconfig

```bash
ansible-playbook -i inventory.ini playbooks/kubeconfig.yml
```

Responsibilities:

- Configure kubectl access on the control-plane node.
- Apply restricted permissions to administrator credentials.
- Assert the administrator configuration exists before copying.
- Suppress sensitive copy output and diffs.
- Validate authenticated API readiness as the ubuntu user.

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
- Detect existing or partially installed Calico using key resources.
- Skip manifest application on an existing installation.
- Verify the deployed Calico node image version, operator rollout and
  scheduled DaemonSet readiness.

Partial installations and version mismatches require investigation;
this is not an automated CNI upgrade procedure. The upstream custom
resources manifest is still used; its settings are not automatically
reconciled with changes to the centralized Pod CIDR.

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
execution and does not modify inventory.ini. API connectivity and
existing-worker readiness checks also execute in check mode; token
generation and joining are explicitly prevented in check mode.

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

### Master Orchestration Validation

Validation date: 2026-12-05

| Node | Dry-run OK | Actual OK | Actual changed | Actual failed | Actual skipped |
|---|---:|---:|---:|---:|---:|
| controlplane | 73 | 76 | 0 | 0 | 7 |
| worker-01 | 45 | 46 | 0 | 0 | 3 |
| worker-02 | 45 | 46 | 0 | 0 | 3 |
| Total | 163 | 168 | 0 | 0 | 13 |

Both runs reported zero unreachable hosts and zero changes. The
actual run validates existing-cluster idempotency under the tested
configuration. APT cache refreshes can legitimately report changes
on subsequent executions. Fresh end-to-end provisioning, expansion
and failure paths remain untested. Pod status is displayed, not
asserted by the final play; functional networking tests remain separate.

## 9. Cluster Health Validation

Direct kubectl access is now available from the management node
using a securely transferred administrator kubeconfig. Installation
and credential handling are documented in the management node guide.

```bash
kubectl get nodes -o wide
kubectl get pods -A
kubectl get --raw='/readyz'
```

The direct node and Pod queries succeeded with all three nodes Ready
and all 23 system Pods Running and Ready. The direct /readyz response
was not captured in the pasted output; API readiness was validated
by the control-plane playbook. The remote Ansible alternatives below
remain useful during initial provisioning and recovery.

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
| Containerd | 2.2.1 |
| Calico | v3.33.1 |
| jq | 1.7 |
| Git | 2.43.0 |

### Centralized Configuration

`group_vars/all.yml` is loaded automatically for hosts in the generated
inventory. The following values reflect the validated configuration.

| Variable | Value |
|---|---|
| kubernetes_version | v1.36.7 |
| kubernetes_repository_version | v1.36 |
| kubernetes_package_version | 1.36.7-1.1 |
| containerd_version | 2.2.1 |
| containerd_package_version | 2.2.1-0ubuntu1~24.04.4 |
| containerd_cri_socket | unix:///run/containerd/containerd.sock |
| calico_version | v3.33.1 |
| kubernetes_pod_cidr | 192.168.0.0/16 |
| kubernetes_service_cidr | 10.96.0.0/12 |
| kubernetes_api_port | 6443 |
| kubernetes_bootstrap_token_ttl | 15m |
| kubernetes_api_connect_timeout | 5 |
| kubernetes_api_wait_timeout | 15 |
| kubernetes_node_ready_timeout | 180 |

The Calico manifest URL is derived from calico_version. The runtime
package version controls installation; containerd_version records the
corresponding upstream release.

Kubernetes and containerd packages are installed at exact versions and
held against routine upgrades. All three nodes reported identical
Debian package versions. Existing mismatches cause provisioning to fail
rather than silently upgrade or downgrade components.

Package holds require an explicit security patch and upgrade process.
Pinned versions may disappear from upstream repositories; package
mirroring or snapshots remain future reproducibility improvements.
Changing variables alone is not a supported cluster upgrade procedure.
Ansible and collection versions are not fully pinned.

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
- Shared configuration through group_vars/all.yml.
- Exact package selection, holds and pre/post-installation assertions.
- Critical failure handling using any_errors_fatal.
- Handler flushing before runtime validation.
- API readiness retries and read-only checks in check mode.
- Static playbook imports for dependency-ordered orchestration.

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

Before joining, verify that installed versions match the existing
cluster. Exact Kubernetes and containerd package versions are now
centrally enforced. If a pinned version is unavailable, investigate
repository availability rather than substituting another version.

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
- [x] Centralize component versions and provisioning parameters
- [x] Pin Kubernetes and containerd package versions and apply holds
- [x] Add control-plane and Calico safety checks
- [x] Create master provisioning playbook
- [x] Validate master dry run and actual existing-cluster execution
- [x] Configure kubectl on management node
- [x] Validate direct private API access
- [ ] Test fresh end-to-end master provisioning
- [ ] Install Helm on management node

## 15. Current Limitations and Future Improvements

- Interactive AWS SSO authentication requires renewal.
- Existing SSH key material is reused.
- Ansible and supporting package versions are not fully pinned.
- AWS infrastructure provisioning remains manual.
- Fresh end-to-end execution of the master playbook is untested.
- No automatic rollback or rolling maintenance orchestration.
- Upstream availability of pinned packages is not guaranteed.
- Full fresh-cluster check mode is not supported by all dependent tasks.
- Kubernetes administrator access requires further RBAC refinement.
- Management node failure requires manual recovery.
- Worker initialization detection relies on local kubelet configuration.
- Revised worker registration and failure paths remain untested.
- Additional worker expansion has not yet been validated end to end.
- Broad self-referencing cluster security group and unrestricted egress
  remain intentional lab limitations.

Planned improvements include:

- Fresh-cluster orchestration testing.
- Ansible collection requirements file.
- Controlled upgrade procedures and package retention strategy.
- Dedicated management-to-cluster SSH credentials.
- Automated post-deployment health validation.
- Terraform-based AWS infrastructure provisioning.
- Automated worker expansion validation.
- Automated security group configuration drift detection.
- Controlled testing of worker connectivity failure and recovery.

## 16. Next Milestones

- Complete documentation alignment for the infrastructure milestone.
- Install Helm on the management node.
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

# Infrastructure Issues and Resolutions

## Overview

This document maintains a record of technical issues encountered
during the Kubernetes SRE platform implementation.

Each issue documents:

- Symptoms
- Diagnostic procedures
- Root cause analysis
- Resolution or mitigation
- Post-resolution validation
- Preventive actions
- Lessons learned

The objective is to develop repeatable troubleshooting procedures
and improve infrastructure reliability through operational experience.

---

## Issue 01 — Ansible SSH Connectivity Failure

**Component:** Ansible / SSH

**Status:** Resolved

### Symptoms

- All three EC2 instances returned UNREACHABLE during Ansible
  connectivity testing.
- SSH host key verification failed.

### Diagnostic Commands

```bash
ansible all -i inventory.ini -m ping
```

Inspect registered SSH host keys:

```bash
ssh-keygen -F <instance-ip>
```

### Root Cause

The EC2 server identities were not registered in the SSH
known_hosts file.

### Resolution

- Retrieved trusted SSH fingerprints through the authenticated
  AWS API.
- Compared trusted fingerprints against live ED25519 host keys.
- Automated verified host key registration using Bash.
- Successfully validated Ansible connectivity across all three nodes.

### Preventive Action

Execute the infrastructure discovery and host verification
script before running Ansible playbooks.

```bash
./scripts/verify-host-keys.sh
```

### Lessons Learned

SSH host key verification should not be disabled to resolve
connectivity issues.

Server identity verification and user authentication are
separate security mechanisms.

---

## Issue 02 — AWS CLI Installation Failure

**Component:** AWS CLI / Ubuntu

**Status:** Resolved

### Symptoms

The APT package manager returned:

```text
Package awscli has no installation candidate
```

### Root Cause

The AWS CLI package was unavailable through the configured
APT repositories.

### Resolution

Installed AWS CLI v2 using the official AWS distribution.

```bash
cd /tmp

curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o awscliv2.zip

unzip -q awscliv2.zip

sudo ./aws/install

aws --version
```

### Validation

```bash
aws sts get-caller-identity --profile sre
```

AWS authentication was successfully validated using
temporary SSO credentials.

### Lessons Learned

- Use official software distribution sources.
- Verify architecture compatibility before installation.
- Verify downloaded software signatures before execution.
- Record installed software versions.

The installer signature was not independently verified
during the implementation.

---

## Issue 03 — SSH Host Key Conflict in Automation Script

**Component:** Bash / SSH

**Status:** Resolved

### Symptoms

The host verification script reported an existing host key
conflict even though trusted and live ED25519 fingerprints
matched.

### Root Cause

The script compared multiple stored SSH host key types
against a single ED25519 fingerprint.

### Diagnostic Commands

Inspect existing host key entries:

```bash
ssh-keygen -F <instance-ip>
```

Display fingerprints:

```bash
ssh-keygen -F <instance-ip> | ssh-keygen -E sha256 -lf -
```

### Resolution

Filtered existing fingerprints to include only the
ED25519 key type.

```bash
awk '/\(ED25519\)$/ {print $2}'
```

### Validation

The corrected script successfully verified existing
host keys without creating duplicate entries.

### Preventive Action

Compare fingerprints using the same host key algorithm
and hashing method.

### Lessons Learned

Automation must account for multiple SSH host key
algorithms and existing configuration states.

A reported fingerprint conflict must be investigated
rather than automatically bypassed.

---

## Issue 04 — Containerd Configuration Failure

**Component:** Ansible / Containerd

**Status:** Resolved

### Symptoms

The Ansible playbook failed while generating the
containerd configuration file.

### Root Cause

The /etc/containerd directory did not exist on
the managed nodes.

### Resolution

Added an Ansible file module task to create the
configuration directory before generating config.toml.

```yaml
- name: Ensure containerd configuration directory exists
  ansible.builtin.file:
    path: /etc/containerd
    state: directory
    owner: root
    group: root
    mode: '0755'
```

### Validation

```bash
ansible all -i inventory.ini -m command -a "systemctl is-active containerd"
```

Expected result:

```text
active
```

### Lessons Learned

- Explicitly manage filesystem prerequisites.
- Do not assume package installation creates every
  required configuration directory.
- Validate service health after configuration changes.

---

## Issue 05 — Ansible Repository Module Deprecation Warning

**Component:** Ansible / Kubernetes

**Status:** Resolved

### Symptoms

Ansible generated a deprecation warning associated with
the repository configuration approach.

### Resolution

- Migrated repository configuration to deb822_repository.
- Installed the python3-debian dependency.
- Removed the legacy repository configuration.
- Refreshed the APT package index.

### Validation

```bash
ansible all -i inventory.ini -m command -a "kubeadm version -o short"
```

Kubernetes package installation was successfully
validated across all three nodes.

### Lessons Learned

- Review dependency and module deprecation warnings.
- Maintain compatibility with supported tooling.
- Prefer maintainable repository configuration formats.
- Ensure module-specific dependencies are installed.

---

## Issue 06 — Kubernetes Cross-Node Networking and DNS Failure

**Component:** AWS EC2 / Calico / CoreDNS

**Status:** Resolved on the initial cluster

**Preventive Configuration:** Applied to replacement EC2 instances

### Symptoms

- All Kubernetes nodes reported Ready.
- All system Pods were running.
- Internal DNS requests timed out.
- Cross-node Pod connectivity experienced 100% packet loss.

### Diagnostic Procedure

The investigation followed a layered troubleshooting approach.

#### Step 1: Verify Kubernetes Node Status

```bash
kubectl get nodes -o wide
```

All nodes reported Ready.

#### Step 2: Verify System Pods

```bash
kubectl get pods -A -o wide
```

CoreDNS and Calico components were running.

#### Step 3: Create a Diagnostic Pod

```bash
kubectl run dns-test \
  --image=busybox:1.36 \
  --restart=Never \
  -- sleep 3600
```

Wait for the diagnostic Pod to become ready:

```bash
kubectl wait --for=condition=Ready pod/dns-test --timeout=120s
```

#### Step 4: Test Internal DNS Resolution

```bash
kubectl exec dns-test -- \
  nslookup kubernetes.default.svc.cluster.local
```

DNS resolution failed.

#### Step 5: Investigate CoreDNS Connectivity

Identify the CoreDNS Pod addresses and node placement:

```bash
kubectl get pods -n kube-system -l k8s-app=kube-dns -o wide
```

Test connectivity directly to a CoreDNS Pod:

```bash
kubectl exec dns-test -- ping -c 4 <coredns-pod-ip>
```

The initial test experienced 100% packet loss.

This indicated that the DNS failure was associated with
underlying Pod network connectivity rather than DNS
configuration alone.

#### Step 6: Inspect Calico Network Configuration

```bash
kubectl get ippools.crd.projectcalico.org -o yaml
```

The selected Calico IP pool used:

```yaml
vxlanMode: CrossSubnet
ipipMode: Never
```

#### Step 7: Investigate AWS Networking

Review the following:

- EC2 security groups.
- VPC subnet configuration.
- Route table configuration.
- EC2 source/destination checks.

### Root Cause

Calico used VXLAN CrossSubnet mode.

Because all Kubernetes EC2 instances resided within
the same subnet, cross-node Pod traffic was not
VXLAN encapsulated.

AWS source/destination checks prevented the EC2
instances from forwarding this Pod traffic correctly.

### Resolution

Disabled source/destination checks on all three
Kubernetes EC2 instances.

AWS Console procedure:

1. Navigate to EC2 > Instances.
2. Select a Kubernetes instance.
3. Navigate to Actions > Networking.
4. Select Change source/destination check.
5. Disable the check and save.
6. Repeat for all Kubernetes nodes.

Existing security group restrictions were retained.

### Post-Resolution Validation

Repeat the DNS test:

```bash
kubectl exec dns-test -- \
  nslookup kubernetes.default.svc.cluster.local
```

Expected DNS server:

```text
10.96.0.10
```

Expected Kubernetes service address:

```text
10.96.0.1
```

Repeat direct Pod connectivity testing:

```bash
kubectl exec dns-test -- ping -c 4 <coredns-pod-ip>
```

| Test | Before | After |
|---|---|---|
| Internal DNS | Timeout | Successful |
| Cross-node connectivity | Failed | Successful |
| Packet loss | 100% | 0% |

Remove the diagnostic Pod:

```bash
kubectl delete pod dns-test
```

### Preventive Action

Source/destination check validation was incorporated
into the automated EC2 discovery script.

The script now aborts if this prerequisite is not
satisfied on discovered Kubernetes nodes.

The management node retains its default
source/destination check configuration.

### Lessons Learned

- Node readiness does not guarantee functional networking.
- Running system Pods do not guarantee service availability.
- DNS failures may originate from underlying network connectivity.
- Cloud networking configuration must align with CNI behavior.
- Validate cross-node communication after cluster provisioning.
- Convert recurring infrastructure failure conditions into
  automated prerequisite checks.

---

## Issue 07 — SSH Connectivity Failure After Workstation Change

**Component:** AWS Security Groups / SSH

**Status:** Resolved

### Symptoms

The SSH verification script successfully discovered
EC2 instances but stopped progressing during
live host key retrieval.

The management workstation had changed.

### Root Cause

The Kubernetes security group permitted SSH access
from the original workstation's public IP address.

The new workstation used a different public IP address.

### Diagnostic Commands

Test TCP connectivity:

```bash
nc -vz -w 5 <instance-public-ip> 22
```

Test live SSH host key retrieval:

```bash
ssh-keyscan -T 5 -t ed25519 <instance-public-ip>
```

These commands provide a bounded connectivity test
without requiring successful SSH authentication.

### Resolution

Updated the Kubernetes security group's inbound SSH
rules to permit the new trusted public IP address.

SSH access was not opened to the entire internet.

### Validation

- Successfully retrieved live SSH host keys.
- Verified all three instance fingerprints.
- Validated Ansible connectivity.

### Preventive Action

A centralized management node was subsequently introduced.

Management-to-cluster traffic now uses private IP
addresses and security group references.

### Lessons Learned

- Workstation IP addresses can change.
- Successful AWS API access does not guarantee SSH connectivity.
- Validate network reachability before investigating authentication.
- Use explicit connection timeouts in automation.
- Centralized management reduces workstation dependencies.

---

## Issue 08 — Kubernetes API Connectivity Through SSH Tunnel

**Component:** SSH / Helm / Kubernetes API

**Status:** Mitigated through architecture change

**Exact Root Cause:** Not conclusively identified

### Symptoms

Helm was installed on the local workstation but could
not communicate with the Kubernetes cluster.

The initial command returned:

```text
Kubernetes cluster unreachable
```

An SSH local port forwarding connection was established,
but subsequent Kubernetes API requests through the
tunnel did not complete.

### Diagnostic Procedure

#### Step 1: Establish Local Port Forwarding

```bash
ssh -i ~/project.pem \
  -N \
  -o ExitOnForwardFailure=yes \
  -L 127.0.0.1:6443:<control-plane-private-ip>:6443 \
  ubuntu@<control-plane-public-ip>
```

#### Step 2: Verify the Local Listening Socket

```bash
ss -lntp | grep ':6443'
```

The SSH process successfully listened on:

```text
127.0.0.1:6443
```

#### Step 3: Test API Connectivity Through the Tunnel

```bash
curl -k --connect-timeout 5 --max-time 10 \
  https://127.0.0.1:6443/version
```

The original request did not complete successfully.

#### Step 4: Test the API Directly From the Control Plane

```bash
ssh -i ~/project.pem ubuntu@<control-plane-public-ip> \
  "curl -k --connect-timeout 5 --max-time 10 https://<control-plane-private-ip>:6443/version"
```

The Kubernetes API successfully returned version information.

### Investigation Findings

| Layer | Result |
|---|---|
| SSH authentication | Successful |
| Local forwarding socket | Listening |
| Control-plane API availability | Successful |
| End-to-end tunnel connectivity | Not validated |

The precise reason for the tunnel connectivity
failure was not conclusively established.

### Mitigation

Introduced a dedicated EC2 management node with
private network connectivity to the Kubernetes nodes.

Created a separate management security group and
allowed the following management-to-cluster traffic:

- TCP 22 for Ansible.
- TCP 6443 for Kubernetes API communication.

### Validation

From the management node:

```bash
nc -vz -w 5 <control-plane-private-ip> 22

nc -vz -w 5 <control-plane-private-ip> 6443
```

Both TCP connectivity tests succeeded.

Subsequent Ansible connectivity testing against
the replacement Kubernetes nodes also succeeded.

### Security Considerations

The curl -k option was used only for temporary,
unauthenticated API connectivity diagnostics.

TLS certificate verification must remain enabled
for normal authenticated Kubernetes administration.

### Lessons Learned

- A listening local socket does not prove end-to-end connectivity.
- Separate network connectivity, TLS and authentication testing.
- Use bounded timeouts during troubleshooting.
- Temporary SSH tunnels are useful for administrative access.
- Long-running automation should not depend on manually
  maintained workstation tunnels.
- An architectural mitigation is not equivalent to a
  confirmed root cause resolution.

---

## Issue 09 — Kubernetes Node Hostname Configuration Order

**Component:** Kubernetes / Ansible / Hostname Management

**Status:** Provisioning workflow corrected

### Symptoms

Kubernetes nodes registered using automatically
generated EC2 hostnames.

The desired hostnames were:

- controlplane
- worker-01
- worker-02

The hostname automation was introduced after
Kubernetes initialization.

### Root Cause

Hostname configuration was missing from the
initial infrastructure provisioning sequence.

Kubernetes node identities had already been
established using the existing hostnames.

Changing Linux hostnames after initialization
could introduce inconsistencies with Kubernetes
node registration and kubelet credentials.

### Safety Control

A protective assertion was added to the
hostname playbook.

```yaml
- name: Check whether Kubernetes is already initialized
  ansible.builtin.stat:
    path: /etc/kubernetes/kubelet.conf
  register: kubelet_config

- name: Prevent renaming existing Kubernetes nodes
  ansible.builtin.assert:
    that:
      - not kubelet_config.stat.exists or
        ansible_hostname == inventory_hostname
    fail_msg: "Node already joined Kubernetes. Hostname migration required."
```

### Validation of Safety Control

The hostname playbook was executed against
the initial cluster.

All three nodes failed the assertion as expected.

The Ansible recap reported:

```text
changed=0
```

No hostname modifications were applied.

### Resolution

The existing Kubernetes infrastructure was
subsequently replaced before application deployment.

The provisioning workflow was redesigned to
configure hostnames before Kubernetes initialization.

The updated automation uses:

- EC2 Name tags for node identity.
- Dynamic Ansible inventory generation.
- inventory_hostname for Linux hostname configuration.
- Jinja2 templating for /etc/hosts entries.
- Persistent cloud-init hostname settings.
- Safety assertions against unsafe hostname changes.

### Post-Resolution Validation

```bash
ansible all -i inventory.ini -m command -a "hostname"

ansible all -i inventory.ini -m command -a "cat /etc/hosts"
```

The desired Linux hostnames and dynamic hosts
configuration were successfully applied to
the replacement EC2 instances.

### Preventive Action

Hostname configuration is now the first
system configuration playbook in the
Kubernetes provisioning workflow.

### Lessons Learned

- Provisioning order is an important dependency.
- Kubernetes node names are operational identities,
  not merely display names.
- Safety assertions can prevent disruptive changes.
- Infrastructure naming standards should be defined
  before deployment.
- Inventory data should be the source of truth
  rather than hardcoded playbook values.

---

## Issue 10 — Incomplete Container Network Cleanup During Cluster Reset

**Component:** kubeadm / containerd / Calico

**Status:** Mitigated through infrastructure replacement

### Context

A controlled cluster reset was attempted to
reconfigure Kubernetes node hostnames.

No application workloads had been deployed.

### Symptoms

The worker node resets completed successfully.

During the control-plane reset, kubeadm returned
a successful exit code but reported container
sandbox cleanup errors.

Reported errors included:

```text
StopPodSandbox from runtime service failed
```

```text
DeadlineExceeded
```

```text
plugin type="calico" failed (delete)
```

```text
error getting ClusterInformation
```

```text
connect: connection refused
```

### Observed Reset Commands

Worker nodes:

```bash
ansible workers -i inventory.ini -b -m command -a "kubeadm reset -f"
```

Control plane:

```bash
ansible control_plane -i inventory.ini -b -m command -a "kubeadm reset -f"
```

These are destructive operations and are recorded
for incident history, not routine execution.

### Root Cause Analysis

The reset removed control-plane configuration
and local etcd data.

During container sandbox cleanup, Calico attempted
to retrieve cluster information from the Kubernetes
API service.

The API service was no longer reachable.

Consequently, some container network cleanup
operations failed.

The exact cause of the initial runtime timeout
was not independently established.

### Investigation Findings

- kubeadm reset returned exit code 0.
- Kubernetes configuration and certificates were removed.
- Local etcd data was removed.
- Some container sandbox cleanup operations failed.
- Residual CNI configuration required separate cleanup.

A successful process exit code did not guarantee
complete infrastructure cleanup.

### Mitigation

Rather than continuing with partially cleaned
Kubernetes nodes, the three EC2 instances were
terminated and replaced.

The existing VPC, security groups, IAM configuration,
management node and Git repository were retained.

The replacement infrastructure was provisioned
using the improved Ansible workflow.

### Preventive Action

For future planned cluster decommissioning:

- Verify workload and persistent data requirements.
- Establish an explicit teardown procedure.
- Remove workloads and networking components in
  an appropriate dependency order.
- Validate residual container runtime and CNI state.
- Inspect command output in addition to exit codes.
- Prefer fresh infrastructure replacement when
  appropriate for disposable environments.

A complete automated teardown workflow has not
yet been implemented.

### Lessons Learned

- Successful exit codes do not guarantee complete cleanup.
- Kubernetes teardown has dependencies between
  networking, runtime and control-plane components.
- Reset and recovery procedures require explicit validation.
- Disposable infrastructure can simplify recovery
  when no persistent workloads must be preserved.
- Production cluster replacement requires appropriate
  backups, migration planning and availability controls.

---

## Issue 11 — Git Commit Failure on Management Node

**Component:** Git / Repository Management

**Status:** Resolved

### Symptoms

The first Git commit from the new management
node failed with:

```text
Author identity unknown
```

### Root Cause

Git author identity had not been configured
on the newly provisioned management instance.

### Resolution

Configured Git author information using the
appropriate GitHub-associated identity.

```bash
git config --global user.name "<author-name>"

git config --global user.email "<verified-email>"
```

Retried the commit and push operation.

```bash
git commit -m "<commit-message>" && git push origin main
```

### Validation

The infrastructure discovery script and hostname
playbook were successfully committed and pushed
to GitHub.

### Lessons Learned

- Management node provisioning should include
  Git configuration prerequisites.
- Git author identity and GitHub authentication
  are separate mechanisms.
- Use conditional command chaining to avoid
  pushing after a failed commit.
- Review staged files before committing.
- Never store GitHub authentication tokens
  directly in repository files.

---

## Issue 12 — Kubernetes Worker Registration Failure Due to Security Group Misconfiguration

**Component:** AWS Security Groups / Kubernetes / Ansible

**Date:** 2026-12-05

**Status:** Resolved

### Symptoms

During the recreated Kubernetes cluster provisioning,
both worker nodes failed to register with the control plane.

The worker registration playbook successfully generated
a temporary bootstrap token but failed during the
kubeadm join operation on both workers.

Observed Ansible error:

```text
TASK [Join Kubernetes cluster]

fatal: [worker-02]: FAILED!
fatal: [worker-01]: FAILED!
```

The detailed error output was intentionally hidden by
the Ansible no_log configuration to protect sensitive
bootstrap credentials.

### Impact

- Both worker nodes failed to register.
- Kubernetes provisioning could not proceed.
- Application deployment was blocked.
- Worker registration experienced an extended timeout.

The control-plane components remained operational.

### Diagnostic Procedure

#### Step 1: Identify the Failing Automation Stage

Execute the worker registration playbook:

```bash
ansible-playbook -i inventory.ini playbooks/workers.yml
```

The execution confirmed:

- Ansible connectivity was successful.
- Bootstrap token generation was successful.
- Worker registration failed on both nodes.

The simultaneous failure suggested a shared infrastructure
or connectivity issue.

Sensitive output protection was retained throughout
the investigation.

#### Step 2: Validate Kubernetes API Connectivity

Test connectivity from both workers to the control-plane
private IP address on TCP port 6443.

```bash
ansible workers -i inventory.ini -m command -a "nc -vz -w 5 10.11.48.25 6443"
```

Observed result:

```text
worker-02 | FAILED | rc=1
nc: connect to 10.11.48.25 port 6443 (tcp) timed out

worker-01 | FAILED | rc=1
nc: connect to 10.11.48.25 port 6443 (tcp) timed out
```

This confirmed that both workers were unable to establish
TCP connections to the Kubernetes API server.

The IP address above represents the control-plane address
at the time of the incident.

For future investigations, retrieve the current address
from the generated Ansible inventory.

#### Step 3: Verify AWS Authentication

During infrastructure discovery, the AWS CLI reported:

```text
Error when retrieving token from sso:
Token has expired and refresh failed
```

Renewed the existing SSO session:

```bash
aws sso login --profile sre --use-device-code
```

Authentication was restored without creating permanent
AWS access keys or modifying IAM permissions.

The expired SSO session was a secondary diagnostic
obstacle, not the cause of the Kubernetes connectivity
failure.

#### Step 4: Verify Security Group Assignments

Retrieved the security groups attached to running
project instances:

```bash
aws ec2 describe-instances \
  --profile sre \
  --region eu-west-1 \
  --filters \
    "Name=tag:Project,Values=kubernetes-sre-platform" \
    "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].{Name:Tags[?Key==`Name`]|[0].Value,SecurityGroups:SecurityGroups[].GroupName}' \
  --output json
```

Confirmed the following assignments:

| Node | Security Group |
|---|---|
| controlplane | sre-k8s-cluster-sg |
| worker-01 | sre-k8s-cluster-sg |
| worker-02 | sre-k8s-cluster-sg |

All Kubernetes instances were attached to the expected
security group.

Incorrect security group assignment was therefore
ruled out.

#### Step 5: Inspect Security Group Inbound Rules

Navigated to:

AWS Console > VPC > Security Groups >
sre-k8s-cluster-sg > Inbound Rules

The existing configuration permitted:

| Protocol | Port | Source |
|---|---|---|
| TCP | 22 | sre-management-sg |
| TCP | 6443 | sre-management-sg |

The self-referencing Kubernetes security group rule
was missing.

### Root Cause

The Kubernetes security group did not permit inbound
communication originating from its own member instances.

Although TCP port 6443 was configured, its authorized
source was exclusively the management security group.

Consequently, the management node could administer
the Kubernetes infrastructure, but the worker nodes
could not connect to the control-plane API server.

Attaching multiple EC2 instances to the same security
group does not automatically authorize communication
between them.

An appropriate inbound rule must explicitly permit
the traffic.

### Failure Architecture

```mermaid
flowchart TD
    M[Management Node]
    CP[Control Plane]
    W1[Worker 01]
    W2[Worker 02]

    M -->|SSH 22 Allowed| CP
    M -->|API 6443 Allowed| CP
    M -->|SSH 22 Allowed| W1
    M -->|SSH 22 Allowed| W2

    W1 -.->|API 6443 Blocked| CP
    W2 -.->|API 6443 Blocked| CP
```

### Resolution

Restored the self-referencing inbound rule in the
Kubernetes security group.

Final inbound configuration:

Security group: `sre-k8s-cluster-sg`

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | sre-management-sg | Ansible administration |
| TCP | 6443 | sre-management-sg | Kubernetes API administration |
| All | All | sre-k8s-cluster-sg | Internal cluster communication |

The management security group retained restricted SSH
access from the trusted administrator public IP.

No additional ports were exposed to the public internet.

No Kubernetes resets, EC2 replacements or operating
system changes were required to resolve this incident.

### Restored Architecture

```mermaid
flowchart TD
    A[SRE Workstation]

    subgraph MSG["sre-management-sg"]
        M[Management Node]
    end

    subgraph KSG["sre-k8s-cluster-sg"]
        CP[Control Plane]
        W1[Worker 01]
        W2[Worker 02]

        CP <-->|Internal Traffic| W1
        CP <-->|Internal Traffic| W2
        W1 <-->|Internal Traffic| W2
    end

    A -->|Restricted SSH 22| M
    M -->|Private SSH 22| CP
    M -->|Private SSH 22| W1
    M -->|Private SSH 22| W2
    M -->|Private API 6443| CP
```

### Post-Resolution Validation

#### Step 1: Worker Registration

Following the security group correction, both workers
successfully registered with the control plane.

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl get nodes -o wide"
```

Initially, both workers reported NotReady while
node-level networking components initialized.

#### Step 2: Wait for Node Readiness

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl wait --for=condition=Ready nodes --all --timeout=180s"
```

Observed result:

```text
node/controlplane condition met
node/worker-01 condition met
node/worker-02 condition met
```

Final node status:

| Node | Status |
|---|---|
| controlplane | Ready |
| worker-01 | Ready |
| worker-02 | Ready |

#### Step 3: Validate System Components

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl get pods -A -o wide"
```

Observed results:

- 23 system Pods running and ready.
- Zero container restarts.
- Three Calico node agents running.
- Three kube-proxy instances running.
- Both CoreDNS replicas running.
- All control-plane components operational.

#### Step 4: Validate Functional Networking

Temporary diagnostic Pods were created on both workers.

Internal Kubernetes DNS resolution succeeded from
both Pods.

Direct bidirectional cross-node Pod communication
was also validated.

| Test | Result |
|---|---|
| Worker 01 DNS resolution | Successful |
| Worker 02 DNS resolution | Successful |
| Worker 01 to Worker 02 | 0% packet loss |
| Worker 02 to Worker 01 | 0% packet loss |
| Worker 01 to Worker 02 average RTT | 0.563 ms |
| Worker 02 to Worker 01 average RTT | 0.744 ms |

The complete validation procedure and recorded results
are available in:

[Cluster Health Check Runbook](cluster-health-check.md)

### Preventive Actions

#### Implemented

- Restored the required self-referencing security
  group rule.
- Retained separate management and Kubernetes
  security groups.
- Documented the required network configuration.
- Validated node readiness and functional networking.

#### Planned Automation Improvements

- Add worker-to-control-plane connectivity validation
  before kubeadm join.
- Dynamically retrieve the control-plane address
  from Ansible inventory.
- Use bounded connection timeouts.
- Fail early with meaningful diagnostic messages.
- Generate bootstrap tokens only when workers
  require registration.
- Retain sensitive credential protection.
- Incorporate network prerequisite validation into
  the master provisioning workflow.
- Manage security group configuration through
  Terraform in a future implementation.

### Security Considerations

The self-referencing rule permits broad internal
communication between Kubernetes nodes.

This configuration is intentionally used for the current
lab architecture and selected Calico networking mode.

It is not equivalent to exposing all ports publicly.

Future production-oriented improvements may include:

- Separate control-plane and worker security groups.
- Explicit infrastructure port restrictions.
- Kubernetes NetworkPolicies.
- Automated network configuration validation.
- Infrastructure configuration drift detection.

### Lessons Learned

- An open port does not guarantee connectivity
  from every source.
- Security group membership alone does not permit
  communication between instances.
- Successful Ansible connectivity does not guarantee
  Kubernetes API connectivity between nodes.
- Validate network prerequisites before executing
  dependent automation.
- Use bounded diagnostic timeouts.
- Protect sensitive bootstrap credentials during
  troubleshooting.
- Distinguish secondary authentication failures from
  the actual infrastructure root cause.
- Avoid destructive recovery actions when a targeted
  configuration correction is sufficient.
- Convert operational incidents into preventive
  automation improvements.

### Incident Outcome

Resolved successfully through a targeted AWS security
group configuration correction.

All three Kubernetes nodes subsequently reached Ready
status, system components were healthy, and functional
DNS and cross-node Pod communication tests passed.


---
## Incident Summary

| ID | Component | Issue | Status |
|---|---|---|---|
| 01 | Ansible / SSH | Host identity verification failure | Resolved |
| 02 | AWS CLI | Package unavailable | Resolved |
| 03 | Bash / SSH | Incorrect fingerprint comparison | Resolved |
| 04 | Containerd | Missing configuration directory | Resolved |
| 05 | Ansible | Repository configuration warning | Resolved |
| 06 | Calico / AWS | Cross-node networking and DNS failure | Resolved and revalidated on rebuilt cluster |
| 07 | AWS Security Groups | Workstation IP change | Resolved |
| 08 | SSH / Kubernetes | Tunnel API connectivity failure | Mitigated |
| 09 | Kubernetes / Ansible | Incorrect hostname provisioning order | Workflow corrected |
| 10 | kubeadm / Calico | Incomplete cluster reset cleanup | Mitigated |
| 11 | Git | Missing author identity | Resolved |
| 12 | AWS Security Groups / Kubernetes | Worker registration failure due to missing self-referencing security group rule | Resolved |

## Outstanding Maintenance

- Resolve the unrelated HashiCorp APT repository GPG
  signing key issue on the original workstation.
- Independently verify infrastructure tool installer signatures.
- Verify the management node's initially accepted SSH fingerprint.
- Introduce dedicated management-to-cluster SSH credentials.
- Remove unnecessary direct public SSH access to Kubernetes nodes.
- Implement a controlled cluster teardown procedure.
- Complete networking and DNS validation on the rebuilt cluster.
- Implement automated post-deployment health checks.
- Implement a master orchestration playbook.
- Test full infrastructure provisioning reproducibility.

## Operational Principles

The following principles emerged from the
implementation and troubleshooting experience:

1. Validate each infrastructure layer independently.
2. Establish the root cause before applying corrective changes.
3. Use explicit connection and execution timeouts.
4. Do not bypass security controls to resolve operational issues.
5. Inspect warnings and command output, not only exit codes.
6. Automate recurring infrastructure prerequisite checks.
7. Maintain configuration and documentation in version control.
8. Avoid hardcoded environment-specific values.
9. Distinguish confirmed resolutions from architectural mitigations.
10. Validate functionality rather than relying solely on status indicators.

## Related Documentation

- [AWS Network Setup](../infrastructure/aws/network-setup.md)
- [Management Node Architecture](../infrastructure/aws/management-node.md)
- [AWS CLI and SSH Automation](../infrastructure/aws/cli-and-ssh-setup.md)
- [Ansible Automation](../ansible/README.md)
- [Best Practices](bestpractices.md)

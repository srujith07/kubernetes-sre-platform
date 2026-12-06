# Kubernetes Cluster Health Check Runbook

## 1. Purpose

This runbook defines the operational health validation procedure
for the self-managed Kubernetes cluster hosted on AWS EC2.

The objective is to verify infrastructure connectivity,
Kubernetes component health, container networking, service
discovery and cross-node pod communication.

This procedure can be executed following:

- Initial cluster provisioning.
- Infrastructure rebuilds.
- Kubernetes upgrades.
- Worker node replacement.
- Network configuration changes.
- Planned maintenance.
- Incident recovery.

Node readiness alone is not considered sufficient evidence
of complete cluster health.

## 2. Infrastructure Overview

| Component | Configuration |
|---|---|
| Management Node | sre-management-node |
| Control Plane | controlplane |
| Worker Node 1 | worker-01 |
| Worker Node 2 | worker-02 |
| Kubernetes | v1.36.7 |
| Container Runtime | containerd 2.2.1 |
| CNI | Calico v3.33.1 |
| DNS | CoreDNS |
| Infrastructure | AWS EC2 |
| Configuration Management | Ansible |

All validation commands are executed from the centralized
management node. Host-level checks use Ansible over verified SSH;
Kubernetes resource checks use local kubectl over the private API
endpoint with authenticated TLS. The administrator kubeconfig is
stored outside the repository at `~/.kube/config`.

## 3. Health Validation Architecture

```mermaid
flowchart TD
    A[SRE Management Node] -->|Ansible SSH| B[Control Plane]
    A -->|Ansible SSH| C[Worker 01]
    A -->|Ansible SSH| D[Worker 02]
    A -->|kubectl private HTTPS 6443| F[Kubernetes API Server]

    B --> E[CoreDNS]
    B --> F[Kubernetes API Server]

    C --> G[Diagnostic Pod 01]
    D --> H[Diagnostic Pod 02]

    G -->|DNS Resolution| E
    H -->|DNS Resolution| E

    G <-->|Cross-node Pod Communication| H
```

## 4. Preparation

Navigate to the Ansible directory:

```bash
cd ~/project/kubernetes-sre-platform/ansible
```

Verify the generated inventory:

```bash
ansible-inventory -i inventory.ini --graph
```

Ensure that the inventory contains the control plane and
both worker nodes. If infrastructure has changed, regenerate the
inventory using `./scripts/verify-host-keys.sh` and stop if verification
fails. Renew the AWS SSO session if necessary.

### 4.1 Validate Local Kubernetes Access

```bash
kubectl version --client
apt-mark showhold
stat -c '%a %n' ~/.kube ~/.kube/config
kubectl config current-context
kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}'; echo
kubectl config view --minify -o jsonpath='{.clusters[0].cluster.insecure-skip-tls-verify}'; echo
kubectl --request-timeout=15s get --raw='/readyz'
```

Expected client version: v1.36.7; kubectl is held, the kubeconfig
directory has permissions 700 and the file has permissions 600.
Confirm the intended cluster context and private HTTPS API endpoint.
The insecure-skip-tls-verify field must be absent or false. The readiness
endpoint should return `ok`. Never disable TLS verification to resolve
connectivity or certificate errors. Do not print raw kubeconfig or
credential data. The current kubeconfig grants administrator privileges;
least-privilege access remains a future improvement.

If direct access fails, investigate the management-to-API network path,
context, certificate validity and credentials. For comparison, use the
existing verified SSH path to the control plane:

```bash
ansible control_plane -i inventory.ini -m command -a "kubectl get --raw=/readyz"
```

### 4.2 Validate Provisioning Automation (when required)

```bash
ansible-playbook -i inventory.ini site.yml --syntax-check
ansible-playbook -i inventory.ini site.yml --check
```

Check mode is intended here for the existing configured cluster. It
is not a complete simulation of a fresh deployment; some tasks are
skipped and read-only live checks explicitly execute. Review predicted
changes and failures before any actual execution.

For an approved provisioning or reconciliation operation, run:

```bash
./scripts/verify-host-keys.sh && ansible-playbook -i inventory.ini site.yml
```

Do not run the master playbook merely to inspect cluster health. It is
a configuration-changing workflow when drift exists. Do not limit the
master playbook to a single worker. Its cross-host dependencies require
the full inventory. The master playbook validates expected node readiness
and displays Pod status; it does not automatically assert every system
Pod is healthy or run the functional networking tests below.

Fail-fast behavior stops further execution on critical errors but does
not roll back changes already made.

## 5. Infrastructure Connectivity

Validate SSH authentication and Ansible module execution
across all managed Kubernetes nodes.

```bash
ansible all -i inventory.ini -m ping
```

Expected result:

- controlplane: SUCCESS
- worker-01: SUCCESS
- worker-02: SUCCESS

Ansible ping validates SSH authentication and remote Python
module execution. It is not an ICMP connectivity test.

## 6. Hostname Validation

Verify the configured hostname on each node:

```bash
ansible all -i inventory.ini -m command -a "hostname"
```

Expected hostnames:

- controlplane
- worker-01
- worker-02

Verify local hostname resolution configuration:

```bash
ansible all -i inventory.ini -m command -a "cat /etc/hosts"
```

All three nodes should contain the Ansible-managed hostname
resolution block with the current private IP addresses.

The IP addresses are dynamically obtained from the generated
inventory rather than hardcoded into provisioning playbooks.

## 7. Container Runtime Validation

Verify containerd service availability:

```bash
ansible all -i inventory.ini -m command -a "systemctl is-active containerd"
```

Expected result:

```text
active
```

Verify kubelet service availability:

```bash
ansible all -i inventory.ini -m command -a "systemctl is-active kubelet"
```

Expected result:

```text
active
```

### 7.1 Validate Installed Versions and Runtime Socket

```bash
ansible all -i inventory.ini -m command -a "dpkg-query -W containerd kubeadm kubelet kubectl"
ansible all -i inventory.ini -m command -a "apt-mark showhold"
ansible all -i inventory.ini -m ansible.builtin.stat -a "path=/run/containerd/containerd.sock"
```

Compare installed packages against `ansible/group_vars/all.yml`:

| Package | Expected package version |
|---|---|
| containerd | 2.2.1-0ubuntu1~24.04.4 |
| kubeadm, kubelet, kubectl | 1.36.7-1.1 |

All four packages should be held on Kubernetes nodes. The socket should
exist and report `issock: true`. Service activity and socket existence
alone do not prove that the CRI API is functioning. Investigate runtime
and kubelet logs if readiness or workload creation fails.

## 8. Kubernetes Node Readiness

Retrieve the registered Kubernetes nodes:

```bash
kubectl get nodes -o wide
```

Wait for all expected nodes to become Ready (adjust names if inventory changes):

```bash
kubectl wait --for=condition=Ready node/controlplane node/worker-01 node/worker-02 --timeout=180s
```

Verify that all three expected nodes are registered and Ready.

| Node | Expected Status |
|---|---|
| controlplane | Ready |
| worker-01 | Ready |
| worker-02 | Ready |

The absence of a worker role label is normal for kubeadm
worker nodes.

A successful readiness check confirms node readiness but
does not independently validate application networking.

## 9. Kubernetes System Component Health

Retrieve all system workloads:

```bash
kubectl get pods -A -o wide
```

Validate the following components:

| Component | Expected Result |
|---|---|
| Kubernetes API Server | Running and Ready |
| etcd | Running and Ready |
| Controller Manager | Running and Ready |
| Scheduler | Running and Ready |
| CoreDNS | 2/2 replicas ready |
| kube-proxy | Running on all three nodes |
| Calico Node | Running on all three nodes |
| Calico Typha | Running and Ready |
| Calico Controllers | Running and Ready |
| Tigera Operator | Running and Ready |
| Calico CSI Node Driver | Running on all three nodes |

Investigate unexpected Pending, CrashLoopBackOff,
ImagePullBackOff or other unhealthy states.

Unexpected container restarts should also be investigated.

### 9.1 Validate Calico Version and DaemonSet Coverage

```bash
kubectl -n tigera-operator rollout status deployment/tigera-operator --timeout=180s
kubectl -n calico-system rollout status daemonset/calico-node --timeout=300s
kubectl -n calico-system get daemonset calico-node csi-node-driver
kubectl -n kube-system get daemonset kube-proxy
kubectl -n calico-system get daemonset calico-node -o jsonpath='{.spec.template.spec.containers[?(@.name=="calico-node")].image}'; echo
kubectl get tigerastatus
```

The calico-node image should have tag v3.33.1. For the current cluster,
expected desired and ready DaemonSet counts are three for calico-node,
csi-node-driver and kube-proxy. Review any unavailable or degraded
Tigera components. Image tag validation is not full CNI configuration
or image digest verification.

## 10. Functional Network Validation

System pod readiness does not guarantee successful
cross-node communication.

Functional networking tests are performed using temporary
BusyBox diagnostic pods.

### 10.1 Create Diagnostic Pods

Create one diagnostic pod on each worker node in the default namespace.
Check that the test names are unused before creation; do not delete
existing unrelated workloads. Explicit node assignment bypasses normal
scheduler placement and is used only for this targeted diagnostic.

```bash
kubectl -n default run dns-test-01 --image=busybox:1.36 --restart=Never --overrides='{"spec":{"nodeName":"worker-01"}}' -- sleep 3600
```

```bash
kubectl -n default run dns-test-02 --image=busybox:1.36 --restart=Never --overrides='{"spec":{"nodeName":"worker-02"}}' -- sleep 3600
```

Explicit node assignment ensures that the diagnostic pods
are placed on different worker nodes.

### 10.2 Wait for Pod Readiness

```bash
kubectl -n default wait --for=condition=Ready pod/dns-test-01 pod/dns-test-02 --timeout=120s
```

Verify pod placement and IP allocation:

```bash
kubectl -n default get pods -o wide
```

Expected result:

| Pod | Node | Status |
|---|---|---|
| dns-test-01 | worker-01 | Running |
| dns-test-02 | worker-02 | Running |

Both diagnostic pods should receive valid addresses from
the configured Kubernetes pod network.

## 11. Kubernetes DNS Validation

Execute DNS resolution from both diagnostic pods.

```bash
kubectl -n default exec dns-test-01 -- nslookup kubernetes.default.svc.cluster.local
```

```bash
kubectl -n default exec dns-test-02 -- nslookup kubernetes.default.svc.cluster.local
```

Expected output:

```text
Server:  10.96.0.10
Address: 10.96.0.10:53

Name:    kubernetes.default.svc.cluster.local
Address: 10.96.0.1
```

Successful DNS resolution validates:

- Connectivity to CoreDNS.
- Kubernetes DNS service availability.
- Internal service name resolution.
- Worker-to-control-plane pod communication when CoreDNS
  is running on the control plane.

## 12. Cross-Node Pod Communication

Direct pod-to-pod communication is tested independently
of Kubernetes service networking.

Retrieve the diagnostic pod IP addresses:

```bash
kubectl -n default get pods -o wide
```

Retrieve current Pod IPs dynamically and verify both are nonempty:

```bash
DNS_TEST_01_IP=$(kubectl -n default get pod dns-test-01 -o jsonpath='{.status.podIP}')
DNS_TEST_02_IP=$(kubectl -n default get pod dns-test-02 -o jsonpath='{.status.podIP}')
printf '%s\n' "$DNS_TEST_01_IP" "$DNS_TEST_02_IP"
```

Only proceed after confirming that both addresses are valid and the
Pods are on different workers.

```bash
kubectl -n default exec dns-test-01 -- ping -c 4 -W 2 "$DNS_TEST_02_IP"
kubectl -n default exec dns-test-02 -- ping -c 4 -W 2 "$DNS_TEST_01_IP"
```

Pod IP addresses are dynamically allocated and must not be assumed
to remain unchanged. These direct kubectl commands are the updated
procedure; the historical tests used Ansible-mediated kubectl.

Expected result for both directions:

```text
4 packets transmitted
4 packets received
0% packet loss
```

Successful bidirectional communication validates direct
cross-node IP connectivity for the diagnostic pods.

This test does not independently validate every application
protocol or network policy.

## 13. AWS Networking Prerequisites

The selected Calico cross-subnet VXLAN configuration
requires appropriate AWS network settings.

### Source/Destination Checks

Source/destination checks must be disabled on all Kubernetes
EC2 instances for the selected networking configuration.

The management node retains its default source/destination
check configuration.

### Kubernetes Security Group

Security group: sre-k8s-cluster-sg

| Protocol | Port | Source |
|---|---|---|
| TCP | 22 | sre-management-sg |
| TCP | 6443 | sre-management-sg |
| All | All | sre-k8s-cluster-sg |

The self-referencing security group rule permits internal
Kubernetes node communication.

Its absence previously caused worker registration failures
because workers could not reach the control-plane API server.

This broad internal rule is appropriate for the current lab
architecture but can be refined in a more granular network
security design.

See:

- [AWS Network Setup](../infrastructure/aws/network-setup.md)
- [Infrastructure Incident Runbook](issue.md)

## 14. Troubleshooting Commands

### Inspect an Unhealthy Node

```bash
kubectl describe node worker-01
```

### Inspect Kubernetes Events

```bash
kubectl get events -A --sort-by=.metadata.creationTimestamp
```

### Inspect Kubelet Logs

```bash
ansible workers -i inventory.ini -b -m command -a "journalctl -u kubelet -n 100 --no-pager"
```

### Inspect Containerd Logs

```bash
ansible all -i inventory.ini -b -m command -a "journalctl -u containerd -n 100 --no-pager"
```

### Inspect CoreDNS Logs

```bash
kubectl logs -n kube-system -l k8s-app=kube-dns --tail=100
```

### Inspect Calico Status

```bash
kubectl get tigerastatus
```

Collect diagnostic evidence before restarting services,
resetting nodes or modifying network configurations.

Avoid destructive recovery operations until the root cause
has been identified.

## 15. Diagnostic Resource Cleanup

Remove temporary diagnostic pods after completing validation.

```bash
kubectl -n default delete pod dns-test-01 dns-test-02 --ignore-not-found=true
```

Verify cleanup:

```bash
kubectl -n default get pods
```

Temporary diagnostic workloads should not remain in the
cluster after operational validation.

## 16. Recorded Validation Results

Validation date: 2026-12-05

Environment: Recreated three-node Kubernetes cluster.

### Infrastructure and Component Health

| Validation | Observed Result |
|---|---|
| Ansible Connectivity | 3/3 nodes successful |
| Kubernetes Node Readiness | 3/3 nodes Ready |
| System Pods | 23/23 Running and Ready |
| Container Restarts | 0 |
| Calico Node Agents | 3/3 Running |
| CoreDNS Replicas | 2/2 Running |
| kube-proxy | 3/3 Running |
| Pod IP Allocation | Successful |
| Worker 01 DNS Resolution | Successful |
| Worker 02 DNS Resolution | Successful |

### Cross-Node Network Test Results

| Direction | Packets Sent | Packets Received | Packet Loss | Average RTT |
|---|---:|---:|---:|---:|
| worker-01 to worker-02 | 4 | 4 | 0% | 0.563 ms |
| worker-02 to worker-01 | 4 | 4 | 0% | 0.744 ms |

### Observed Diagnostic Pod IP Addresses

| Pod | Assigned IP |
|---|---|
| dns-test-01 | 192.168.171.2 |
| dns-test-02 | 192.168.37.194 |

These IP addresses are recorded as historical diagnostic
evidence and must not be reused as static configuration.

### DNS Resolution Results

| Component | Observed Address |
|---|---|
| CoreDNS Service | 10.96.0.10 |
| Kubernetes API Service | 10.96.0.1 |

DNS resolution succeeded from both worker nodes.

### Validation Outcome

PASS

The recreated Kubernetes cluster successfully passed node
readiness, system component health, DNS resolution and
bidirectional pod connectivity tests.

The recorded latency measurements represent a small
diagnostic sample, not a network performance benchmark
or service-level objective.

### Master Playbook and Management Access Validation

The subsequent existing-cluster master playbook dry run and actual
execution produced the following results:

| Node | Dry-run OK | Actual OK | Dry-run changed | Actual changed | Actual failed |
|---|---:|---:|---:|---:|---:|
| controlplane | 73 | 76 | 0 | 0 | 0 |
| worker-01 | 45 | 46 | 0 | 0 | 0 |
| worker-02 | 45 | 46 | 0 | 0 | 0 |
| Total | 163 | 168 | 0 | 0 | 0 |

Both runs reported zero unreachable hosts and zero failures. Dry-run
skips totaled 18; actual execution skips totaled 13. Existing worker
registration, token generation and control-plane initialization were
unnecessary. All expected nodes passed readiness validation.

Direct management-node kubectl queries subsequently confirmed 3/3 Ready
nodes, 23/23 Running and Ready system Pods and zero container restarts.
The client version was v1.36.7 and the package hold was confirmed.
The direct management-node `/readyz` response was not present in the
captured output; the master playbook API readiness check passed.

These results validate the existing-cluster execution path, not a
fresh end-to-end master-playbook rebuild or additional-worker expansion.
The historical functional networking results above predate the final
master playbook run. The updated direct functional test procedure has
not been independently rerun.

## 17. Operational Acceptance Checklist

Use this checklist for future cluster validation.

- [ ] Ansible connectivity successful.
- [ ] Intended kubectl context and TLS configuration verified.
- [ ] API readiness endpoint returns ok.
- [ ] Installed package versions, holds and runtime socket verified.
- [ ] Node hostnames correctly configured.
- [ ] Hostname resolution configuration correct.
- [ ] Container runtime active.
- [ ] Kubelet active.
- [ ] All expected Kubernetes nodes registered.
- [ ] All Kubernetes nodes Ready.
- [ ] Control-plane components healthy.
- [ ] Calico agents running on all nodes.
- [ ] Calico version and DaemonSet coverage verified.
- [ ] CoreDNS replicas healthy.
- [ ] Diagnostic pod scheduling successful.
- [ ] Pod IP allocation successful.
- [ ] DNS resolution successful from both workers.
- [ ] Bidirectional cross-node pod communication successful.
- [ ] Unexpected container restarts investigated.
- [ ] Diagnostic resources removed.
- [ ] Validation results recorded.

## 18. Future Improvements

- Extend existing master-playbook node readiness checks with automated system Pod health assertions.
- Automate functional DNS and cross-node connectivity tests, including cleanup on failure.
- Validate fresh master-playbook provisioning and worker expansion.
- Test deliberate connectivity failures and recovery.
- Introduce least-privilege Kubernetes diagnostic credentials.
- Introduce Prometheus-based continuous monitoring.
- Implement alerting for node and system component failures.
- Define service-level indicators and objectives.
- Introduce application-level synthetic monitoring.

## 19. Related Documentation

- [Project Overview](../README.md)
- [Ansible Infrastructure Automation](../ansible/README.md)
- [AWS Network Setup](../infrastructure/aws/network-setup.md)
- [Management Node Architecture](../infrastructure/aws/management-node.md)
- [Infrastructure Incidents](issue.md)
- [Engineering Best Practices](bestpractices.md)

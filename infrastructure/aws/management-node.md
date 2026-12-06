# Centralized SRE Management Node

## 1. Overview

A dedicated EC2 management node provides a centralized environment
for managing the Kubernetes infrastructure and deploying platform
components.

Initially, infrastructure management was performed from local
workstations. This required configuring AWS CLI, Ansible, SSH keys,
inventory files and Kubernetes access separately on each machine.

To reduce workstation dependencies, a dedicated management
node was introduced.

The management node provides a consistent environment for
infrastructure discovery, SSH verification, Ansible automation,
Kubernetes administration, GitOps platform deployment and centralized HTTPS dashboard access.

Infrastructure administration is now centralized through the
management node using private VPC connectivity.

Direct public SSH access to Kubernetes nodes has been removed
from the Kubernetes security group.

The three-node Kubernetes cluster has been successfully rebuilt
and validated using centralized infrastructure automation.

## 2. Architecture Decision

The management node separates infrastructure administration from
Kubernetes workload execution.

```mermaid
flowchart TD
    A[SRE Workstation]
    B[SRE Management Node]
    F[AWS EC2 API]
    G[GitHub]

    A -->|Restricted Public SSH TCP 22| B
    A -->|Restricted HTTPS TCP 443| B
    B -->|Private HTTPS NodePort 30443| D
    B -->|Private HTTPS NodePort 30443| E

    subgraph K8S["Kubernetes Cluster"]
        C[Control Plane]
        D[Worker 01]
        E[Worker 02]

        C <-->|Internal Traffic| D
        C <-->|Internal Traffic| E
        D <-->|Internal Traffic| E
    end

    B -->|Private SSH TCP 22| C
    B -->|Private SSH TCP 22| D
    B -->|Private SSH TCP 22| E
    B -->|Private kubectl API TCP 6443| C
    B -->|AWS API HTTPS| F
    B -->|Git HTTPS| G
```

The private Kubernetes API network path is permitted by the
security group configuration.

Direct Kubernetes administration using kubectl from the management
node is now operational over the private API endpoint. Helm and the Argo CD CLI are installed, and Argo CD has been bootstrapped using Helm. The management node also hosts the NGINX HTTPS gateway.

### Benefits

- Centralized management tools and configuration.
- Consistent automation environment across workstations.
- Private IP-based communication with Kubernetes nodes.
- No requirement to expose the Kubernetes API publicly.
- No direct public SSH access to Kubernetes nodes.
- Separation of management and workload infrastructure.
- Reduced dependency on individual workstations.
- Simplified infrastructure recovery and administration.
- Centralized infrastructure discovery and host verification.
- Reusable automation for infrastructure expansion.
- Consistent environment for GitOps administration.

### Workstation Independence

Administrators can access the centralized environment
from different authorized workstations without reinstalling
AWS CLI, Ansible or other infrastructure management tools
on each workstation.

Each authorized workstation still requires:

- An SSH client.
- Authorized SSH credentials.
- A trusted source public IP permitted by the management
  security group.
- Access to the IAM Identity Center authentication flow
  when SSO session renewal is required.

The management node reduces workstation configuration
dependencies but does not eliminate authentication
and access requirements.

## 3. EC2 Configuration

| Parameter | Configuration |
|---|---|
| Instance Name | sre-management-node |
| Instance Type | t3.small |
| Memory | 2 GiB |
| Operating System | Ubuntu 24.04 LTS |
| Region | eu-west-1 |
| VPC | sre-platform-vpc |
| Subnet | sre-public-subnet-01 |
| Security Group | sre-management-sg |
| Public IPv4 | Enabled |
| Kubernetes Membership | None |
| Source/Destination Check | Enabled |

The management node operates independently of the
Kubernetes cluster.

It does not run Kubernetes workload components and
is not registered as a Kubernetes node.

This separation allows infrastructure troubleshooting
and recovery operations to continue even when the
Kubernetes cluster is unavailable, provided the
management instance and required AWS services remain
accessible.

Source/destination checking remains enabled because
the management node does not forward Kubernetes
Pod traffic.

## 4. Resource Tagging

The following tagging standard is defined for the
management instance.

| Key | Value |
|---|---|
| Name | sre-management-node |
| Project | kubernetes-sre-platform |
| Role | management |

Role-based tagging allows automation to distinguish management
infrastructure from Kubernetes nodes.

The Kubernetes discovery script filters instances by the
project tag and the following role values:

- control-plane
- worker

The management role is intentionally excluded from
Kubernetes inventory generation.

The discovery process must not include the management node
as a Kubernetes provisioning target.

The management tagging table represents the intended
resource tagging standard. Management instance tags
should be verified independently because Kubernetes
discovery only validates its selected cluster resources.

## 5. Network Security

A dedicated security group was created for the management
node to enforce network segmentation.

### 5.1 Management Security Group

Security group: `sre-management-sg`

| Direction | Protocol | Port | Source/Destination |
|---|---|---|---|
| Inbound | TCP | 22 | Trusted administrator public IP /32 |
| Inbound | TCP | 443 | Trusted administrator public IP /32 |
| Outbound | All | All | 0.0.0.0/0 |

The management node serves as the centralized SSH
administrative entry point.

Public SSH access is restricted to trusted administrator
public IP addresses.

If an administrator's public IP changes, the management
security group must be updated before SSH access can
be restored.

The Kubernetes security group does not require modification
when an administrator changes workstations or public
IP addresses.

### 5.2 Kubernetes Security Group

Security group: `sre-k8s-cluster-sg`

#### Inbound Rules

| Protocol | Port | Source | Purpose |
|---|---|---|---|
| TCP | 22 | sre-management-sg | Ansible and SSH administration |
| TCP | 6443 | sre-management-sg | Kubernetes API administration |
| TCP | 30443 | sre-management-sg | Argo CD HTTPS NodePort |
| All | All | sre-k8s-cluster-sg | Internal Kubernetes node communication |

#### Outbound Rules

| Protocol | Port | Destination |
|---|---|---|
| All | All | 0.0.0.0/0 |

Security group references are used instead of hardcoded
management instance IP addresses.

This allows the management instance to be replaced
without modifying the Kubernetes security group rules,
provided the same security group is attached.

The self-referencing Kubernetes security group rule
permits internal communication between cluster nodes.

This rule is required by the current shared security
group design and supports Kubernetes registration,
node management and Calico networking.

The Kubernetes API server is not directly exposed
to the public internet.

Direct public SSH access to Kubernetes nodes has been
removed.

### 5.3 Administrative Access Flow

```mermaid
flowchart LR
    A[Authorized Workstation]
    B[Management Node]
    C[Control Plane]
    D[Worker Nodes]

    A -->|Restricted Public SSH| B
    B -->|Private SSH| C
    B -->|Private SSH| D
    B -->|Private Kubernetes API via kubectl| C
```

Ansible connects to Kubernetes nodes using dynamically
discovered private IPv4 addresses.

Kubernetes administrative API access is permitted
from the management security group.

The management node is not required for normal
worker-to-control-plane communication.

Cluster nodes communicate directly through the
internal VPC network.

### 5.4 Network Access Matrix

| Source | Destination | Traffic | Access |
|---|---|---|---|
| Trusted workstation | Management node | TCP 22 | Allowed |
| Trusted workstation | Management node | TCP 443 | Allowed (intended restriction) |
| Management node | Worker nodes | TCP 30443 | Allowed |
| Management node | Kubernetes nodes | TCP 22 | Allowed |
| Management node | Kubernetes security group | TCP 6443 | Allowed |
| Kubernetes nodes | Other Kubernetes nodes | Internal traffic | Allowed |
| Management node | AWS APIs | HTTPS | Allowed |
| Management node | GitHub | HTTPS | Allowed |
| Public internet | Kubernetes nodes | Direct SSH | Not permitted |
| Public internet | Kubernetes API | TCP 6443 | Not permitted |

These access decisions describe the intended network security group permissions. HTTPS gateway and private NodePort connectivity were tested successfully; the final AWS security group rules were not independently audited.

SSH authentication, Kubernetes authentication and
authorization remain separate security requirements.

## 6. IAM and AWS Authentication

AWS CLI authentication uses the existing IAM Identity
Center configuration.

| Component | Configuration |
|---|---|
| IAM Identity Center User | sre-admin |
| Group | SRE-Engineers |
| Permission Set | SRE-EC2-ReadOnly |
| AWS CLI Profile | sre |
| SSO Session | sre-session |
| Region | eu-west-1 |
| Authentication Method | Temporary SSO credentials |

The existing read-only permissions are reused for:

- EC2 instance discovery.
- Resource tag retrieval.
- Private IP address discovery.
- EC2 console output retrieval.
- SSH host fingerprint verification.
- Source/destination check validation.
- Security group attachment identification.

No permanent AWS access keys are required for
the configured discovery workflow.

### 6.1 Initial SSO Configuration

Configure authentication on the management node:

```bash
aws configure sso --use-device-code
```

Complete the browser-based authentication flow from
an authorized workstation.

The AWS CLI profile is configured as:

`sre`

Validate the authenticated identity:

```bash
aws sts get-caller-identity --profile sre
```

### 6.2 SSO Session Renewal

IAM Identity Center credentials are temporary and
require periodic renewal.

If the AWS CLI reports an expired SSO session,
renew authentication using:

```bash
aws sso login --profile sre --use-device-code
```

Validate the session:

```bash
aws sts get-caller-identity --profile sre
```

After authentication is restored, rerun the required
AWS discovery operation.

Session expiration does not indicate that permanent
access keys need to be created.

### 6.3 Permission Boundaries

The current permission set is intentionally restricted
to read-only operations required by infrastructure
discovery.

The configured EC2 permissions include:

| Permission | Purpose |
|---|---|
| ec2:DescribeInstances | Instance and infrastructure discovery |
| ec2:GetConsoleOutput | Trusted SSH fingerprint retrieval |

The existing permission set does not authorize
security group modification or EC2 provisioning.

Detailed security group rule inspection also requires
permissions beyond the current discovery configuration.

Infrastructure changes are performed separately using
an appropriately authorized AWS identity.

The management discovery workflow does not require
administrative AWS permissions.

### 6.4 Authentication Design

```mermaid
flowchart TD
    A[SRE Administrator]
    B[Management Node AWS CLI]
    C[IAM Identity Center]
    D[Temporary AWS Credentials]
    E[Read-Only EC2 API Access]
    F[Infrastructure Discovery]

    A --> B
    B --> C
    C --> D
    D --> E
    E --> F
```

Interactive SSO authentication is appropriate for the
current administrator-driven lab workflow.

A dedicated least-privilege EC2 IAM role is a future
improvement for unattended infrastructure discovery.

## 7. Management Tools

| Tool | Purpose | Status |
|---|---|---|
| Git | Repository management | Installed |
| Ansible Core | Infrastructure automation | Installed |
| AWS CLI v2 | AWS resource discovery | Installed |
| Python 3 | Automation runtime | Installed |
| jq | JSON processing | Installed |
| curl | Downloads and API testing | Installed |
| unzip | Archive extraction | Installed |
| OpenSSH Client | Secure infrastructure communication | Available |
| Helm | Platform component deployment | Installed and validated |
| Argo CD CLI | GitOps administration | Installed and password rotation validated |
| NGINX | Centralized HTTPS reverse proxy | Installed and validated |
| bash-completion | Interactive shell productivity | Configured |
| kubectl | Direct Kubernetes administration | Installed and validated |

### 7.1 Recorded Tool Versions

The following versions were observed during management
node configuration.

| Component | Recorded Version |
|---|---|
| Ubuntu | 24.04 LTS |
| Ansible Core | 2.16.3 |
| Git | 2.43.0 |
| Python | 3.12.3 |
| jq | 1.7 |
| AWS CLI | Version 2 |
| kubectl | v1.36.7 |
| Kustomize (bundled with kubectl) | v5.8.1 |
| Helm | v4.3.2 |
| Argo CD CLI | v3.6.4 (linux/amd64) |
| NGINX | 1.24.0 (Ubuntu) |

Recorded versions describe the observed environment. kubectl is
installed at an exact APT package version and held; other management
tool versions are not fully pinned, except the explicitly versioned Helm and Argo CD CLI binaries.

### 7.2 Install Supporting Packages

```bash
sudo apt update
sudo apt install -y ansible git curl unzip jq bash-completion
```

AWS CLI v2 is installed separately using the official
AWS CLI distribution.

### 7.3 Validate Management Tools

```bash
ansible --version
git --version
python3 --version
jq --version
aws --version
ssh -V
kubectl version --client
apt-mark showhold
helm version
argocd version --client
nginx -v
```

### 7.4 Clone the Repository

```bash
mkdir -p ~/project
cd ~/project
git clone https://github.com/srujith07/kubernetes-sre-platform.git
```

Repository location:

`~/project/kubernetes-sre-platform`

Retrieve subsequent repository updates using:

```bash
cd ~/project/kubernetes-sre-platform
git pull --ff-only
```

### 7.5 Install and Pin kubectl

The management node uses the same kubectl version as the validated
Kubernetes cluster. Only the client is installed; kubeadm, kubelet
and containerd are not required on the management node.

The following commands reproduce the installation on a fresh
Ubuntu management instance without an existing Kubernetes APT repository.

```bash
sudo apt install -y ca-certificates curl gpg
sudo mkdir -p /etc/apt/keyrings

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key \
  | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /" \
  | sudo tee /etc/apt/sources.list.d/kubernetes.list

sudo apt update
sudo apt install -y kubectl=1.36.7-1.1
sudo apt-mark hold kubectl
```

Validate the installation:

```bash
kubectl version --client
apt-mark showhold
```

Observed results: kubectl v1.36.7, Kustomize v5.8.1, and kubectl
listed as held. The package version matches the cluster configuration
in `ansible/group_vars/all.yml`. Management-node installation is still
manual; future upgrades must coordinate both client and cluster versions.
Exact installation also depends on the package remaining available.

### 7.6 Configure Secure Kubernetes API Access

After successful cluster provisioning and SSH host verification,
retrieve the control-plane administrator kubeconfig using Ansible.
Run the following on the management node as the ubuntu user:

```bash
cd ~/project/kubernetes-sre-platform/ansible
mkdir -p ~/.kube
chmod 700 ~/.kube
ls -la ~/.kube
```

If `~/.kube/config` already exists, stop and inspect the existing
configuration before replacing or merging it. Do not print credentials
or overwrite unrelated contexts.

For an initial installation without an existing config:

```bash
umask 077
ansible control_plane -i inventory.ini \
  -m ansible.builtin.fetch \
  -a "src=/home/ubuntu/.kube/config dest=$HOME/.kube/config flat=true"
```

Continue only after the fetch succeeds:

```bash
chmod 600 ~/.kube/config
stat -c '%a %n' ~/.kube ~/.kube/config
```

The Ansible fetch module uses the verified SSH connection and
inventory-derived private addresses. No hardcoded node IP or new
SSH credential is required. The source kubeconfig is configured by
`playbooks/kubeconfig.yml` on the control plane.

The kubeconfig includes the API endpoint, cluster CA information
and highly privileged administrator authentication material. Keep TLS
certificate verification enabled; do not use insecure-skip-tls-verify.
The local copy must stay outside the Git repository and must not be
shared in logs, tickets or chat messages. It must be refreshed securely
if the cluster is rebuilt or its credentials change.

### 7.7 Validate Direct Access

```bash
kubectl get nodes -o wide
kubectl get pods -A
kubectl get --raw='/readyz'
```

The node and Pod queries succeeded directly from the management node.
All three nodes were Ready and all 23 system Pods were Running and
Ready with zero restarts. The expected readiness endpoint response is
`ok`; the operator subsequently confirmed this response. The master playbook separately passed its API readiness check.

### 7.8 Install Helm

Helm v4.3.2 was installed as a standalone binary at `/usr/local/bin/helm`.
The following reproduces the versioned Linux AMD64 installation with a
checksum verification step. Confirm the architecture with `uname -m` first.

```bash
(
  set -e
  workdir=$(mktemp -d)
  trap 'rm -rf "$workdir"' EXIT
  cd "$workdir"
  archive=helm-v4.3.2-linux-amd64.tar.gz
  curl -fsSLO "https://get.helm.sh/$archive"
  curl -fsSLO "https://get.helm.sh/$archive.sha256sum"
  sha256sum -c "$archive.sha256sum"
  tar -xzf "$archive"
  sudo install -m 755 linux-amd64/helm /usr/local/bin/helm
)
helm version
helm list -A
```

The version and cluster access were validated. The earlier installation
used checksum instructions, but the checksum result was not retained in
the captured evidence. Binary upgrades remain manual.

### 7.9 Configure kubectl Bash Completion and Alias

Run as the `ubuntu` user, not root. These settings are local to the
management environment and do not change Kubernetes resources.

```bash
sudo apt install -y bash-completion
mkdir -p ~/.local/share/bash-completion/completions
kubectl completion bash > ~/.local/share/bash-completion/completions/kubectl
source /usr/share/bash-completion/bash_completion
source ~/.local/share/bash-completion/completions/kubectl
```

Add the following block once to `~/.bashrc`. The explicit source ensures
that the alias completion function is loaded before registration, even in
new SSH sessions. This is a recommended persistent refinement of the
interactive setup used in the lab.

```bash
alias k=kubectl
if [ -r /usr/share/bash-completion/bash_completion ]; then
    source /usr/share/bash-completion/bash_completion
fi
if [ -r "$HOME/.local/share/bash-completion/completions/kubectl" ]; then
    source "$HOME/.local/share/bash-completion/completions/kubectl"
    complete -o default -F __start_kubectl k
fi
```

```bash
source ~/.bashrc
k get nodes
k get pods -n argocd
```

Type `k get po` and press Tab to test resource completion. Namespace and
resource-name completion also work when the API is accessible and the
user has appropriate permissions. The operator confirmed the interactive
productivity improvement; a fresh SSH-session test was not captured.
Regenerate the completion file after upgrading kubectl. Avoid duplicate
alias and completion declarations when updating an existing `.bashrc`.

### 7.10 Install the Argo CD CLI

The installed CLI matches the deployed server version, v3.6.4.
The management instance was confirmed as Linux AMD64.

```bash
curl -fL \
  https://github.com/argoproj/argo-cd/releases/download/v3.6.4/argocd-linux-amd64 \
  -o /tmp/argocd-linux-amd64
sudo install -m 755 /tmp/argocd-linux-amd64 /usr/local/bin/argocd
rm /tmp/argocd-linux-amd64
argocd version --client
```

Observed version: `v3.6.4+79451a9`. The binary was downloaded from the
official release over HTTPS; independent checksum or signature verification
was not recorded and should be added to future installations using official
release verification material. The CLI is useful for operational tasks;
normal workload deployment remains declarative through Git and Argo CD.

### 7.11 Centralized HTTPS Gateway

NGINX runs on the management node, outside Kubernetes. The gateway
configuration is tracked in `infrastructure/nginx/argocd.conf`, while
Argo CD Helm values are tracked in `gitops/bootstrap/argocd/values.yaml`.
Argo CD chart version 10.20.4 and application version v3.6.4 were deployed
in a non-HA lab configuration.

```mermaid
flowchart LR
    W[Trusted workstation] -->|HTTPS 443| N[Management NGINX]
    N -->|Verified HTTPS 30443| A[Worker 01 NodePort]
    N -->|Verified HTTPS 30443| B[Worker 02 NodePort]
    A --> S[Argo CD server]
    B --> S
    S --> K[Kubernetes API]
```

The HTTPS gateway uses `/argo/` as the application subpath. Root requests
redirect to `/argo/`; unmatched routes return 404. Planned routes are
`/prometheus/`, `/grafana/`, `/alertmanager/` and `/kibana/`.
No additional dashboard routes are currently deployed.

The public-facing self-signed certificate is stored at
`/etc/nginx/certs/platform.crt`, with its private key at
`/etc/nginx/certs/platform.key`. NGINX verifies the upstream certificate
using `/etc/nginx/certs/argocd-backend.crt` and the upstream TLS identity
`argocd-server.argocd.svc.cluster.local`. Neither private keys nor
credentials belong in Git. Refresh the upstream trust material if its
certificate changes.

Validate the active gateway from the management node without depending
on public-IP connectivity from the instance itself:

```bash
sudo nginx -t
systemctl is-active nginx
read -rp 'Gateway public IPv4: ' GATEWAY_IP
curl -I --cacert /etc/nginx/certs/platform.crt \
  --resolve "$GATEWAY_IP:443:127.0.0.1" \
  "https://$GATEWAY_IP/argo/"
```

HTTP 200 was observed locally and the browser login page loaded externally.
Browser certificate trust remains deferred. The checked-in NGINX file uses
static worker private addresses; this is a deliberate lab trade-off, not
an automatically discovered or highly available gateway. The current
configuration was enabled via symlinks into the repository checkout.
For a hardened deployment, install reviewed configuration as root-owned
files rather than allowing a user-writable checkout to control root-loaded
NGINX configuration. The single gateway and single Argo CD server are
not HA. Future dashboards require their own authentication and access
controls; path routing alone is not a security boundary.

### 7.12 Argo CD Administrative Access and Password Rotation

The CLI connection to the gateway public IPv4 from the management node
timed out, despite a successful local HTTPS test. The exact network
cause was not established. The operator used private worker NodePort
access instead, mapping the backend certificate hostname to worker-01
in `/etc/hosts`. This mapping is a lab workaround and must be refreshed
if the worker is replaced; internal DNS and a stable private endpoint
are preferable in production.

The initial CLI login reported an unknown certificate authority. Login
then succeeded after accepting the insecure prompt. This is an observed
security limitation, not the recommended operating procedure.

For verified CLI access, obtain the trusted backend public certificate
from the existing verified deployment, confirm its identity, and configure
local trust if necessary:

```bash
sudo cp /etc/nginx/certs/argocd-backend.crt \
  /usr/local/share/ca-certificates/argocd-backend.crt
sudo update-ca-certificates
argocd login argocd-server.argocd.svc.cluster.local:30443 \
  --username admin --grpc-web --grpc-web-root-path /argo \
  --server-crt /etc/nginx/certs/argocd-backend.crt --insecure=false
```

The trust-store configuration is a proposed remediation; successful
warning-free CLI authentication was not confirmed. If any verification
warning appears, decline the insecure prompt and investigate certificate
identity, validity, trust and CLI configuration before entering credentials.

Password rotation was successfully performed using the interactive command:

```bash
argocd account update-password
```

Enter credentials only at the interactive prompts. Argo CD stores a bcrypt
password hash in `argocd-secret`; the CLI stores an authentication token
in its local configuration. Neither the password nor its hash should be
committed to Git. Protect local CLI configuration and Kubernetes Secrets.
The earlier successful rotation does not by itself establish that TLS
verification was enabled for that session.

After verifying a new login with the rotated password over trusted TLS,
remove the initial administrator password Secret if it still exists:

```bash
kubectl delete secret argocd-initial-admin-secret -n argocd --ignore-not-found
kubectl get deployments,statefulsets,pods -n argocd
```

New-password login, warning-free CLI TLS verification and initial Secret
removal remain unconfirmed in the captured evidence. SSO, scoped RBAC and
retirement of the built-in administrator account are future improvements.

## 8. Automated Infrastructure Discovery

Script location:

`ansible/scripts/verify-host-keys.sh`

The discovery script performs the following operations:

1. Discovers running EC2 instances using project and role tags.
2. Excludes the dedicated management instance.
3. Retrieves node names and private IP addresses.
4. Validates the expected control-plane topology.
5. Validates unique hostnames and IP addresses.
6. Validates AWS source/destination check configuration.
7. Retrieves trusted SSH fingerprints from EC2 console output.
8. Compares trusted fingerprints with live ED25519 host keys.
9. Registers verified host keys in the SSH known_hosts file.
10. Generates the Ansible inventory after successful verification.

### 8.1 Discovery Workflow

```mermaid
flowchart TD
    A[Execute Discovery Script]
    B[Authenticate to AWS]
    C[Discover Tagged EC2 Instances]
    D[Validate Infrastructure Configuration]
    E[Retrieve Trusted SSH Fingerprints]
    F[Compare Live SSH Host Keys]
    G{Verification Successful?}
    H[Generate Ansible Inventory]
    I[Abort with Diagnostic Message]

    A --> B
    B --> C
    C --> D
    D --> E
    E --> F
    F --> G
    G -->|Yes| H
    G -->|No| I
```

### 8.2 Execute Infrastructure Discovery

```bash
cd ~/project/kubernetes-sre-platform/ansible
./scripts/verify-host-keys.sh
```

The generated inventory is excluded from version control.

No EC2 instance IDs, individual node names or IP addresses
are hardcoded in the discovery script.

The inventory contains private IP addresses and logical
node names derived from AWS resource tags.

Inventory generation occurs only after successful
host verification.

Existing SSH host key conflicts cause the discovery
process to fail rather than silently accepting an
unexpected host identity.

### 8.3 Infrastructure Expansion

The discovery workflow supports discovering additional
worker instances that follow the existing tagging
and networking standards.

Adding a worker is intended to require:

- Launching an appropriately configured EC2 instance.
- Assigning the required project and role tags.
- Configuring source/destination checking.
- Regenerating the Ansible inventory.
- Configuring the new worker's hostname and prerequisites.
- Executing the worker registration playbook.
- Validating node readiness and networking.

The complete additional-worker expansion workflow
has not yet been tested with a fourth Kubernetes node.

## 9. SSH Authentication

The management node authenticates to Kubernetes instances
using SSH private key authentication.

Current private key location:

`~/.ssh/project.pem`

Restrict private key permissions:

```bash
chmod 400 ~/.ssh/project.pem
```

Validate Ansible connectivity:

```bash
cd ~/project/kubernetes-sre-platform/ansible
ansible all -i inventory.ini -m ping
```

SSH host key checking remains enabled.

### 9.1 Host Identity Verification

The infrastructure discovery workflow retrieves trusted
ED25519 fingerprints from AWS EC2 console output and
compares them against the live SSH host keys.

This avoids automatically trusting unknown SSH hosts.

The generated Ansible inventory enforces strict SSH
host key checking.

Unexpected host identity changes require investigation
before the affected host can be trusted.

### 9.2 Credential Protection

The following sensitive and environment-specific data
must never be committed to GitHub:

- SSH private keys.
- AWS credentials.
- AWS SSO session caches.
- Generated Ansible inventory files.
- Kubernetes administrator kubeconfig files.
- Kubernetes bootstrap tokens.
- GitHub personal access tokens.
- Application secrets and authentication credentials.

Repository ignore rules provide an additional protection
against accidental inclusion of sensitive local files.

Ignore rules do not replace credential management,
repository review or secret scanning.

### 9.3 Current SSH Credential Design

Existing SSH key material is currently reused for
administrative access to the management node and
management-to-cluster authentication.

This is a documented limitation of the current
lab implementation.

Dedicated management-to-cluster credentials and
independent workstation access credentials are
planned security improvements.

## 10. Infrastructure Automation

The management node acts as the centralized Ansible
control node for Kubernetes infrastructure provisioning.

### 10.1 Provisioning Workflow

```mermaid
flowchart TD
    A[Infrastructure Discovery]
    B[SSH Host Verification]
    C[Ansible Connectivity Validation]
    D[Hostname Configuration]
    E[OS Prerequisites]
    F[Containerd Configuration]
    G[Kubernetes Installation]
    H[Control Plane Initialization]
    I[Kubeconfig Configuration]
    J[Calico Installation]
    K[Worker API Connectivity Validation]
    L[Conditional Worker Registration]
    M[Node Readiness Validation]
    N[Cluster Health and Network Validation]

    A --> B --> C --> D --> E --> F --> G
    G --> H --> I --> J --> K --> L --> M --> N
```

The master playbook `ansible/site.yml` now orchestrates all eight
modular provisioning playbooks in dependency order. It validates
inventory topology and SSH connectivity first, and checks expected
node readiness and displays system Pod status at the end. Functional
network checks remain a separate runbook procedure.

From the management node:

```bash
cd ~/project/kubernetes-sre-platform/ansible
./scripts/verify-host-keys.sh && ansible-playbook -i inventory.ini site.yml
```

The AWS infrastructure, security groups, resource tags and source/
destination check settings must already be prepared. The `&&` prevents
execution if discovery fails, avoiding accidental use of stale inventory.

The following checks were validated against the existing healthy cluster:

```bash
ansible-playbook -i inventory.ini site.yml --syntax-check
ansible-playbook -i inventory.ini site.yml --check
```

Check mode is not a full simulation of fresh provisioning. Some
mutating tasks and validations are skipped; selected read-only checks
execute against the current cluster. Do not use a whole-site `--limit`
for worker expansion because control-plane tasks are required.

Component versions, network ranges, runtime socket and registration
timeouts are centralized in `ansible/group_vars/all.yml`. Kubernetes
packages and containerd use exact package versions and package holds.
Version assertions prevent unintended upgrades or downgrades; containerd
configuration changes notify a restart handler. The control-plane and
Calico playbooks guard against unnecessary reinitialization or
reinstallation. See [Ansible Automation](../../ansible/README.md) for
the complete configuration and individual playbook responsibilities.

Fresh infrastructure provisioning with the final master playbook has
not yet been tested. Failure handling does not provide automatic rollback.

### 10.2 Preventive Hostname Configuration

The hostname provisioning playbook configures node
hostnames before Kubernetes initialization.

The playbook also maintains a managed block in
`/etc/hosts` using the dynamically generated inventory.

A safety assertion prevents renaming existing Kubernetes
nodes when their current hostnames do not match the
inventory names.

Already initialized nodes with matching hostnames can
pass the safety assertion without being renamed.

This protects existing Kubernetes node identities
during subsequent infrastructure automation.

### 10.3 Preventive Worker Registration

The worker registration playbook includes preventive
network connectivity validation.

Playbook location:

`ansible/playbooks/workers.yml`

The updated registration workflow:

1. Checks for existing kubelet configuration.
2. Validates worker-to-control-plane API connectivity.
3. Dynamically identifies workers requiring registration.
4. Generates a temporary bootstrap token only when required.
5. Registers uninitialized worker nodes.
6. Protects sensitive bootstrap credentials.
7. Validates expected worker node readiness.

The control-plane private IP address is dynamically
retrieved from Ansible inventory.

| Parameter | Configuration |
|---|---|
| Kubernetes API Port | 6443 |
| Connection Timeout | 5 seconds |
| Overall Connectivity Wait Timeout | 15 seconds |
| Bootstrap Token TTL | 15 minutes |
| Worker Readiness Timeout | 180 seconds per worker |

The connectivity precheck was introduced following a
worker registration incident caused by a missing
self-referencing security group rule.

### 10.4 Worker Registration Idempotency

The updated worker playbook was executed against
the existing healthy Kubernetes cluster.

Observed results:

| Validation | Result |
|---|---|
| Worker API connectivity | Passed |
| Existing configuration detection | Passed |
| Bootstrap token generation | Skipped |
| Existing worker registration | Skipped |
| Worker readiness validation | Passed |
| Configuration changes | 0 |
| Unreachable nodes | 0 |
| Failures | 0 |

This confirms the existing-cluster execution path
does not unnecessarily regenerate bootstrap tokens
or repeat worker registration.

Fresh worker registration and deliberate network
failure paths remain to be tested.

The existence of kubelet.conf is used as a local
initialization indicator.

It does not independently guarantee valid cluster
membership or healthy kubelet credentials.

The final readiness check helps detect discrepancies,
but automated stale credential recovery is not
implemented.

## 11. Infrastructure Validation

Validation period: 2026-12-05 to 2026-12-06

The Kubernetes cluster was successfully rebuilt and
validated using the centralized management environment.

### 11.1 Management and Automation Validation

| Operation | Status |
|---|---|
| AWS SSO authentication | Validated |
| AWS SSO session renewal | Validated |
| Tag-based EC2 discovery | Validated |
| Source/destination check validation | Validated |
| SSH fingerprint verification | Validated |
| Automated inventory generation | Validated |
| Private Ansible connectivity | Validated |
| Automated hostname configuration | Validated |
| Dynamic /etc/hosts configuration | Validated |
| Kubernetes infrastructure provisioning | Validated |
| Worker API connectivity prechecks | Validated |
| Worker registration idempotency | Validated |
| Centralized configuration and exact package versions | Validated on existing cluster |
| Master playbook syntax and dry run | Passed |
| Master playbook actual execution | Passed, zero changes |
| Management-node kubectl installation and hold | Validated |
| Direct management-node Kubernetes access | Validated |

### 11.2 Kubernetes Cluster Validation

| Component | Observed Result |
|---|---|
| Control Plane | Ready |
| Worker 01 | Ready |
| Worker 02 | Ready |
| System Pods | 23/23 Running and Ready |
| Container Restarts | 0 |
| Calico Node Agents | 3/3 Running |
| CoreDNS Replicas | 2/2 Running |
| kube-proxy | 3/3 Running |
| Internal Kubernetes DNS | Successful |
| Bidirectional Cross-Node Pod Communication | Successful |

### 11.3 Recorded Network Validation

| Test Direction | Packets Sent | Packets Received | Packet Loss | Average RTT |
|---|---:|---:|---:|---:|
| worker-01 to worker-02 | 4 | 4 | 0% | 0.563 ms |
| worker-02 to worker-01 | 4 | 4 | 0% | 0.744 ms |

The recorded latency measurements represent a small
functional diagnostic sample rather than a formal
performance benchmark.

The complete health validation procedure is documented in:

[Cluster Health Check Runbook](../../runbooks/cluster-health-check.md)

### 11.4 Kubernetes Administration Validation

Direct kubectl access is now the normal administrative workflow:

```bash
kubectl get nodes -o wide
kubectl get pods -A -o wide
kubectl get --raw='/readyz'
```

Ansible-based commands on the control plane remain useful for
troubleshooting management-node kubeconfig or API connectivity:

```bash
cd ~/project/kubernetes-sre-platform/ansible
ansible control_plane -i inventory.ini \
  -m command -a "kubectl get nodes -o wide"
```

### 11.5 Master Playbook Execution Results

| Node | Dry-run OK | Actual OK | Actual changed | Actual failed |
|---|---:|---:|---:|---:|
| controlplane | 73 | 76 | 0 | 0 |
| worker-01 | 45 | 46 | 0 | 0 |
| worker-02 | 45 | 46 | 0 | 0 |
| Total | 163 | 168 | 0 | 0 |

Both executions reported zero unreachable hosts and zero failures.
The dry run predicted zero changes; the actual run also reported zero
changes and all expected nodes passed readiness validation. This is
observed existing-cluster idempotency, not proof of fresh provisioning,
worker expansion or automatic recovery. System Pod status was displayed
by the playbook and reviewed separately.

### 11.6 GitOps and Gateway Validation

The NGINX demo was deployed by registering an Argo CD Application, with
workload manifests retrieved from GitHub. Automated synchronization,
health checks, Git-driven scaling from two to three replicas, Service
pruning and Service recovery through Git revert were observed. The
operator also reported two replicas after a manual scale-to-four test;
the intermediate drift event was not captured in the supplied output.
The demo Application and namespace were subsequently deleted and Git
manifests removed. The management NGINX gateway remains operational.

Git polling was configured for 120 seconds plus up to 60 seconds of
jitter. No GitHub webhook or manual synchronization was needed for the
observed Git-driven workload updates.

## 12. Operational Incident Experience

### 12.1 Workstation Public IP Change

Changes to the administrator's public IP address
previously affected SSH connectivity.

Centralized management reduces the scope of required
security group changes.

Only the management security group's trusted source
IP configuration needs to be updated.

Kubernetes nodes continue accepting administrative
SSH connections from the management security group.

### 12.2 SSH Tunnel Connectivity Failure

An earlier workstation-based SSH tunnel approach
encountered Kubernetes API connectivity difficulties.

The centralized management architecture provides
a consistent private network environment for
subsequent Kubernetes administration.

The Kubernetes API does not require direct public
internet exposure.

### 12.3 Worker Registration Failure

During the recreated Kubernetes cluster deployment,
both worker nodes failed to register with the
control plane.

The management node successfully established
Ansible connectivity, but the workers could not
reach the Kubernetes API server.

The root cause was a missing self-referencing
Kubernetes security group rule.

Restoring the rule resolved the registration failure.

Preventive worker-to-API connectivity checks were
subsequently implemented in the Ansible registration
playbook.

### 12.4 Expired SSO Session

During infrastructure troubleshooting, an expired
AWS SSO session temporarily prevented EC2 API
discovery operations.

Authentication was restored using:

```bash
aws sso login --profile sre --use-device-code
```

No permanent access keys or additional AWS permissions
were required.

This was a secondary diagnostic obstacle rather than
the root cause of the Kubernetes registration failure.

Detailed incident analysis is available in:

[Infrastructure Incident Runbook](../../runbooks/issue.md)

## 13. Current Implementation Status

| Component | Status |
|---|---|
| Dedicated Management EC2 Instance | Implemented |
| Restricted Public SSH Entry Point | Implemented |
| Separate Security Groups | Implemented |
| Removal of Direct Public Cluster SSH | Completed |
| Private Ansible Connectivity | Validated |
| IAM Identity Center Authentication | Validated |
| Dynamic Infrastructure Discovery | Validated |
| Trusted SSH Fingerprint Verification | Validated |
| Kubernetes Provisioning | Validated |
| Preventive Worker Connectivity Checks | Validated on Existing Cluster |
| Worker Registration Idempotency | Validated |
| Kubernetes Cluster Health Checks | Validated |
| Additional Worker Expansion | Designed, Not Yet Tested |
| Master Provisioning Playbook | Implemented and validated on existing cluster |
| Direct Management-Node kubectl Access | Implemented and validated |
| Management-node kubectl package hold | Validated |
| Fresh end-to-end master provisioning | Not yet tested |
| Helm Installation | Installed and validated |
| kubectl Bash completion and alias | Configured; fresh-session validation pending |
| Argo CD CLI | Installed and validated |
| HTTPS gateway and Argo CD subpath | Validated |
| GitOps lifecycle demonstration | Completed; demo removed |
| Argo CD administrator password rotation | Completed |
| Verified CLI TLS and initial admin Secret removal | Pending confirmation |
| Argo CD Deployment | Implemented |
| Prometheus Monitoring Stack | Planned |
| Centralized Logging Stack | Planned |
| Dedicated Management SSH Credentials | Planned |
| Unattended IAM Role Authentication | Planned |

## 14. Current Security and Operational Limitations

This environment is a cost-conscious, production-inspired
implementation rather than a fully hardened enterprise
environment.

Current limitations include:

- Management instance is deployed in a public subnet.
- The management instance retains a public IPv4 address.
- SSH access requires trusted source IP restrictions.
- Existing SSH key material is reused.
- Interactive SSO authentication requires periodic renewal.
- Outbound security group traffic is unrestricted.
- Kubernetes nodes use a shared security group.
- Internal cluster traffic permissions are broad.
- Centralized administrative access auditing is not
  implemented.
- The management node is a single point of failure
  for centralized administrative access.
- Management node provisioning remains manual.
- Remaining APT-installed management tools are not fully pinned; kubectl, Helm and Argo CD CLI have explicit versions.
- NGINX is a single gateway with static upstream IP addresses and self-signed frontend TLS.
- Browser trust and warning-free CLI authentication remain unconfirmed.
- Initial administrator Secret cleanup remains unconfirmed.
- Gateway configuration should be installed as root-owned files for production use.
- The complete management node recovery workflow
  has not been independently tested.
- Automated security group configuration drift detection
  is not implemented.
- Fresh provisioning with the final master playbook, additional worker
  expansion and deliberate failure scenarios remain untested.
- The administrator kubeconfig on the management node grants broad
  cluster privileges; dedicated least-privilege RBAC is not implemented.
- Management-node kubectl installation and kubeconfig transfer remain
  manual and require secure credential refresh after cluster replacement.

The management node is an administrative dependency,
not a Kubernetes workload execution dependency.

Its failure would interrupt centralized administration and external dashboard access,
but would not inherently stop an otherwise healthy Kubernetes cluster from running
existing workloads or Argo CD from reconciling Git over its own network access.

## 15. Future Improvements

### Infrastructure Automation

- Infrastructure provisioning through Terraform.
- Dedicated management node provisioning automation.
- Fresh-infrastructure validation of the master Kubernetes provisioning playbook.
- Automated management environment recovery.
- Pin remaining management tools and automate kubectl installation.
- Automated worker expansion validation.
- Infrastructure configuration drift detection.

### Identity and Access Management

- Dedicated management-to-cluster SSH credentials.
- Independent workstation SSH credentials.
- Least-privilege EC2 IAM role for unattended discovery.
- Centralized administrative access auditing.
- Least-privilege Kubernetes RBAC for administrative access.
- Automated credential rotation where appropriate.
- Repository secret scanning.

### Network Security

- Private subnet deployment for management infrastructure.
- AWS Systems Manager Session Manager integration.
- Restricted outbound network rules.
- More granular Kubernetes security groups.
- Automated security group configuration validation.

### Platform Administration

- Automate verified installation and upgrades of Helm and Argo CD CLI.
- Validate trusted CLI authentication and initial administrator Secret cleanup.
- Replace static gateway mappings with stable private endpoints and managed TLS.
- Extend the validated GitOps workflow to the remaining platform components.
- Deploy Prometheus, Grafana and Alertmanager.
- Configure centralized alerting.
- Deploy centralized logging components.
- Implement operational dashboards and incident simulations.

## 16. Related Documentation

- [Project Overview](../../README.md)
- [AWS Infrastructure Setup](network-setup.md)
- [IAM Setup](iam-setup.md)
- [AWS CLI and SSH Setup](cli-and-ssh-setup.md)
- [Ansible Automation](../../ansible/README.md)
- [Infrastructure Incident Runbook](../../runbooks/issue.md)
- [Cluster Health Check Runbook](../../runbooks/cluster-health-check.md)
- [Engineering Best Practices](../../runbooks/bestpractices.md)

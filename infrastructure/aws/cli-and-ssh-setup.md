# AWS CLI and Secure SSH Automation

## 1. Objective

Establish secure, automated access to AWS EC2 instances
from a dedicated management node for Ansible-based
Kubernetes provisioning.

The implementation focuses on:

- Temporary AWS authentication.
- Least-privilege AWS permissions.
- Dynamic infrastructure discovery.
- SSH host identity verification.
- Automated inventory generation.
- Private network communication.
- Elimination of hardcoded instance IDs and IP addresses.

## 2. Management Architecture

Infrastructure administration was initially performed
from local Ubuntu workstations.

A dedicated management EC2 instance was subsequently
introduced to centralize management tools, credentials
and infrastructure automation.

```mermaid
flowchart TD
    A[SRE Workstation] -->|SSH| B[sre-management-node]
    B -->|Temporary SSO Credentials| C[AWS EC2 API]
    C --> D[Discover Kubernetes Instances]
    D --> E[Retrieve Trusted SSH Fingerprints]
    B --> F[Retrieve Live SSH Host Keys]
    E --> G[Compare Fingerprints]
    F --> G
    G -->|Match| H[Register Trusted Host Keys]
    G -->|Mismatch| I[Abort Execution]
    H --> J[Generate Ansible Inventory]
    J --> K[Ansible Infrastructure Automation]
```

All management-to-cluster communication uses private
IPv4 addresses within the AWS VPC.

## 3. AWS CLI v2 Installation

Install the required supporting packages:

```bash
sudo apt update
sudo apt install -y curl unzip jq
```

Download and install AWS CLI v2 on the management node:

```bash
cd /tmp

curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o awscliv2.zip

unzip -q awscliv2.zip

sudo ./aws/install

aws --version
```

The installer used in this implementation targets
the Linux x86_64 architecture.

## 4. AWS Authentication

AWS CLI authentication is configured through IAM Identity
Center using temporary credentials and a restricted
permission set.

### Authentication Configuration

| Component | Configuration |
|---|---|
| Authentication Method | IAM Identity Center |
| Permission Set | SRE-EC2-ReadOnly |
| IAM Identity Center Group | SRE-Engineers |
| AWS CLI Profile | sre |
| AWS Region | eu-west-1 |
| Credential Type | Temporary credentials |

### Headless SSO Configuration

The management node does not require a graphical browser.

Device-code authentication allows the SSO authorization
process to be completed using a separate workstation browser.

```bash
aws configure sso --use-device-code
```

Configure the AWS CLI profile as `sre` to maintain
consistency with the infrastructure discovery script.

### Validate Authentication

```bash
aws sts get-caller-identity --profile sre
```

Verify that the authenticated identity uses the restricted
SSO role rather than root credentials.

### Renew Expired Authentication

```bash
aws sso login --profile sre --use-device-code
```

Root credentials and permanent AWS access keys are not
used for routine infrastructure discovery.

## 5. IAM Permission Requirements

The discovery automation requires the following
AWS API permissions:

| Permission | Purpose |
|---|---|
| ec2:DescribeInstances | Instance discovery and metadata retrieval |
| ec2:GetConsoleOutput | Trusted SSH fingerprint retrieval |

These permissions are provided through the existing
restricted IAM Identity Center permission set.

The discovery automation does not require permissions
to create, terminate or modify EC2 instances.

AWS API permissions are restricted to the configured
AWS region through the IAM policy.

## 6. Dynamic EC2 Discovery

EC2 instances are identified using resource tags
rather than hardcoded instance IDs or IP addresses.

### Required Tags

| Tag | Purpose |
|---|---|
| Project | Identifies project infrastructure |
| Role | Identifies infrastructure responsibilities |
| Name | Determines inventory names and Linux hostnames |

### Kubernetes Resource Tagging

| Instance | Project | Role |
|---|---|---|
| controlplane | kubernetes-sre-platform | control-plane |
| worker-01 | kubernetes-sre-platform | worker |
| worker-02 | kubernetes-sre-platform | worker |
| sre-management-node | kubernetes-sre-platform | management |

The discovery script filters for:

- Running EC2 instances.
- Matching Project tag.
- Control-plane and worker Role tags.

The management node is excluded from Kubernetes
inventory generation.

### Discovery Validation

The script validates that:

- Exactly one control-plane instance exists.
- At least one worker instance exists.
- Node names are valid and unique.
- Private IP addresses are present and unique.
- Source/destination checks are disabled on Kubernetes nodes.

The source/destination check requirement is specific
to the selected Calico networking configuration.

Invalid infrastructure configuration causes the
script to abort before generating a new inventory.

## 7. Automated SSH Host Key Verification

Script location:

`ansible/scripts/verify-host-keys.sh`

SSH host key verification establishes the identity
of the remote server before Ansible authentication.

The automation workflow:

1. Discover running Kubernetes EC2 instances.
2. Retrieve instance IDs, names, roles and private IPs.
3. Retrieve trusted SSH fingerprints through the authenticated
   AWS EC2 API.
4. Extract ED25519 fingerprints from EC2 console output.
5. Retrieve live ED25519 SSH host keys using ssh-keyscan.
6. Calculate SHA256 fingerprints using ssh-keygen.
7. Compare trusted and live fingerprints.
8. Check existing known_hosts entries.
9. Register verified host keys.
10. Generate the Ansible inventory after successful verification.

### Verification Tools

| Tool | Responsibility |
|---|---|
| AWS CLI | EC2 discovery and trusted console output retrieval |
| jq | JSON processing and infrastructure validation |
| ssh-keyscan | Retrieve live SSH host public keys |
| ssh-keygen | Calculate fingerprints and inspect known_hosts |
| Bash | Coordinate validation and inventory generation |

The output of ssh-keyscan is not trusted automatically.

A live fingerprint must match the fingerprint retrieved
through the authenticated AWS API before the host key
is registered.

### Execute Verification

```bash
cd ~/project/kubernetes-sre-platform/ansible

bash -n scripts/verify-host-keys.sh

./scripts/verify-host-keys.sh
```

### Failure Handling

The script aborts when:

- Required infrastructure tags are missing or invalid.
- Duplicate node names or private IP addresses exist.
- Source/destination checks remain enabled.
- Trusted fingerprints are missing or ambiguous.
- Live SSH host keys cannot be retrieved.
- Trusted and live fingerprints do not match.
- Existing known_hosts entries conflict with trusted keys.

Existing host key conflicts require manual investigation.

Host verification must not be bypassed simply to allow
automation to continue.

## 8. Dynamic Ansible Inventory Generation

The discovery script generates the following file:

`ansible/inventory.ini`

The inventory is generated only after all discovered
Kubernetes nodes pass SSH fingerprint verification.

### Inventory Structure

```ini
[control_plane]
controlplane ansible_host=<discovered-private-ip>

[workers]
worker-01 ansible_host=<discovered-private-ip>
worker-02 ansible_host=<discovered-private-ip>

[all:vars]
ansible_user=ubuntu
ansible_ssh_private_key_file=/home/ubuntu/.ssh/project.pem
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_common_args='-o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519'
```

The example illustrates the generated structure.
Actual node addresses are retrieved dynamically
from AWS.

The Name tag determines the Ansible inventory hostname.

The Role tag determines inventory group membership.

### Inventory Security

The script uses:

- umask 077 for restrictive default file permissions.
- mktemp for temporary inventory creation.
- trap for temporary file cleanup.
- chmod 600 for inventory permissions.
- File replacement after successful verification.

The generated inventory is excluded from version control.

## 9. SSH Authentication

SSH host verification and SSH user authentication
serve different purposes.

| Mechanism | Purpose |
|---|---|
| Host Key Verification | Establish the remote server's identity |
| Private Key Authentication | Authenticate the connecting user |

The management node uses the following private key
for Kubernetes node administration:

`~/.ssh/project.pem`

Restrict private key permissions:

```bash
chmod 400 ~/.ssh/project.pem
```

Inspect file permissions without displaying key contents:

```bash
ls -l ~/.ssh/project.pem
```

The private key must never be committed to GitHub,
included in documentation or shared through unsecured
communication channels.

### Validate Ansible Connectivity

```bash
cd ~/project/kubernetes-sre-platform/ansible

ansible all -i inventory.ini -m ping
```

Expected results:

| Node | Connectivity |
|---|---|
| controlplane | SUCCESS |
| worker-01 | SUCCESS |
| worker-02 | SUCCESS |

Successful responses validate SSH authentication
and remote Python module execution.

## 10. Infrastructure Replacement Workflow

When Kubernetes EC2 instances are replaced:

1. Provision the replacement instances.
2. Apply the required resource tags.
3. Configure the Kubernetes security group.
4. Disable source/destination checks.
5. Verify AWS SSO authentication.
6. Execute the infrastructure discovery script.
7. Investigate any SSH host key conflicts.
8. Generate the updated inventory.
9. Validate Ansible connectivity.
10. Execute the provisioning playbooks.

No manual IP address changes are required in the
Ansible provisioning playbooks.

If a replacement instance receives a previously used
private IP address, the existing known_hosts entry
may conflict with its new SSH host key.

Such conflicts must be verified before removing
or replacing the existing entry.

## 11. Security Practices

- Temporary AWS SSO credentials.
- Least-privilege AWS API permissions.
- Private IP-based infrastructure administration.
- Dedicated management security group.
- Security group referencing.
- SSH host fingerprint verification.
- Strict SSH host key checking.
- ED25519 host key verification.
- Restricted SSH private key permissions.
- Restricted generated inventory permissions.
- Duplicate host key registration prevention.
- Explicit failure handling.
- No hardcoded credentials or instance IP addresses.
- Sensitive files excluded from version control.

## 12. Validation Results

The updated discovery automation was successfully
executed against three replacement Kubernetes
EC2 instances.

The following operations were validated:

| Operation | Result |
|---|---|
| AWS SSO authentication | Successful |
| Tag-based infrastructure discovery | Successful |
| Management node exclusion | Successful |
| Source/destination check validation | Successful |
| Private IP discovery | Successful |
| SSH fingerprint comparison | Successful |
| Trusted host key registration | Successful |
| Dynamic inventory generation | Successful |
| Ansible connectivity | Successful |

The generated inventory was subsequently used
to configure Linux hostnames and provision
Kubernetes components.

## 13. Implementation Status

- [x] AWS CLI v2 installation
- [x] Headless SSO authentication
- [x] Restricted AWS discovery permissions
- [x] Centralized management environment
- [x] Tag-based EC2 discovery
- [x] Private IP discovery
- [x] Infrastructure prerequisite validation
- [x] Automated SSH fingerprint verification
- [x] Trusted host key registration
- [x] Dynamic inventory generation
- [x] Ansible connectivity validation

## 14. Current Limitations

- AWS CLI installer signature was not independently verified.
- AWS CLI installation does not pin an exact release version.
- Interactive SSO authentication requires periodic renewal.
- Host key verification depends on fingerprint availability
  in EC2 console output.
- Existing SSH key material is reused between management
  and Kubernetes infrastructure.
- Host key conflicts require manual review.
- Management node SSH host identity verification was not
  independently completed during its initial connection.
- Successful discovery does not guarantee that all required
  Kubernetes components are healthy.
- Inventory generation is automated, but AWS infrastructure
  provisioning remains manual.

## 15. Future Improvements

- Dedicated management-to-cluster SSH credentials.
- AWS CLI installer signature verification.
- Version-controlled management tool requirements.
- Least-privilege EC2 IAM role for unattended automation.
- Centralized SSH credential rotation.
- Removal of direct public SSH access to Kubernetes nodes.
- Automated discovery script testing.
- Centralized administrative access auditing.
- Infrastructure provisioning through Terraform.

## 16. Related Documentation

- [AWS Network Setup](network-setup.md)
- [IAM Setup](iam-setup.md)
- [Management Node Architecture](management-node.md)
- [Ansible Automation](../../ansible/README.md)
- [Troubleshooting Runbook](../../runbooks/issue.md)

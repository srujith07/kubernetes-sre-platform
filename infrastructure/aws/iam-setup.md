# AWS Identity and Access Management

## 1. Objective

Implement secure AWS authentication using IAM Identity
Center, eliminating the need for root credentials and
permanent AWS access keys during routine infrastructure
discovery and administration.

The implementation focuses on:

- Centralized identity management.
- Principle of least privilege.
- Temporary AWS credentials.
- Group-based permission management.
- Regional access restrictions.
- Separation of authentication and authorization.
- Secure infrastructure automation.

---

## 2. Authentication Architecture

AWS authentication is centralized on a dedicated
management EC2 instance.

The existing IAM Identity Center configuration is
reused rather than creating additional IAM users
or permanent access keys.

```mermaid
flowchart TD
    A[SRE Engineer] -->|SSH Authentication| B[Management Node]
    A -->|Browser Authentication| C[AWS IAM Identity Center]

    C --> D[SRE-Engineers Group]
    D --> E[SRE-EC2-ReadOnly Permission Set]
    E --> F[Temporary AWS Credentials]

    F --> G[AWS CLI Profile: sre]
    B --> G

    G --> H[EC2 Instance Discovery]
    G --> I[EC2 Console Output Retrieval]

    H --> J[Dynamic Ansible Inventory]
    I --> K[SSH Host Fingerprint Verification]

    K --> J
    J --> L[Ansible Infrastructure Automation]
```

The management node uses interactive SSO authentication
for AWS API operations.

An EC2 instance IAM role has not been configured for
unattended automation.

---

## 3. IAM Identity Center Configuration

| Component | Configuration |
|---|---|
| Instance Type | Organization instance |
| Region | eu-west-1 |
| User | sre-admin |
| Group | SRE-Engineers |
| Permission Set | SRE-EC2-ReadOnly |
| Session Duration | 1 hour |
| Authentication | AWS SSO |
| CLI Profile | sre |
| Credential Type | Temporary credentials |
| Management Environment | sre-management-node |

### Group-Based Access Management

The SRE user is assigned to the SRE-Engineers group.

The group is assigned the restricted permission set
for the AWS account.

Permissions are managed through group membership
rather than individually assigning permissions
to each user.

### Session Duration

The permission set is configured with a one-hour
AWS role session duration.

AWS CLI authentication may require renewal when
the underlying SSO session expires.

This reduces dependency on long-lived AWS credentials.

---

## 4. Least-Privilege IAM Policy

The permission set contains the following inline policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:DescribeInstances",
        "ec2:GetConsoleOutput"
      ],
      "Resource": "*",
      "Condition": {
        "StringEquals": {
          "aws:RequestedRegion": "eu-west-1"
        }
      }
    }
  ]
}
```

### Permission Breakdown

| Permission | Purpose |
|---|---|
| ec2:DescribeInstances | Discover EC2 instances and retrieve infrastructure metadata |
| ec2:GetConsoleOutput | Retrieve EC2 console output for trusted SSH fingerprint verification |
| aws:RequestedRegion | Restrict permitted API requests to eu-west-1 |

### Infrastructure Discovery Requirements

The automation retrieves:

- EC2 instance IDs.
- Instance state.
- Private IPv4 addresses.
- Resource tags.
- Source/destination check configuration.
- SSH host fingerprints from EC2 console output.

### Restricted Operations

The configured permission set does not grant permissions to:

- Create EC2 instances.
- Terminate EC2 instances.
- Stop or start EC2 instances.
- Modify security groups.
- Modify source/destination checks.
- Modify IAM policies.
- Create permanent AWS access keys.

These administrative operations are performed separately
from the read-only discovery workflow.

### Permission Scope Considerations

The current policy uses Resource: "*".

Although the permitted API actions and region are
restricted, the policy is not limited exclusively
to resources belonging to this project.

The Project and Role filters used in the discovery
script determine which instances are processed by
the automation.

These filters are not IAM authorization boundaries.

Further resource-level restrictions should be evaluated
for API actions that support them.

---

## 5. Centralized AWS CLI Authentication

Initially, AWS CLI authentication was configured
individually on local Ubuntu workstations.

After introducing the dedicated management node,
AWS CLI authentication was centralized.

### Configure Headless SSO Authentication

Run the following command on the management node:

```bash
aws configure sso --use-device-code
```

Use the existing IAM Identity Center configuration.

| Configuration | Value |
|---|---|
| SSO Session Name | sre-session |
| SSO Start URL | Existing IAM Identity Center access portal URL |
| SSO Region | eu-west-1 |
| Registration Scope | sso:account:access |
| Permission Set | SRE-EC2-ReadOnly |
| Default Client Region | eu-west-1 |
| Output Format | json |
| Profile Name | sre |

Complete the device authorization process using
a trusted workstation browser.

### AWS CLI Profile Configuration

The resulting configuration is stored in:

```text
~/.aws/config
```

Example configuration:

```ini
[profile sre]
sso_session = sre-session
sso_account_id = <aws-account-id>
sso_role_name = SRE-EC2-ReadOnly
region = eu-west-1
output = json

[sso-session sre-session]
sso_start_url = <identity-center-start-url>
sso_region = eu-west-1
sso_registration_scopes = sso:account:access
```

Account-specific identifiers and access portal details
are omitted from this documentation.

### Validate Authentication

```bash
aws sts get-caller-identity --profile sre
```

Verify that the returned identity corresponds to the
AWSReservedSSO role associated with SRE-EC2-ReadOnly.

Root credentials must not be used for routine
infrastructure discovery.

### Renew Authentication

```bash
aws sso login --profile sre --use-device-code
```

### End the SSO Session

```bash
aws sso logout
```

This removes locally cached SSO authentication information.

Previously issued temporary role credentials may remain
valid until their configured expiration.

---

## 6. Integration With Infrastructure Automation

The existing IAM permission set supports the
automated infrastructure discovery script.

Script location:

```text
ansible/scripts/verify-host-keys.sh
```

The script uses the AWS CLI profile:

```bash
AWS_PROFILE="${AWS_PROFILE:-sre}"
```

And the configured AWS region:

```bash
AWS_REGION="${AWS_REGION:-eu-west-1}"
```

These defaults allow consistent execution while
supporting environment-specific overrides.

### Discovery Workflow

1. Authenticate through AWS IAM Identity Center.
2. Retrieve running EC2 instances.
3. Filter instances using Project and Role tags.
4. Retrieve instance names and private IP addresses.
5. Validate infrastructure prerequisites.
6. Retrieve trusted SSH host fingerprints.
7. Compare trusted and live SSH fingerprints.
8. Register verified SSH host keys.
9. Generate the Ansible inventory.
10. Validate Ansible connectivity.

No permanent AWS access keys are required for
this workflow.

### Failure Handling

If the AWS CLI authentication expires or an API
request fails, the discovery script terminates.

A new inventory is not generated unless the
required discovery and host verification operations
complete successfully.

---

## 7. Authentication and Authorization Boundaries

AWS IAM, SSH and Kubernetes access serve different
security responsibilities.

| Security Mechanism | Responsibility |
|---|---|
| IAM Identity Center | Authenticate the AWS user |
| IAM Permission Set | Authorize AWS API operations |
| AWS Security Groups | Restrict network connectivity |
| SSH Host Keys | Verify remote server identity |
| SSH Private Keys | Authenticate Linux user access |
| Kubernetes Kubeconfig | Configure Kubernetes API access and credentials |
| Kubernetes RBAC | Authorize Kubernetes API operations |

### Important Security Distinction

AWS read-only permissions do not automatically
restrict Linux or Kubernetes permissions.

An administrator with SSH access and privileged
Linux permissions may still perform system-level
configuration changes.

Similarly, Kubernetes administrator credentials
provide privileges independently of the AWS
discovery permission set.

Each security layer must be configured and
validated independently.

---

## 8. Credential Management

### Implemented Practices

- Root account protected with MFA.
- Permanent root access keys avoided.
- Temporary AWS credentials through IAM Identity Center.
- Restricted AWS API permission set.
- Group-based access management.
- Region-restricted AWS permissions.
- Centralized AWS CLI configuration.
- Restricted SSH private key permissions.
- SSH host key verification remains enabled.

### Sensitive Files

The following files and directories must remain
outside version control:

```text
~/.aws/config
~/.aws/credentials
~/.aws/sso/cache/
~/.ssh/
~/.kube/config
ansible/inventory.ini
```

Authentication tokens, private keys and Kubernetes
administrator credentials must never be published
in GitHub repositories or troubleshooting logs.

Temporary credentials must still be treated as
sensitive information.

---

## 9. Validation

### Validate AWS Identity

```bash
aws sts get-caller-identity --profile sre
```

Successfully verified authentication through the
restricted IAM Identity Center role on the
centralized management node.

### Validate EC2 Discovery

```bash
aws ec2 describe-instances \
  --profile sre \
  --region eu-west-1 \
  --filters \
    "Name=tag:Project,Values=kubernetes-sre-platform" \
    "Name=tag:Role,Values=control-plane,worker" \
    "Name=instance-state-name,Values=running" \
  --output table
```

### Validate Automated SSH Verification

```bash
cd ~/project/kubernetes-sre-platform/ansible

./scripts/verify-host-keys.sh
```

### Validate Ansible Connectivity

```bash
ansible all -i inventory.ini -m ping
```

### Validation Results

| Operation | Result |
|---|---|
| IAM Identity Center authentication | Successful |
| Temporary AWS role authentication | Successful |
| Management node AWS CLI authentication | Successful |
| Tag-based EC2 discovery | Successful |
| Private IP address discovery | Successful |
| EC2 console output retrieval | Successful |
| SSH fingerprint verification | Successful |
| Dynamic inventory generation | Successful |
| Ansible connectivity | Successful |

The existing permission set was successfully reused
against replacement Kubernetes EC2 instances.

No additional AWS discovery permissions were required.

---

## 10. Implementation Status

- [x] Configure IAM Identity Center
- [x] Create dedicated SRE user and group
- [x] Configure restricted EC2 permission set
- [x] Configure temporary AWS credentials
- [x] Restrict API permissions to eu-west-1
- [x] Configure AWS CLI SSO authentication
- [x] Verify assumed IAM role
- [x] Validate EC2 instance discovery
- [x] Automate verified SSH host key registration
- [x] Centralize authentication on the management node
- [x] Configure headless SSO authentication
- [x] Automate Ansible inventory generation
- [x] Validate Ansible connectivity
- [ ] Introduce dedicated machine identity
- [ ] Implement unattended AWS authentication
- [ ] Evaluate additional resource-level restrictions
- [ ] Implement granular Kubernetes RBAC

---

## 11. Architectural Decisions

### IAM Identity Center Instead of Permanent Access Keys

Temporary credentials reduce the risks associated
with long-lived AWS access keys.

### Restricted Discovery Permission Set

The infrastructure discovery workflow requires only
read access to selected EC2 API operations.

Administrative permissions are not included in the
discovery permission set.

### Reuse of Existing Identity Infrastructure

The existing IAM Identity Center user, group and
permission set were retained when transitioning
to centralized management.

Additional IAM resources were not introduced
without an operational requirement.

### Interactive Authentication

Interactive SSO authentication was selected
for the current administrator-driven workflow.

A dedicated EC2 IAM role would be more appropriate
if infrastructure discovery must execute without
human intervention.

---

## 12. Current Limitations

This implementation is a production-inspired
personal infrastructure environment.

Current limitations include:

- The organization management account also hosts
  the project workloads.
- Interactive SSO authentication requires renewal.
- No dedicated machine identity is configured.
- The IAM policy uses wildcard resource scope.
- AWS authentication is centralized on a single
  management instance.
- SSH credentials are currently reused.
- Granular Kubernetes RBAC is not yet implemented.
- Centralized administrative access auditing has
  not yet been implemented.

The implemented AWS permission set restricts the
discovery workflow but does not represent a complete
enterprise access management architecture.

---

## 13. Future Production Improvements

| Current Implementation | Potential Improvement |
|---|---|
| Shared AWS management and workload account | Separate workload and organization management accounts |
| Interactive SSO authentication | Dedicated IAM role for unattended automation |
| Region-restricted EC2 permissions | Additional resource restrictions where supported |
| SSH private key authentication | Short-lived SSH certificates or managed access |
| Reused SSH credentials | Separate credentials and controlled rotation |
| Administrator kubeconfig | Least-privilege Kubernetes RBAC |
| Manual administrative access | Centralized access auditing |
| Single management node | Resilient management infrastructure |

Future improvements will be introduced according
to operational requirements rather than adding
unnecessary architectural complexity.

---

## 14. Key Engineering Lessons

- Human and machine identities serve different purposes.
- Temporary credentials are preferable to permanent
  AWS access keys.
- AWS IAM permissions do not control every
  infrastructure security layer.
- Infrastructure discovery does not require
  infrastructure modification permissions.
- Resource tags support automation but are not
  automatically authorization boundaries.
- Existing identity infrastructure should be reused
  when it satisfies the required permissions.
- Security controls must be validated independently.
- Access management documentation must distinguish
  implemented controls from planned improvements.

---

## 15. Related Documentation

- [AWS Network Setup](network-setup.md)
- [Management Node Architecture](management-node.md)
- [AWS CLI and SSH Automation](cli-and-ssh-setup.md)
- [Ansible Infrastructure Automation](../../ansible/README.md)
- [Infrastructure Issues and Resolutions](../../runbooks/issue.md)
- [DevOps and SRE Best Practices](../../runbooks/bestpractices.md)

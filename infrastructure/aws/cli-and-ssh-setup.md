# AWS CLI and Secure SSH Automation

## Objective

Establish secure, automated access to AWS EC2 instances from a local Ubuntu workstation for Ansible-based Kubernetes provisioning.

## AWS CLI v2 Installation

```bash
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"

unzip awscliv2.zip -d /tmp/

sudo /tmp/aws/install

aws --version
```

## AWS Authentication

Configured AWS CLI authentication through IAM Identity Center using temporary credentials and a restricted permission set.

```bash
aws configure sso
aws sts get-caller-identity --profile sre
```

Root credentials are not used for routine infrastructure automation.

## Dynamic EC2 Discovery

EC2 instances are identified using resource tags rather than hardcoded instance IDs and public IP addresses.

| Tag | Value |
|---|---|
| Project | kubernetes-sre-platform |

## Automated SSH Host Key Verification

Developed a reusable Bash script to automate trusted SSH host key registration.

The automation workflow:

1. Discover running EC2 instances using AWS resource tags.
2. Retrieve trusted SSH fingerprints through the authenticated AWS API.
3. Retrieve live ED25519 SSH host keys.
4. Compare trusted and live fingerprints.
5. Register verified public keys in known_hosts.
6. Abort execution if fingerprints do not match.

## Security Practices

- Temporary AWS SSO credentials.
- Least-privilege IAM permissions.
- SSH host key verification enabled.
- Restricted SSH private key permissions.
- No hardcoded credentials or public IP addresses in the automation script.
- Duplicate host key registration prevention.
- Existing host key conflicts require manual review.

## Validation

Successfully verified and registered SSH host keys for all three EC2 instances.

Validated secure Ansible connectivity across all three nodes.

## Implementation Status

- [x] AWS CLI installation
- [x] SSO authentication
- [x] Tag-based EC2 discovery
- [x] Automated SSH fingerprint verification
- [x] Trusted host key registration
- [x] Ansible connectivity validation

## Limitations

Host key verification depends on fingerprints being available in EC2 console output. The installer signature was not independently verified during the initial installation.

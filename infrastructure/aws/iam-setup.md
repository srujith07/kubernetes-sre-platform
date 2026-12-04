# AWS Identity and Access Management

## Objective

Implement secure AWS CLI authentication using IAM Identity Center, eliminating the need for root credentials and permanent access keys during routine infrastructure operations.

## IAM Identity Center Configuration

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

## Least-Privilege IAM Policy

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

## Security Practices

- Root account protected with MFA.
- No permanent root access keys.
- Group-based access management.
- Temporary credentials through AWS IAM Identity Center.
- Least-privilege and region-restricted permissions.
- SSH host key verification remains enabled.

## Validation

Successfully verified the assumed IAM role:

```bash
aws sts get-caller-identity --profile sre
```

Successfully retrieved EC2 instance details:

```bash
aws ec2 describe-instances --profile sre
```

## Current Status

- [x] Configure IAM Identity Center
- [x] Create dedicated SRE user and group
- [x] Configure least-privilege permission set
- [x] Configure AWS CLI SSO authentication
- [x] Verify temporary credentials
- [x] Validate EC2 instance discovery
- [ ] Automate verified SSH host key registration
- [ ] Validate Ansible connectivity

## Architectural Considerations

The existing AWS account serves as both the organization management account and workload account for this personal project. A production environment should separate management and workload accounts.

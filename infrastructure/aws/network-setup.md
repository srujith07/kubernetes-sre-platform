# AWS Infrastructure Setup

## Overview
Provisioned a custom AWS network environment to host a three-node Kubernetes cluster using kubeadm.

## Network Configuration

| Resource | Configuration |
|---|---|
| Region | eu-west-1 (Ireland) |
| VPC | sre-platform-vpc |
| VPC CIDR | 10.11.0.0/16 |
| Public Subnet | sre-public-subnet-01 |
| Subnet CIDR | 10.11.48.0/24 |
| Internet Gateway | sre-platform-igw |
| Route Table | sre-public-rt |
| Security Group | sre-k8s-cluster-sg |

## Routing

| Destination | Target |
|---|---|
| 10.11.0.0/16 | Local |
| 0.0.0.0/0 | Internet Gateway |

The public subnet is explicitly associated with the custom route table.

## Security Group Configuration

- SSH (TCP 22) restricted to administrator's IP address.
- Internal node-to-node communication allowed through a self-referencing security group rule.
- Outbound traffic allowed.

## EC2 Configuration

- Number of instances: 3
- Instance type: t3.medium
- Operating system: Ubuntu 24.04 LTS
- Memory: 4 GB per instance
- Storage: 20 GB per instance
- Public IP assignment: Enabled
- Cluster topology: One control-plane node and two worker nodes (planned).

## Architectural Decisions

A custom VPC provides network isolation and control over routing and security.

A public subnet with restricted inbound access was chosen to balance infrastructure costs and administrative simplicity.

For a production environment, improvements would include private subnets, granular security group rules, multi-AZ deployment, high availability and infrastructure provisioning through Terraform.

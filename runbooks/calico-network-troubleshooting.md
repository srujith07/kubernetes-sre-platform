# Calico Cross-Node Networking Troubleshooting

## Incident

Kubernetes Pods were unable to resolve internal service DNS names despite all three nodes being Ready and all system Pods running.

## Investigation

- Verified CoreDNS Pod health.
- Identified the nodes hosting the test Pod and CoreDNS.
- Tested direct cross-node Pod connectivity.
- Observed 100% packet loss.
- Inspected Calico IPPool configuration.
- Verified AWS EC2 Source/Destination Check settings.

## Root Cause

Calico was configured with VXLAN CrossSubnet mode. Since all EC2 instances were in the same subnet, cross-node Pod traffic was not encapsulated.

AWS Source/Destination Check prevented this Pod traffic from being forwarded correctly.

## Resolution

Disabled Source/Destination Check on all three Kubernetes EC2 instances while retaining the existing security group restrictions.

## Post-Resolution Validation

| Test | Before | After |
|---|---|---|
| DNS resolution | Connection timeout | Successful |
| Cross-node Pod connectivity | Failed | Successful |
| Packet loss | 100% | 0% |

## Lessons Learned

- Kubernetes node readiness does not guarantee functional Pod networking.
- DNS failures can originate from underlying network connectivity issues.
- Cloud networking requirements must align with the CNI encapsulation mode.
- Validate the root cause before modifying infrastructure configurations.

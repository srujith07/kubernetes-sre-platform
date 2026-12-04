# Infrastructure Issues and Resolutions

This document maintains a record of technical issues encountered during the Kubernetes SRE platform implementation, including root cause analysis, resolutions and lessons learned.

## Issue 01 — Ansible SSH Connectivity Failure

**Component:** Ansible / SSH

**Status:** Resolved

### Symptoms
- All three EC2 instances returned UNREACHABLE during Ansible connectivity testing.
- SSH host key verification failed.

### Root Cause
The EC2 server identities were not registered in the local SSH known_hosts file.

### Resolution
- Retrieved trusted SSH fingerprints through the authenticated AWS API.
- Compared trusted fingerprints against live ED25519 host keys.
- Automated verified host key registration using Bash.
- Successfully validated Ansible connectivity across all three nodes.

### Lessons Learned
SSH host key verification should not be disabled to resolve connectivity issues.

---

## Issue 02 — AWS CLI Installation Failure

**Component:** AWS CLI / Ubuntu

**Status:** Resolved

### Symptoms
The APT package manager returned "Package awscli has no installation candidate."

### Root Cause
The AWS CLI package was unavailable through the configured APT repositories.

### Resolution
Installed AWS CLI v2 using the official AWS installer and verified the installation.

### Lessons Learned
Use official installation sources and verify downloaded software signatures before installation.

---

## Issue 03 — SSH Host Key Conflict in Automation Script

**Component:** Bash / SSH

**Status:** Resolved

### Symptoms
The host verification script reported an existing host key conflict even though trusted and live fingerprints matched.

### Root Cause
The script compared multiple stored SSH key types against a single ED25519 fingerprint.

### Resolution
Filtered existing fingerprints to include only the ED25519 key type.

### Lessons Learned
Automation must account for multiple SSH host key algorithms and existing configuration states.

---

## Issue 04 — Containerd Configuration Failure

**Component:** Ansible / Containerd

**Status:** Resolved

### Symptoms
The Ansible playbook failed while generating containerd configuration.

### Root Cause
The /etc/containerd directory did not exist on the managed nodes.

### Resolution
Added an Ansible file module task to create the configuration directory before generating config.toml.

### Lessons Learned
Automation should explicitly manage filesystem prerequisites.

---

## Issue 05 — Deprecated Ansible Repository Module

**Component:** Ansible / Kubernetes

**Status:** Resolved

### Symptoms
Ansible generated a deprecation warning for the apt_repository module.

### Root Cause
The playbook used a deprecated repository management module.

### Resolution
- Migrated to deb822_repository.
- Installed the python3-debian dependency.
- Removed the legacy repository configuration.
- Refreshed the APT package index.

### Lessons Learned
Address dependency deprecations to improve long-term maintainability.

---

## Issue 06 — Kubernetes Cross-Node Networking and DNS Failure

**Component:** AWS EC2 / Calico / CoreDNS

**Status:** Resolved

### Symptoms
- All Kubernetes nodes reported Ready.
- All system Pods were running.
- Internal DNS requests timed out.
- Cross-node Pod connectivity experienced 100% packet loss.

### Root Cause
Calico used VXLAN CrossSubnet mode. Because all EC2 instances resided in the same subnet, cross-node Pod traffic was not encapsulated.

AWS Source/Destination Check prevented this traffic from being forwarded correctly.

### Resolution
Disabled Source/Destination Check on all three Kubernetes EC2 instances while retaining existing security group restrictions.

### Post-Resolution Validation

| Test | Before | After |
|---|---|---|
| Internal DNS | Timeout | Successful |
| Cross-node connectivity | Failed | Successful |
| Packet loss | 100% | 0% |

### Lessons Learned
- Node readiness does not guarantee functional application networking.
- DNS failures may originate from underlying network connectivity.
- Cloud networking configuration must align with CNI behavior.

---

## Outstanding Maintenance

- Resolve the unrelated HashiCorp APT repository GPG signing key issue on the local workstation.
- Verify installer signatures when downloading infrastructure tools in future.

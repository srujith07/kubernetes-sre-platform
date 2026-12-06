# Kubernetes SRE Platform

A self-managed Kubernetes platform on AWS demonstrating infrastructure automation, GitOps, observability and incident response. The project applies production-oriented engineering practices within a cost-optimized lab, with explicit architectural trade-offs and a roadmap toward production readiness.

## Architecture

```mermaid
flowchart TD
    ENG[SRE engineer] -->|Restricted SSH and HTTPS| MGMT
    subgraph AWS[ AWS eu-west-1 ]
      subgraph VPC[Custom VPC]
        MGMT[Management EC2: Ansible, kubectl, Helm, Argo CD CLI, NGINX]
        CP[Control plane]
        W1[Worker 01]
        W2[Worker 02]
        MGMT -->|Private API 6443| CP
        MGMT -->|Private SSH| CP
        MGMT -->|Private SSH| W1
        MGMT -->|Private SSH| W2
        MGMT -->|Verified TLS NodePort 30443| W1
        MGMT -->|Verified TLS NodePort 30443| W2
        CP --- W1
        CP --- W2
        ARGO[Argo CD: Kubernetes workload]
        W1 -.- ARGO
        W2 -.- ARGO
      end
    end
    MGMT -->|Tagged instance discovery| EC2[AWS EC2 API]
    MGMT -->|Git push| GIT[GitHub]
    ARGO -->|Poll desired state| GIT
    ARGO -->|Reconcile resources| CP
```

The management host centralizes administration and HTTPS access. Kubernetes API and workload NodePorts are accessed over private VPC connectivity. The gateway is separate from application workloads. The diagram shows logical connectivity, not guaranteed workload placement or gateway failover.

## Infrastructure and technology stack

| Component | Configuration / status |
|---|---|
| AWS | EC2, custom VPC, eu-west-1, single availability zone |
| Management | One t3.small, Ubuntu 24.04 LTS |
| Kubernetes | One control plane and two workers, t3.medium, Ubuntu 24.04 LTS |
| Provisioning | Ansible and kubeadm; AWS resources created manually |
| Kubernetes version | v1.36.7 |
| Container runtime | containerd 2.2.1 |
| Networking | Calico v3.33.1 |
| AWS authentication | IAM Identity Center; temporary discovery credentials |
| Helm | v4.3.2 |
| Argo CD | Chart 10.20.4, server and CLI v3.6.4 |
| Gateway | NGINX with frontend TLS and verified backend TLS |
| Prometheus, Grafana, Alertmanager | Planned |
| Slack notifications | Planned |
| Elasticsearch, Fluentd, Kibana | Planned; subject to resource capacity |

## Infrastructure automation

```mermaid
flowchart TD
    A[Provision AWS resources] --> B[Discover tagged EC2 instances]
    B --> C[Validate topology and source/destination checks]
    C --> D[Verify SSH fingerprints against EC2 console output]
    D --> E[Generate inventory]
    E --> F[Configure hostnames and OS prerequisites]
    F --> G[Install containerd and Kubernetes packages]
    G --> H[Initialize control plane and kubeconfig]
    H --> I[Install Calico]
    I --> J[Join workers with temporary token]
    J --> K[Verify node readiness and inspect workloads]
```

The discovery script validates the expected topology, checks for duplicate names and addresses, verifies SSH fingerprints and writes a generated inventory. Modular playbooks use version pins, conditional execution, assertions, handlers and restricted output for sensitive operations. The provisioning workflow avoids hardcoded instance addresses; the NGINX gateway currently uses explicit backend addresses as a lab trade-off.

From the management host, with AWS SSO and SSH prerequisites already configured:

```bash
cd ansible
./scripts/verify-host-keys.sh
ansible-playbook -i inventory.ini site.yml
```

The existing-cluster orchestration run reported zero changes and zero failures, providing evidence of idempotency for that state. A complete fresh automated rebuild and worker expansion still require validation. Node readiness alone is not proof of end-to-end network or application health.

## GitOps and centralized access

Argo CD is bootstrapped with a pinned Helm chart and repository-managed values. Subsequent application delivery uses declarative Application resources and Git as the source of desired workload state. Automated synchronization, self-healing and pruning were exercised with a disposable NGINX workload.

NGINX on the management node terminates frontend HTTPS and establishes a separate verified TLS connection to the private Argo CD NodePort. The Argo CD server is configured for the `/argo` subpath. The gateway preserves the request path rather than stripping the prefix.

| Gateway path | Status |
|---|---|
| `/argo/` | Login page and local verified HTTPS request validated |
| `/prometheus/` | Planned |
| `/grafana/` | Planned |
| `/alertmanager/` | Planned |
| `/kibana/` | Planned |

Future routes require application-specific base URL settings and appropriate authentication and authorization. A shared origin is not a security isolation boundary.

### GitOps validation results

| Test | Result |
|---|---|
| Application registration and automatic deployment | Synced and Healthy; two ready replicas observed |
| Manual replica drift | Return to two replicas reported; full transition not captured |
| Git-based scaling | Three ready replicas reported after polling |
| Automated pruning | Service absent; three ready replicas remained; application Synced and Healthy |
| Git-based recovery | Service recreation after revert reported |
| Cascading deletion | Application and demo namespace deletion confirmed |

The demo manifests were removed after the exercise; the Git history and lifecycle runbook preserve the implementation. Git polling is configured for 120 seconds plus up to 60 seconds of jitter. No GitHub webhook was required for the demonstrated workflow. A Synced status reflects the revision last evaluated, not necessarily the latest remote commit.

## Security and operations

- Dedicated security groups restrict management SSH and HTTPS and allow private cluster administration; cluster traffic is permitted as required for the network design.
- SSH host-key verification, temporary AWS SSO credentials, scoped discovery permissions and protected administrator kubeconfig are part of the management workflow.
- Argo CD runs with TLS enabled; the NGINX upstream verifies the backend certificate and hostname.
- The frontend uses a self-signed certificate. Browser trust is deferred; a local curl request using the explicit certificate succeeded.
- The CLI was installed at the same version as the server. Private NodePort login succeeded after accepting a certificate warning, and interactive administrator password rotation succeeded. Warning-free CLI login and initial administrator Secret deletion have not been independently confirmed.
- Passwords, private keys, CLI tokens and generated inventory must remain outside version control. Kubernetes Secrets and administrator kubeconfig require restricted access.
- Management shell productivity includes persistent kubectl Bash completion and an optional `k` alias with completion support.

## Troubleshooting and engineering experience

| Issue | Investigation and result |
|---|---|
| Cross-node networking and DNS failure | AWS source/destination checks were disabled for the selected Calico topology; cross-node connectivity and DNS were subsequently validated. Discovery now checks this prerequisite. |
| Worker join failure | Missing cluster security-group self-reference prevented API connectivity; restoring the rule allowed workers to join. |
| Node naming and rebuild | Recreated nodes rather than renaming initialized nodes; hostnames are configured before kubeadm initialization. |
| Management access complexity | Introduced dedicated management EC2 instead of relying on workstation-specific tooling and unvalidated SSH tunnels. |
| Argo CD polling delay | Compared remote and last reconciled Git revisions; automatic scaling subsequently succeeded. |
| Gateway public IP timeout from management host | Local verified HTTPS worked; direct private NodePort access was used for CLI administration. Exact cause of public IP timeout was not confirmed. |
| CLI certificate warning | System certificate trust was proposed; warning-free authentication remains to be verified. |

## Repository structure

```text
kubernetes-sre-platform/
├── README.md
├── LICENSE
├── infrastructure/
│   ├── aws/
│   └── nginx/
│       ├── argocd.conf
│       └── README.md
├── ansible/
│   ├── README.md
│   ├── site.yml
│   ├── group_vars/
│   ├── scripts/
│   └── playbooks/
├── gitops/
│   └── bootstrap/
│       └── argocd/
│           ├── values.yaml
│           └── README.md
├── runbooks/
└── docs/
    └── runbooks/
        ├── gitops-lifecycle.md
        ├── argocd-security.md
        └── gitops-troubleshooting.md
```

This is the intended structure based on the implemented workflow and reported documentation commits. Empty demo directories are not tracked by Git.

## Documentation

| Document | Purpose |
|---|---|
| [AWS network setup](infrastructure/aws/network-setup.md) | VPC, EC2 and network controls |
| [IAM setup](infrastructure/aws/iam-setup.md) | AWS authentication and permissions |
| [AWS CLI and SSH](infrastructure/aws/cli-and-ssh-setup.md) | Administrative access |
| [Management node](infrastructure/aws/management-node.md) | Management tooling and shell productivity |
| [Ansible automation](ansible/README.md) | Kubernetes provisioning |
| [Infrastructure incidents](runbooks/issue.md) | Troubleshooting history |
| [Operational practices](runbooks/bestpractices.md) | Reliability and security practices |
| [Cluster health checks](runbooks/cluster-health-check.md) | Readiness and network validation |
| [Argo CD bootstrap](gitops/bootstrap/argocd/README.md) | Pinned deployment and GitOps configuration |
| [NGINX gateway](infrastructure/nginx/README.md) | Routing and TLS |
| [GitOps lifecycle](docs/runbooks/gitops-lifecycle.md) | Deployment, reconciliation and recovery tests |
| [Argo CD security](docs/runbooks/argocd-security.md) | Credential rotation and certificate trust |
| [GitOps troubleshooting](docs/runbooks/gitops-troubleshooting.md) | Operational diagnostics |

## Project roadmap

- [x] AWS infrastructure and centralized management
- [x] Dynamic discovery and modular Kubernetes automation
- [x] Cluster readiness, cross-node connectivity and DNS validation
- [x] Existing-cluster orchestration idempotency test
- [x] Helm and Argo CD bootstrap
- [x] Centralized HTTPS gateway and Argo CD subpath
- [x] GitOps lifecycle demonstration and cleanup
- [x] Interactive administrator password rotation
- [ ] Verify trusted CLI login and remove initial password Secret
- [ ] Assess cluster resources and storage before observability deployment
- [ ] Deploy Prometheus, Grafana, node exporter and kube-state-metrics via Argo CD
- [ ] Configure Alertmanager and Slack notifications
- [ ] Monitor Argo CD synchronization and application health
- [ ] Deploy capacity-appropriate centralized logging stack
- [ ] Exercise application and infrastructure failure scenarios
- [ ] Validate fresh rebuild, backup and recovery procedures

## Architectural trade-offs and production roadmap

The platform deliberately balances learning objectives, operational realism and cloud costs. Current constraints include one availability zone, one control plane, one management gateway, non-HA Argo CD, static gateway backends, manually provisioned AWS infrastructure, public subnet placement, self-signed certificates and privileged lab administration. Failover, restore times and full rebuild reproducibility have not yet been established.

Production evolution would include infrastructure as code, private subnets, multi-AZ control plane and gateways, stable internal DNS or load balancing, automated certificate issuance and rotation, SSO and least-privilege RBAC, network policy and secret management, durable storage, tested backups, recovery objectives and capacity planning. The management gateway configuration should be root-owned in a hardened deployment.

## Project objective

Demonstrate the ability to design, automate, secure, observe, troubleshoot and recover Kubernetes infrastructure, with documented decisions and reproducible evidence rather than installation alone.

## License

[MIT](LICENSE)

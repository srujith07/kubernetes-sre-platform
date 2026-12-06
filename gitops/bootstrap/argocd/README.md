# Argo CD Bootstrap

## Purpose

Argo CD is the GitOps controller for the Kubernetes SRE platform. Helm bootstraps the controller; subsequent workloads are declared in Git and reconciled by Argo CD. This avoids manually installing every application on the cluster.

## Deployment profile

| Item | Configuration |
|---|---|
| Helm CLI | v4.3.2 |
| Helm chart | argo/argo-cd, 10.20.4 |
| Argo CD server and CLI | v3.6.4 |
| Namespace / release | argocd / argocd |
| Topology | Non-HA lab; one replica per enabled component |
| Access | Private NodePort through management-node NGINX |
| HTTPS NodePort | 30443 |
| HTTP NodePort | 30080 (not intended for public access) |
| Public URL | https://3.253.0.123/argo/ |
| Authentication | Local administrator; Dex disabled |
| Notifications | Disabled; planned Prometheus/Alertmanager integration |

These versions were used in the lab on 6 December 2026. They are pinned for reproducibility, not a claim that they are the latest or free of vulnerabilities.

## Architecture

```text
Operator browser --> management NGINX :443 --> worker NodePort :30443
                     TLS termination          TLS to Argo CD server

GitHub <-- outbound Git polling -- repo server / application controller
                                              |
                                              v
                                      Kubernetes API
                                              |
                                              v
                                       Managed workloads
```

The API server provides the UI and CLI API; the repository server retrieves source manifests and generates desired resources; the application controller compares desired and live state and reconciles differences. ApplicationSet supports generating Applications, and Redis provides caching. The built-in Redis instance is non-HA. No ingress controller or external Kubernetes load balancer is required for this lab.

## Prerequisites

- Healthy Kubernetes cluster and working management-node kubeconfig.
- Helm installed on the management node.
- Outbound connectivity to the Helm repository, container registries and GitHub.
- Private connectivity from the management node to the Kubernetes API and HTTPS NodePort.
- Repository checkout at `~/project/kubernetes-sre-platform`.

Run from the repository root:

```bash
kubectl get nodes
kubectl get --raw='/readyz'
helm version
```

## Installation and upgrades

The adjacent `values.yaml` is the canonical bootstrap configuration. Do not copy credentials into it.

```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update
helm show chart argo/argo-cd --version 10.20.4
helm template argocd argo/argo-cd \
  --version 10.20.4 --namespace argocd \
  --values gitops/bootstrap/argocd/values.yaml > /tmp/argocd-rendered.yaml
```

Review the rendered resources before installation. Treat rendered Secret manifests as sensitive and remove the temporary file afterward.

```bash
helm upgrade --install argocd argo/argo-cd \
  --version 10.20.4 \
  --namespace argocd --create-namespace \
  --values gitops/bootstrap/argocd/values.yaml \
  --wait --timeout 5m
```

The original implementation installed the chart and subsequently upgraded it to expose a private NodePort and configure the `/argo` subpath. The combined command above describes the intended repeatable bootstrap; a fresh end-to-end rebuild using this combined command has not yet been validated.

## Configuration decisions

| Component | CPU request / limit | Memory request / limit |
|---|---|---|
| Application controller | 250m / 1000m | 256Mi / 768Mi |
| Server | 100m / 500m | 128Mi / 256Mi |
| Repository server | 100m / 1000m | 128Mi / 512Mi |
| ApplicationSet | 50m / 250m | 64Mi / 256Mi |
| Redis | 50m / 250m | 64Mi / 256Mi |
| Redis secret initialization job | 50m / 100m | 32Mi / 64Mi |

Steady-state configured requests total 550m CPU and 640Mi memory for the five primary containers; limits total 3000m CPU and 2048Mi memory. These totals exclude initialization and additional containers. They are not measurements of actual usage. Dex, notifications and Redis HA are disabled to reduce lab footprint.

The Helm values configure `configs.cm.url` to the external `/argo` URL, `server.rootpath` and `server.basehref` to `/argo`, and `server.insecure` to false. These settings support path-based routing while retaining backend TLS. NGINX must preserve the `/argo/` URI when proxying requests. The gateway configuration lives at `infrastructure/nginx/argocd.conf`.

## Validation

```bash
helm list -n argocd
kubectl get pods,svc -n argocd
kubectl get configmap argocd-cmd-params-cm -n argocd \
  -o yaml | grep -E 'server.rootpath|server.basehref|server.insecure'
kubectl rollout status deployment/argocd-server -n argocd
```

Expected parameters: `/argo`, `/argo`, and `false`, respectively. The initial installation showed five ready running pods and a completed Redis initialization job. Both worker HTTPS NodePorts were tested successfully. The public browser login page and verified local HTTPS request to `/argo/` subsequently worked.

On the management node, once the gateway and certificate are configured:

```bash
curl -I --cacert /etc/nginx/certs/platform.crt \
  --resolve 3.253.0.123:443:127.0.0.1 \
  https://3.253.0.123/argo/
```

The observed response was HTTP 200. This is a local gateway test, not a test of public network reachability or authenticated API operations.

## CLI and administrator security

The management node has the official Linux AMD64 CLI v3.6.4 installed at `/usr/local/bin/argocd`. The downloaded binary version was verified with `argocd version --client`; release checksum verification was not recorded. Verify release integrity before installing binaries in a production environment.

The public IP connection from the management node timed out. A private endpoint was used instead, with a local `/etc/hosts` mapping of `argocd-server.argocd.svc.cluster.local` to worker `10.11.48.155`. This is a lab workaround, not a highly available endpoint. The exact cause of the public timeout was not established.

The backend certificate was obtained from the Argo CD Secret and stored as a public certificate at `/etc/nginx/certs/argocd-backend.crt`. The hostname is present in its SAN. The CLI initially reported an unknown certificate authority; the operator accepted the insecure prompt and authenticated successfully. This was a security exception, not the recommended operating procedure.

Proposed trust configuration (completion not independently confirmed):

```bash
sudo cp /etc/nginx/certs/argocd-backend.crt \
  /usr/local/share/ca-certificates/argocd-backend.crt
sudo update-ca-certificates
argocd login argocd-server.argocd.svc.cluster.local:30443 \
  --username admin --grpc-web --grpc-web-root-path /argo \
  --insecure=false
```

If a certificate warning occurs, decline the prompt and investigate certificate trust and identity. Do not send new credentials over an unverified connection. A self-signed certificate must be refreshed in the trust configuration if it changes.

Password rotation was performed interactively using:

```bash
argocd account update-password
```

The command reported `Password updated`. The password itself is not stored in repository YAML or Helm values; Argo CD stores a bcrypt hash in its Kubernetes Secret. The CLI stores authentication tokens locally. Never commit passwords, tokens, private keys, kubeconfigs or Secret exports.

After confirming a warning-free login with the new password, remove the bootstrap Secret if it still exists:

```bash
kubectl delete secret argocd-initial-admin-secret -n argocd --ignore-not-found
```

Warning-free login and initial Secret deletion were not explicitly confirmed in the recorded session. Browser certificate trust was deferred. For production, prefer trusted certificates, SSO, scoped RBAC and disabling the built-in administrator only after alternative administrative access is verified.

## GitOps operating model

Application manifests live under `gitops/applications/`; workload manifests were placed under `gitops/workloads/`. The demo used the public project repository, `main`, and the destination `https://kubernetes.default.svc` in namespace `demo`. Automated sync, pruning, self-healing and `CreateNamespace=true` were enabled.

The initial Application was registered using `kubectl apply -f gitops/applications/nginx-demo.yaml`. Argo CD, rather than kubectl, created the workload resources. This is a one-time registration pattern, not an app-of-apps deployment. The demo has since been removed, so the command is historical rather than runnable against the current checkout.

The configured reconciliation timeout is 120 seconds with 60 seconds of jitter. GitHub webhooks were not configured. Automated synchronization worked using outbound polling; the restricted HTTPS gateway does not need to be opened to GitHub for this pattern.

## Validated lifecycle

| Test | Observed result |
|---|---|
| Initial deployment | Synced, Healthy; two ready NGINX replicas |
| Manual replica drift | Returned to two replicas after attempted scaling to four; intermediate four-replica state was not captured |
| Git scaling | Git change from two to three replicas reconciled automatically; 3/3 ready |
| Pruning | Service removed from Git and automatically deleted; three Pods remained ready |
| Recovery | Git revert restored Service, as confirmed by operator |
| Teardown | Application deleted with Argo CD resource finalizer; dedicated namespace deleted; Git cleanup confirmed by operator |

The demo resources are intentionally no longer deployed. Git history retains the manifests and test commits. The demo used the default AppProject; production applications should use scoped projects. Application health and sync status are distinct: a workload can be Synced while Progressing or unhealthy.

## Troubleshooting

### New Git commit not detected yet

```bash
git ls-remote origin refs/heads/main
kubectl get applications -n argocd
kubectl get application <application-name> -n argocd \
  -o jsonpath='{.status.sync.revision}{"\n"}{.status.sync.status}{"\n"}{.status.reconciledAt}{"\n"}'
kubectl get configmap argocd-cm -n argocd \
  -o yaml | grep -E 'timeout.reconciliation'
```

Replace `<application-name>` before executing. Compare the remote commit with the last evaluated revision. A Synced status can refer to an older commit. Allow the configured polling cycle before escalating. If reconciliation remains stale, inspect controller and repository-server logs and check outbound Git connectivity; do not immediately force sync or restart components.

### Gateway or certificate failures

Separate network reachability, TLS verification, HTTP routing and authentication. Use the local curl test above, verify both worker NodePorts, check NGINX configuration with `sudo nginx -t`, and inspect the server certificate and Argo CD parameters. Do not treat successful insecure authentication as proof of certificate trust.

## Maintenance and limitations

- Review Helm changes and rendered manifests before applying upgrades; keep chart versions explicit.
- Keep Helm bootstrap independent of the applications managed by Argo CD.
- Use Git history for workload changes and recovery. Helm release rollback is a separate operation and does not guarantee recovery of persistent data or CRDs.
- The management gateway, controller and Redis are single points of failure; static worker addresses and self-signed certificates are lab compromises.
- The admin kubeconfig is highly privileged. Production access should be least-privilege and audited.
- No fresh rebuild, controller failover, backup restore, or disaster recovery timing has been proven yet.
- Planned next milestone: Prometheus, Grafana and Alertmanager through GitOps, including Argo CD metrics and Slack alerting. These are not deployed by this bootstrap.

## References

- [Argo CD documentation](https://argo-cd.readthedocs.io/)
- [Argo Helm repository](https://github.com/argoproj/argo-helm)
- [Argo CD releases](https://github.com/argoproj/argo-cd/releases)


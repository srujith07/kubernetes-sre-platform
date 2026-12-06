# GitOps and Gateway Troubleshooting Runbook

## Purpose

Operational diagnostics for the Kubernetes SRE platform's Argo CD deployment and management-node NGINX gateway. This runbook records observations from the lab on 6 December 2026 and provides repeatable diagnostic procedures. It does not assert production readiness or tested high availability.

## Environment

| Component | Configuration |
|---|---|
| Argo CD | v3.6.4, Helm chart 10.20.4 |
| Namespace | `argocd` |
| Gateway | NGINX on management node |
| Public endpoint | `https://3.253.0.123/argo/` |
| Backend | HTTPS NodePort 30443 |
| Worker private IPs | `10.11.48.155`, `10.11.48.74` |
| Git source | `https://github.com/srujith07/kubernetes-sre-platform.git`, branch `main` |
| Reconciliation | 120 seconds plus up to 60 seconds jitter |

Addresses are lab-specific; verify them after infrastructure recreation. Never paste passwords, tokens, private keys or complete Secret contents into incident reports.

## Diagnostic order

1. Establish the affected endpoint and symptoms.
2. Check connectivity, then TLS, then HTTP routing, then authentication.
3. For GitOps problems, compare the desired Git revision with Argo CD's evaluated revision before forcing synchronization.
4. Check application health independently from synchronization status.
5. Apply the smallest justified correction and verify recovery.

## 1. Private NodePort connectivity timeout

**Observed:** Initial management-node connections to the Argo CD NodePort timed out. Both worker endpoints subsequently responded successfully. The precise corrective action was not captured, so the root cause is not confirmed.

From the management node:

```bash
kubectl get nodes -o wide
kubectl get svc argocd-server -n argocd
kubectl get endpointslices -n argocd -l kubernetes.io/service-name=argocd-server
nc -vz -w 5 10.11.48.155 30443
nc -vz -w 5 10.11.48.74 30443
```

Check the cluster security group's TCP 30443 ingress from the management security group, routing, service endpoints and NetworkPolicy where applicable. Do not expose NodePorts publicly to fix a private connectivity problem.

Validate TLS and HTTP after TCP succeeds:

```bash
for ip in 10.11.48.155 10.11.48.74; do
  curl --connect-timeout 5 --max-time 15 -I \
    --cacert /etc/nginx/certs/argocd-backend.crt \
    --resolve "argocd-server.argocd.svc.cluster.local:30443:$ip" \
    https://argocd-server.argocd.svc.cluster.local:30443/argo/
done
```

**Recovery evidence:** Both workers returned successful HTTPS responses during initial setup. Repeat these checks after changes; successful responses from both NodePorts are not proof of redundant Argo CD replicas.

## 2. Gateway routing and subpath problems

Argo CD was initially exposed at `/` and subsequently moved to `/argo/` successfully.

Check the application configuration:

```bash
kubectl get cm argocd-cmd-params-cm -n argocd -o yaml | \
  grep -E 'server.rootpath|server.basehref|server.insecure'
kubectl rollout status deployment/argocd-server -n argocd
sudo nginx -t
systemctl is-active nginx
```

Expected: `server.rootpath: /argo`, `server.basehref: /argo`, `server.insecure: "false"`.

The NGINX location `/argo/` uses `proxy_pass https://argocd_backend;` without a URI suffix, preserving the request path. The Helm configuration also sets `configs.cm.url` to the external Argo CD URL. Root redirects to `/argo/`; unknown paths return 404.

```bash
curl -I --cacert /etc/nginx/certs/platform.crt \
  --resolve 3.253.0.123:443:127.0.0.1 \
  https://3.253.0.123/argo/
```

**Recovery evidence:** HTTP 200 and browser login page confirmed. HTTP 200 alone does not establish that authentication, API calls and all static assets work.

For HTTP 502/504, inspect backend connectivity and NGINX logs. For 404 or broken assets, compare application base paths and proxy URI handling. For redirects, inspect the Location header and external URL settings.

```bash
sudo journalctl -u nginx -n 50 --no-pager
sudo tail -n 50 /var/log/nginx/error.log
```

Sanitize logs before sharing.

## 3. Public IP timeout from the management node

**Observed:** `argocd login 3.253.0.123` timed out connecting to TCP 443 at 04:19:01 UTC. A local curl using `--resolve` returned HTTP 200 at 04:19:39 UTC with certificate verification enabled.

**Interpretation:** Local gateway connectivity worked. The public-IP network path failed. Restricted security-group ingress is a plausible contributor, but the exact network cause was not confirmed.

Use the local curl test above to isolate the gateway. Do not add broad public ingress solely to enable administrative access from the management node.

The lab used a local `/etc/hosts` mapping for the backend service hostname to worker-01 (`10.11.48.155`) and accessed HTTPS NodePort 30443. This mapping is static and must be maintained; internal DNS and stable endpoints are preferable for production.

## 4. CLI certificate trust and authentication

**Observed:** Private CLI access reached the server but reported `x509: certificate signed by unknown authority`, even with `--server-crt`. The operator accepted the insecure prompt. The first authentication attempt failed; the second succeeded. Password rotation subsequently succeeded.

Do not treat successful authentication after accepting an insecure prompt as verified TLS. The exact reason the certificate flag did not resolve the warning was not established.

Check the backend certificate from its trusted local copy:

```bash
openssl x509 -in /etc/nginx/certs/argocd-backend.crt \
  -noout -subject -issuer -dates -ext subjectAltName -fingerprint -sha256
```

Repeat the verified NodePort curl tests in section 1. If the certificate changed, obtain the current public certificate from the authenticated Kubernetes API and verify its identity before updating trust. Do not import an arbitrary certificate presented by an untrusted connection.

The proposed management-node trust procedure was:

```bash
sudo cp /etc/nginx/certs/argocd-backend.crt \
  /usr/local/share/ca-certificates/argocd-backend.crt
sudo update-ca-certificates
```

Then retry:

```bash
argocd login argocd-server.argocd.svc.cluster.local:30443 \
  --username admin --grpc-web --grpc-web-root-path /argo --insecure=false
```

Decline any insecure prompt. Enter passwords only interactively. If trust still fails, inspect the certificate chain and trust configuration before continuing. Warning-free login was not confirmed in the captured evidence.

Password rotation succeeded using `argocd account update-password`. Verify the new password over trusted TLS before removing the bootstrap Secret. See [Argo CD security runbook](argocd-security.md). The initial Secret deletion was not independently confirmed.

## 5. Git commit pushed but replicas do not change

**Observed:** The demo Deployment remained at two replicas after a commit changed the desired count to three. Argo CD reported Synced against the previously evaluated revision.

```bash
git ls-remote origin refs/heads/main
kubectl get application nginx-demo -n argocd \
  -o jsonpath='{.status.sync.revision}{"\n"}{.status.sync.status}{"\n"}{.status.reconciledAt}{"\n"}'
kubectl get cm argocd-cm -n argocd -o yaml | grep -E 'timeout.reconciliation'
date -u
```

Captured evidence:

| Field | Observed value |
|---|---|
| Remote main | `b14ed9fca44b90d551d8b1a14be9cefd0ca914bc` |
| Evaluated revision | `229579e35dedb8eab134db3534e9a67faf4da47e` |
| Sync status | Synced |
| Last reconciliation | `2026-12-06T03:52:49Z` |
| Reconciliation interval | `120s` |
| Jitter | `60s` |

**Resolution:** No manual sync or webhook was needed. The operator later confirmed three ready replicas after automatic reconciliation. The final evaluated revision was not captured in the transcript.

The configured polling cadence is normally two to three minutes; this is not a guaranteed end-to-end deployment deadline. Repository access, queues and rollout readiness can add delay.

If the application remains stale beyond the normal polling cycle, inspect conditions and controller logs:

```bash
kubectl describe application nginx-demo -n argocd
kubectl logs -n argocd statefulset/argocd-application-controller --since=15m
kubectl logs -n argocd deployment/argocd-repo-server --since=15m
```

Confirm the branch, source directory, automated sync policy and repository access. A manual refresh can isolate detection problems; manual sync should not be used to claim that automated reconciliation was validated.

The demo has since been deleted. Substitute an existing Application name when reusing these diagnostics.

## 6. Synced but Progressing or Degraded

Sync status describes desired versus evaluated live configuration. Health status describes resource health. They are separate signals.

```bash
kubectl get applications -n argocd
kubectl get deployment,pods,svc -n demo
kubectl get events -n demo --sort-by=.lastTimestamp
kubectl describe deployment nginx-demo -n demo
```

**Observed:** The initial demo was Synced and Progressing with two running but unready Pods at age 10 seconds. At age 43 seconds both Pods were ready, with zero restarts, and the Application was Healthy. This was consistent with normal startup and readiness checks.

If progression persists, inspect scheduling, image pulls, probe failures, resource constraints and container logs. Do not disable health probes merely to obtain a Healthy status.

The pruning test also demonstrated that Synced and Healthy can coexist with an intentionally removed Service. Application health is not a substitute for end-to-end service availability monitoring.

## 7. Application teardown and missing Git source paths

Removing the last tracked file from a source directory can make the directory disappear from Git. Argo CD also protects against automated pruning of all resources by default unless explicitly configured otherwise.

For a disposable, independently registered Application, the lab used cascading deletion instead of temporary cleanup manifests:

```bash
kubectl patch application nginx-demo -n argocd --type merge \
  -p '{"metadata":{"finalizers":["resources-finalizer.argocd.argoproj.io"]}}'
kubectl delete application nginx-demo -n argocd
kubectl delete namespace demo
```

These are destructive operations. Confirm the Application and namespace are dedicated to the intended workload, inspect existing finalizers before patching, and preserve unrelated finalizers. If managed by a parent Application, remove its desired declaration through the parent workflow to prevent recreation. Never delete a shared namespace as a shortcut.

**Observed:** The finalizer patch emitted a naming-convention warning but succeeded. Application and dedicated namespace deletion succeeded. The operator confirmed Git cleanup afterward. The temporary cleanup manifest was not deployed.

If deletion stalls, inspect Application conditions, finalizers and controller logs. Do not force-remove finalizers as a routine fix; doing so may orphan resources.

## 8. kubectl Tab completion missing

Management-node Bash completion was added as an operational productivity improvement:

```bash
sudo apt install -y bash-completion
mkdir -p ~/.local/share/bash-completion/completions
kubectl completion bash > ~/.local/share/bash-completion/completions/kubectl
source /usr/share/bash-completion/bash_completion
source ~/.local/share/bash-completion/completions/kubectl
```

For the `k` alias, ensure the kubectl completion function is loaded before registering the alias completion. Add once to the interactive Bash configuration, after Bash completion initialization:

```bash
alias k=kubectl
source ~/.local/share/bash-completion/completions/kubectl
complete -o default -F __start_kubectl k
```

Test in a fresh SSH session. Avoid repeatedly appending duplicate entries. This affects the management user's shell only, not cluster state.

## Operational follow-up

- Verify trusted CLI login and bootstrap Secret removal.
- Validate CLI binary checksums against trusted release metadata; version verification alone is not integrity verification.
- Replace static gateway endpoints and self-signed certificates with managed discovery and certificate lifecycle when appropriate.
- Add monitoring for GitOps sync and health, reconciliation failures, gateway errors and certificate expiry.
- Protect future Prometheus and Alertmanager endpoints with authentication before exposing them.
- Validate recovery and failover separately; the current single gateway and single control plane are availability limitations.

## References within the repository

- `gitops/bootstrap/argocd/values.yaml`
- `gitops/bootstrap/argocd/README.md`
- `infrastructure/nginx/argocd.conf`
- `infrastructure/nginx/README.md`
- [GitOps lifecycle runbook](gitops-lifecycle.md)
- [Argo CD security runbook](argocd-security.md)


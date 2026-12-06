# GitOps Lifecycle Validation Runbook

## Purpose and scope

Validate Argo CD reconciliation, drift correction, scaling, pruning and Git-based recovery using a disposable NGINX workload. The exercise was performed on the Kubernetes SRE platform on 6 December 2026. The demo has since been removed; its manifests and changes remain in Git history. This runbook is a reproducible exercise, not a declaration of production readiness.

## Prerequisites

- Management node with authenticated `kubectl` access to the cluster.
- Argo CD installed in the `argocd` namespace (chart 10.20.4, application v3.6.4 in the tested environment).
- Git access to `https://github.com/srujith07/kubernetes-sre-platform.git` and permission to push to `main` for this lab.
- Available worker capacity and registry access for the demo image.
- No existing Application named `nginx-demo` or unrelated resources in the dedicated `demo` namespace.

Run from the repository root. Start with a clean working tree. In production, use reviewed pull requests and restricted AppProjects rather than unrestricted direct pushes.

```bash
git status --short
kubectl get nodes
kubectl get pods -n argocd
kubectl get applications -n argocd
kubectl get namespace demo --ignore-not-found
```

## Architecture

```text
GitHub main branch (desired state)
          |
          | outbound Git polling
          v
Argo CD application controller / repository server
          |
          | reconcile Kubernetes resources
          v
Demo namespace: Deployment -> Pods, ClusterIP Service -> ready Pods
```

Git polling does not require an inbound GitHub webhook. The management gateway is independent of the demo workload. No public Service, ingress, security group change or port forwarding is required.

## 1. Define the desired state

```bash
mkdir -p gitops/applications gitops/workloads/nginx-demo
```

`gitops/workloads/nginx-demo/deployment.yaml`:

```yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx-demo
  labels:
    app: nginx-demo
spec:
  replicas: 2
  selector:
    matchLabels:
      app: nginx-demo
  template:
    metadata:
      labels:
        app: nginx-demo
    spec:
      containers:
        - name: nginx
          image: nginx:1.28.0
          ports:
            - name: http
              containerPort: 80
          resources:
            requests:
              cpu: 50m
              memory: 32Mi
            limits:
              cpu: 200m
              memory: 128Mi
          readinessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 5
            periodSeconds: 10
          livenessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 10
            periodSeconds: 10
```

The image tag is the historical test version, not a recommendation for current production use. Review vulnerabilities and use an approved immutable digest for production workloads. Resource values are lab sizing choices.

`gitops/workloads/nginx-demo/service.yaml`:

```yaml
---
apiVersion: v1
kind: Service
metadata:
  name: nginx-demo
  labels:
    app: nginx-demo
spec:
  type: ClusterIP
  selector:
    app: nginx-demo
  ports:
    - name: http
      protocol: TCP
      port: 80
      targetPort: http
```

`gitops/applications/nginx-demo.yaml`:

```yaml
---
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: nginx-demo
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/srujith07/kubernetes-sre-platform.git
    targetRevision: main
    path: gitops/workloads/nginx-demo
  destination:
    server: https://kubernetes.default.svc
    namespace: demo
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

`prune` removes managed resources deleted from Git; `selfHeal` corrects live drift. `CreateNamespace=true` allows namespace creation. The default project is permissive and was used for this isolated lab. Automatic pruning of an entirely empty application is not enabled.

## 2. Register and validate automated deployment

```bash
git add gitops/workloads/nginx-demo/ gitops/applications/nginx-demo.yaml
git diff --cached --stat
git commit -m "feat(gitops): define nginx demo application with automated sync, pruning and self-healing"
git push origin main
kubectl apply -f gitops/applications/nginx-demo.yaml
kubectl get applications -n argocd
kubectl get deployment,pods,svc -n demo
```

Only the Application is registered manually; Argo CD creates the workload. Initial observed state was `Synced / Progressing`, with two running but not ready Pods and a ClusterIP Service. Subsequent observation at Pod age 43 seconds showed `Synced / Healthy`, two `1/1 Running` Pods and zero restarts.

Sync describes desired versus observed configuration; health describes resource health. Neither alone proves end-to-end availability. No independent HTTP request through the demo Service was recorded.

## 3. Introduce live configuration drift

```bash
kubectl scale deployment nginx-demo -n demo --replicas=4
kubectl get deployment nginx-demo -n demo -w
```

Press Ctrl+C after reconciliation. Git remains at two replicas. Argo CD should restore the live Deployment specification to two. The operator reported two replicas after the test; the transient four-replica state and controller event were not captured. For stronger repeatable evidence, capture the successful scale command, watch output and Application events.

Deleting a Pod would test the Kubernetes Deployment controller instead; changing the Deployment replica specification tests Argo CD reconciliation. The imperative scale command is intentional fault injection only.

## 4. Scale through Git

Edit `gitops/workloads/nginx-demo/deployment.yaml` and change only `replicas: 2` to `replicas: 3`.

```bash
git diff -- gitops/workloads/nginx-demo/deployment.yaml
git add gitops/workloads/nginx-demo/deployment.yaml
git commit -m "feat(demo): scale nginx replicas from two to three through GitOps"
git push origin main
kubectl get deployment nginx-demo -n demo -w
```

Do not manually refresh or sync during this test. Expected and operator-confirmed outcome: `3/3` ready replicas after polling. Exit the watch with Ctrl+C and check Application status.

### Troubleshooting: latest commit not yet reconciled

The initial watch showed two replicas. Comparing remote and observed revisions revealed:

| Source | Observed revision |
| --- | --- |
| GitHub main | `b14ed9fca44b90d551d8b1a14be9cefd0ca914bc` |
| Argo CD last evaluated | `229579e35dedb8eab134db3534e9a67faf4da47e` |

Argo CD reported Synced against its previously evaluated revision. Last observed reconciliation timestamp was `2026-12-06T03:52:49Z`.

```bash
git ls-remote origin refs/heads/main
kubectl get application nginx-demo -n argocd \
  -o jsonpath='{.status.sync.revision}{"\n"}{.status.sync.status}{"\n"}{.status.reconciledAt}{"\n"}'
kubectl get configmap argocd-cm -n argocd -o yaml | grep -E 'timeout.reconciliation'
date -u
```

Actual ConfigMap settings were `timeout.reconciliation: 120s` and `timeout.reconciliation.jitter: 60s`. The nominal polling interval is two to three minutes; this is not a guaranteed end-to-end deployment deadline. The operator subsequently confirmed three ready replicas without a manual sync. The final revision and exact reconciliation latency were not captured.

If reconciliation remains stalled beyond the normal polling interval, inspect Application conditions, repository connectivity and logs before changing configuration:

```bash
kubectl describe application nginx-demo -n argocd
kubectl logs -n argocd statefulset/argocd-application-controller --since=10m
kubectl logs -n argocd deployment/argocd-repo-server --since=10m
```

Avoid posting logs containing sensitive information publicly. These log commands are suggested diagnostics, not steps required in the observed incident.

## 5. Validate automated pruning

```bash
git rm gitops/workloads/nginx-demo/service.yaml
git diff --cached --stat
git commit -m "test(gitops): remove nginx service to validate automated pruning"
git push origin main
kubectl get svc -n demo -w
```

After deletion, exit the watch and verify:

```bash
kubectl get applications -n argocd
kubectl get deployment,pods,svc -n demo
```

Observed: `Synced / Healthy`, Deployment `3/3`, three ready Pods with zero restarts, and no Service listed. The workload remained running but lost its stable Service endpoint. Pruning was performed by Argo CD rather than direct Kubernetes deletion.

## 6. Validate Git-based recovery

```bash
git log -1 --oneline
```

Only if HEAD is the Service-removal test commit, with a clean working tree:

```bash
git revert --no-edit HEAD
git push origin main
kubectl get svc -n demo -w
```

Otherwise, identify and revert the specific deletion commit rather than reverting unrelated work. The operator confirmed that the Service was recreated. A replacement Service may have a different ClusterIP. This demonstrates recovery of declarative configuration, not restoration of persistent application data or an Argo CD historical rollback operation.

## 7. Tear down the disposable application

The demo was removed after validation to free resources for monitoring. Prefer cascading Application deletion before removing its source directory. Verify the Application owns only the disposable resources and that the namespace contains no unrelated workloads.

```bash
kubectl describe application nginx-demo -n argocd
kubectl get all -n demo
kubectl get application nginx-demo -n argocd -o jsonpath='{.metadata.finalizers}'
```

If other finalizers exist, preserve them rather than replacing them blindly. For an Application without other finalizers, the tested procedure was:

```bash
kubectl patch application nginx-demo -n argocd --type merge \
  -p '{"metadata":{"finalizers":["resources-finalizer.argocd.argoproj.io"]}}'
kubectl delete application nginx-demo -n argocd
kubectl delete namespace demo
```

A Kubernetes warning about the finalizer name was observed, but patch and deletion succeeded. Do not forcibly remove finalizers if cascading deletion stalls; investigate the controller and resource ownership first. Namespace deletion is destructive and appropriate only for this dedicated demo namespace.

Remove the manifests from Git after deletion:

```bash
git rm -r gitops/workloads/nginx-demo/
git rm gitops/applications/nginx-demo.yaml
git diff --cached --stat
git commit -m "chore(gitops): remove completed nginx demo application"
git push origin main
```

During the original session, workload files were staged for deletion before the Application was removed, and an unnecessary temporary cleanup ConfigMap manifest was created locally. It was never pushed or deployed; it was removed before the final commit. The streamlined order above avoids that extra step. Deleting the source directory while an active Application still references it may cause manifest-generation errors; automated pruning of all resources also requires explicit allowance for an empty application.

Verify cleanup:

```bash
kubectl get application nginx-demo -n argocd --ignore-not-found
kubectl get namespace demo --ignore-not-found
git status --short
```

The original operator confirmed Application and namespace deletion and Git cleanup. The commands above are additional repeatable post-cleanup checks. The management node NGINX gateway is unrelated and must not be deleted.

## Validation summary

| Test | Result and evidence |
| --- | --- |
| Repository integration and automated deployment | Observed Synced, resources created |
| Application health | Observed Healthy, two ready Pods |
| Drift correction | Operator reported two replicas after manual scale; transient state not captured |
| Git-based scaling | Operator confirmed three ready replicas after polling |
| Automated pruning | Observed no Service, three ready Pods |
| Git-based recovery | Operator confirmed Service recreation |
| Cascading cleanup | Application and namespace deletion output captured; Git cleanup confirmed |

## Operational lessons and next steps

- Git is the desired-state authority; avoid manual workload changes outside controlled tests.
- Compare evaluated Git revisions before treating a Synced status as proof that the newest commit has been deployed.
- Health probes and application health complement synchronization status, but end-to-end availability requires additional checks.
- Automated pruning is destructive: review Git deletions and restrict application ownership.
- Preserve audit history through Git revert rather than rewriting shared history.
- Production extensions include restricted AppProjects and RBAC, reviewed changes, immutable images, monitoring and alerting, tested backup/restore, and highly available infrastructure where required.
- Monitoring and logging are separate milestones. Argo CD OutOfSync alerting, Slack delivery and disaster recovery have not been validated by this exercise.

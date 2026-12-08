# NGINX HTTPS Management Gateway

## Overview

NGINX provides a centralized HTTPS entry point for the
Kubernetes SRE platform.

It runs on the dedicated Ubuntu management node, outside
the Kubernetes cluster, and forwards requests to private
Kubernetes NodePort Services.

The gateway provides access to:

- Argo CD
- Prometheus
- Grafana
- Alertmanager

This architecture avoids deploying an additional Kubernetes
ingress controller or AWS load balancer for the laboratory
environment.

The implementation follows production-oriented engineering
practices within a cost-optimized Kubernetes lab, with
explicit security and availability trade-offs.

## Architecture

```mermaid
flowchart TD
    User[Administrator Browser]
    User -->|HTTPS 443| Gateway[NGINX Management Node]

    subgraph Kubernetes Cluster
        W1[Worker 01]
        W2[Worker 02]

        Argo[Argo CD]
        Grafana[Grafana]
        Prometheus[Prometheus]
        Alertmanager[Alertmanager]

        W1 --> Argo
        W1 --> Grafana
        W1 --> Prometheus
        W1 --> Alertmanager

        W2 --> Argo
        W2 --> Grafana
        W2 --> Prometheus
        W2 --> Alertmanager
    end

    Gateway -->|Private NodePorts| W1
    Gateway -->|Private NodePorts| W2

    Grafana --> Prometheus
    Grafana --> Alertmanager
```

NGINX uses both Kubernetes worker nodes as upstream
network entry points.

Kubernetes Service routing forwards requests to the
appropriate application Pods.

The use of two worker upstreams does not make the
single-replica backend applications highly available.

## Infrastructure Configuration

| Parameter | Value |
|---|---|
| Operating system | Ubuntu 24.04 LTS |
| NGINX version observed | 1.24.0 |
| Deployment location | Dedicated EC2 management node |
| Management private IP | 10.11.48.158 |
| Worker 01 private IP | 10.11.48.155 |
| Worker 02 private IP | 10.11.48.74 |
| Frontend protocol | HTTPS |
| Frontend port | 443 |
| TLS protocols | TLS 1.2 and TLS 1.3 |
| Certificate type | Self-signed |
| Routing mechanism | Application URL paths |
| Availability profile | Non-HA |

Private addresses are specific to the deployed lab
environment and must be reviewed following infrastructure
reconstruction.

The management node uses a dynamically assigned public
IPv4 address that can change after EC2 stop/start cycles.

## Dashboard Routes

| Application | URL Path | NodePort | Backend Protocol | Authentication |
|---|---|---:|---|---|
| Argo CD | /argo/ | 30443 | HTTPS | Native |
| Grafana | /grafana/ | 30300 | HTTP | Native |
| Prometheus | /prometheus/ | 30090 | HTTP | NGINX Basic Auth |
| Alertmanager | /alertmanager/ | 30093 | HTTP | NGINX Basic Auth |

All four dashboard routes have been implemented.

The root URL redirects to Argo CD.

Unknown application paths return HTTP 404.

### Access URLs

```text
https://<management-public-ip>/argo/
https://<management-public-ip>/grafana/
https://<management-public-ip>/prometheus/
https://<management-public-ip>/alertmanager/
```

Replace the placeholder with the management node's
current public IPv4 address.

Kibana and centralized logging routes are not part of
the final implementation scope.

## Network Security

The gateway architecture separates external access
from private Kubernetes service connectivity.

### Management Security Group

Security group:

```text
sre-management-sg
```

Intended inbound access:

| Protocol | Port | Source |
|---|---:|---|
| TCP | 22 | Administrator trusted public IP |
| TCP | 443 | Administrator trusted public IP |

SSH and HTTPS access must remain restricted.

Public HTTP access is not required.

### Kubernetes Security Group

Security group:

```text
sre-k8s-cluster-sg
```

Management gateway connectivity:

| Protocol | Port | Source |
|---|---:|---|
| TCP | 30443 | Management security group |
| TCP | 30300 | Management security group |
| TCP | 30090 | Management security group |
| TCP | 30093 | Management security group |

Existing SSH, Kubernetes API and cluster-internal
networking rules must be preserved.

Dashboard NodePorts must not be exposed directly
to the public internet.

No broad public NodePort range is required.

The cluster security group retains its existing
self-referencing rules for intra-cluster traffic.

Consequently, gateway authentication does not prevent
direct access from permitted internal cluster sources.

Security group restrictions should be independently
verified in AWS.

Successful management-node connectivity alone does not
prove that unauthorized network sources are blocked.

### Auxiliary NodePorts

Prometheus and Alertmanager Services also contain
configuration-reloader ports.

Kubernetes automatically allocated additional
NodePorts for these auxiliary endpoints.

These ports are not required for dashboard access
and are not intentionally exposed through the
management gateway security group rules.

## NGINX Installation

Install NGINX on the management node:

```bash
sudo apt update

sudo apt install -y nginx

sudo systemctl enable --now nginx

nginx -v
```

Verify the service:

```bash
sudo systemctl is-active nginx
```

The NGINX configuration is maintained in Git at:

```text
infrastructure/nginx/argocd.conf
```

Although the filename reflects its original Argo CD
purpose, the configuration now implements the complete
management dashboard gateway.

The configuration file is the authoritative source
for gateway routing.

## Frontend TLS Configuration

The management gateway uses a self-signed TLS
certificate containing the public IPv4 address
in its Subject Alternative Name.

Certificate files:

```text
/etc/nginx/certs/platform.crt
/etc/nginx/certs/platform.key
```

### Generate the Frontend Certificate

Generate a certificate only during initial provisioning
or deliberate certificate replacement.

Set PUBLIC_IP to the current management public address.

```bash
PUBLIC_IP="<current-management-public-ip>"

sudo install -d -m 755 /etc/nginx/certs

sudo openssl req -x509 -nodes -days 365 \
  -newkey rsa:2048 \
  -keyout /etc/nginx/certs/platform.key \
  -out /etc/nginx/certs/platform.crt \
  -subj "/CN=${PUBLIC_IP}" \
  -addext "subjectAltName=IP:${PUBLIC_IP}"
```

Configure file permissions:

```bash
sudo chmod 600 /etc/nginx/certs/platform.key

sudo chmod 644 /etc/nginx/certs/platform.crt
```

The private key must never be committed to Git.

Certificate replacement should be performed during
a controlled maintenance operation.

Back up the existing certificate and key securely
if rollback is required.

### Certificate Validation

```bash
openssl x509 \
  -in /etc/nginx/certs/platform.crt \
  -noout -subject -issuer -dates -ext subjectAltName
```

Verify that:

- The certificate is within its validity period.
- The Subject Alternative Name matches the gateway address.
- The private key has restricted filesystem permissions.
- The certificate is trusted by authorized clients.

### Browser Certificate Trust

The laboratory uses self-signed certificates rather
than certificates issued by a publicly trusted CA.

Browser trust configuration was deferred during
initial implementation.

A browser certificate warning must not be treated
as evidence that the endpoint has been authenticated.

Establish certificate trust before transmitting
administrator credentials.

For production, prefer stable DNS names and publicly
trusted or organization-managed certificates with
automated renewal.

## Argo CD Backend TLS

Argo CD retains its native HTTPS configuration.

The relevant Helm parameter is:

```yaml
configs:
  params:
    server.insecure: false
```

NGINX terminates frontend TLS and establishes
a separate verified TLS connection to Argo CD.

The backend trust certificate is stored at:

```text
/etc/nginx/certs/argocd-backend.crt
```

### Retrieve the Backend Certificate

Export only the public certificate using authorized
Kubernetes access:

```bash
kubectl get secret argocd-secret -n argocd \
  -o jsonpath='{.data.tls\.crt}' \
  | base64 -d \
  | sudo tee /etc/nginx/certs/argocd-backend.crt \
  > /dev/null
```

This command reflects the certificate location used
by the deployed laboratory installation.

Installations using a dedicated argocd-server-tls
Secret may require a different extraction procedure.

Do not export the backend private key.

Verify the certificate:

```bash
openssl x509 \
  -in /etc/nginx/certs/argocd-backend.crt \
  -noout -subject -issuer -dates -ext subjectAltName
```

Confirm the certificate identity against the actual
Argo CD server before establishing trust.

### Backend Certificate Identity

NGINX uses the internal service hostname for SNI
and certificate verification:

```text
argocd-server.argocd.svc.cluster.local
```

Certificate verification uses the service hostname
rather than the worker node IP address.

The relevant NGINX directives are:

```nginx
proxy_ssl_verify on;
proxy_ssl_trusted_certificate /etc/nginx/certs/argocd-backend.crt;
proxy_ssl_server_name on;
proxy_ssl_name argocd-server.argocd.svc.cluster.local;
```

Refresh the trusted certificate if the Argo CD
backend certificate is replaced.

### Validate Both Worker Endpoints

```bash
for ip in 10.11.48.155 10.11.48.74; do
  curl -I \
    --cacert /etc/nginx/certs/argocd-backend.crt \
    --resolve "argocd-server.argocd.svc.cluster.local:30443:$ip" \
    https://argocd-server.argocd.svc.cluster.local:30443/argo/
done
```

Both worker HTTPS NodePorts were successfully
validated during implementation.

## Monitoring Backend Transport

Prometheus, Grafana and Alertmanager use private
HTTP connections between NGINX and their Kubernetes
NodePort Services.

External browser connections use HTTPS.

The distinction is important:

| Connection | Encryption |
|---|---|
| Browser to NGINX | HTTPS |
| NGINX to Argo CD | Verified HTTPS |
| NGINX to Grafana | Private HTTP |
| NGINX to Prometheus | Private HTTP |
| NGINX to Alertmanager | Private HTTP |

The monitoring transport configuration does not
provide end-to-end TLS encryption.

Private HTTP is an explicit laboratory trade-off.

Production implementations should evaluate backend
TLS, stronger network isolation and application-level
authentication and authorization.

## Dashboard Authentication

Authentication responsibilities are separated
according to application capabilities.

### Argo CD

Argo CD uses native administrator authentication.

The initial administrator password was rotated
during implementation.

Credentials are not maintained in the gateway
configuration or repository.

### Grafana

Grafana uses native administrator authentication.

Anonymous authentication and user self-registration
are disabled.

Administrator credentials are maintained in a
dedicated Kubernetes Secret:

```text
monitoring-grafana-admin
```

The monitoring Helm values reference the Secret
without storing actual credential values in Git.

### Prometheus and Alertmanager

Prometheus and Alertmanager are protected externally
using NGINX Basic Authentication.

Both routes reference the same authentication file:

```text
/etc/nginx/.htpasswd
```

The shared authentication mechanism is suitable
for the single-administrator lab.

It does not provide application-specific roles
or fine-grained authorization.

### Create the Authentication File

Install the password management utility:

```bash
sudo apt install -y apache2-utils
```

Create the authentication file:

```bash
sudo htpasswd -cB /etc/nginx/.htpasswd monitoring-admin
```

Enter a strong password interactively.

The password must not be supplied directly on the
command line or committed to the repository.

The -B option generates a bcrypt password hash.

The -c option creates a new file and can overwrite
an existing authentication file.

Use it only during initial creation.

For an existing file, rotate the password without
the -c option:

```bash
sudo htpasswd -B /etc/nginx/.htpasswd monitoring-admin
```

Configure restricted permissions:

```bash
sudo chown root:www-data /etc/nginx/.htpasswd

sudo chmod 640 /etc/nginx/.htpasswd
```

Verify permissions without displaying credentials:

```bash
sudo ls -l /etc/nginx/.htpasswd
```

### NGINX Authentication Configuration

Both protected location blocks contain:

```nginx
auth_basic "Monitoring Platform";
auth_basic_user_file /etc/nginx/.htpasswd;
```

NGINX rejects unauthenticated requests before
forwarding them to the application backend.

Basic Authentication must be used over a trusted
HTTPS connection.

The password file contains password hashes rather
than plaintext credentials, but must still be
treated as sensitive.

### Authentication Boundaries

Gateway authentication protects requests passing
through NGINX.

It does not enforce authentication for direct
in-cluster connections to Prometheus or Alertmanager.

The current implementation also does not explicitly
remove the Basic Authentication Authorization header
before forwarding requests to these HTTP backends.

This is a security improvement opportunity for
future gateway hardening.

The four dashboards share a single browser origin.

Path-based routing does not provide the same security
isolation as separate application origins.

Production implementations should evaluate dedicated
hostnames and centralized identity management.

## Application Subpath Configuration

NGINX preserves each application URL prefix
when forwarding requests to the upstream service.

Application configurations must therefore use
matching external URLs and route prefixes.

### Argo CD

Configuration file:

```text
gitops/bootstrap/argocd/values.yaml
```

Relevant settings:

```yaml
configs:
  cm:
    url: "https://<management-public-ip>/argo"

  params:
    server.insecure: false
    server.rootpath: /argo
    server.basehref: /argo
```

Argo CD uses HTTPS NodePort 30443.

The HTTP NodePort 30080 is not used by the gateway.

### Prometheus

Configuration file:

```text
gitops/workloads/monitoring/values.yaml
```

Relevant settings:

```yaml
prometheus:
  prometheusSpec:
    externalUrl: "https://<management-public-ip>/prometheus/"
    routePrefix: /prometheus
```

Prometheus uses NodePort 30090.

### Grafana

Relevant settings:

```yaml
grafana:
  grafana.ini:
    server:
      root_url: "https://<management-public-ip>/grafana/"
      serve_from_sub_path: true
```

Grafana uses NodePort 30300.

The Grafana ServiceMonitor also uses the application
subpath:

```yaml
grafana:
  serviceMonitor:
    enabled: true
    path: /grafana/metrics
```

This prevents metrics scraping from being redirected
to the external gateway.

### Alertmanager

Relevant settings:

```yaml
alertmanager:
  alertmanagerSpec:
    externalUrl: "https://<management-public-ip>/alertmanager/"
    routePrefix: /alertmanager
```

Alertmanager uses NodePort 30093.

The public IP placeholders above are illustrative.

The actual Helm values must contain the deployed
gateway address.

## NGINX Upstream Configuration

The gateway defines dedicated upstream groups
for each application.

| Upstream | Worker 01 Port | Worker 02 Port |
|---|---:|---:|
| argocd_backend | 30443 | 30443 |
| prometheus_backend | 30090 | 30090 |
| grafana_backend | 30300 | 30300 |
| alertmanager_backend | 30093 | 30093 |

Both worker nodes were validated as reachable
for all three monitoring NodePorts.

The upstream groups use the default NGINX
round-robin selection behavior.

Kubernetes Service routing performs backend
Pod selection independently.

The existence of multiple upstream worker
addresses does not guarantee application availability.

No active upstream health-check or failover
timing benchmark was performed.

### URI Preservation

Upstream proxy_pass URLs intentionally omit
a trailing URI slash.

For example:

```nginx
location /grafana/ {
    proxy_pass http://grafana_backend;
}
```

This preserves the /grafana/ request prefix.

Removing or rewriting application prefixes
incorrectly can cause:

- Broken dashboard assets.
- Redirect loops.
- HTTP 404 responses.
- Authentication failures.
- Incorrect metrics scraping paths.

### Common Proxy Settings

The gateway configuration centralizes common
proxy settings at the server level:

```nginx
proxy_http_version 1.1;

proxy_set_header Host $http_host;
proxy_set_header X-Real-IP $remote_addr;
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $scheme;

proxy_connect_timeout 5s;
proxy_read_timeout 60s;
proxy_send_timeout 60s;
```

Forwarded headers communicate request context
to the upstream applications.

Dedicated Grafana Live WebSocket upgrade handling
has not been configured or independently validated.

The authoritative executable configuration remains:

```text
infrastructure/nginx/argocd.conf
```

## Configuration Activation

The existing laboratory implementation uses
symbolic links to the repository configuration.

For initial setup, execute from the repository root:

```bash
sudo ln -s "$PWD/infrastructure/nginx/argocd.conf" \
  /etc/nginx/sites-available/argocd.conf

sudo ln -s /etc/nginx/sites-available/argocd.conf \
  /etc/nginx/sites-enabled/argocd.conf
```

Skip links that already exist.

Verify the active links:

```bash
ls -l /etc/nginx/sites-available/argocd.conf

ls -l /etc/nginx/sites-enabled/argocd.conf
```

### Validate and Reload

```bash
sudo nginx -t && sudo systemctl reload nginx
```

Verify service status:

```bash
sudo systemctl is-active nginx
```

The configuration must pass syntax validation
before reloading.

A successful syntax test does not guarantee
that upstream services are reachable.

### Configuration Ownership Consideration

The symbolic-link approach simplifies configuration
management in this lab.

However, allowing a user-writable repository checkout
to control configuration loaded by a privileged NGINX
process introduces a security risk.

Production deployments should install reviewed
configuration as root-owned files using an authorized
deployment mechanism.

## Private Backend Connectivity Validation

Before exposing the monitoring routes, private
connectivity was tested through both worker nodes.

```bash
for NODE in 10.11.48.155 10.11.48.74; do
  echo "========== $NODE =========="

  curl -fsS --max-time 5 \
    "http://$NODE:30090/prometheus/-/ready"
  echo

  curl -fsS --max-time 5 \
    "http://$NODE:30300/grafana/api/health"
  echo

  curl -fsS --max-time 5 \
    "http://$NODE:30093/alertmanager/-/ready"
  echo
done
```

Recorded results:

| Application | Worker 01 | Worker 02 |
|---|---|---|
| Prometheus | Ready | Ready |
| Grafana | Database OK | Database OK |
| Alertmanager | OK | OK |

All six monitoring connectivity checks passed.

This validated private network connectivity,
NodePort routing and application readiness.

It did not establish backend encryption or
high availability.

## HTTPS Gateway Validation

The management node can test its own HTTPS
gateway through the loopback interface without
depending on public-IP routing.

Set the current public IPv4 address:

```bash
PUBLIC_IP="<current-management-public-ip>"
```

Execute:

```bash
for PATH_NAME in argo grafana prometheus alertmanager; do
  echo "========== $PATH_NAME =========="

  curl -sS -o /dev/null \
    -w "HTTP Status: %{http_code}\n" \
    --cacert /etc/nginx/certs/platform.crt \
    --resolve "${PUBLIC_IP}:443:127.0.0.1" \
    "https://${PUBLIC_IP}/$PATH_NAME/"
done
```

Recorded results:

| Application | HTTP Status | Interpretation |
|---|---:|---|
| Argo CD | 200 | Login page accessible |
| Grafana | 302 | Login redirect |
| Prometheus | 401 | Authentication required |
| Alertmanager | 401 | Authentication required |

The 401 responses are expected for unauthenticated
Prometheus and Alertmanager requests.

These results were reproduced following the EC2
stop/start recovery procedure.

Certificate verification remained enabled.

The curl insecure option was not required.

This test validates local gateway behavior but
does not independently validate public network
reachability.

## Authenticated Access Validation

### Prometheus

```bash
curl -fsS \
  --user monitoring-admin \
  --cacert /etc/nginx/certs/platform.crt \
  --resolve "${PUBLIC_IP}:443:127.0.0.1" \
  "https://${PUBLIC_IP}/prometheus/-/ready"
```

Expected response:

```text
Prometheus Server is Ready.
```

### Alertmanager

```bash
curl -fsS \
  --user monitoring-admin \
  --cacert /etc/nginx/certs/platform.crt \
  --resolve "${PUBLIC_IP}:443:127.0.0.1" \
  "https://${PUBLIC_IP}/alertmanager/-/ready"
```

Expected response:

```text
OK
```

Both authenticated checks were reported as
successfully completed during initial implementation.

### Grafana

```bash
curl -fsS \
  --user admin \
  --cacert /etc/nginx/certs/platform.crt \
  --resolve "${PUBLIC_IP}:443:127.0.0.1" \
  "https://${PUBLIC_IP}/grafana/api/user" \
  | jq '{login, isGrafanaAdmin}'
```

Recorded response:

```json
{
  "login": "admin",
  "isGrafanaAdmin": true
}
```

The command prompts for the password interactively.

Authenticated Grafana administrator access was
successfully validated following credential rotation.

Explicit rejection of the previous Grafana password
was not recorded.

### Argo CD

The external Argo CD login page was confirmed
to load during implementation.

Authenticated CLI access and password rotation
were performed through a private backend endpoint.

Authenticated CLI operations through the NGINX
gateway were not independently validated.

## EC2 Stop/Start Recovery

The EC2 instances were stopped between development
sessions to reduce AWS compute costs.

Following startup, the management node received
a different public IPv4 address.

The Kubernetes nodes retained their private
IP addresses.

Consequently, the upstream worker configurations
did not require modification during the observed
recovery cycles.

### Retrieve the Current Public IP

Execute on the management node using IMDSv2:

```bash
TOKEN=$(curl -fsS -X PUT \
  "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 60")

PUBLIC_IP=$(curl -fsS \
  -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/public-ipv4)

echo "$PUBLIC_IP"

unset TOKEN
```

### Configuration Files Requiring Updates

| File | Required Change |
|---|---|
| infrastructure/nginx/argocd.conf | NGINX server_name |
| gitops/bootstrap/argocd/values.yaml | Argo CD external URL |
| gitops/workloads/monitoring/values.yaml | Prometheus, Grafana and Alertmanager URLs |

The frontend certificate must also be regenerated
if its IP identity no longer matches the gateway.

The Argo CD backend certificate does not require
replacement solely because the management public
IP has changed.

### Recovery Workflow

1. Verify Kubernetes node and Pod health.
2. Verify API server readiness.
3. Verify Argo CD Application health.
4. Retrieve the current management public IP.
5. Update the affected repository configurations.
6. Regenerate the frontend certificate.
7. Validate and reload NGINX.
8. Upgrade Argo CD using the pinned Helm chart.
9. Commit monitoring URL changes through GitOps.
10. Verify the reconciled Git revision.
11. Validate all dashboard endpoints.
12. Commit the remaining gateway and bootstrap changes.
13. Establish client trust for the replacement certificate.
14. Verify authenticated access where required.

The recovery procedure was successfully exercised
during the laboratory implementation.

No Ansible rerun or Kubernetes reinstallation
was required for the observed stop/start recovery.

The procedure remains manual.

A stable public endpoint and DNS-based certificate
identity would reduce operational maintenance.

## Troubleshooting

### NGINX Configuration Failure

```bash
sudo nginx -t

sudo systemctl status nginx --no-pager
```

Correct configuration errors before attempting
another reload.

### Backend Timeout or HTTP 502/504

Verify the corresponding application:

```bash
kubectl get pods,svc -n argocd

kubectl get pods,svc -n monitoring
```

Inspect Service endpoints:

```bash
kubectl get endpointslices -n argocd

kubectl get endpointslices -n monitoring
```

Check direct worker NodePort connectivity.

Inspect security group rules and NGINX logs:

```bash
sudo tail -n 50 /var/log/nginx/error.log
```

Investigate the affected upstream before
restarting components.

### TLS Certificate Failure

Check:

- Certificate validity period.
- Subject Alternative Name.
- Current gateway public IP.
- Trusted certificate configuration.
- Backend SNI.
- Backend certificate replacement.

Do not bypass certificate verification as
a permanent corrective action.

### HTTP 401 Responses

For Prometheus and Alertmanager, HTTP 401 is
expected when credentials are not supplied.

If valid credentials are rejected, verify:

- Correct authentication username.
- Correct password.
- Authentication file location.
- Authentication file ownership and permissions.
- NGINX error logs.

Do not display or share password hashes
during troubleshooting.

### Redirect Loops or Missing Dashboard Assets

Verify the application external URL and
configured subpath.

Check that proxy_pass preserves the original
request prefix.

For Grafana, confirm:

```yaml
serve_from_sub_path: true
```

For Argo CD, confirm the rootpath and basehref
configuration.

For Prometheus and Alertmanager, confirm the
routePrefix configuration.

### Public IP Timeout from Management Node

A public-IP connection timeout was observed
during Argo CD CLI troubleshooting.

The verified local HTTPS request through
loopback succeeded.

The exact network cause was not independently
established.

A private hostname mapping was used for
Argo CD CLI access.

Do not widen security group access merely
to work around this symptom.

### Troubleshooting Reference

| Symptom | Primary Diagnostic Area |
|---|---|
| NGINX syntax failure | Configuration validation |
| HTTP 502 | Backend connectivity or protocol |
| HTTP 504 | Upstream timeout |
| HTTP 401 | Authentication |
| HTTP 404 | Routing and application prefix |
| Certificate warning | Certificate identity and trust |
| Grafana No Data | Data source and metrics availability |
| Dashboard unavailable after restart | Public IP and certificate configuration |

## Recorded Validation

| Validation | Result |
|---|---|
| NGINX installation | Successful |
| Configuration syntax validation | Successful |
| Gateway reload | Successful |
| Argo CD backend TLS verification | Successful |
| Both Argo CD worker NodePorts | Reachable |
| Both Prometheus worker NodePorts | Reachable |
| Both Grafana worker NodePorts | Reachable |
| Both Alertmanager worker NodePorts | Reachable |
| Unauthenticated dashboard routing | Verified |
| Prometheus and Alertmanager authentication | Reported successful |
| Grafana administrator authentication | Verified |
| EC2 public IP replacement | Successful |
| Frontend certificate regeneration | Successful |
| Post-restart HTTPS endpoint validation | Successful |
| Gateway configuration version control | Completed |

These results describe recorded laboratory
validation rather than continuous availability
or security guarantees.

## Architectural Trade-offs

The centralized gateway reduces infrastructure
cost and operational complexity.

The following limitations are explicitly retained:

- Single management gateway.
- Static private worker upstream addresses.
- Self-signed frontend TLS certificates.
- Dynamic public IPv4 address.
- Manual certificate replacement.
- Private HTTP monitoring backend connections.
- Shared Basic Authentication credentials.
- No application-specific gateway RBAC.
- Shared browser origin for dashboard applications.
- Repository-linked NGINX configuration.
- No dedicated Kubernetes ingress controller.
- No external managed load balancer.
- No measured upstream failover timing.
- No independently validated Grafana Live WebSocket routing.

The current deployment should not be presented
as a highly available production gateway.

## Future Improvements

Potential production-oriented enhancements include:

- Stable DNS-based application access.
- Automated trusted certificate issuance and renewal.
- Highly available reverse proxy deployment.
- Managed load balancing where appropriate.
- Separate application hostnames for origin isolation.
- End-to-end backend TLS.
- Centralized identity management and SSO.
- Fine-grained authorization.
- Removal of unnecessary forwarded credentials.
- Root-owned configuration deployment.
- Automated configuration validation and rollback.
- Gateway request metrics and structured access logging.
- Explicit network policies for backend access.
- Automated availability and failover validation.
- External secret management.

These enhancements are outside the completed
laboratory implementation scope.

## Related Documentation

- [Management Node Setup](../aws/management-node.md)
- [AWS Network Setup](../aws/network-setup.md)
- [Argo CD Bootstrap](../../gitops/bootstrap/argocd/README.md)
- [Monitoring and Observability](../../gitops/workloads/monitoring/README.md)
- [Argo CD Security Runbook](../../docs/runbooks/argocd-security.md)
- [Monitoring Troubleshooting](../../docs/runbooks/monitoring-troubleshooting.md)

## References

- [NGINX Documentation](https://nginx.org/en/docs/)
- [NGINX Reverse Proxy](https://docs.nginx.com/nginx/admin-guide/web-server/reverse-proxy/)
- [Kubernetes Services](https://kubernetes.io/docs/concepts/services-networking/service/)
- [Argo CD Documentation](https://argo-cd.readthedocs.io/)
- [Grafana Documentation](https://grafana.com/docs/grafana/latest/)

## Summary

The NGINX management gateway provides centralized,
authenticated HTTPS access to Argo CD, Grafana,
Prometheus and Alertmanager.

The implementation demonstrates:

- Reverse proxy architecture.
- Application-aware path-based routing.
- TLS termination and backend certificate verification.
- Private Kubernetes Service connectivity.
- Restricted network access.
- Authentication and credential management.
- Configuration version control.
- Operational recovery following infrastructure restart.

The platform applies production-oriented engineering
practices within a cost-optimized Kubernetes lab,
with documented architectural trade-offs and a
clear roadmap toward production readiness.

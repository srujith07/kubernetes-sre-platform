# NGINX HTTPS Gateway

## Overview

NGINX on the Ubuntu 24.04 management node provides a centralized HTTPS entry point for the Kubernetes SRE platform. It runs outside Kubernetes and forwards traffic to private worker NodePorts. This avoids introducing a separate load balancer or ingress controller for the lab.

## Architecture

```text
Administrator browser
        | HTTPS :443
        v
Management node (NGINX)
        | HTTPS :30443 (verified backend TLS)
        +-- Worker 01: 10.11.48.155
        +-- Worker 02: 10.11.48.74
                     |
                     v
             Argo CD Service -> Argo CD server
```

Management node: `10.11.48.158` (private), `3.253.0.123` (public at implementation time). NGINX version observed: `1.24.0` (Ubuntu package). Addresses are lab-specific and must be reviewed after infrastructure recreation.

| Path | Destination | Status |
|---|---|---|
| `/argo/` | Argo CD | Validated |
| `/prometheus/` | Prometheus | Planned |
| `/grafana/` | Grafana | Planned |
| `/alertmanager/` | Alertmanager | Planned |
| `/kibana/` | Kibana | Planned |

## Network security

- Management security group: allow inbound TCP 443 from the administrator's trusted public IP only; retain restricted SSH access.
- Kubernetes security group: allow TCP 30443 from the management security group, not from the public internet.
- Preserve the existing cluster-internal networking rules.
- Public NodePort access is not part of this design. The security group rules should be verified in AWS independently; successful connectivity alone does not prove that other sources are blocked.
- No inbound GitHub webhook is required for Git polling and automated synchronization.

## Installation

```bash
sudo apt update
sudo apt install -y nginx
sudo systemctl enable --now nginx
nginx -v
```

The repository configuration is `infrastructure/nginx/argocd.conf`. The existing lab deployment uses symbolic links from `/etc/nginx/sites-available/argocd.conf` to the checkout and from `sites-enabled` to `sites-available`. For production, install reviewed configuration as a root-owned file instead of allowing an unprivileged checkout to control privileged reloads.

## Frontend TLS

The lab uses a self-signed certificate with the public IP in its subject alternative name. Generate it only during initial provisioning or deliberate certificate replacement:

```bash
sudo install -d -m 755 /etc/nginx/certs
sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /etc/nginx/certs/platform.key \
  -out /etc/nginx/certs/platform.crt \
  -subj '/CN=3.253.0.123' \
  -addext 'subjectAltName=IP:3.253.0.123'
sudo chmod 600 /etc/nginx/certs/platform.key
```

Never commit private keys or credentials. Verify the certificate identity and expiry:

```bash
openssl x509 -in /etc/nginx/certs/platform.crt -noout -subject -issuer -dates -ext subjectAltName
```

Browser trust was deferred. A browser warning is not evidence that the endpoint is authenticated; verify and establish trust before entering credentials. Production should use a stable DNS name and a publicly trusted or organization-managed certificate with automated renewal.

## Backend TLS

Argo CD retains HTTPS internally (`server.insecure: false`). Export only its public certificate using authorized Kubernetes access:

```bash
kubectl get secret argocd-secret -n argocd -o jsonpath='{.data.tls\.crt}' \
  | base64 -d | sudo tee /etc/nginx/certs/argocd-backend.crt > /dev/null
openssl x509 -in /etc/nginx/certs/argocd-backend.crt -noout -subject -issuer -dates -ext subjectAltName
```

This extraction reflects the deployed lab certificate location; installations using a dedicated `argocd-server-tls` Secret may differ. Confirm that the certificate matches the actual server before trusting it. Refresh the trust file if Argo CD rotates its certificate. No backend private key is exported.

Validate both worker endpoints:

```bash
for ip in 10.11.48.155 10.11.48.74; do
  curl -I --cacert /etc/nginx/certs/argocd-backend.crt \
    --resolve "argocd-server.argocd.svc.cluster.local:30443:$ip" \
    https://argocd-server.argocd.svc.cluster.local:30443/argo/
done
```

## Argo CD configuration

The pinned Helm values in `gitops/bootstrap/argocd/values.yaml` include:

```yaml
configs:
  cm:
    url: https://3.253.0.123/argo
  params:
    server.insecure: false
    server.rootpath: /argo
    server.basehref: /argo
server:
  service:
    type: NodePort
    nodePortHttp: 30080
    nodePortHttps: 30443
  ingress:
    enabled: false
```

Only HTTPS NodePort 30443 is used by this gateway. The HTTP NodePort is not needed for gateway access.

## NGINX configuration

The following is the configuration implemented in the lab. Keep `argocd.conf` as the authoritative configuration rather than maintaining a second executable copy here.

```nginx
upstream argocd_backend {
    server 10.11.48.155:30443;
    server 10.11.48.74:30443;
}

server {
    listen 443 ssl;
    server_name 3.253.0.123;

    ssl_certificate /etc/nginx/certs/platform.crt;
    ssl_certificate_key /etc/nginx/certs/platform.key;
    ssl_protocols TLSv1.2 TLSv1.3;

    location = / {
        return 302 /argo/;
    }

    location = /argo {
        return 301 /argo/;
    }

    location /argo/ {
        proxy_pass https://argocd_backend;

        proxy_ssl_verify on;
        proxy_ssl_trusted_certificate /etc/nginx/certs/argocd-backend.crt;
        proxy_ssl_server_name on;
        proxy_ssl_name argocd-server.argocd.svc.cluster.local;

        proxy_http_version 1.1;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        proxy_connect_timeout 5s;
        proxy_read_timeout 60s;
        proxy_send_timeout 60s;
    }

    location / {
        return 404;
    }
}
```

The upstream URL intentionally has no trailing slash: NGINX preserves the `/argo/` prefix required by the application. Backend SNI and certificate name verification use the Kubernetes service DNS name, not the worker IP. The upstream worker list provides alternate network entry points but does not make a single-replica Argo CD server highly available.

## Activate and validate

For initial deployment, from the repository root (skip links that already exist):

```bash
sudo ln -s "$PWD/infrastructure/nginx/argocd.conf" /etc/nginx/sites-available/argocd.conf
sudo ln -s /etc/nginx/sites-available/argocd.conf /etc/nginx/sites-enabled/argocd.conf
```

For subsequent configuration changes:

```bash
sudo nginx -t && sudo systemctl reload nginx
```

Test locally without relying on the public IP route:

```bash
curl -I --cacert /etc/nginx/certs/platform.crt \
  --resolve 3.253.0.123:443:127.0.0.1 \
  https://3.253.0.123/argo/
```

Observed: HTTP 200 with NGINX 1.24.0. The external Argo CD login page was also confirmed to load. Authenticated CLI operations through the gateway have not been validated; successful login and password rotation occurred through the private backend instead.

## Troubleshooting

| Symptom | Checks |
|---|---|
| NGINX syntax failure | `sudo nginx -t`; correct errors before reload |
| Backend timeout / 502 / 504 | Check worker connectivity, security groups, Service endpoints and NGINX error log |
| TLS certificate failure | Check expiry, certificate identity, trusted certificate and SNI; do not bypass verification |
| Missing UI assets or 404 | Check Argo CD rootpath/basehref and preserved request prefix |
| Public IP times out from management node | Test loopback with curl `--resolve`; investigate routing and SG restrictions without widening public access |

```bash
sudo systemctl status nginx --no-pager
sudo tail -n 50 /var/log/nginx/error.log
kubectl get svc,endpointslices -n argocd
kubectl get pods -n argocd
```

A public-IP CLI timeout was observed from the management node, while the verified local HTTPS request succeeded. The exact network cause was not independently established. A private endpoint hostname mapping was used for CLI authentication. Password rotation succeeded, but warning-free CLI TLS verification and initial admin Secret deletion were not independently confirmed at documentation time.

## Future monitoring routes

Add application-specific upstreams and location blocks only when each service is deployed. Configure the application's external URL and path prefix consistently with the proxy. Use private NodePorts and appropriate backend TLS or equivalent protected transport. Prometheus and Alertmanager must have an appropriate authentication/access-control layer before external exposure. Sharing a gateway origin does not isolate applications from one another. Evaluate separate hostnames for stronger isolation in production.

## Production considerations

- Replace static worker addresses with stable private service discovery or a managed load balancer.
- Remove the management gateway single point of failure where availability requires it.
- Use trusted certificates and monitored renewal; avoid bypassing TLS verification.
- Deploy root-owned reviewed configuration and automate validation and rollback.
- Establish appropriate authentication, authorization, logging and network restrictions for every dashboard.
- Validate failover, recovery, security group restrictions and authenticated access separately; these have not been fully tested.

This platform implements production-grade engineering practices within a cost-optimized Kubernetes lab, with documented architectural trade-offs and a clear roadmap towards production readiness.

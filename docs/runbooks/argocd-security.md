# Argo CD Security and Administration Runbook

## 1. Purpose

This runbook documents secure administrative access, certificate management and credential rotation for the Kubernetes SRE platform. It applies to the cost-optimized lab deployment of Argo CD v3.6.4 (Helm chart 10.20.4).

The platform uses production-oriented engineering practices with documented availability and security trade-offs.

## 2. Security architecture

- Argo CD runs in the `argocd` namespace with server TLS enabled.
- The management node hosts NGINX and exposes the Argo CD UI at `/argo/` over HTTPS.
- NGINX verifies the Argo CD backend certificate and hostname.
- The intended AWS security group policy restricts management HTTPS to trusted administrator source addresses and backend TCP 30443 to the management security group, in addition to internal cluster traffic allowed by the cluster security group.
- The private NodePort is not intended for direct public access.
- GitHub is polled by Argo CD; no inbound GitHub webhook is required.
- The built-in administrator account is retained for lab administration; SSO and granular RBAC are future improvements.

Network connectivity has been tested, but security group rules should be independently reviewed in AWS before treating this policy as verified.

## 3. Certificate inventory

| File on management node | Purpose |
| --- | --- |
| `/etc/nginx/certs/platform.crt` | Public certificate for the NGINX HTTPS gateway |
| `/etc/nginx/certs/platform.key` | Private gateway key; keep root-owned and mode 0600 |
| `/etc/nginx/certs/argocd-backend.crt` | Trusted public certificate for the Argo CD backend |

The gateway certificate is self-signed and contains the public IPv4 address as an IP subject alternative name. The backend certificate contains `argocd-server.argocd.svc.cluster.local` as a DNS subject alternative name. The certificates observed during deployment were valid from 6 December 2026 to 6 December 2027.

Inspect public certificate metadata without displaying private keys:

```bash
openssl x509 -in /etc/nginx/certs/platform.crt -noout -subject -issuer -dates -fingerprint -sha256 -ext subjectAltName
openssl x509 -in /etc/nginx/certs/argocd-backend.crt -noout -subject -issuer -dates -fingerprint -sha256 -ext subjectAltName
```

Keep private keys, kubeconfig files, CLI authentication tokens and Kubernetes Secret exports outside Git. Public certificates are not confidential, but their integrity and provenance must be verified before trusting them.

## 4. Validate HTTPS access

On the management node, test the local NGINX gateway without routing through the EC2 public address:

```bash
curl -I --cacert /etc/nginx/certs/platform.crt \
  --resolve 3.253.0.123:443:127.0.0.1 \
  https://3.253.0.123/argo/
```

Observed result: HTTP 200. This validates the web route and certificate verification, not administrator authentication.

The public IP shown is the address used during the lab deployment; update it if the instance address changes. The public-address CLI attempt from the management node timed out. The exact network cause was not independently established.

For browser administration, verify the gateway certificate fingerprint using a trusted channel and configure trust on the administrator device before entering credentials. Browser certificate trust was deferred during implementation. Do not ignore certificate warnings for routine administration.

## 5. Private administrative CLI access

The official Argo CD CLI v3.6.4 was installed on the AMD64 management node and its version was verified:

```bash
argocd version --client
```

For repeat installations, verify the release binary against the official published checksum or signature where available before installing. Binary integrity verification was not captured during the original installation.

The lab uses a management-node `/etc/hosts` mapping for the backend DNS identity:

```text
10.11.48.155 argocd-server.argocd.svc.cluster.local
```

Verify the mapping and the private endpoint:

```bash
getent hosts argocd-server.argocd.svc.cluster.local
curl -I --cacert /etc/nginx/certs/argocd-backend.crt \
  https://argocd-server.argocd.svc.cluster.local:30443/argo/
```

The mapping is tied to one worker and must be revised if its address changes. A stable private DNS endpoint is preferable in production.

The initial CLI login reported an unknown certificate authority even with the custom certificate option. Authentication subsequently succeeded after an insecure exception was accepted. This is not the recommended operating procedure.

After verifying the backend certificate's provenance, install it into the Ubuntu trust store if appropriate for the lab:

```bash
sudo install -m 0644 /etc/nginx/certs/argocd-backend.crt \
  /usr/local/share/ca-certificates/argocd-backend.crt
sudo update-ca-certificates
```

This expands host-wide trust. Prefer a scoped trust configuration where supported, or use an internally managed CA in production. A self-signed certificate may not be accepted by every client; do not assume that installing it resolves all verification errors.

Retry authentication:

```bash
argocd login argocd-server.argocd.svc.cluster.local:30443 \
  --username admin \
  --grpc-web \
  --grpc-web-root-path /argo \
  --insecure=false
```

Enter the password interactively. If a certificate warning appears, decline the insecure exception and investigate the trust chain, hostname, certificate expiry and stored CLI context. Warning-free authentication has not yet been confirmed in the captured implementation evidence.

## 6. Administrator password rotation

Use the native CLI rather than editing password hashes manually.

Prerequisite: establish a verified TLS connection and authenticate as the administrator.

```bash
argocd account update-password
```

Enter the current password, new password and confirmation at the prompts. Use a unique password generated and retained by a password manager.

Observed implementation result: `Password updated`. The rotation was successful, but the transcript does not independently confirm that the connection used for that operation had certificate verification enabled. Repeat rotation over verified TLS if an insecure context was used or if a credential may have been exposed.

### Credential storage

- The password is not written to repository YAML or Helm values by this command.
- Argo CD stores the bcrypt hash and password modification timestamp in the Kubernetes `argocd-secret` Secret.
- Interactive entry avoids embedding the password in shell command history.
- The CLI retains sensitive authentication session material in its local configuration.
- Kubernetes Secrets are not automatically encrypted at rest simply because they are base64 encoded. Restrict access and enable encryption at rest for production.

Do not pass passwords as command arguments, include them in logs or screenshots, export complete Secret manifests, or commit credentials to Git.

## 7. Validate rotation and remove bootstrap credentials

Use a fresh verified login to confirm the new password works. Do not rely solely on an existing session token.

```bash
argocd logout argocd-server.argocd.svc.cluster.local:30443/argo
argocd login argocd-server.argocd.svc.cluster.local:30443 \
  --username admin --grpc-web --grpc-web-root-path /argo --insecure=false
argocd account get-user-info
```

If the context name differs, use `argocd context` to identify it. Decline any certificate warning.

Only after successful verification, remove the original bootstrap password Secret:

```bash
kubectl delete secret argocd-initial-admin-secret -n argocd --ignore-not-found
kubectl get secret argocd-initial-admin-secret -n argocd --ignore-not-found
```

The second command should return no resource. This does not remove the updated administrator password hash. Do not delete `argocd-secret`.

Removal of the initial administrator Secret has not been explicitly confirmed in the captured terminal output.

## 8. Post-change health validation

```bash
kubectl get pods -n argocd
kubectl get applications -n argocd
kubectl rollout status deployment/argocd-server -n argocd --timeout=120s
```

Verify that Argo CD pods are Ready, existing Applications (if any) are in their expected state, and the HTTPS gateway remains accessible. The demo Application was intentionally removed after GitOps validation, so an empty Application list is acceptable before the monitoring deployment.

## 9. Credential exposure response

If a password, token or private key is accidentally pasted into a chat, terminal recording or repository, treat it as potentially compromised. Rotate the affected credential over verified TLS, review active sessions and access logs, and revoke affected tokens where supported. Password rotation alone should not be assumed to invalidate every kind of token. Remove exposed material from the relevant systems and follow the incident process. Never reproduce the credential in an incident report.

## 10. Certificate renewal and operational checks

Monitor certificate expiry and renew ahead of the expiry date. If the Argo CD backend certificate changes, verify the replacement through a trusted channel before updating the NGINX trust file and any management-node trust configuration.

After gateway certificate or configuration changes:

```bash
sudo nginx -t && sudo systemctl reload nginx
```

Repeat the verified HTTPS tests. Do not disable upstream certificate verification to work around certificate rotation failures.

## 11. Production hardening roadmap

- Replace self-signed certificates with managed CA-issued certificates and automated renewal.
- Adopt SSO with least-privilege RBAC; disable the built-in administrator only after testing alternative administrative and recovery access.
- Use restrictive AppProjects rather than the permissive default project for real workloads.
- Implement stable private DNS and redundant gateway endpoints.
- Protect Kubernetes Secrets with encryption at rest and tightly scoped RBAC; use a managed secret system where appropriate.
- Restrict repository access and enable branch protection and review policies.
- Protect root-loaded NGINX configuration from unprivileged modification; deploy reviewed configuration as root-owned files rather than symlinks into a writable checkout.
- Validate authentication and authorization for each future dashboard. A shared URL origin and separate paths do not provide security isolation.
- Establish certificate expiry alerts, audit logging, tested backups and recovery procedures.

These are recommendations, not claims that these controls have already been implemented.

## 12. Implementation evidence

| Control | Status |
| --- | --- |
| HTTPS gateway and backend verification | Verified by connectivity tests |
| Argo CD CLI installation | Verified, v3.6.4 |
| Private administrator authentication | Succeeded with an insecure exception |
| Password rotation | Confirmed successful |
| Warning-free CLI login | Pending confirmation |
| Initial administrator Secret deletion | Pending confirmation |
| Browser certificate trust | Deferred |
| SSO, restricted AppProjects and HA | Future hardening |

## References

- [Argo CD documentation](https://argo-cd.readthedocs.io/)
- [Official Argo CD releases](https://github.com/argoproj/argo-cd/releases)
- [Kubernetes Secrets documentation](https://kubernetes.io/docs/concepts/configuration/secret/)

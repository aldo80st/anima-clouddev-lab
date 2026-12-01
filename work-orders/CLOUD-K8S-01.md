# CLOUD-K8S-01 — candidate / NOT_RUN

Scope: one manually admitted D0 test in a disposable public-repository GitHub-hosted Linux VM. No private repo checkout, production endpoint, credentials, actual identities, tunnels, persistent cloud service, or deploy. Generic synthetic fixture independent of any internal inventory. No schedule, PR trigger or automatic execution. Cost target 0 MXN; no cache, artifact upload, paid runner, API billing or self-hosted runner. Standard public runners are free according to GitHub documentation; confirm actual repo visibility, Actions enablement, applicable billing rules and global cloud concurrency before dispatch. Hosted ephemeral VM Docker daemon is privileged infrastructure; this route requires a bounded Docker-use admission under the no-admin policy. No sudo or privileged external hosts.

References:
- https://docs.github.com/en/actions/concepts/billing-and-usage
- https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow
- https://k3d.io/v5.8.3/usage/commands/
- https://github.com/k3d-io/k3d/releases
- https://github.com/k3d-io/k3d/issues/1710 (review version-specific security before admission; no automatic selection of v5.9.0)
- https://github.com/k3s-io/k3s/pkgs/container/k3s/
- https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

Before dispatch: independent reviewer checks candidate SHA, versions and vulnerabilities, official amd64 release digests for k3d and kubectl v1.37.2, k3s Linux/amd64 OCI digest for v1.37.2-k3s1, and fixture images/version provenance. Record exact inputs and one attempt approval. Review runner isolation and allowed public registry/download endpoints. If any prerequisite fails, HOLD. No automatic retry.

Candidate workflow is intentionally stored outside .github/workflows; owner must review/promote it into .github/workflows/cloud-k8s-01.yml on the default branch and enable GitHub Actions if disabled. GitHub requires the workflow file on default branch for manual dispatch. Do not trigger merely by reading this order. Dispatch only approved revision with inputs, no secrets. Existing CLOUDDEV-01 OPA pilot remains separate and unmodified. A successful Kubernetes experiment does not automatically approve that pilot, Claude Cloud, private data access or deployment.

Tests: Kubernetes API readiness; bundled Traefik as ClusterIP; server-side schema; three real workloads (generic static Nginx portal, AdGuard setup UI, Uptime Kuma); three routes; unrecognized host 404; monitor volume survives restart; no app NodePort/LoadBalancer; cluster deletion. NetworkPolicy restricts pod ingress/egress; enforcement, DNS query behavior, application setup, backup/restore, TLS and adversarial isolation tests are NOT_RUN until explicitly tested. HTTP checks do not certify full application functionality. Image tags are version pinned; runtime image IDs are logged. No public ingress or production routes. Evidence: run/attempt, candidate SHA, UTC, versions, resources, exit status, test logs and cleanup, independent review on exact SHA. No run exists yet; code preparation only.

After one attempt, disable the manual workflow or revoke route per approval; review evidence before any further dispatch. No merge/deploy to private infrastructure by this pilot.

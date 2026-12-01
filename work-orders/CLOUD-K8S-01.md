# CLOUD-K8S-01 — authorized single pilot / candidate / NOT_RUN

Scope: one manually admitted D0 test in a disposable public-repository GitHub-hosted standard Ubuntu 24.04 VM. Owner authorized Docker on this runner only, zero incremental cost, public/synthetic data, destruction of the cluster, no private infrastructure. No scheduled or automatic trigger. No private repository checkout, production endpoint, credentials, cloud service persistence, paid runner, cache or artifact upload. GitHub API readback: public repo; Actions enabled; default workflow token read-only; PR approval disabled; zero workflow runs at preflight. Public standard hosted runners are free per GitHub billing docs. Global concurrency and independent review remain mandatory gates.

## Corrected runtime

- k3d v5.9.0 rejected: upstream open high-severity dependency report #1731. Earlier candidate incorrectly referenced #1710, which concerns registry image update.
- Use official K3s container directly per https://docs.k3s.io/advanced#running-k3s-in-docker. Its privileged container is restricted to the disposable GitHub-hosted VM, never on a shared/self-hosted node. API mapped to loopback only. No sudo, no private networks, no Docker socket passed into workloads, no production access. The VM boundary is the isolation boundary; privileged Docker is not a sandbox.
- Official linux/amd64 K3s v1.37.2-k3s1 manifest digest: sha256:bc340b84540f351ae23a1cef63b93d05bab20e12318d8186d60ce127c10d2124.
- kubectl v1.37.2 linux/amd64 official checksum obtained from https://dl.k8s.io/release/v1.37.2/bin/linux/amd64/kubectl.sha256 : c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4. Runtime must verify downloaded binary; not downloaded in preflight.
- Workload manifest digests queried from official registry entries for nginx:1.28-alpine, adguard/adguardhome:v0.107.79, louislam/uptime-kuma:2.5.5; recorded in stack.yaml. Upstream K3s advisory affected versions reviewed, v1.37.2 not in listed ranges. Full image CVE/SBOM and independent review still pending.
- No claims of vulnerability-free software. K3s bundled controller images are governed by the pinned K3s release; runtime IDs recorded for fixture pods.

## Activation gate

Workflow staged on review branch at .github/workflows/cloud-k8s-01.yml; manual dispatch only on main, exact reviewed main SHA required. Candidate remains inert before promotion. No automatic retry. Contract prohibits agent merge/write to main; obtain independent review of exact candidate and owner promotion of reviewed content. Confirm no active cloud pilot and actual standard runner/billing eligibility. Then dispatch once using admission CLOUD-K8S-01 and reviewed_sha equal to the promoted main SHA. Verify run ID and reconcile before any retry; do not auto-dispatch after an unknown response. No PR with trigger title of other CloudDev order. Existing CLOUDDEV-01 OPA pilot remains separate and unmodified.

Tests: API readiness; bundled Traefik as ClusterIP; server-side schema; portal, DNS setup UI and Kuma deployment; three ingress routes; unknown host 404; marker persists across pod recreation; no app NodePort/LoadBalancer; container and temporary kubeconfig cleanup. NetworkPolicy restricts pod ingress/egress, but enforcement, DNS behavior, application setup, backup/restore, TLS and adversarial isolation remain NOT_RUN until separately tested. HTTP checks do not certify full application function.

Evidence: exact run/attempt, SHA, UTC, versions, resources, exit status, test logs, cleanup, independent review. After the authorized attempt, disable the workflow and review evidence; no recurring schedule or promotion into private infrastructure. No run exists at this checkpoint.

References: https://github.com/k3d-io/k3d/issues/1731 ; https://github.com/k3s-io/k3s/pkgs/container/k3s/ ; https://github.com/k3s-io/k3s/security/advisories ; https://docs.github.com/en/actions/concepts/billing-and-usage ; https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow .

## Review reconciliation — 2026-12-01 (candidate, not executed)

The workflow rejects reruns (run_attempt != 1), bounds the test step and
reserves a separate teardown check. A second manual dispatch is not prevented
by this check: the order remains single-use under owner-controlled admission
and global exclusivity; disable the workflow after the one admitted attempt.
The script requires the default local Unix Docker daemon and rejects overrides.
The hosted VM boundary is not evidence of an enforced private/link-local
egress restriction. Confirm actual runner isolation, no private attachments,
approved outbound scope, zero incremental cost and exclusivity before activation.

Namespace labels, quota and NetworkPolicy are applied before workloads; a
server-side dry-run privileged Pod must be denied specifically by PodSecurity.
Ingress checks compare HTTP status and response body or Location with a direct
loopback reference to each service; the portal additionally checks its marker.
PVC test requires a new Pod UID. NetworkPolicy connectivity enforcement and
negative egress testing are still NOT_RUN; the manifest alone is not proof.
Cleanup checks use a successful Docker query to distinguish confirmed absence
from a failed daemon query; forced runner cancellation can still leave cleanup
UNKNOWN until verified. No new cluster or workflow run has occurred.

Second review follow-up: both test and fallback cleanup explicitly target the
verified local Docker socket and require a run-specific container label before
removal. The run-specific directory contains an ownership marker; cleanup
checks its absence. Checkout has a two-minute cap. Verify quota readback and
Traefik port-forward readiness; require three distinct direct backend
signatures, and write/read the PVC marker using exact named pods with UID
checks. These are candidate test-oracle corrections, not proof of behavior.
The manual dispatch remains an externally controlled one-use authorization,
not a consumed token. No environment protection rule, private-network egress
enforcement, runtime, cost or cleanup outcome is asserted.

Third-review follow-up: simplify teardown. The active process removes only its
captured container ID after matching its run label, and its claimed work
directory. The fallback performs read-only checks; it never deletes an
unclaimed resource. Interrupted creation or deletion yields UNKNOWN/FAIL,
not success. The disposable hosted runner remains the final isolation
boundary. Quota readback compares exact hard limits. Each ingress must match
its intended direct backend and differ from both alternatives under the same
Host header. This is a static candidate correction; runtime and independent
review of the final SHA remain pending.

Fourth review follow-up: invoke the checksum-verified kubectl by exact path
rather than prepending an unclaimed directory to PATH. Separate native
Docker create/start to capture identity before startup. Cleanup confirmation
requires the cleanup operations themselves to succeed and successful empty
queries by both run name and label; fallback only verifies. An interrupted
create with no captured ID remains a conservative UNKNOWN if a residual
resource is found. Static verification only; final exact-SHA independent
review and all external gates remain pending.

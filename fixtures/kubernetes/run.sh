#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
# D0 only. No existing cluster, shared Docker daemon, private network or real credentials.
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${RUNNER_OS:-}" == Linux ]]
[[ "${D0_APPROVED:-}" == CLOUD-K8S-01 ]]
[[ "$(id -u)" != 0 ]]
[[ "${K3S_IMAGE:-}" =~ ^ghcr\.io/k3s-io/k3s@sha256:[0-9a-f]{64}$ ]]
[[ "${K3D_SHA256:-}" =~ ^[0-9a-f]{64}$ && "${KUBECTL_SHA256:-}" =~ ^[0-9a-f]{64}$ ]]
[[ "${K3D_VERSION:-}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "${KUBECTL_VERSION:-}" == v1.37.2 ]]
[[ "$(uname -m)" == x86_64 ]]
cd "$(dirname "$0")"
work=$(mktemp -d)
cluster="cloud-k8s-${GITHUB_RUN_ID:?}-${GITHUB_RUN_ATTEMPT:?}"
export KUBECONFIG="$work/kubeconfig"
export PATH="$work:$PATH"
pf=''
created=0
cleanup(){
  rc=$?
  trap - EXIT
  if [[ -n "$pf" ]]; then kill "$pf" 2>/dev/null || true; fi
  if ((created)); then
    if ! k3d cluster delete "$cluster"; then rc=1; fi
    if k3d cluster list -o json | python3 -c 'import json,sys; sys.exit(0 if any(x["name"]==sys.argv[1] for x in json.load(sys.stdin)) else 1)' "$cluster"; then rc=1; fi
  fi
  rm -rf "$work"
  echo "cleanup_exit=$rc utc=$(date -u +%FT%TZ)"
  exit "$rc"
}
trap cleanup EXIT
echo "start_utc=$(date -u +%FT%TZ) sha=$(git rev-parse HEAD) run=$GITHUB_RUN_ID attempt=$GITHUB_RUN_ATTEMPT"
docker info --format 'Docker {{.ServerVersion}}'
free -m
df -h .
curl -fsSL --retry 2 "https://github.com/k3d-io/k3d/releases/download/$K3D_VERSION/k3d-linux-amd64" -o "$work/k3d"
printf '%s  %s\n' "$K3D_SHA256" "$work/k3d" | sha256sum -c -
curl -fsSL --retry 2 "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl" -o "$work/kubectl"
printf '%s  %s\n' "$KUBECTL_SHA256" "$work/kubectl" | sha256sum -c -
chmod 700 "$work/k3d" "$work/kubectl"
k3d version
kubectl version --client
# No pre-existing cluster or external listener. Only this runner's Docker daemon.
test "$(k3d cluster list -o json | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')" = 0
created=1
k3d cluster create "$cluster" --image "$K3S_IMAGE" --servers 1 --agents 0 --api-port 127.0.0.1:16443 --k3s-arg '--disable=servicelb@server:0' --volume "$PWD/traefik-config.yaml:/var/lib/rancher/k3s/server/manifests/d0-traefik-config.yaml@server:0" --kubeconfig-update-default=false --kubeconfig-switch-context=false --wait --timeout 180s
k3d kubeconfig get "$cluster" > "$KUBECONFIG"
kubectl wait --for=condition=Ready node --all --timeout=120s
kubectl get --raw=/readyz
kubectl -n kube-system rollout status deployment/traefik --timeout=180s
test "$(kubectl -n kube-system get svc traefik -o jsonpath='{.spec.type}')" = ClusterIP
kubectl create namespace synthetic-lab --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --dry-run=server -f stack.yaml >/dev/null
kubectl apply -f stack.yaml
for app in portal dns monitor; do
  kubectl -n synthetic-lab rollout status "deployment/$app" --timeout=180s
done
kubectl -n synthetic-lab get pods,pvc,svc,ingress,networkpolicy
kubectl -n synthetic-lab get pods -o json | python3 -c 'import json,sys; print(json.dumps([(p["metadata"]["name"],c.get("imageID")) for p in json.load(sys.stdin)["items"] for c in p["status"].get("containerStatuses",[])],indent=2))'
kubectl -n kube-system port-forward --address 127.0.0.1 svc/traefik 18080:80 >"$work/pf.log" 2>&1 &
pf=$!
for i in $(seq 1 20); do
  if grep -q 'Forwarding from 127.0.0.1:18080' "$work/pf.log"; then break; fi
  kill -0 "$pf"
  sleep 1
done
for host in portal dns monitor; do
  status=$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' -H "Host: $host.example.test" http://127.0.0.1:18080/)
  case "$status" in 2??|3??) echo "PASS route=$host status=$status";; *) echo "FAIL route=$host status=$status"; exit 1;; esac
done
test "$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' -H 'Host: missing.example.test' http://127.0.0.1:18080/)" = 404
echo 'PASS unknown hostname rejected'
# Write a synthetic marker to a PVC, recreate pod, verify persistence.
kubectl -n synthetic-lab exec deployment/monitor -- sh -c 'printf d0-marker > /app/data/.d0-marker'
kubectl -n synthetic-lab rollout restart deployment/monitor
kubectl -n synthetic-lab rollout status deployment/monitor --timeout=180s
test "$(kubectl -n synthetic-lab exec deployment/monitor -- cat /app/data/.d0-marker)" = d0-marker
echo 'PASS PVC persistence'
test "$(kubectl -n synthetic-lab get svc -o json | python3 -c 'import json,sys; print(sum(s["spec"]["type"]!="ClusterIP" for s in json.load(sys.stdin)["items"]))')" = 0
echo 'PASS no application NodePort or LoadBalancer'
echo "end_utc=$(date -u +%FT%TZ)"

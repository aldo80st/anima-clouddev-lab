#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
# D0 only. No existing cluster, shared Docker daemon, private network or real credentials.
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${RUNNER_OS:-}" == Linux ]]
[[ "${D0_APPROVED:-}" == CLOUD-K8S-01 ]]
[[ "$(id -u)" != 0 ]]
K3S_IMAGE='ghcr.io/k3s-io/k3s@sha256:bc340b84540f351ae23a1cef63b93d05bab20e12318d8186d60ce127c10d2124'
KUBECTL_SHA256='c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4'
KUBECTL_VERSION=v1.37.2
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
    if docker container inspect "$cluster" >/dev/null 2>&1; then
      if ! docker rm -f -v "$cluster" >/dev/null; then rc=1; fi
    fi
    if docker container inspect "$cluster" >/dev/null 2>&1; then rc=1; fi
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
curl -fsSL --retry 2 "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl" -o "$work/kubectl"
printf '%s  %s\n' "$KUBECTL_SHA256" "$work/kubectl" | sha256sum -c -
chmod 700 "$work/kubectl"
kubectl version --client
# Official K3s-in-Docker method; privileged ONLY inside disposable hosted runner.
if docker container inspect "$cluster" >/dev/null 2>&1; then exit 1; fi
docker pull --platform linux/amd64 "$K3S_IMAGE"
created=1
docker run -d --privileged --name "$cluster" --hostname "$cluster" --publish 127.0.0.1:16443:6443 --mount "type=bind,source=$PWD/traefik-config.yaml,target=/var/lib/rancher/k3s/server/manifests/d0-traefik-config.yaml,readonly" "$K3S_IMAGE" server --disable=servicelb --tls-san=127.0.0.1 >/dev/null
for _ in $(seq 1 60); do
  if docker cp "$cluster:/etc/rancher/k3s/k3s.yaml" "$work/kubeconfig.raw" 2>/dev/null; then break; fi
  test "$(docker inspect -f '{{.State.Running}}' "$cluster")" = true
  sleep 3
done
test -s "$work/kubeconfig.raw"
sed 's#https://127.0.0.1:6443#https://127.0.0.1:16443#' "$work/kubeconfig.raw" > "$KUBECONFIG"
chmod 600 "$KUBECONFIG"
grep -q 'server: https://127.0.0.1:16443' "$KUBECONFIG"
for _ in $(seq 1 60); do
  if kubectl get --raw=/readyz >/dev/null 2>&1 && kubectl get nodes -o name | grep -q '^node/'; then break; fi
  sleep 2
done
kubectl get nodes -o name | grep -q '^node/'
kubectl wait --for=condition=Ready node --all --timeout=120s
kubectl get --raw=/readyz
for _ in $(seq 1 60); do
  if kubectl -n kube-system get deployment traefik >/dev/null 2>&1; then break; fi
  sleep 2
done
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
for _ in $(seq 1 20); do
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

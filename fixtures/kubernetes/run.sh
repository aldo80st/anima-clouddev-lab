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
[[ "${GITHUB_RUN_ID:?}" =~ ^[0-9]+$ && "${GITHUB_RUN_ATTEMPT:?}" == 1 ]]
cluster="cloud-k8s-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
[[ -d "${RUNNER_TEMP:?}" && ! -L "$RUNNER_TEMP" ]]
work="$RUNNER_TEMP/$cluster"
export KUBECONFIG="$work/kubeconfig"
pf=''
ref_pf=''
created_id=""
owned_work=0
cleanup(){
  rc=$?
  cleanup_ok=1
  trap - EXIT
  if [[ -n "$ref_pf" ]]; then kill "$ref_pf" 2>/dev/null || true; fi
  if [[ -n "$pf" ]]; then kill "$pf" 2>/dev/null || true; fi
  if [[ -n "$created_id" ]]; then
    if [[ "$created_id" =~ ^[a-f0-9]{64}$ ]] && [[ "$(docker inspect --format '{{index .Config.Labels "org.anima.d0-run"}}' "$created_id" 2>/dev/null)" == "$cluster" ]]; then
      docker rm -f -v "$created_id" >/dev/null || cleanup_ok=0
    else cleanup_ok=0
    fi
  fi
  if ((owned_work)); then
    if [[ -d "$work" && ! -L "$work" && -O "$work" ]]; then
      rm -rf -- "$work" || cleanup_ok=0
    else cleanup_ok=0
    fi
  fi
  if ((cleanup_ok)) && ids=$(docker ps -aq --filter "name=^/${cluster}$") &&
     labels=$(docker ps -aq --filter "label=org.anima.d0-run=$cluster") &&
     [[ -z "$ids" && -z "$labels" && ! -e "$work" && ! -L "$work" ]]; then
    echo 'CLEANUP_CONFIRMED'
  else
    echo 'CLEANUP_UNKNOWN_OR_FAILED'; rc=1
  fi
  echo "cleanup_exit=$rc utc=$(date -u +%FT%TZ)"
  exit "$rc"
}
[[ -z "${DOCKER_HOST:-}" && -z "${DOCKER_CONTEXT:-}" ]]
test "$(command docker context inspect --format '{{.Endpoints.docker.Host}}' "$(command docker context show)")" = unix:///var/run/docker.sock
docker(){ command docker --host unix:///var/run/docker.sock "$@"; }
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
mkdir -m 700 -- "$work"
owned_work=1
echo "start_utc=$(date -u +%FT%TZ) sha=$(git rev-parse HEAD) run=$GITHUB_RUN_ID attempt=$GITHUB_RUN_ATTEMPT"
docker info --format 'Docker {{.ServerVersion}}'
free -m
df -h .
curl -fsSL --retry 2 --max-time 45 "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl" -o "$work/kubectl"
printf '%s  %s\n' "$KUBECTL_SHA256" "$work/kubectl" | sha256sum -c -
chmod 700 "$work/kubectl"
kubectl(){ "$work/kubectl" "$@"; }
kubectl version --client
# Official K3s-in-Docker method; privileged ONLY inside disposable hosted runner.
if docker container inspect "$cluster" >/dev/null 2>&1; then exit 1; fi
docker pull --platform linux/amd64 "$K3S_IMAGE"
created_id=$(docker create --privileged --label "org.anima.d0-run=$cluster" --name "$cluster" --hostname "$cluster" --publish 127.0.0.1:16443:6443 --mount "type=bind,source=$PWD/traefik-config.yaml,target=/var/lib/rancher/k3s/server/manifests/d0-traefik-config.yaml,readonly" "$K3S_IMAGE" server --disable=servicelb --tls-san=127.0.0.1)
[[ "$created_id" =~ ^[a-f0-9]{64}$ ]]
docker start "$created_id" >/dev/null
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
kubectl apply -f namespace.yaml
test "$(kubectl get ns synthetic-lab -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')" = baseline
kubectl apply --dry-run=server -f guardrails.yaml >/dev/null
kubectl apply -f guardrails.yaml
kubectl -n synthetic-lab get networkpolicy default-restricted >/dev/null
kubectl -n synthetic-lab get resourcequota budget -o json | python3 -c 'import json,sys,pathlib; expected=next(json.loads(x)["spec"]["hard"] for x in pathlib.Path("guardrails.yaml").read_text().strip().split("\n---\n") if json.loads(x)["kind"]=="ResourceQuota"); actual=json.load(sys.stdin)["spec"]["hard"]; assert actual==expected, (actual,expected)'
echo 'PASS quota readback'
# Negative admission check; no Pod is created. Check the actual policy denial.
if kubectl create --dry-run=server -f - >"$work/pod-negative.log" 2>&1 <<'POD'
apiVersion: v1
kind: Pod
metadata:
  name: d0-denied
  namespace: synthetic-lab
spec:
  automountServiceAccountToken: false
  restartPolicy: Never
  containers:
  - name: denied
    image: docker.io/library/nginx@sha256:0dcc88822d45581e65ae329f8be769762bf628d3b2bb7d2a077d4aa5c98b30e3
    securityContext:
      privileged: true
    resources:
      requests:
        cpu: 10m
        memory: 16Mi
      limits:
        cpu: 20m
        memory: 32Mi
POD
then
  echo 'FAIL privileged pod admitted'; exit 1
fi
grep -qi 'violates PodSecurity.*baseline' "$work/pod-negative.log"
echo 'PASS baseline admission rejects privileged pod'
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
grep -q 'Forwarding from 127.0.0.1:18080' "$work/pf.log"
# Match each ingress against all direct services under the SAME Host header.
# A matching wrong backend is a failure, not evidence of successful routing.
signature(){
  local status="$1" prefix="$2" location
  case "$status" in
    2??) printf '%s %s\n' "$status" "$(sha256sum "$prefix.body" | cut -d" " -f1)";;
    3??) location=$(grep -i '^location:' "$prefix.headers" | tr -d '\r'); test -n "$location"; printf '%s %s\n' "$status" "$location";;
    *) printf '%s\n' "$status";;
  esac
}
for host in portal dns monitor; do
  a=$(curl -sS --max-time 10 -H "Host: $host.example.test" -D "$work/ingress.headers" -o "$work/ingress.body" -w '%{http_code}' http://127.0.0.1:18080/)
  case "$a" in 2??|3??) ;; *) exit 1;; esac
  target_sig=$(signature "$a" "$work/ingress")
  if [[ "$host" == portal ]]; then grep -Fq 'Cloud Kubernetes Lab' "$work/ingress.body"; fi
  for backend in portal dns monitor; do
    case "$backend" in portal) port=80;; dns) port=3000;; monitor) port=3001;; esac
    kubectl -n synthetic-lab port-forward --address 127.0.0.1 "svc/$backend" "18081:$port" >"$work/ref.log" 2>&1 &
    ref_pf=$!
    for _ in $(seq 1 15); do
      if grep -q 'Forwarding from 127.0.0.1:18081' "$work/ref.log"; then break; fi
      kill -0 "$ref_pf"; sleep 1
    done
    grep -q 'Forwarding from 127.0.0.1:18081' "$work/ref.log"
    b=$(curl -sS --max-time 10 -H "Host: $host.example.test" -D "$work/direct.headers" -o "$work/direct.body" -w '%{http_code}' http://127.0.0.1:18081/)
    direct_sig=$(signature "$b" "$work/direct")
    if [[ "$backend" == "$host" ]]; then
      test "$target_sig" = "$direct_sig"
    else
      test "$target_sig" != "$direct_sig"
    fi
    kill "$ref_pf"; wait "$ref_pf" 2>/dev/null || true; ref_pf=''
  done
  echo "PASS route=$host status=$a only_expected_backend_matches=true"
done
test "$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' -H 'Host: missing.example.test' http://127.0.0.1:18080/)" = 404
echo 'PASS unknown hostname rejected'
# Write a synthetic marker to a PVC, recreate pod, verify persistence.
old_name=$(kubectl -n synthetic-lab get pods -l app=monitor -o jsonpath='{.items[*].metadata.name}')
[[ "$old_name" =~ ^[a-z0-9-]+$ ]]
old_uid=$(kubectl -n synthetic-lab get pod "$old_name" -o jsonpath='{.metadata.uid}')
[[ "$old_uid" =~ ^[a-f0-9-]+$ ]]
kubectl -n synthetic-lab exec "pod/$old_name" -- sh -c 'printf d0-marker > /app/data/.d0-marker'
test "$(kubectl -n synthetic-lab get pod "$old_name" -o jsonpath='{.metadata.uid}')" = "$old_uid"
kubectl -n synthetic-lab rollout restart deployment/monitor
kubectl -n synthetic-lab rollout status deployment/monitor --timeout=180s
new_name=$(kubectl -n synthetic-lab get pods -l app=monitor -o jsonpath='{.items[*].metadata.name}')
[[ "$new_name" =~ ^[a-z0-9-]+$ ]]
new_uid=$(kubectl -n synthetic-lab get pod "$new_name" -o jsonpath='{.metadata.uid}')
[[ "$new_uid" =~ ^[a-f0-9-]+$ && "$new_uid" != "$old_uid" ]]
test "$(kubectl -n synthetic-lab exec "pod/$new_name" -- cat /app/data/.d0-marker)" = d0-marker
test "$(kubectl -n synthetic-lab get pod "$new_name" -o jsonpath='{.metadata.uid}')" = "$new_uid"
echo 'PASS PVC persistence'
test "$(kubectl -n synthetic-lab get svc -o json | python3 -c 'import json,sys; print(sum(s["spec"]["type"]!="ClusterIP" for s in json.load(sys.stdin)["items"]))')" = 0
echo 'PASS no application NodePort or LoadBalancer'
echo "end_utc=$(date -u +%FT%TZ)"

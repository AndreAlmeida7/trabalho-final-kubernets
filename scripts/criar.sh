#!/usr/bin/env bash
# Dia 1: cria o cluster, a plataforma e a aplicação. Uso: bash scripts/criar.sh
set -euo pipefail
cd "$(dirname "$0")/.."
for c in docker k3d kubectl openssl; do command -v "$c" >/dev/null || { echo "falta instalar: $c"; exit 1; }; done
CLUSTER=trabalho-final

if k3d cluster list "$CLUSTER" >/dev/null 2>&1; then
  echo "O cluster $CLUSTER já existe. Para recriar: bash scripts/remover.sh"; exit 1
fi
# K3D_EXTRA permite acrescentar opções do k3d (ex.: volume com imagens offline)
# shellcheck disable=SC2086
k3d cluster create --config cluster/k3d.yaml ${K3D_EXTRA:-}
kubectl config use-context "k3d-$CLUSTER" >/dev/null

echo "== Plataforma"
kubectl apply -f plataforma/storageclass.yaml -f plataforma/traefik.yaml
echo "aguardando as CRDs da Gateway API e o Traefik..."
espera() { for _ in $(seq 1 120); do "$@" >/dev/null 2>&1 && return 0; sleep 3; done; echo "tempo esgotado: $*"; return 1; }
espera kubectl get crd gateways.gateway.networking.k8s.io
espera kubectl -n kube-system get deploy traefik
espera kubectl -n kube-system get deploy metrics-server
kubectl -n kube-system rollout status deploy/traefik --timeout=300s
kubectl -n kube-system rollout status deploy/metrics-server --timeout=300s
kubectl apply -f plataforma/gateway.yaml

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# MSYS_NO_PATHCONV evita que o Git Bash do Windows altere o "/CN="
MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:2048 -nodes -days 90 -subj "/CN=guess.localtest.me" \
  -addext "subjectAltName=DNS:guess.localtest.me" -keyout "$TMP/tls.key" -out "$TMP/tls.crt" 2>/dev/null
kubectl -n plataforma create secret tls tls-publico --cert="$TMP/tls.crt" --key="$TMP/tls.key"

echo "== Segredos (gerados agora, nunca gravados no Git: 1.4.3)"
kubectl apply -f aplicacao/namespace.yaml
for s in guess-db-admin guess-db-app; do
  kubectl -n guess-game create secret generic "$s" --from-literal=password="$(openssl rand -hex 24)"
done

echo "== Aplicação"
kubectl apply -k aplicacao
kubectl -n guess-game rollout status statefulset/guess-db --timeout=300s
kubectl -n guess-game rollout status deploy/guess-backend --timeout=300s
kubectl -n guess-game rollout status deploy/guess-frontend --timeout=300s
kubectl -n guess-game wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/guess-backend --timeout=180s
echo; echo "Pronto: https://guess.localtest.me:8443 (certificado autoassinado)"
echo "Testes: bash scripts/testar.sh"

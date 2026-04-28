#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== Creating kind cluster ==="
if kind get clusters | grep -q gateway-demo; then
  echo "Cluster 'gateway-demo' already exists, skipping creation"
else
  kind create cluster --config "${SCRIPT_DIR}/kind-cluster.yaml"
  echo "Cluster created"

  echo "Updating kubeconfig to use host.docker.internal instead of 127.0.0.1"
  sed -i 's/127\.0\.0\.1/host.docker.internal/g' ~/.kube/config
fi

echo ""
echo "=== Creating namespace ==="
kubectl create namespace gateway-demo --dry-run=client -o yaml | kubectl apply -f -

echo ""
echo "=== Installing Gateway API CRDs ==="
kubectl kustomize "https://github.com/nginx/nginx-gateway-fabric/config/crd/gateway-api/standard?ref=v2.5.1" | kubectl apply -f -

echo ""
echo "=== Installing NGINX Gateway Fabric ==="
if helm status ngf -n nginx-gateway &>/dev/null; then
  echo "NGINX Gateway Fabric already installed"
else
  helm install ngf oci://ghcr.io/nginx/charts/nginx-gateway-fabric \
    --create-namespace \
    --namespace nginx-gateway \
    --set nginx.service.type=NodePort \
    --set 'nginx.service.nodePorts[0].port=30080' \
    --set 'nginx.service.nodePorts[0].listenerPort=80' \
    --wait
  echo "NGINX Gateway Fabric installed"
fi

echo ""
echo "=== Building and loading app images ==="
docker build -t root-api:latest "${SCRIPT_DIR}/apps/root-api"
kind load docker-image root-api:latest --name gateway-demo

docker build -t api-service:latest "${SCRIPT_DIR}/apps/api-service"
kind load docker-image api-service:latest --name gateway-demo

echo ""
echo "=== Deploying apps ==="
kubectl apply -f "${SCRIPT_DIR}/apps/root-api/k8s.yaml"
kubectl apply -f "${SCRIPT_DIR}/apps/api-service/k8s.yaml"
kubectl apply -f "${SCRIPT_DIR}/apps/echo-app/k8s.yaml"

echo ""
echo "=== Deploying Gateway API resources ==="
kubectl apply -f "${SCRIPT_DIR}/gateway/gateway.yaml"
sleep 2
kubectl apply -f "${SCRIPT_DIR}/gateway/httproutes.yaml"
kubectl apply -f "${SCRIPT_DIR}/gateway/httproutes-domain.yaml"
kubectl apply -f "${SCRIPT_DIR}/gateway/httproutes-rewrite.yaml"

echo ""
echo "=== Waiting for all pods to be ready ==="
kubectl wait --for=condition=ready pod -l app=root-api -n gateway-demo --timeout=60s
kubectl wait --for=condition=ready pod -l app=api-service -n gateway-demo --timeout=60s
kubectl wait --for=condition=ready pod -l app=echo-app -n gateway-demo --timeout=60s

echo ""
echo "=== Deploy complete! ==="
echo ""
echo "Test path-based routing:"
echo "  curl http://host.docker.internal/        -> Root Service"
echo "  curl http://host.docker.internal/api/    -> API Service"
echo ""
echo "Test domain-based routing:"
NGF_IP=$(getent ahostsv4 host.docker.internal | head -1 | awk '{print $1}')
echo "  curl --resolve example.com:80:${NGF_IP} http://example.com/        -> Root Service"
echo "  curl --resolve api.example.com:80:${NGF_IP} http://api.example.com/ -> API Service"
echo "  curl --resolve app.example.org:80:${NGF_IP} http://app.example.org/ -> Root Service (wildcard *.example.org)"
echo ""
echo "Test path rewrite (Ingress rewrite-target equivalent):"
echo "  curl --resolve app.example.com:80:${NGF_IP} http://app.example.com/api/v1/users"
echo "  -> Shows request URI as /v1/users (/api prefix stripped)"
echo ""
echo "Test request header injection:"
echo "  curl --resolve app.example.com:80:${NGF_IP} http://app.example.com/echo/test"
echo "  -> Shows X-Forwarded-Prefix and X-Gateway-Host headers"
echo ""
echo "Test response header modification:"
echo "  curl -I --resolve app.example.com:80:${NGF_IP} http://app.example.com/secure-echo/test"
echo "  -> Shows X-Response-Source and Strict-Transport-Security in response"

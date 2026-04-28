#!/usr/bin/env bash
set -euo pipefail

echo "=== Tearing down k8s gateway-api demo ==="

if kind get clusters | grep -q gateway-demo; then
  kind delete cluster --name gateway-demo
  echo "Kind cluster 'gateway-demo' deleted"
else
  echo "Cluster 'gateway-demo' not found, skipping"
fi

echo ""
echo "=== Teardown complete ==="

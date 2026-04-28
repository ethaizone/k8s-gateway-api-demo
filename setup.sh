#!/usr/bin/env bash
set -euo pipefail

echo "=== Installing kind ==="
if command -v kind &>/dev/null; then
  echo "kind already installed: $(kind version)"
else
  curl -Lo /usr/local/bin/kind https://kind.sigs.k8s.io/dl/v0.24.0/kind-linux-amd64
  chmod +x /usr/local/bin/kind
  echo "kind installed: $(kind version)"
fi

echo ""
echo "=== Installing kubectl ==="
if command -v kubectl &>/dev/null; then
  echo "kubectl already installed: $(kubectl version --client --short 2>/dev/null || kubectl version --client 2>/dev/null | head -1)"
else
  curl -Lo /usr/local/bin/kubectl "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
  chmod +x /usr/local/bin/kubectl
  echo "kubectl installed: $(kubectl version --client --short 2>/dev/null || kubectl version --client 2>/dev/null | head -1)"
fi

echo ""
echo "=== Installing helm ==="
if command -v helm &>/dev/null; then
  echo "helm already installed: $(helm version --short)"
else
  curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  echo "helm installed: $(helm version --short)"
fi

echo ""
echo "=== Setup complete ==="

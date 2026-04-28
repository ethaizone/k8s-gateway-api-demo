# Kubernetes Gateway API Demo

A proof-of-concept demonstrating [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io/) routing using [NGINX Gateway Fabric](https://docs.nginx.com/nginx-gateway-fabric/) on a local [kind](https://kind.sigs.k8s.io/) cluster.

Covers **path-based routing**, **domain-based routing**, **path rewriting**, **request/response header modification** — all common Ingress patterns migrated to Gateway API.

**Designed to run inside Docker (DinD).** Uses `host.docker.internal` for all host access — no `localhost` or `127.0.0.1` required.

## Architecture

```
                    ┌─────────────────────────────────────────────┐
                    │            kind cluster                     │
                    │         (gateway-demo)                      │
                    │                                             │
  host.docker.internal:80 ──► NodePort 30080                      │
                              │                                   │
                              ▼                                   │
                    ┌──────────────────┐                          │
                    │  NGINX Gateway   │  ← Gateway + HTTPRoutes  │
                    │  Fabric (NGF)    │                          │
                    └──────┬───────────┘                          │
                      ┌────┼──────────┐                           │
                      ▼    ▼          ▼                           │
              ┌──────────┐┌───────────┐┌──────────┐               │
              │ root-api ││api-service││ echo-app │               │
              └──────────┘└───────────┘└──────────┘               │
                    │                                             │
                    └─────────────────────────────────────────────┘
```

## Routing Examples

### 1. Path-based routing

| Path   | Backend     | Description       |
| ------ | ----------- | ----------------- |
| `/`    | root-api    | Default catch-all |
| `/api` | api-service | API endpoints     |

### 2. Domain-based routing

| Hostname          | Backend     | Description                      |
| ----------------- | ----------- | -------------------------------- |
| `example.com`     | root-api    | Exact domain match               |
| `example.com/api` | api-service | Domain + path prefix match       |
| `api.example.com` | api-service | Exact domain match               |
| `*.example.org`   | root-api    | Wildcard — matches any subdomain |

### 3. Path rewriting + Header modification

Uses `app.example.com` hostname with an echo backend to demonstrate advanced features.

| Path             | Feature                     | Ingress Equivalent                        |
| ---------------- | --------------------------- | ----------------------------------------- |
| `/api/v1/users`  | Path rewrite (`/api` → `/`) | `rewrite-target: /$2`                     |
| `/echo/test`     | Request header injection    | `configuration-snippet: proxy_set_header` |
| `/secure-echo/*` | Response header injection   | `response-snippet: add_header`            |

**Note on `proxy-redirect`:** Gateway API's `ResponseHeaderModifier` supports static `add`/`set`/`remove` of headers, but does **not** support regex-based dynamic rewriting (like rewriting `Location: /v1/login` → `Location: /api/v1/login`). For that pattern, handle it at the application level or use NGF-specific NginxProxy policies.

## Prerequisites

| Tool    | Version |
| ------- | ------- |
| Docker  | 20+     |
| kind    | 0.24+   |
| kubectl | latest  |
| helm    | 3.0+    |

Install all tools at once:

```bash
./setup.sh
```

## Quick Start

```bash
# Deploy everything (cluster + NGF + apps + Gateway API resources)
./deploy.sh
```

This will:

1. Create a kind cluster with port `80 → 30080` mapping
2. Install Gateway API CRDs
3. Install NGINX Gateway Fabric v2.5.1 via Helm (OCI registry)
4. Build and load app images into the cluster
5. Deploy the Gateway, HTTPRoutes, and backend services

## Test

```bash
# --- 1. Path-based routing ---

curl http://host.docker.internal/
# → <h1>Root Service</h1>

curl http://host.docker.internal/api/
# → <h1>API Service</h1>


# --- 2. Domain-based routing (use --resolve to map fake domains) ---
NGF_IP=$(getent ahostsv4 host.docker.internal | head -1 | awk '{print $1}')

# example.com → Root Service
curl --resolve "example.com:80:${NGF_IP}" http://example.com/

# example.com/api → API Service (domain + path routing)
curl --resolve "example.com:80:${NGF_IP}" http://example.com/api/

# api.example.com → API Service
curl --resolve "api.example.com:80:${NGF_IP}" http://api.example.com/

# Wildcard *.example.org → Root Service (any subdomain)
curl --resolve "app.example.org:80:${NGF_IP}" http://app.example.org/


# --- 3. Path rewrite (Ingress rewrite-target equivalent) ---
# /api/v1/users is rewritten to /v1/users before hitting the backend
curl --resolve "app.example.com:80:${NGF_IP}" http://app.example.com/api/v1/users
# → "path": "/v1/users"   (the /api prefix was stripped)


# --- 4. Request header injection ---
# Gateway injects X-Forwarded-Prefix and X-Gateway-Host into the request
curl --resolve "app.example.com:80:${NGF_IP}" http://app.example.com/echo/test
# → "headers": { "x-forwarded-prefix": "/echo", "x-gateway-host": "app.example.com" }


# --- 5. Response header modification ---
# Gateway adds custom headers to the response
curl -I --resolve "app.example.com:80:${NGF_IP}" http://app.example.com/secure-echo/test
# → X-Response-Source: gateway-api
# → Strict-Transport-Security: max-age=31536000; includeSubDomains
```

## Ingress → Gateway API Migration Reference

| Ingress Feature        | Ingress Annotation                        | Gateway API Equivalent                        |
| ---------------------- | ----------------------------------------- | --------------------------------------------- |
| Path rewrite           | `rewrite-target: /$2`                     | `URLRewrite` filter with `ReplacePrefixMatch` |
| Request headers        | `configuration-snippet: proxy_set_header` | `RequestHeaderModifier` filter                |
| Response headers       | `response-snippet: add_header`            | `ResponseHeaderModifier` filter               |
| Domain routing         | `spec.rules[].host`                       | `spec.hostnames[]`                            |
| Wildcard domains       | `host: *.example.org`                     | `hostnames: ["*.example.org"]`                |
| Path matching          | `path: /api(/\|$)(.*)`                    | `pathPrefix: /api`                            |
| Proxy redirect (regex) | `proxy-redirect-from/to`                  | ⚠️ No direct equivalent — handle at app level |

## Teardown

```bash
./teardown.sh
```

## Project Structure

```
.
├── deploy.sh                      # Main deployment script
├── setup.sh                       # Install prerequisites (kind, kubectl, helm)
├── teardown.sh                    # Delete the kind cluster
├── kind-cluster.yaml              # kind cluster config (DinD-friendly)
├── gateway/
│   ├── gateway.yaml               # Gateway resource (GatewayClass created by NGF helm chart)
│   ├── httproutes.yaml            # HTTPRoute rules — path-based routing
│   ├── httproutes-domain.yaml     # HTTPRoute rules — domain-based routing
│   └── httproutes-rewrite.yaml    # HTTPRoute rules — rewrite + header modification
└── apps/
    ├── root-api/                  # Simple nginx serving "/"
    │   ├── Dockerfile
    │   ├── index.html
    │   └── k8s.yaml               # Deployment + Service
    ├── api-service/               # Simple nginx serving "/api" and "/"
    │   ├── Dockerfile
    │   ├── default.conf
    │   ├── index.html             # Content for /api path
    │   ├── home.html              # Content for / (used by domain routing)
    │   └── k8s.yaml               # Deployment + Service
    └── echo-app/                  # Echo server (returns request info as JSON)
        └── k8s.yaml               # Deployment + Service (uses public image)
```

## Gateway API Resources

| Resource     | Name                         | Purpose                                                        |
| ------------ | ---------------------------- | -------------------------------------------------------------- |
| GatewayClass | `nginx`                      | Auto-created by NGF helm chart                                 |
| Gateway      | `demo-gateway`               | Listens on port 80, accepts same-namespace                     |
| HTTPRoute    | `root-api-route`             | Routes path `/` → root-api:80                                  |
| HTTPRoute    | `api-service-route`          | Routes path `/api` → api-service:80                            |
| HTTPRoute    | `example-com-route`          | Routes host `example.com` `/` → root-api, `/api` → api-service |
| HTTPRoute    | `api-example-com-route`      | Routes host `api.example.com` → api-service                    |
| HTTPRoute    | `wildcard-example-com-route` | Routes host `*.example.org` → root-api:80                      |
| HTTPRoute    | `echo-rewrite-route`         | Routes host `app.example.com` with path rewrite + header mods  |

## DinD (Docker-in-Docker) Notes

- **kubeconfig** is patched to use `host.docker.internal` instead of `127.0.0.1`
- **kind port mapping** uses `containerPort: 30080` → `hostPort: 80` to route through the NodePort service
- **All test URLs** use `http://host.docker.internal` — not `localhost` or `127.0.0.1`
- **Domain-based tests** use `--resolve` with the IPv4 of `host.docker.internal` to simulate custom domains

## References

- [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io/)
- [NGINX Gateway Fabric Docs](https://docs.nginx.com/nginx-gateway-fabric/)
- [NGINX Gateway Fabric - Helm Install](https://docs.nginx.com/nginx-gateway-fabric/install/helm/)
- [kind Documentation](https://kind.sigs.k8s.io/)

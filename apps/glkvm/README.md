# GLKVM Routing & Health Architecture

This directory configures external ingress routing and dashboard discovery for the physical GLKVM device located outside the Kubernetes cluster at `glkvm.home.kevinastone.com`.

## Current Setup

### 1. External Envoy Gateway Backend (`backend.yaml`)

- **TLS & Self-Signed Certificates**: The GLKVM device serves HTTPS on port 443 with a self-signed certificate, so Envoy Gateway's `Backend` skips upstream TLS verification (`tls.insecureSkipVerify: true`).
- **WebSocket over TLS**: `appProtocols: [gateway.envoyproxy.io/wss]` configures Envoy Gateway to support WebSocket upgrade handshakes over TLS using HTTP/1.1 upstream.
- **FQDN Endpoint**: Routes upstream traffic to `glkvm.home.kevinastone.com:443`.

### 2. Homepage Health Check Stub (`deployment.yaml`)

- Homepage discovers the GLKVM dashboard entry via annotations on [`http-route.yaml`](./http-route.yaml).
- Following the same pattern as [`apps/unifi`](../unifi/README.md), a lightweight stub `pause` deployment ([`deployment.yaml`](./deployment.yaml)) satisfies Homepage's `gethomepage.dev/pod-selector: "app.kubernetes.io/name=glkvm"` health check.

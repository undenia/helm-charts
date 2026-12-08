# undenia-gateway

The Undenia gateway sits between AI agents and model providers (OpenAI-,
Anthropic- and Mistral-compatible APIs) and MCP servers. It records prompts,
responses and tool calls, signs them and forwards them to Undenia ingestion over
mTLS. Real provider keys never reach the agents: agents only hold a short-lived
gateway token.

## Install

```bash
helm install undenia-gateway oci://ghcr.io/undenia/charts/undenia-gateway \
  --version 0.1.0 --namespace undenia --create-namespace \
  --set ingest.endpoint=ingest.undenia.com:443 \
  --set ingest.clientCertSecret=gateway-ingest-client \
  --set signing.existingSecret=gateway-signing \
  --set agentAuth.existingSecret=gateway-agent-auth \
  --set providerCredentialsSecret=gateway-providers \
  --set tls.existingSecret=gateway-tls
```

Secrets are never created by the chart: create them yourself, or with External
Secrets Operator or cert-manager (`tls.certManager.enabled=true`).

| Secret | Keys |
| --- | --- |
| `signing.existingSecret` | `signing.key` (Ed25519 private key) |
| `ingest.clientCertSecret` | `tls.crt`, `tls.key` (mTLS client certificate) |
| `agentAuth.existingSecret` | `public.pem` (verifies agent tokens), unless `agentAuth.jwksUrl` is set |
| `providerCredentialsSecret` | e.g. `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `MISTRAL_API_KEY` |
| `tls.existingSecret` | `tls.crt`, `tls.key` (serving certificate) |

Point the agents' model API base URL to
`https://undenia-gateway.<namespace>.svc:8443` and label agent pods
`undenia.com/agent=true` (the NetworkPolicy only admits those).

## Security

- Non-root (uid 65532), read-only root filesystem, all capabilities dropped,
  seccomp `RuntimeDefault`, no service account token mounted.
- TLS 1.3 for agents and for ingestion (mTLS).
- NetworkPolicy: ingress only from agent pods (and metrics from the monitoring
  namespace); egress only to DNS, HTTPS on public addresses (private ranges are
  excluded so the gateway cannot be used to reach internal services) and the
  ingestion endpoint.
- HorizontalPodAutoscaler (CPU and memory), PodDisruptionBudget, spread across
  zones and nodes.

## Values

| Key | Default | Description |
| --- | --- | --- |
| `replicaCount` | `2` | Replicas when autoscaling is disabled |
| `providers` | `[openai, anthropic, mistral]` | Allowed model providers |
| `providerCredentialsSecret` | `""` | Secret with provider API keys (env vars) |
| `mcp.enabled` | `true` | Proxy MCP tool calls |
| `agentAuth.jwksUrl` | `""` | JWKS URL (HTTPS) for agent tokens |
| `agentAuth.existingSecret` | `""` | Public key for agent tokens when no JWKS URL |
| `agentAuth.maxTokenTTL` | `1h` | Longest accepted agent token |
| `signing.existingSecret` / `.secretKey` | `""` / `signing.key` | **Required.** Ed25519 signing key |
| `ingest.endpoint` | `""` | **Required.** `host:port` of ingestion |
| `ingest.serverName` | `""` | TLS server name override |
| `ingest.clientCertSecret` | `""` | **Required.** mTLS client certificate |
| `ingest.caBundle.*` | `""` | Extra CA to verify ingestion |
| `tls.enabled` | `true` | Serve agents over TLS |
| `tls.existingSecret` | `""` | Serving certificate (required unless cert-manager) |
| `tls.certManager.*` | disabled | Issue the serving certificate with cert-manager |
| `logLevel` | `info` | Log level |
| `service.type` / `.port` | `ClusterIP` / `8443` | Service |
| `resources` | 100m/128Mi – 1/512Mi | Requests and limits |
| `autoscaling.*` | enabled, 2–10, 70 % CPU, 80 % memory | HorizontalPodAutoscaler |
| `podDisruptionBudget.*` | enabled, minAvailable 1 | PodDisruptionBudget |
| `topologySpread.enabled` | `true` | Spread across zones and nodes |
| `podSecurityContext` | non-root 65532, RuntimeDefault | `runAsNonRoot` must stay `true` |
| `networkPolicy.*` | enabled | See Security |
| `metrics.*` | enabled on 9464, no ServiceMonitor | Prometheus metrics |
| `image.*` | `ghcr.io/undenia/gateway` | Prefer a digest in production |

## Tests

`helm test <release>` runs a pod that calls `/healthz` on the gateway.

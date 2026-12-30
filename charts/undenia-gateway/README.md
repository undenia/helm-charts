# undenia-gateway

The Undenia gateway sits between AI agents and model providers (OpenAI- and
Anthropic-compatible APIs, or any HTTP JSON API) and MCP servers. It records
prompts, responses and tool calls, signs them and sends them to Undenia
ingestion (gRPC, mutual TLS) or a community server. Real provider keys never
reach the agents: agents only hold a short-lived gateway token.

## Install

```bash
kubectl -n undenia create secret generic gateway-keys \
  --from-literal=signing-key="$(undenia-gateway keygen)" \
  --from-literal=token-key="$(undenia-gateway keygen)" \
  --from-literal=body-key="$(undenia-gateway keygen)" \
  --from-literal=admin-token="$(undenia-gateway keygen)"
kubectl -n undenia create secret generic gateway-providers \
  --from-literal=OPENAI_API_KEY=... --from-literal=ANTHROPIC_API_KEY=...

helm install undenia-gateway oci://ghcr.io/undenia/charts/undenia-gateway \
  --version 0.2.1 --namespace undenia \
  --set secrets.existingSecret=gateway-keys \
  --set providerCredentialsSecret=gateway-providers
```

The chart renders the gateway's configuration (`gateway.yaml`, YAML, keys of
`gateway/src/config.rs` and `gateway/examples/gateway.yaml` in the undenia
repository) into a ConfigMap mounted at `/etc/undenia/gateway.yaml`; the
rendered files pass `undenia-gateway check-config`. Secrets are never in the
configuration: keys are mounted as files from `secrets.existingSecret` and
provider keys come as environment variables from `providerCredentialsSecret`.

| Secret | Keys |
| --- | --- |
| `secrets.existingSecret` | `signing-key`, `token-key`, `admin-token`; `body-key` with `recording.storeBodies`; `previous-token-key` with `secrets.previousTokenKey`; `sink-token` with `sink.kind=http`; `webhook-secret` with `approvals.webhookUrl` |
| `providerCredentialsSecret` | the variables named by `upstreams[].api_key.env` and `mcp.servers[].bearer.env` |
| `sink.clientCertSecret` | `tls.crt`, `tls.key` (with `sink.kind=grpc`) |

Issue agent tokens with
`kubectl exec deploy/<release> -- undenia-gateway token --config /etc/undenia/gateway.yaml --agent <id> --name "<name>" --ttl 3600`,
point the agents' base URL to `http://<release>.<namespace>.svc:8787/<upstream>`
(for example `/openai/v1`, `/anthropic`) and MCP clients to
`/mcp/<server>`, and label agent pods `undenia.com/agent=true` (the
NetworkPolicy only admits those).

## Ports

| Port | Service | Use |
| --- | --- | --- |
| 8787 | `<release>` | Agents: LLM proxy (`/<upstream>/...`), MCP proxy (`/mcp/<name>`), `/healthz`, `/readyz` |
| 8788 | `<release>-admin` (ClusterIP) | Administration: approvals API (bearer `admin-token`) |

The gateway serves plain HTTP: terminate TLS in front of it (service mesh,
ingress or sidecar) for any traffic that leaves the node. It has no Prometheus
endpoint yet.

## Security

- Non-root (uid 65532), read-only root filesystem, all capabilities dropped,
  seccomp `RuntimeDefault`, no service account token mounted.
- Exactly one replica (`Recreate`): one gateway identity writes one hash
  chain, and two writers would fork it. Scale with several releases, one
  identity each.
- NetworkPolicy: agents port only from agent pods, admin port only from the
  release namespace (`networkPolicy.adminPeers`); egress only to DNS, HTTPS on
  public addresses (private ranges are excluded so the gateway cannot be used
  to reach internal services) and the evidence sink.
- MCP `Host` header allow-list (DNS rebinding protection): the Service names
  and localhost, plus `mcp.extraAllowedHosts`.
- The journal volume carries `helm.sh/resource-policy: keep`.

## Values

| Key | Default | Gateway key | Description |
| --- | --- | --- | --- |
| `secrets.existingSecret` | `""` | `identity`, `auth`, `admin`, ... | **Required.** Gateway keys (see above) |
| `secrets.previousTokenKey` | `false` | `auth.previous_token_key` | Accept tokens of the previous key |
| `providerCredentialsSecret` | `""` | | Provider and MCP credentials (environment) |
| `upstreams` | OpenAI, Anthropic | `upstreams` | `name`, `kind`, `base_url`, `provider`, `api_key: {env}`, `auth_header`, `auth_scheme` |
| `auth.maxTokenTtlSecs` | `86400` | `auth.max_token_ttl_secs` | Longest agent token |
| `limits` | `{}` | `limits` | Request limits (keys of the gateway) |
| `mcp.servers` | `[]` | `mcp.servers` | `name`, `url`, `bearer: {env}` |
| `mcp.policy` | `{}` | `mcp.policy` | Tool policy (`allow`, `deny`, `require_approval`) |
| `mcp.extraAllowedHosts` | `[]` | `mcp.allowed_hosts` | Added to the Service names |
| `approvals.timeoutSecs` / `.maxPending` / `.webhookUrl` | `300` / `256` / `""` | `approvals` | Human approvals |
| `recording.storeBodies` | `true` | `recording.store_bodies` | Bodies encrypted with `body-key` |
| `recording.redaction` | enabled, built-in rules | `recording.redaction` | Redaction |
| `sink.kind` | `none` | `sink.kind` | `none`, `grpc` or `http` |
| `sink.endpoint` / `.serverName` / `.caBundle` / `.clientCertSecret` | | `sink.endpoint`, `domain`, `ca_file`, `cert_file`, `key_file` | gRPC ingestion (mutual TLS) |
| `sink.url` | `""` | `sink.url` | Community server ingestion URL (`sink-token`) |
| `persistence.*` | enabled, 5Gi | `data_dir` | Journal volume at `/var/lib/undenia-gateway` |
| `logLevel` | `info` | `UNDENIA_LOG` | Level or tracing filter (JSON logs) |
| `service.type` / `.port` / `.adminPort` | `ClusterIP` / `8787` / `8788` | `listen`, `admin_listen` | Services |
| `resources` | 100m/128Mi – 1/512Mi | | Requests and limits |
| `podSecurityContext` | non-root 65532, RuntimeDefault | | `runAsNonRoot` must stay `true` |
| `networkPolicy.*` | enabled | | See Security |
| `image.*` | `ghcr.io/undenia/gateway` | | Prefer a digest in production |

### Changes in 0.2.1

The default image is version 0.1.2. Images are published from 0.1.1: the
earlier default, 0.1.0, does not exist.

### Changes in 0.2.0

The chart now renders the gateway's real configuration and ports. Removed
values the gateway never read: `replicaCount` and `autoscaling` (one replica
per identity), `podDisruptionBudget`, `topologySpread`, `providers` (now
`upstreams`), `mcp.enabled`, `agentAuth` (the gateway issues its own tokens),
`signing` and `ingest` (now `secrets` and `sink`), `tls` (TLS is terminated in
front of the gateway) and `metrics` (no Prometheus endpoint yet).

## Tests

`helm test <release>` runs a pod labelled as an agent that calls `/healthz`.

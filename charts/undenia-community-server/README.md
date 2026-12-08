# undenia-community-server

A self-hosted Undenia ingestion service and dashboard for individuals and small
teams: receives events from sensors and gateways over mTLS, verifies the hash
chains, anchors checkpoints with OpenTimestamps and shows sessions, timelines and
verification status. Data lives in SQLite on a persistent volume, so the server
runs as **one replica**. For multi-tenancy, long retention and compliance
features, use the hosted Undenia platform.

## Install

```bash
helm install undenia oci://ghcr.io/undenia/charts/undenia-community-server \
  --version 0.1.0 --namespace undenia --create-namespace \
  --set ingest.tls.existingSecret=community-tls \
  --set ingest.tls.clientCASecret=community-client-ca \
  --set dashboard.auth.existingSecret=community-dashboard
```

| Secret | Keys |
| --- | --- |
| `ingest.tls.existingSecret` | `tls.crt`, `tls.key`: server certificate shown to sensors |
| `ingest.tls.clientCASecret` | `ca.crt`: CA of the sensor client certificates (mTLS is mandatory) |
| `dashboard.auth.existingSecret` | `password-hash`: argon2id hash of the administrator password |
| `ingest.enrollment.existingSecret` | `token`: secret used to issue sensor enrollment tokens (optional) |

Then install sensors with `--set ingest.endpoint=<ingest address>:4433` and
`--set ingest.caBundle.configMapName=<ConfigMap with your server CA>`.

## Security

- Non-root (uid 65532), read-only root filesystem, all capabilities dropped,
  seccomp `RuntimeDefault`, no service account token.
- Ingestion: TLS 1.3, client certificate required.
- Dashboard: plain HTTP inside the pod network, only reachable from your ingress
  controller namespaces (label them `undenia.com/ingress=true`) or through
  `kubectl port-forward`. The Ingress always requires a TLS secret.
- The data volume carries `helm.sh/resource-policy: keep`: uninstalling the
  release never deletes evidence. Use an encrypted storage class.

## Values

| Key | Default | Description |
| --- | --- | --- |
| `ingest.port` | `4433` | gRPC ingestion port (mTLS) |
| `ingest.tls.existingSecret` | `""` | **Required.** Server certificate |
| `ingest.tls.clientCASecret` | `""` | **Required.** CA of sensor certificates |
| `ingest.enrollment.existingSecret` | `""` | Enrollment secret |
| `dashboard.port` | `8080` | Dashboard port |
| `dashboard.auth.existingSecret` | `""` | **Required.** Administrator password hash |
| `anchoring.opentimestamps.enabled` / `.calendars` | `true` / three public calendars | OpenTimestamps anchoring (HTTPS calendars only) |
| `retention.days` | `365` | Days to keep events (`0` = forever) |
| `persistence.*` | enabled, 20Gi, RWO | Data volume |
| `service.type` | `ClusterIP` | Dashboard Service |
| `service.ingest.type` / `.annotations` | `ClusterIP` / `{}` | Ingestion Service (use `LoadBalancer` for external sensors) |
| `ingress.*` | disabled | Dashboard Ingress (`host` and `tlsSecret` required) |
| `resources` | 100m/128Mi – 1/1Gi | Requests and limits |
| `podSecurityContext` | non-root 65532 | `runAsNonRoot` must stay `true` |
| `networkPolicy.*` | enabled | Ingest open to mTLS clients, dashboard to ingress namespaces |
| `metrics.*` | enabled on 9464 | Prometheus metrics, optional ServiceMonitor |
| `image.*` | `ghcr.io/undenia/community-server` | Prefer a digest in production |

## Backups

Back up the volume (for example with Velero) and keep exports: an export plus
the sensors' public keys is enough to verify the evidence anywhere, without this
server.

## Tests

`helm test <release>` checks that the dashboard answers on `/healthz`.

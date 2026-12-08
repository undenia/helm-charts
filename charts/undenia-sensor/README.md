# undenia-sensor

The Undenia sensor records what AI agents really do on a Linux node (process
execution, file access, network connections) with eBPF, chains and signs every
event, and sends it to an Undenia ingestion endpoint over mTLS. One sensor per
node sees every container on that node.

## Install

```bash
kubectl create namespace undenia-sensor
kubectl -n undenia-sensor create secret generic undenia-enrollment --from-literal=token=<enrollment token>

helm install undenia-sensor oci://ghcr.io/undenia/charts/undenia-sensor \
  --version 0.1.0 --namespace undenia-sensor \
  --set ingest.endpoint=ingest.undenia.com:443 \
  --set ingest.enrollment.existingSecret=undenia-enrollment
```

Verify the chart signature before installing (see the repository README).

## Requirements

- Linux nodes with kernel **5.8 or later** and BTF (`/sys/kernel/btf/vmlinux`);
  kernels 5.15, 6.1 and 6.8 are tested.
- A container runtime whose default seccomp profile allows `bpf()` with
  `CAP_BPF` and `perf_event_open()` with `CAP_PERFMON` (containerd 1.7+, CRI-O 1.26+).
- Not supported as is: Fargate, GKE Autopilot, Cloud Run (no kernel access),
  gVisor and Kata (one kernel per sandbox).

## Privileges, and why

The sensor is **not** a privileged container. It needs exactly:

| Setting | Reason |
| --- | --- |
| `CAP_BPF` | Load eBPF programs and maps |
| `CAP_PERFMON` | Attach programs to tracepoints and perf events |
| `CAP_SYS_RESOURCE` | Raise the locked-memory limit for eBPF maps on kernels older than 5.11 |
| `hostPID: true` | Attribute every event to the real host process, then to its pod and container |
| uid 0 | Kubernetes does not set ambient capabilities, so added capabilities are only effective for root. Every other capability is dropped. |
| `hostPath` `/sys/kernel/tracing`, `/sys/kernel/btf` (read-only) | Tracepoint definitions and kernel type information (CO-RE) |
| `hostPath` `/var/lib/undenia-sensor` | Encrypted local buffer, sensor key and certificate, kept across restarts so the hash chain never breaks |

Everything else is locked down: read-only root filesystem,
`allowPrivilegeEscalation: false`, seccomp `RuntimeDefault`, AppArmor
`RuntimeDefault`, no host network, no host IPC, **no listening port** unless
metrics are enabled, read-only Kubernetes access limited to pods and namespaces.
`compatibility.privileged` exists only for kernels without `CAP_BPF`; avoid it.

If your cluster enforces Pod Security Admission, label the sensor namespace
`pod-security.kubernetes.io/enforce=privileged` (the `restricted` and `baseline`
profiles forbid `hostPID` and added capabilities) and keep every other namespace
`restricted`. With Kyverno or Gatekeeper, scope the exception to this namespace,
this image and these three capabilities.

## Connection to ingestion

- TLS 1.3 only, mutual TLS. The enrollment token in `ingest.enrollment` is used
  once to obtain the sensor client certificate; the private key is generated on
  the node and never leaves it. The tenant is identified by that certificate,
  never by request content.
- `ingest.caBundle` adds a private CA for a self-hosted community server.
- When the endpoint is unreachable, events wait in the encrypted local buffer
  (`buffer.maxSizeMiB`). An overflow is recorded as a signed `sensor.gap` event.

## Values

| Key | Default | Description |
| --- | --- | --- |
| `ingest.endpoint` | `""` | **Required.** `host:port` of the ingestion service |
| `ingest.serverName` | `""` | TLS server name, if different from the host |
| `ingest.caBundle.configMapName` / `.key` | `""` / `ca.crt` | Extra CA to verify the server |
| `ingest.enrollment.existingSecret` / `.secretKey` | `""` / `token` | Secret with the one-time enrollment token |
| `capture.process` / `.file` / `.network` | `true` | Event families to record |
| `capture.excludeNamespaces` | `[kube-system]` | Namespaces never recorded |
| `masking.enabled` | `true` | Mask secrets in captured command lines and paths |
| `buffer.maxSizeMiB` | `1024` | Maximum size of the local encrypted buffer |
| `stateHostPath` | `/var/lib/undenia-sensor` | Host directory for sensor state |
| `hostPID` | `true` | Share the host PID namespace |
| `kubernetesEnrichment.enabled` | `true` | Add pod, namespace, labels and service account to events |
| `logLevel` | `info` | `error`, `warn`, `info`, `debug` |
| `seccompProfile` | `RuntimeDefault` | `RuntimeDefault` or `Localhost` (never `Unconfined`) |
| `appArmorProfile` | `RuntimeDefault` | AppArmor profile |
| `compatibility.privileged` | `false` | Privileged mode for kernels without `CAP_BPF` only |
| `resources` | 50m/128Mi – 500m/512Mi | Requests and limits (both required) |
| `priorityClass.create` / `.value` / `.name` | `true` / `1000000` / `""` | Scheduling priority |
| `terminationGracePeriodSeconds` | `30` | Time to sign the final checkpoint |
| `updateStrategy` | RollingUpdate, 1 unavailable | DaemonSet update strategy |
| `nodeSelector` | `kubernetes.io/os: linux` | Node selection |
| `tolerations` | `[{operator: Exists}]` | Run on every node |
| `probes.command` | `[undenia-sensor, health]` | Exec liveness/readiness command |
| `serviceAccount.*` | create | Service account |
| `metrics.enabled` / `.port` | `false` / `9464` | Prometheus metrics on the pod IP |
| `metrics.serviceMonitor.*` | disabled | ServiceMonitor (Prometheus Operator) |
| `networkPolicy.enabled` | `true` | Egress only to DNS, ingestion and the Kubernetes API |
| `networkPolicy.ingestCIDRs` | `[0.0.0.0/0]` | Restrict to your ingestion addresses when known |
| `networkPolicy.kubeAPI.cidrs` / `.ports` | `[0.0.0.0/0]` / `[443, 6443]` | Kubernetes API address |
| `image.registry` / `.repository` / `.tag` / `.digest` | `ghcr.io` / `undenia/sensor` / appVersion / `""` | Prefer a digest in production |

All values are validated by `values.schema.json`; unknown keys are rejected.

## Hardening checklist

- Pin `image.digest` and verify the image signature at admission.
- Narrow `networkPolicy.ingestCIDRs` and `networkPolicy.kubeAPI.cidrs`.
- Alert when a sensor pod is missing on a node: no sensor, no evidence.

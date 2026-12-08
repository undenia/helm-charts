# undenia-sensor

The Undenia sensor records what AI agents really do on a Linux node (process
execution, file access, network connections) with eBPF, chains and signs every
event, and sends it to an Undenia ingestion endpoint over mutual TLS. One sensor per
node sees every container on that node.

## Install

```bash
kubectl create namespace undenia-sensor
# CA that signs the ingestion server certificate: the sensor trusts it only.
kubectl -n undenia-sensor create configmap undenia-ingest-ca --from-file=ca.crt=ingest-ca.pem

helm install undenia-sensor oci://ghcr.io/undenia/charts/undenia-sensor \
  --version 0.2.0 --namespace undenia-sensor \
  --set upload.mode=community \
  --set ingest.endpoint=undenia.example.lan:7443 \
  --set ingest.caBundle.configMapName=undenia-ingest-ca
```

Verify the chart signature before installing (see the repository README).

The chart renders the sensor's TOML configuration (`sensor.toml`, keys
documented in `sensor/linux/README.md` of the undenia repository) into a
ConfigMap mounted at `/etc/undenia/sensor.toml`, and the node directory
`stateHostPath` at `/var/lib/undenia`.

## Enrolment

A client certificate identifies one sensor, and each node runs its own sensor
(its own id and signing key in `stateHostPath`), so every node needs its own
certificate. The sensor does not enrol by itself yet; per node:

1. Install the chart with `upload.mode=none` (or `file`). The sensor creates
   its id and keys and starts recording into its encrypted local buffer.
2. Print the node's sensor id and public key:
   `kubectl -n undenia-sensor exec <pod> -- undenia-sensor --config /etc/undenia/sensor.toml init`
3. Enrol them with a single-use token (`POST /v1/enroll` on the community
   server, or the platform console), with a certificate request for a key
   generated on the node, and store the certificate and key on the node as
   `stateHostPath/tls/client.crt` and `stateHostPath/tls/client.key`
   (mode 0600, owned by root).
4. Switch to `upload.mode=community` or `platform`. The sensor uploads what it
   buffered, then streams new events.

In `community` and `platform` mode, a sensor whose certificate files are
missing does not start.

## Requirements

- Linux nodes with kernel **5.8 or later** and BTF (`/sys/kernel/btf/vmlinux`);
  kernels 5.15, 6.1 and 6.8 are tested.
- A container runtime whose default seccomp profile allows `bpf()` with
  `CAP_BPF` and `perf_event_open()` with `CAP_PERFMON` (containerd 1.7+, CRI-O 1.26+).
- Not supported as is: Fargate, GKE Autopilot, Cloud Run (no kernel access),
  gVisor and Kata (one kernel per sandbox).

## Privileges, and why

The sensor is **not** a privileged container. It starts as uid 0 with only
these capabilities, loads its eBPF programs and reads its keys, then switches
to the distroless `nonroot` user (65532), clears every capability set and sets
`no_new_privs`: the running sensor holds no privilege at all.

| Setting | Reason |
| --- | --- |
| `CAP_BPF` | Load eBPF programs and maps |
| `CAP_PERFMON` | Attach programs to tracepoints and perf events |
| `CAP_SYS_RESOURCE` | Raise the locked-memory limit for eBPF maps on kernels older than 5.11 |
| `CAP_SETUID`, `CAP_SETGID` | Switch to the `nonroot` user and group after loading |
| `CAP_CHOWN` | Hand the buffer directory over to the `nonroot` user |
| `hostPID: true` | Attribute every event to the real host process, then to its pod and container |
| uid 0 at start | Kubernetes does not set ambient capabilities, so added capabilities are only effective for root. Every other capability is dropped. |
| `hostPath` `/sys/kernel/tracing`, `/sys/kernel/btf` (read-only) | Tracepoint definitions and kernel type information (CO-RE) |
| `hostPath` `stateHostPath` | Sensor id, signing key, encrypted buffer and client certificate, kept across restarts so the hash chain never breaks |
| `hostPath` `sdk.hostPath` (only with `sdk.enabled`) | Local socket for agent SDKs |

Everything else is locked down: read-only root filesystem,
`allowPrivilegeEscalation: false`, seccomp `RuntimeDefault`, AppArmor
`RuntimeDefault`, no host network, no host IPC, **no listening port** unless
metrics are enabled, no Kubernetes API access (no service account token).
`compatibility.privileged` exists only for kernels without `CAP_BPF`; avoid it.

If your cluster enforces Pod Security Admission, label the sensor namespace
`pod-security.kubernetes.io/enforce=privileged` (the `restricted` and `baseline`
profiles forbid `hostPID` and added capabilities) and keep every other namespace
`restricted`. With Kyverno or Gatekeeper, scope the exception to this namespace,
this image and these six capabilities.

## Connection to ingestion

- `upload.mode`: `platform` (mutual TLS required), `community` (self-hosted
  community server), `file` (JSON Lines under `stateHostPath/export` on the
  node) or `none` (local buffer only).
- TLS 1.3 with mutual TLS. The server is verified against
  `ingest.caBundle` only, never against system roots, so the CA is required in
  `platform` and `community` modes. The client certificate and key are read
  from the node (see Enrolment); the private key never leaves it.
- When the endpoint is unreachable, events wait in the encrypted local buffer
  (`buffer.maxSizeMiB`). An overflow is recorded as a signed `sensor.gap` event.
- The host name in `sensor.started` is the pod name; the sensor id, kept in
  `stateHostPath`, identifies the node.

## Values

| Key | Default | Sensor key | Description |
| --- | --- | --- | --- |
| `upload.mode` | `platform` | `[upload] mode` | `platform`, `community`, `file` or `none` |
| `upload.batchMaxEvents` | `500` | `[upload] batch_max_events` | Events per batch (1 to 10000) |
| `ingest.endpoint` | `""` | `[upload] endpoint` | `host:port`, required in `platform` and `community` modes |
| `ingest.serverName` | `""` | `[upload] server_name` | TLS server name, if different from the host |
| `ingest.caBundle.configMapName` / `.key` | `""` / `ca.crt` | `[upload] ca_file` | CA of the ingestion server, required in `platform` and `community` modes |
| `ingest.clientCertificate.enabled` | `true` | | Mutual TLS (required by `platform`) |
| `ingest.clientCertificate.certFile` / `.keyFile` | `tls/client.crt` / `tls/client.key` | `[upload] cert_file` / `key_file` | Per-node files, relative to `stateHostPath` |
| `capture.fileReads` | `true` | `[capture] file_reads` | Record read-only opens |
| `capture.redactArgv` | `true` | `[capture] redact_argv` | Mask secrets in command lines |
| `capture.extraExcludePathPrefixes` | `[]` | `[capture] exclude_path_prefixes` | Added to the sensor defaults |
| `capture.extraProtectedPaths` | `[]` | `[capture] protected_paths` | Added to the sensor defaults and `stateHostPath` |
| `agents.builtinRules` | `true` | `[agents] builtin_rules` | Built-in agent rules |
| `agents.rules` | `[]` | `[[agents.rules]]` | `id`, `name`, `exe_names`, `exe_paths`, `argv_contains`, `cgroup_contains` |
| `buffer.maxSizeMiB` | `1024` | `[buffer] max_bytes` | Local encrypted buffer, 32 MiB to 64 GiB |
| `sdk.enabled` / `.hostPath` / `.allowedUids` | `false` / `/run/undenia` / `[]` | `[sdk]` | SDK socket on the node, group 65532 |
| `stateHostPath` | `/var/lib/undenia-sensor` | `[sensor] state_dir` | Node directory for the sensor state |
| `hostPID` | `true` | | Share the host PID namespace |
| `logLevel` | `info` | `UNDENIA_LOG` | `error`, `warn`, `info`, `debug` |
| `seccompProfile` | `RuntimeDefault` | | `RuntimeDefault` or `Localhost` (never `Unconfined`) |
| `appArmorProfile` | `RuntimeDefault` | | AppArmor profile |
| `compatibility.privileged` | `false` | | Privileged mode for kernels without `CAP_BPF` only |
| `resources` | 50m/128Mi – 500m/512Mi | | Requests and limits (both required) |
| `priorityClass.create` / `.value` / `.name` | `true` / `1000000` / `""` | | Scheduling priority |
| `terminationGracePeriodSeconds` | `30` | | Time to sign the final checkpoint |
| `updateStrategy` | RollingUpdate, 1 unavailable | | DaemonSet update strategy |
| `nodeSelector` | `kubernetes.io/os: linux` | | Node selection |
| `tolerations` | `[{operator: Exists}]` | | Run on every node |
| `probes.command` | `undenia-sensor --config /etc/undenia/sensor.toml health` | | Exec liveness/readiness command |
| `serviceAccount.*` | create | | Service account (its token is never mounted) |
| `metrics.enabled` / `.port` | `false` / `9464` | `[metrics] listen`, `allow_remote` | Prometheus metrics on the pod IP |
| `metrics.serviceMonitor.*` | disabled | | ServiceMonitor (Prometheus Operator) |
| `networkPolicy.enabled` | `true` | | Egress only to DNS and ingestion (none in `file` and `none` modes) |
| `networkPolicy.ingestCIDRs` | `[0.0.0.0/0]` | | Restrict to your ingestion addresses when known |
| `image.registry` / `.repository` / `.tag` / `.digest` | `ghcr.io` / `undenia/sensor` / appVersion / `""` | | Prefer a digest in production |

All values are validated by `values.schema.json`; unknown keys are rejected.

### Changes in 0.2.0

The chart now renders the sensor's real TOML configuration. Removed values
that the sensor never read: `ingest.enrollment`, `capture.process`,
`capture.file`, `capture.network`, `capture.excludeNamespaces`,
`masking.enabled` (now `capture.redactArgv`), `kubernetesEnrichment` (and its
ClusterRole) and `networkPolicy.kubeAPI`.

## Hardening checklist

- Pin `image.digest` and verify the image signature at admission.
- Narrow `networkPolicy.ingestCIDRs`.
- Scope recording with a `cgroup_contains` agent rule rather than names.
- Alert when a sensor pod is missing on a node: no sensor, no evidence.

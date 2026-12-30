# Undenia Helm charts

Kubernetes charts for [Undenia](https://github.com/undenia/undenia), the open
source flight recorder for AI agents.

| Chart | Deploys |
| --- | --- |
| [`undenia-sensor`](charts/undenia-sensor/) | The eBPF sensor as a DaemonSet, one per Linux node |
| [`undenia-gateway`](charts/undenia-gateway/) | The LLM and MCP gateway as a Deployment, with HPA and NetworkPolicy |
| [`undenia-community-server`](charts/undenia-community-server/) | The self-hosted ingestion service and dashboard |

> Status: preview. The charts are tested (lint, schema, rendering, security
> checks) and install version 0.1.2 of the images by default.

## Install

Charts are published as signed OCI artifacts on GitHub Container Registry:

```bash
helm install undenia-sensor oci://ghcr.io/undenia/charts/undenia-sensor \
  --version 0.3.1 --namespace undenia-sensor --create-namespace \
  --set upload.mode=community \
  --set ingest.endpoint=undenia.example.lan:7443 \
  --set ingest.caBundle.configMapName=undenia-ingest-ca
```

Until the first charts are published there, or to install a chart from a copy
of this repository, replace the `oci://` address with its directory
(`./charts/undenia-sensor`) and drop `--version`.

Each node's sensor needs its own enrolled client certificate: see
[Enrolment](charts/undenia-sensor/README.md#enrolment).

### Verify the signature first

Every chart is signed with [Sigstore Cosign](https://docs.sigstore.dev/) by the
release workflow of this repository, without long-lived keys:

```bash
cosign verify ghcr.io/undenia/charts/undenia-sensor:0.3.1 \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/undenia/helm-charts/\.github/workflows/release\.yml@refs/tags/undenia-sensor-v'
```

Container images (`ghcr.io/undenia/*`) are signed the same way by the
`undenia/undenia` release workflow. Enforce it at admission (Kyverno, Sigstore
policy-controller) and pin image digests in production.

## Security defaults

- No chart creates or embeds secrets: they come from existing Secrets (or
  External Secrets Operator, cert-manager).
- Gateway and community server run non-root, read-only root filesystem, all
  capabilities dropped, seccomp `RuntimeDefault`, no service account token, and
  ship a default-deny style NetworkPolicy.
- The sensor is not privileged: it runs with `CAP_BPF`, `CAP_PERFMON` and
  `CAP_SYS_RESOURCE` only, `hostPID`, read-only root filesystem, seccomp and
  AppArmor `RuntimeDefault` (details in its README).
- TLS 1.3 and mutual TLS between components.
- `values.schema.json` rejects unknown keys and unsafe values (for example an
  `Unconfined` seccomp profile, a non-HTTPS JWKS URL, a non-root setting turned off).

## Installers outside Kubernetes

Kubernetes is one way to run Undenia. Native installers are built by the
[`undenia`](https://github.com/undenia/undenia) repository (`packaging/`), signed
by its isolated release pipeline, and published with each release on
`get.undenia.com` and GitHub Releases:

| Platform | Package | Built with | Signature | Installs |
| --- | --- | --- | --- | --- |
| Windows 10 (2004+) and 11 (x64) | **MSI** | WiX | Authenticode through SignPath (see `CODE_SIGNING.md` in `undenia`) and Sigstore bundle | Sensor service, user mode only (ETW capture, no kernel driver); silent install with `msiexec /qn` for fleet tools (Intune, SCCM, GPO) |
| macOS 13+ (Apple silicon, Intel) | **PKG** | `pkgbuild` / `productbuild` | Developer ID and Apple notarization (`notarytool`) once enabled in the release workflow, and Sigstore bundle | Sensor daemon (launchd), user-space capture without any system extension: best effort, every captured event is marked `completeness: best_effort`; deployable by MDM. The Endpoint Security extension is not shipped yet |
| Debian, Ubuntu (amd64, arm64) | **DEB** | `nfpm` | Signed APT repository (`apt.undenia.com`) and Sigstore bundle | Sensor (systemd service, eBPF, kernel 5.8+), gateway, CLI |
| RHEL, Rocky, Alma, Fedora, Amazon Linux (x86_64, aarch64) | **RPM** | `nfpm` | Signed package and YUM/DNF repository | Same as DEB |
| Containers | OCI images | distroless | Cosign keyless + SLSA provenance + SBOM | `ghcr.io/undenia/{sensor,gateway,community-server}` |

Every installer ships with its SHA-256 checksum, an SBOM and a SLSA provenance
statement. The sensor on every platform keeps the same evidence format
(`spec/SPEC.md`) and the same enrolment model: a single-use enrolment token
registers the sensor's public key and obtains its mTLS client certificate,
and the private keys stay on the machine (TPM, Secure Enclave or OS keystore
where available).

## Development

```bash
scripts/test-charts.sh                 # helm lint, template, kubeconform, security checks, schema cases
ct lint --config ct.yaml               # chart-testing (version bump, Chart.yaml schema, YAML lint)
```

Releases: bump `version` in `Chart.yaml`, merge, then push a tag
`<chart>-v<version>` (for example `undenia-sensor-v0.1.0`). The `release`
workflow runs in a protected environment (one approval and a 24-hour wait),
tests the chart again, pushes it to `oci://ghcr.io/undenia/charts` and signs it.

## Contributing

Bump the chart `version` in `Chart.yaml` with every change. Sign off every
commit (DCO), as described in the
[main contributing guide](https://github.com/undenia/undenia/blob/main/CONTRIBUTING.md).

## License

Apache License 2.0.

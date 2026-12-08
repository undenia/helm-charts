#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Offline chart tests, run in CI and locally:
#   - helm lint --strict with every ci/*.yaml values file;
#   - helm template + kubeconform (strict, Kubernetes API schemas and CRD catalog);
#   - security posture of rendered workloads (scripts/check-security.py);
#   - values.schema.json rejects invalid values (negative cases below).
# Requirements: helm, kubeconform, python3 with PyYAML.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
k8s_versions="${K8S_VERSIONS:-1.30.0 1.34.0}"
api=(--api-versions monitoring.coreos.com/v1 --api-versions cert-manager.io/v1)
fail=0

for chart in "${root}"/charts/*/; do
  name="$(basename "${chart}")"
  for values in "${chart}"ci/*.yaml; do
    echo "==> ${name} with $(basename "${values}")"
    helm lint --strict "${chart}" -f "${values}" >/dev/null
    rendered="$(helm template test "${chart}" -n test -f "${values}" "${api[@]}")"
    for v in ${k8s_versions}; do
      kubeconform -strict -summary -kubernetes-version "${v}" \
        -schema-location default \
        -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
        - <<<"${rendered}"
    done
    python3 "${root}/scripts/check-security.py" "${name}" <<<"${rendered}" || fail=1
  done
done

# Values that must be rejected by values.schema.json or by the templates.
expect_failure() {
  local chart="$1"; shift
  if helm template test "${root}/charts/${chart}" -f "${root}/charts/${chart}/ci/default-values.yaml" "$@" >/dev/null 2>&1; then
    echo "::error::${chart}: accepted invalid values: $*"
    fail=1
  else
    echo "${chart}: rejected as expected: $*"
  fi
}
expect_failure undenia-sensor --set ingest.endpoint=
expect_failure undenia-sensor --set ingest.endpoint=no-port
expect_failure undenia-sensor --set ingest.caBundle.configMapName=
expect_failure undenia-sensor --set upload.mode=bogus
expect_failure undenia-sensor --set ingest.clientCertificate.enabled=false
expect_failure undenia-sensor --set ingest.clientCertificate.certFile=../../etc/shadow
expect_failure undenia-sensor --set buffer.maxSizeMiB=16
expect_failure undenia-sensor --set sdk.enabled=true --set sdk.hostPath=/run
expect_failure undenia-sensor --set capture.extraProtectedPaths={relative/path}
expect_failure undenia-sensor --set 'agents.rules[0].name=no-id'
expect_failure undenia-sensor --set ingest.enrollment.existingSecret=x
expect_failure undenia-sensor --set enrollment.enabled=true --set enrollment.existingSecret=t
expect_failure undenia-sensor --set enrollment.enabled=true --set enrollment.url=https://api.undenia.com
expect_failure undenia-sensor --set enrollment.enabled=true --set enrollment.existingSecret=t --set enrollment.url=http://api.undenia.com
expect_failure undenia-sensor --set enrollment.enabled=true --set enrollment.existingSecret=t --set enrollment.url=https://api.undenia.com --set upload.mode=file
expect_failure undenia-sensor --set ingest.caBundle.configMapName= --set enrollment.enabled=true --set enrollment.existingSecret=t --set enrollment.url=https://h.example:8443 --set enrollment.api=community
expect_failure undenia-sensor --set enrollment.api=other
expect_failure undenia-sensor --set seccompProfile.type=Unconfined
expect_failure undenia-sensor --set stateHostPath=/
expect_failure undenia-sensor --set stateHostPath=/etc
expect_failure undenia-sensor --set image.digest=latest
expect_failure undenia-sensor --set resources=null
expect_failure undenia-sensor --set unknownKey=1
expect_failure undenia-gateway --set podSecurityContext.runAsNonRoot=false
expect_failure undenia-gateway --set secrets.existingSecret=
expect_failure undenia-gateway --set sink.kind=grpc
expect_failure undenia-gateway --set sink.kind=grpc --set sink.endpoint=x.example:443
expect_failure undenia-gateway --set sink.kind=http
expect_failure undenia-gateway --set sink.kind=http --set sink.url=http://insecure.example/v1/ingest
expect_failure undenia-gateway --set 'upstreams[0].name=x' --set 'upstreams[0].kind=openai' --set 'upstreams[0].base_url=http://insecure.example'
expect_failure undenia-gateway --set approvals.webhookUrl=http://insecure.example
expect_failure undenia-gateway --set replicaCount=2
expect_failure undenia-gateway --set tls.enabled=true
expect_failure undenia-gateway --set metrics.enabled=true
expect_failure undenia-community-server --set tls.mode=files
expect_failure undenia-community-server --set tls.mode=off
expect_failure undenia-community-server --set grpc.clientAuth=maybe
expect_failure undenia-community-server --set ingress.enabled=true --set ingress.host=x.example
expect_failure undenia-community-server --set anchoring.calendars={http://insecure.example}
expect_failure undenia-community-server --set anchoring.intervalMinutes=1
expect_failure undenia-community-server --set 'logLevel=info"\ninjected = 1'
expect_failure undenia-community-server --set dashboard.auth.existingSecret=x
expect_failure undenia-community-server --set metrics.enabled=true

exit "${fail}"

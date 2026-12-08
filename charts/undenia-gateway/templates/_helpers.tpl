{{- /* SPDX-License-Identifier: Apache-2.0 */ -}}

{{- define "undenia-gateway.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "undenia-gateway.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "undenia-gateway.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "undenia-gateway.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: undenia
{{- end }}

{{- define "undenia-gateway.selectorLabels" -}}
app.kubernetes.io/name: {{ include "undenia-gateway.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "undenia-gateway.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "undenia-gateway.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "undenia-gateway.image" -}}
{{- $tag := default .Chart.AppVersion .Values.image.tag }}
{{- if .Values.image.digest }}
{{- printf "%s/%s@%s" .Values.image.registry .Values.image.repository .Values.image.digest }}
{{- else }}
{{- printf "%s/%s:%s" .Values.image.registry .Values.image.repository $tag }}
{{- end }}
{{- end }}

{{- define "undenia-gateway.tlsSecret" -}}
{{- if .Values.tls.certManager.enabled }}
{{- printf "%s-tls" (include "undenia-gateway.fullname" .) }}
{{- else }}
{{- required "tls.existingSecret is required when tls.enabled is true and cert-manager is not used" .Values.tls.existingSecret }}
{{- end }}
{{- end }}

{{- define "undenia-gateway.ingestPort" -}}
{{- regexFind "[0-9]+$" (required "ingest.endpoint is required (host:port)" .Values.ingest.endpoint) }}
{{- end }}

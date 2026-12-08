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

{{- define "undenia-gateway.secret" -}}
{{- required "secrets.existingSecret is required (gateway keys)" .Values.secrets.existingSecret }}
{{- end }}

{{- /* Port of the evidence sink, for the NetworkPolicy. */ -}}
{{- define "undenia-gateway.sinkPort" -}}
{{- if eq .Values.sink.kind "grpc" }}
{{- regexFind "[0-9]+$" (required "sink.endpoint is required with sink.kind=grpc (host:port)" .Values.sink.endpoint) }}
{{- else if eq .Values.sink.kind "http" }}
{{- $u := urlParse (required "sink.url is required with sink.kind=http" .Values.sink.url) }}
{{- $port := regexFind ":[0-9]+$" $u.host | trimPrefix ":" }}
{{- default "443" $port }}
{{- end }}
{{- end }}

{{- /* SPDX-License-Identifier: Apache-2.0 */ -}}

{{- define "undenia-sensor.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "undenia-sensor.fullname" -}}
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

{{- define "undenia-sensor.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "undenia-sensor.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: undenia
{{- end }}

{{- define "undenia-sensor.selectorLabels" -}}
app.kubernetes.io/name: {{ include "undenia-sensor.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "undenia-sensor.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "undenia-sensor.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "undenia-sensor.image" -}}
{{- $tag := default .Chart.AppVersion .Values.image.tag }}
{{- if .Values.image.digest }}
{{- printf "%s/%s@%s" .Values.image.registry .Values.image.repository .Values.image.digest }}
{{- else }}
{{- printf "%s/%s:%s" .Values.image.registry .Values.image.repository $tag }}
{{- end }}
{{- end }}

{{- define "undenia-sensor.ingestEndpoint" -}}
{{- required "ingest.endpoint is required in platform and community modes (host:port of the ingestion service)" .Values.ingest.endpoint }}
{{- end }}

{{- /* True when events leave the node. */ -}}
{{- define "undenia-sensor.remote" -}}
{{- if or (eq .Values.upload.mode "platform") (eq .Values.upload.mode "community") }}true{{ end }}
{{- end }}

{{- define "undenia-sensor.caKey" -}}
{{- if not .Values.ingest.caBundle.configMapName }}
{{- fail "ingest.caBundle.configMapName is required in platform and community modes: the sensor verifies the ingestion server against this CA only" }}
{{- end }}
{{- .Values.ingest.caBundle.key }}
{{- end }}

{{- define "undenia-sensor.ingestPort" -}}
{{- regexFind "[0-9]+$" (include "undenia-sensor.ingestEndpoint" .) }}
{{- end }}

{{- define "undenia-sensor.priorityClassName" -}}
{{- if .Values.priorityClass.create }}
{{- include "undenia-sensor.fullname" . }}
{{- else }}
{{- .Values.priorityClass.name }}
{{- end }}
{{- end }}

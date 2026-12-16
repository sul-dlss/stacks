{{- define "stacks.fullname" -}}
{{- if contains .Chart.Name .Release.Name -}}
{{- .Release.Name | trunc 52 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 52 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "stacks.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: web
{{- end -}}

{{- define "stacks.redisSelectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: redis
{{- end -}}

{{- define "stacks.commonLabels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
app.kubernetes.io/version: {{ .Values.image.tag | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "stacks.labels" -}}
{{ include "stacks.selectorLabels" . }}
{{ include "stacks.commonLabels" . }}
{{- end -}}

{{- define "stacks.redisLabels" -}}
{{ include "stacks.redisSelectorLabels" . }}
{{ include "stacks.commonLabels" . }}
{{- end -}}

{{- define "stacks.redisName" -}}
{{ include "stacks.fullname" . }}-redis
{{- end -}}

{{- define "stacks.image" -}}
{{ .Values.image.repository }}:{{ required "image.tag is required: set it in values/<environment>.yaml" .Values.image.tag }}
{{- end -}}

{{/* Where the pods mount the locations Secret. */}}
{{- define "stacks.locationsDir" -}}
/etc/stacks/locations
{{- end -}}

{{/*
The headers the gateway sets on the login routes from the OIDC ID token. They
must match WebauthController::USER_HEADER and ENTITLEMENTS_HEADER in the app.
*/}}
{{- define "stacks.userHeader" -}}
X-Auth-User
{{- end -}}
{{- define "stacks.entitlementsHeader" -}}
X-Auth-Entitlements
{{- end -}}

{{/* The credentials the app reads from the Secret, by environment variable. */}}
{{- define "stacks.secretKeys" -}}
{{- list "SECRET_KEY_BASE" "HONEYBADGER_API_KEY" "SETTINGS__S3__ACCESS_KEY_ID" "SETTINGS__S3__SECRET_ACCESS_KEY" "SETTINGS__STREAM__SECURITY_TOKEN_SECRET" "SETTINGS__SERVICE_TOKEN__HMAC_SECRET" | toJson -}}
{{- end -}}

{{/* Fails the render if a setting is missing or misplaced. */}}
{{- define "stacks.checkValues" -}}
{{- range list "HONEYBADGER_ENV" "SETTINGS__IMAGESERVER__BASE_URI" "SETTINGS__PURL__URL" "SETTINGS__STREAM__URL" "SETTINGS__CORS__ALLOW_ORIGIN_URL" -}}
{{- if not (index $.Values.env .) -}}
{{- fail (printf "env.%s is required" .) -}}
{{- end -}}
{{- end -}}
{{- range include "stacks.secretKeys" $ | fromJsonArray -}}
{{- if hasKey $.Values.env . -}}
{{- fail (printf "env.%s is a credential; put it in the %s Secret instead" . $.Values.secretName) -}}
{{- end -}}
{{- end -}}
{{- range list "REDIS_URL" "SETTINGS__USER__LOCATIONS_FILE" "HOME" "SETTINGS__AUTH__TRUST_GATEWAY_HEADERS" -}}
{{- if hasKey $.Values.env . -}}
{{- fail (printf "env.%s is set by the chart" .) -}}
{{- end -}}
{{- end -}}
{{- if .Values.oidc.enabled -}}
{{- if not .Values.route.enabled -}}
{{- fail "oidc.enabled requires route.enabled" -}}
{{- end -}}
{{- if not .Values.oidc.clientID -}}
{{- fail "oidc.clientID is required when oidc.enabled is true" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "stacks.containerSecurityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop: ["ALL"]
{{- end -}}

{{/*
Chart name, used in labels.
*/}}
{{- define "build-config.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Prefix for resource names. Defaults to the release name, so a release called
"build-config" creates the ConfigMaps "build-config-env" and "build-config-jcasc".
*/}}
{{- define "build-config.fullname" -}}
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

{{/*
Common labels.
*/}}
{{- define "build-config.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/name: {{ include "build-config.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Turns a list entry name into an environment variable fragment:
"java-runtime" -> "JAVA_RUNTIME"
*/}}
{{- define "build-config.envName" -}}
{{- regexReplaceAll "[^A-Z0-9]+" (upper .) "_" -}}
{{- end }}

{{/*
Every variable this chart publishes, as a JSON object of NAME: value pairs.
Both ConfigMaps are rendered from it (include "build-config.env" . | fromJson).

Rules:
  registries[]  ->  <prefix><NAME>_URL = url
  images[]      ->  <prefix><NAME>     = image, or [registry url/]repository[:tag|@digest]
  extraEnv      ->  copied as is
*/}}
{{- define "build-config.env" -}}
{{- $env := dict -}}
{{- $registryHosts := dict -}}
{{- range .Values.registries -}}
  {{- if hasKey $registryHosts .name -}}
    {{- fail (printf "registries: the name %q is used more than once" .name) -}}
  {{- end -}}
  {{- /* the host part is what goes in front of an image name: no scheme, no trailing slash */ -}}
  {{- $_ := set $registryHosts .name (regexReplaceAll "^https?://" .url "" | trimSuffix "/") -}}
  {{- $_ := set $env (printf "%s%s_URL" $.Values.envPrefix.registries (include "build-config.envName" .name)) .url -}}
{{- end -}}
{{- range .Values.images -}}
  {{- $ref := "" -}}
  {{- if .image -}}
    {{- $ref = .image -}}
  {{- else -}}
    {{- $ref = required (printf "images: entry %q needs either 'image' or 'repository'" .name) .repository -}}
    {{- if .registry -}}
      {{- if not (hasKey $registryHosts .registry) -}}
        {{- fail (printf "images: entry %q refers to registry %q, which is not listed under 'registries'" .name .registry) -}}
      {{- end -}}
      {{- $ref = printf "%s/%s" (get $registryHosts .registry) $ref -}}
    {{- end -}}
    {{- if .digest -}}
      {{- $ref = printf "%s@%s" $ref .digest -}}
    {{- else if .tag -}}
      {{- $ref = printf "%s:%s" $ref (toString .tag) -}}
    {{- end -}}
  {{- end -}}
  {{- $key := printf "%s%s" $.Values.envPrefix.images (include "build-config.envName" .name) -}}
  {{- if hasKey $env $key -}}
    {{- fail (printf "images: the name %q produces the variable %s, which already exists" .name $key) -}}
  {{- end -}}
  {{- $_ := set $env $key $ref -}}
{{- end -}}
{{- range $name, $value := .Values.extraEnv -}}
  {{- $_ := set $env $name (toString $value) -}}
{{- end -}}
{{- toJson $env -}}
{{- end }}

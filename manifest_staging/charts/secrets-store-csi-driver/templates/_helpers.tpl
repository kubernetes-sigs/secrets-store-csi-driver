{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "sscd.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "sscd.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Standard labels for helm resources
*/}}
{{- define "sscd.labels" -}}
app.kubernetes.io/instance: "{{ .Release.Name }}"
app.kubernetes.io/managed-by: "{{ .Release.Service }}"
app.kubernetes.io/name: "{{ template "sscd.name" . }}"
app.kubernetes.io/version: "{{ .Chart.AppVersion }}"
app: {{ template "sscd.name" . }}
helm.sh/chart: "{{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}"
{{- if .Values.commonLabels}}
{{ toYaml .Values.commonLabels }}
{{- end }}
{{- end -}}

{{- define "sscd-psp.fullname" -}}
{{- printf "%s-psp" (include "sscd.name" .) -}}
{{- end }}

{{/*
Return the appropriate apiVersion for CSIDriver.
*/}}
{{- define "csidriver.apiVersion" -}}
{{- if semverCompare ">=1.18-0" .Capabilities.KubeVersion.Version }}
{{- print "storage.k8s.io/v1" -}}
{{- else -}}
{{- print "storage.k8s.io/v1beta1" -}}
{{- end -}}
{{- end -}}

{{/*
Validate and normalize an integer Helm value, rejecting non-integers,
zero-padded octal-ambiguous strings, and out-of-range values.
*/}}
{{- define "sscd.registrarInt" -}}
{{- $val := .value -}}
{{- $min := int64 .min -}}
{{- $max := int64 (default 2147483647 .max) -}}
{{- if kindIs "invalid" $val -}}
{{- printf "%d" (int64 .default) -}}
{{- else if or (kindIs "int" $val) (kindIs "int64" $val) (kindIs "uint" $val) (kindIs "uint64" $val) (kindIs "float64" $val) -}}
{{- $f := float64 $val -}}
{{- if not (and (ge $f (float64 $min)) (le $f (float64 $max)) (eq (float64 (int64 $val)) $f)) -}}
{{- fail (printf "%s must be an integer between %d and %d" .field $min $max) -}}
{{- end -}}
{{- printf "%d" (int64 $val) -}}
{{- else if kindIs "string" $val -}}
{{- $pattern := "^[1-9][0-9]{0,9}$" -}}
{{- if eq $min 0 -}}
{{- $pattern = "^(0|[1-9][0-9]{0,9})$" -}}
{{- end -}}
{{- if not (regexMatch $pattern $val) -}}
{{- fail (printf "%s must be a decimal integer between %d and %d without leading zeros" .field $min $max) -}}
{{- end -}}
{{- $n := int64 (atoi $val) -}}
{{- if or (ne (printf "%d" $n) $val) (lt $n $min) (gt $n $max) -}}
{{- fail (printf "%s must be an integer between %d and %d" .field $min $max) -}}
{{- end -}}
{{- printf "%d" $n -}}
{{- else -}}
{{- fail (printf "%s must be an integer between %d and %d" .field $min $max) -}}
{{- end -}}
{{- end -}}

{{/*
Resolve and validate the node-driver-registrar liveness probe port for a given OS ("linux" or "windows").
Defaults to enabled when the livenessProbe map or enabled key is absent (for helm upgrade --reuse-values),
returns "" when explicitly disabled, and fails on invalid types or port collisions with existing pod ports.
*/}}
{{- define "sscd.registrarLivenessProbePort" -}}
{{- $os := .os -}}
{{- $osValues := index .root.Values $os -}}
{{- $registrar := $osValues.registrar | default dict -}}
{{- $lp := dict -}}
{{- if and (hasKey $registrar "livenessProbe") (not (kindIs "invalid" $registrar.livenessProbe)) -}}
{{- if not (kindIs "map" $registrar.livenessProbe) -}}
{{- fail (printf "%s.registrar.livenessProbe must be a map" $os) -}}
{{- end -}}
{{- $lp = $registrar.livenessProbe -}}
{{- end -}}
{{- $enabled := true -}}
{{- if and (hasKey $lp "enabled") (not (kindIs "invalid" $lp.enabled)) -}}
{{- if not (kindIs "bool" $lp.enabled) -}}
{{- fail (printf "%s.registrar.livenessProbe.enabled must be a boolean" $os) -}}
{{- end -}}
{{- $enabled = $lp.enabled -}}
{{- end -}}
{{- if $enabled -}}
{{- $portStr := include "sscd.registrarInt" (dict "value" (index $lp "port") "default" 9809 "min" 1 "max" 65535 "field" (printf "%s.registrar.livenessProbe.port" $os)) -}}
{{- if and (kindIs "map" .root.Values.livenessProbe) (not (kindIs "invalid" (index .root.Values.livenessProbe "port"))) -}}
{{- $drvPortRaw := index .root.Values.livenessProbe "port" -}}
{{- $drvPort := "" -}}
{{- if or (kindIs "int" $drvPortRaw) (kindIs "int64" $drvPortRaw) (kindIs "uint" $drvPortRaw) (kindIs "uint64" $drvPortRaw) (kindIs "float64" $drvPortRaw) -}}
{{- $drvPort = printf "%d" (int64 $drvPortRaw) -}}
{{- else -}}
{{- $drvPort = regexReplaceAll "^0+" (toString $drvPortRaw) "" -}}
{{- end -}}
{{- if eq $portStr $drvPort -}}
{{- fail (printf "%s.registrar.livenessProbe.port (%s) conflicts with livenessProbe.port (%s)" $os $portStr $drvPort) -}}
{{- end -}}
{{- end -}}
{{- if not (kindIs "invalid" $osValues.metricsAddr) -}}
{{- $metricsAddr := toString $osValues.metricsAddr -}}
{{- if regexMatch ":[0-9]+$" $metricsAddr -}}
{{- $metricsPort := regexReplaceAll "^0+" (regexReplaceAll "^.*:" $metricsAddr "") "" -}}
{{- if and $metricsPort (eq $portStr $metricsPort) -}}
{{- fail (printf "%s.registrar.livenessProbe.port (%s) conflicts with %s.metricsAddr (%s)" $os $portStr $os $metricsAddr) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $portStr -}}
{{- end -}}
{{- end -}}

{{/*
Render ports and livenessProbe fields for the node-driver-registrar container.
*/}}
{{- define "sscd.registrarLivenessProbe" -}}
{{- $os := .os -}}
{{- $osValues := index .root.Values $os -}}
{{- $registrar := $osValues.registrar | default dict -}}
{{- $lp := $registrar.livenessProbe | default dict -}}
{{- $failureThreshold := include "sscd.registrarInt" (dict "value" (index $lp "failureThreshold") "default" 5 "min" 1 "field" (printf "%s.registrar.livenessProbe.failureThreshold" $os)) -}}
{{- $initialDelaySeconds := include "sscd.registrarInt" (dict "value" (index $lp "initialDelaySeconds") "default" 30 "min" 0 "field" (printf "%s.registrar.livenessProbe.initialDelaySeconds" $os)) -}}
{{- $timeoutSeconds := include "sscd.registrarInt" (dict "value" (index $lp "timeoutSeconds") "default" 10 "min" 1 "field" (printf "%s.registrar.livenessProbe.timeoutSeconds" $os)) -}}
{{- $periodSeconds := include "sscd.registrarInt" (dict "value" (index $lp "periodSeconds") "default" 15 "min" 1 "field" (printf "%s.registrar.livenessProbe.periodSeconds" $os)) -}}
ports:
  - containerPort: {{ .port }}
    name: reg-healthz
    protocol: TCP
livenessProbe:
  failureThreshold: {{ $failureThreshold }}
  httpGet:
    path: /healthz
    port: reg-healthz
  initialDelaySeconds: {{ $initialDelaySeconds }}
  timeoutSeconds: {{ $timeoutSeconds }}
  periodSeconds: {{ $periodSeconds }}
{{- end -}}

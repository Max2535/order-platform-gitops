{{/*
Naming and labels.

Kept in one file so every resource in the chart agrees. Two Deployments that
compute their selector labels slightly differently is the kind of bug that only
shows up as "the Service has no endpoints".
*/}}

{{- define "order-platform.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "order-platform.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/*
Labels on every object. Only the four selector labels below may ever appear in
a Deployment's matchLabels — spec.selector is immutable, so a chart version or
an app version in there makes the next upgrade fail with a message about an
immutable field rather than about the label.
*/}}
{{- define "order-platform.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/name: {{ include "order-platform.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: order-platform
{{- end -}}

{{/*
Selector labels for one component. Stable across upgrades by construction.
*/}}
{{- define "order-platform.selectorLabels" -}}
app.kubernetes.io/name: {{ include "order-platform.name" .root }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end -}}

{{/*
Fully qualified image reference. Fails the render — rather than deploying
something unintended — when the tag is empty.

An empty tag makes Kubernetes pull `latest`, which would silently deploy
whatever happens to be under that tag. That is precisely the failure this
project's tagging policy exists to prevent, so it must not be reachable through
a missing value either.
*/}}
{{- define "order-platform.image" -}}
{{- $tag := .tag -}}
{{- if not $tag -}}
{{- fail (printf "image tag for %q is empty — set it in the environment's values file (CI rewrites it at stage 10)" .repository) -}}
{{- end -}}
{{- printf "%s/%s:%s" .registry .repository $tag -}}
{{- end -}}

{{/*
Expand the name of the chart.
*/}}
{{- define "charts.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "charts.fullname" -}}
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
Create chart name and version as used by the chart label.
*/}}
{{- define "charts.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels

版本标签跟随**实际拉取的镜像 tag**，其取值链与 deployment.yaml 的 image 表达式逐字相同
(image.tag | default appVersion)。appVersion 只作兜底: image.tag 留空时才用它。
这样标签描述的版本与 pod 真跑的镜像永远一致,不会出现「标签 6.0.0 / 镜像 :latest」的自相矛盾。
空值时不渲染该标签,避免产出 value 为空的 label。
*/}}
{{- define "charts.labels" -}}
{{- $imgTag := .Values.image.tag | default .Chart.AppVersion }}
helm.sh/chart: {{ include "charts.chart" . }}
{{ include "charts.selectorLabels" . }}
{{- if $imgTag }}
app.kubernetes.io/version: {{ $imgTag | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Base selector labels (name + instance)
*/}}
{{- define "charts.baseSelectorLabels" -}}
app.kubernetes.io/name: {{ include "charts.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Base selector labels: {name, instance}。
仅用于 metadata labels(如 charts.labels),不作为任何资源 selector。
*/}}
{{- define "charts.selectorLabels" -}}
{{ include "charts.baseSelectorLabels" . }}
{{- end }}

{{/*
Stable selector labels: {name, instance, component: stable}。
零重叠设计: stable Deployment 的 spec.selector 恒定 {name, instance, component: stable},
与 canary 的 {name, instance, component: canary} 完全不相交,Deployment/ReplicaSet 层
零重叠,不依赖 ownerReferences 兜底。selector 不绑 canary.enabled 开关(Deployment selector
不可变,否则开关 canary 时 helm upgrade 会报 field is immutable)。
stable Service 的 selector 也用 {name, instance, component: stable} 精确选中 stable pod。
注意: Service 的 spec.selector 只支持扁平 map[string]string,不能用 matchExpressions,
否则 apiserver 报 "cannot unmarshal array into ServiceSpec.spec.selector"。
*/}}
{{- define "charts.stableSelectorLabels" -}}
{{ include "charts.baseSelectorLabels" . }}
app.kubernetes.io/component: stable
{{- end }}

{{/*
Canary selector labels: 与 stable 区分(component: canary)。
*/}}
{{- define "charts.canarySelectorLabels" -}}
{{ include "charts.baseSelectorLabels" . }}
app.kubernetes.io/component: canary
{{- end }}

{{/*
Canary common labels

与 charts.labels 同一原则: 版本标签跟随实际镜像 tag。取值链与 canary-deployment.yaml 的
image 表达式逐字相同 (canary.image.tag | default image.tag | default appVersion),
故 canary 侧标签同样不可能与它自己的镜像脱节。
*/}}
{{- define "charts.canaryLabels" -}}
{{- $imgTag := .Values.canary.image.tag | default .Values.image.tag | default .Chart.AppVersion }}
helm.sh/chart: {{ include "charts.chart" . }}
{{ include "charts.canarySelectorLabels" . }}
{{- if $imgTag }}
app.kubernetes.io/version: {{ $imgTag | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "charts.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "charts.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

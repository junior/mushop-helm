{{/* What a Deployment, its pods and its Service have in common: include "mushop.selector" (list . "api"). A Deployment
     can never change it, so there is no version in it. */}}
{{- define "mushop.selector" -}}
app.kubernetes.io/name: mushop-{{ index . 1 }}
app.kubernetes.io/instance: {{ (index . 0).Release.Name | quote }}
{{- end }}

{{/* The name and the labels of an object. */}}
{{- define "mushop.metadata" -}}
name: {{ (index . 0).Release.Name }}-{{ index . 1 }}
labels:
  {{- include "mushop.selector" . | nindent 2 }}
  app.kubernetes.io/part-of: mushop
  app.kubernetes.io/managed-by: {{ (index . 0).Release.Service }}
  helm.sh/chart: mushop-{{ (index . 0).Chart.Version | replace "+" "_" }}
{{- end }}

{{/* What all pods have, with .Values.pod on top. It keeps them at the level "restricted" of Kubernetes. */}}
{{- define "mushop.pod" -}}
{{- $context := dict "runAsNonRoot" true "seccompProfile" (dict "type" "RuntimeDefault") -}}
{{- $pod := dict "automountServiceAccountToken" false "securityContext" $context -}}
{{- toYaml (mergeOverwrite $pod (deepCopy .Values.pod)) }}
{{- end }}

{{/* What all containers have. An old one goes on answering until the cluster has stopped sending visitors to it. */}}
{{- define "mushop.container" -}}
lifecycle:
  preStop: {sleep: {seconds: 5}}
securityContext:
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities: {drop: [ALL]}
{{- end }}

{{/* The container of mushop-api, for the shop and for a part of it. */}}
{{- define "mushop.program" -}}
image: {{ .Values.api.image }}
ports:
  - {name: http, containerPort: 8080}
  - {name: ops, containerPort: 8081} # health and metrics, not in the Service
readinessProbe:
  httpGet: {path: /readyz, port: ops}
livenessProbe:
  httpGet: {path: /healthz, port: ops}
resources: {{- toYaml .Values.api.resources | nindent 2 }}
{{ include "mushop.container" . }}
{{- end }}

{{- define "mushop.service" -}}
apiVersion: v1
kind: Service
metadata: {{- include "mushop.metadata" . | nindent 2 }}
spec:
  selector: {{- include "mushop.selector" . | nindent 4 }}
  ports:
    - {name: http, port: 80, targetPort: http}
{{- end }}

{{/* What has no sign-in may be called by only one: include "mushop.only" (list . "agent" "api") for the agent and the
     shop. The network plugin of the cluster has to enforce it, and not every one does. */}}
{{- define "mushop.only" -}}
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {{- include "mushop.metadata" . | nindent 2 }}
spec:
  podSelector:
    matchLabels: {{- include "mushop.selector" . | nindent 6 }}
  ingress:
    - from:
        - podSelector:
            matchLabels: {{- include "mushop.selector" (list (index . 0) (index . 2)) | nindent 14 }}
      ports:
        - port: http
{{- end }}

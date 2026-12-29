#!/usr/bin/env bash
# The chart has to start the same as the plain files of mushop-api in the version that it names. What may differ is
# written down here. Give it a folder to compare with other files: tests/same.sh ../mushop-api/deploy/kubernetes
set -euo pipefail
cd "$(dirname "$0")/.."
files=${1:-} ref=
if [ -z "$files" ]; then
  files=https://github.com/junior/mushop-api/deploy/kubernetes ref="?ref=v$(yq .appVersion Chart.yaml)"
fi

# What the cluster gets, one object per line.
meaning() {
  yq --output-format json --indent 0 'select(. != null)' | jq --slurp --compact-output --sort-keys '
    (map(select(.kind == "ConfigMap") | {(.metadata.name): .data}) | add) as $maps
    # The chart leaves the namespace to you. It has no example products: its catalogue sells those of the program.
    | .[] | select(.kind | IN("Namespace", "ConfigMap") | not) | del(.metadata.namespace)
    | if .metadata.name == "mushop-catalogue" and .kind == "Deployment"
        then del(.spec.template.spec | .volumes, .containers[0].volumeMounts) else . end
    # Only the chart has these labels.
    | del(.metadata.labels) | del(.. | objects | .["app.kubernetes.io/instance"])
    # The files leave out what is so anyway.
    | if .kind == "Service" then .spec.type //= "ClusterIP" else . end
    | if .kind == "Deployment" then .spec.replicas //= 1 else . end
    # The chart starts every new pod before the old one stops. The files do it the other way round where something is in
    # its memory. Helm 4 cannot change that for a Deployment that is there already.
    | del(.spec.strategy, .spec.template.spec.containers[]?.lifecycle)
    # The files have one network policy for all parts, and another name for the route.
    | if .metadata.name == "mushop-parts" then .spec.podSelector.matchExpressions[0].values[] as $part
        | .metadata.name = $part | .spec.podSelector = {matchLabels: {"app.kubernetes.io/name": $part}} else . end
    | if .kind == "HTTPRoute" and .metadata.name == "mushop" then .metadata.name = "mushop-shop" else . end
    # The files take two settings from ConfigMaps, and their Secret for the parts has another name. The chart writes
    # down the default settings, too.
    | (.spec.template.spec.containers[]? | select(.env)).env |= (map({(.name): (.value
        // $maps[.valueFrom.configMapKeyRef.name // ""][.valueFrom.configMapKeyRef.key // ""]
        // (.valueFrom.secretKeyRef | if .name == "mushop-model" then "\(.key) of \(.name)" else .key end))})
        | add | del(.MUSHOP_PRODUCTS)
        | with_entries(select(.value | IN(null, "sample", "200", "http://localhost:8080") | not)))
    # The files start the door also without a Secret.
    | del(.spec.template.spec.containers[]?.envFrom[]?.secretRef.optional)
  ' | sort
}

compare() { # FOLDERS SETTINGS...
  local plain="" chart folder
  for folder in $1; do
    plain+=$(kubectl kustomize "$files/$folder$ref")$'\n---\n'
  done
  plain=$(meaning <<< "$plain")
  chart=$(helm template mushop . --skip-tests "${@:2}" | meaning)
  diff <(echo "$plain") <(echo "$chart") || { echo "Not the same: $1 (< files, > chart)"; exit 1; }
  echo "The same $(grep -c . <<< "$chart") objects: $1"
}

compare base
compare "split helper gateway agents" --set secret=mine,agent.secret=mushop-model,helper=agent \
  --set catalogue=service,cart=service,customer=service,order=service,api.replicas=2 \
  --set url=https://shop.example.com,gateway.name=my-gateway,gateway.namespace=my-gateway-namespace \
  --set 'assistantTools={search_catalog,lookup_catalog,get_product}'

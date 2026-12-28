#!/usr/bin/env bash
# The packaged chart in a cluster: installed, changed, brought back and removed. It makes a cluster of its own with
# kind, and deletes it at the end. Your other clusters and your kubeconfig are not touched.
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
export KUBECONFIG=$work/kubeconfig
finish() {
  local code=$?
  if [ $code != 0 ]; then
    kubectl --namespace cats get pods,events || true
    kubectl --namespace cats logs mushop-test || true
  fi
  kind delete cluster --name mushop-chart
  rm -r "$work"
  exit $code
}
kind create cluster --name mushop-chart --wait 2m # if there is one already, this ends here, and it stays
trap finish EXIT
helm package . --destination "$work"

shop() { # SETTINGS...
  echo "=== ${*:-as it comes}"
  helm upgrade --install mushop "$work"/mushop-*.tgz --namespace cats --wait --timeout 5m --reset-values "$@" > /dev/null
  answers
}
answers() { helm test mushop --namespace cats | grep "Phase: *Succeeded"; }
secret() { kubectl --namespace cats get secret mushop-secret --output jsonpath='{.data.MUSHOP_SECRET}'; }

kubectl create namespace cats
kubectl label namespace cats pod-security.kubernetes.io/enforce=restricted
services=catalogue=service,cart=service,customer=service,order=service

shop
# The schema has the names of all tools.
diff <(jq .properties.assistantTools.items.enum values.schema.json) \
  <(kubectl --namespace cats exec deployment/mushop-storefront -- wget -qO- --header "MCP-Protocol-Version: 2025-11-25" \
    --post-data '{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}' http://mushop-api/api/ucp/mcp |
    jq '[.result.tools[].name]')
shop --set $services,api.replicas=2,helper=agent
before=$(secret)
shop --set $services,api.replicas=2,helper=none
[ "$(secret)" = "$before" ] || { echo "WRONG: an update has changed the secret"; exit 1; }
shop
echo "=== and back again, to the second one of these"
helm rollback mushop 2 --namespace cats --wait
answers

helm uninstall mushop --namespace cats --wait
kubectl --namespace cats wait --for=delete pod --all --timeout=1m
left=$(kubectl --namespace cats get deployments,services,networkpolicies,pods,secrets --output name)
[ -z "$left" ] || { echo "WRONG: this is left: $left"; exit 1; }

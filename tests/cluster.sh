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

# A stand-in for a language model, outside of the shop. It says one word, and only to somebody with the key.
pages=$(yq .storefront.image values.yaml) # it has a web server, and a shell for the questions below
kubectl create namespace elsewhere
kubectl --namespace elsewhere create --filename - <<EOF
apiVersion: v1
kind: ConfigMap
metadata: {name: model}
data:
  nginx.conf: |
    pid /tmp/pid;
    events {}
    http {
      server {
        listen 8080;
        if (\$http_authorization != "Bearer my-key") { return 401; }
        location = /v1/chat/completions { return 200 '{"choices": [{"message": {"content": "Purr"}}]}'; }
      }
    }
---
apiVersion: v1
kind: Pod
metadata: {name: model, labels: {app: model}}
spec:
  containers:
    - name: model
      image: $pages
      command: [nginx, -c, /model/nginx.conf, -g, daemon off;]
      volumeMounts: [{name: model, mountPath: /model}]
  volumes: [{name: model, configMap: {name: model}}]
---
apiVersion: v1
kind: Service
metadata: {name: model}
spec: {selector: {app: model}, ports: [{port: 80, targetPort: 8080}]}
EOF
kubectl --namespace cats create secret generic my-model --from-literal=MODEL_URL=http://model.elsewhere/v1 \
  --from-literal=MODEL_NAME=cat --from-literal=MODEL_KEY=my-key

shop
# The schema has the names of all tools.
diff <(jq .properties.assistantTools.items.enum values.schema.json) \
  <(kubectl --namespace cats exec deployment/mushop-storefront -- wget -qO- --header "MCP-Protocol-Version: 2025-11-25" \
    --post-data '{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}' http://mushop-api/api/ucp/mcp |
    jq '[.result.tools[].name]')
shop --set $services,api.replicas=2,helper=agent
before=$(secret)

shop --set $services,api.replicas=2,helper=agent,agent.secret=my-model
question='{"threadId": "t", "runId": "r", "messages": [{"id": "m", "role": "user", "content": "Hello"}],
  "state": {}, "tools": [], "context": [], "forwardedProps": {}}'
kubectl --namespace cats exec deployment/mushop-storefront -- wget -qO- --header "Content-Type: application/json" \
  --header "Accept: text/event-stream" --post-data "$question" http://mushop-api/api/helper | grep Purr ||
  { echo "WRONG: the chat does not get the answer of the model"; exit 1; }
# A pod in the place of the agent, but with a shell: it has no key, and it reaches the shop and the door, but not the
# model.
kubectl --namespace cats get deployment mushop-agent --output json | jq --arg image "$pages" '
  {apiVersion: "v1", kind: "Pod", metadata: {name: "probe", labels: .spec.template.metadata.labels},
    spec: .spec.template.spec}
  | .spec.containers[0] |= (del(.readinessProbe) + {image: $image, command: ["sleep", "600"]})' |
  kubectl --namespace cats create --filename -
kubectl --namespace cats wait --for=condition=Ready pod/probe --timeout=1m
probe() { kubectl --namespace cats exec probe -- "$@" 2>&1 || true; }
[[ $(probe env) != *my-key* ]] || { echo "WRONG: the agent has the key"; exit 1; }
sees() { # ADDRESS WORDS: what comes back from there. The rules for a new pod can be a moment late.
  local answer
  for _ in 1 2 3 4 5; do
    answer=$(probe wget -T 5 -SqO /dev/null "http://$1/")
    [[ $answer != *"$2"* ]] || { echo "$1: $2"; return; }
    sleep 2
  done
  echo "WRONG: from $1, the agent gets: $answer"
  exit 1
}
sees model.elsewhere "timed out"
sees mushop-api "200 OK"
sees mushop-door "404 Not Found"
kubectl --namespace cats delete pod probe --now

shop --set $services,api.replicas=2,helper=none
[ "$(secret)" = "$before" ] || { echo "WRONG: an update has changed the secret"; exit 1; }
shop
echo "=== and back again, to the second one of these"
helm rollback mushop 2 --namespace cats --wait
answers

helm uninstall mushop --namespace cats --wait
kubectl --namespace cats delete secret my-model
kubectl --namespace cats wait --for=delete pod --all --timeout=1m
left=$(kubectl --namespace cats get deployments,services,networkpolicies,pods,secrets --output name)
[ -z "$left" ] || { echo "WRONG: this is left: $left"; exit 1; }

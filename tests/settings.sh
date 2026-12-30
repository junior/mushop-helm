#!/usr/bin/env bash
# What the chart makes of its settings, and what it says about wrong ones.
set -euo pipefail
cd "$(dirname "$0")/.."

wrong() { echo "WRONG: $1"; exit 1; }

refuses() { # WORDS SETTINGS...: it stops, and says why with these words
  local answer
  if answer=$(helm template mushop . "${@:2}" 2>&1); then wrong "it takes ${*:2}"; fi
  [[ $answer == *"$1"* ]] || wrong "for ${*:2} it does not say \"$1\" but: $answer"
}

makes() { # QUESTION SETTINGS...: jq says yes to the question about the list of objects
  helm template "${name:-mushop}" . --skip-tests "${@:2}" | yq --output-format json --indent 0 'select(. != null)' |
    jq --slurp --exit-status "$1" > /dev/null || wrong "no to $1 with ${*:2}"
}

services=cart=service,customer=service,order=service

refuses "replica" --set replica=2 # a setting that does not exist
refuses "/url" --set url=https://shop.example.com/cats
refuses "one of 'sample', 'agent', 'none'" --set helper=robot
refuses "one of 'sample', 'service'" --set cart=database
refuses "/catalogue" --set catalogue=http://me:cat@catalogue.example # the program does not take these three, either
refuses "/helper" --set 'helper=http://agent.example/run?key=1'
refuses "/url" --set url=$'https://caf\xc3\xa9.example'
refuses "/gateway" --set gateway.namespace=mine
refuses "/pod" --set 'pod.volumes[0].name=mine'
refuses "/agent/pod" --set 'agent.pod.containers[0].name=mine'
refuses "/agent/egress" --set agent.egress=everything
refuses "/agent/egress/0" --set 'agent.egress[0].cidr=10.96.0.10/32' # without "to", the rule would allow everything
refuses "two shops" --set api.replicas=2
refuses "two shops" --set api.replicas=2,cart=service,customer=service
refuses "'cart', 'customer', 'order'" --values <(printf 'cart:\ncustomer:\norder:\napi: {replicas: 2}') # left empty
refuses "another name" --set $services,secret=mushop-secret
refuses "set url, too" --set url=http://localhost:8080,gateway.name=mine
refuses "/assistantTools" --set "url=https://shop.example.com,gateway.name=mine,assistantTools={get_products}"
refuses "set gateway, too" --set 'assistantTools={get_product}'
# With --reuse-values, a shop of 0.1.1 has none of the new settings. So Helm says what is missing.
refuses "'door'" --set door=null
refuses "'egress', 'pod'" --set agent.egress=null,agent.pod=null

secret='map(select(.kind == "Secret"))'
makes "$secret == []"
makes "$secret == []" --set catalogue=service
makes "${secret}[0].data.MUSHOP_SECRET | @base64d | length >= 32" --set $services
makes "$secret == []" --set $services,secret=mine
makes 'map(select(.kind == "Deployment").spec.template.spec.containers[0].env[]?
  | select(.name == "MUSHOP_SECRET").valueFrom.secretKeyRef.name) == ["mine"]' --set $services,secret=mine
makes 'map(select(.kind == "Deployment") | .metadata.name) == ["mushop-api", "mushop-storefront"]'
makes 'map(.kind) | index("NetworkPolicy") | not' --set cart=http://cart.example --set helper=http://agent.example

makes '.[].spec.template.spec.containers[0].env[]? | select(.name == "MUSHOP_HELPER_RUNS").value == "1000000"' \
  --values <(echo 'helperRuns: 1000000')
makes 'map(select(.kind == "Deployment").spec.template.spec.containers[0] | select(.resources).name) == ["door"]' \
  --set helper=agent,agent.secret=mine,api.resources=null,storefront.resources=null,agent.resources=null # no limits
makes 'length == 4' --set global.team=cats,enabled=true # as a part of another chart

# There is a door only if there is a model, and only the door gets the key. An agent of your own keeps this door.
makes 'map(select(.kind == "Deployment") | .metadata.name) == ["mushop-agent", "mushop-api", "mushop-storefront"]' \
  --set helper=agent
makes 'map(select(.kind == "Deployment") | .metadata.name) == ["mushop-api", "mushop-storefront"]' \
  --set agent.secret=mine
makes 'map(select(.kind == "Deployment").spec.template.spec.containers[0] | {(.name): [.image == "cat:1",
  .envFrom[]?.secretRef, (.env[]?.valueFrom.secretKeyRef | values)]}) | add == {api: [false], storefront: [false],
  door: [false, {name: "mine"}], agent: [true, {name: "mine", key: "MODEL_NAME"}]}' \
  --set helper=agent,agent.secret=mine,agent.image=cat:1

# Each rule for the agent says where to and at which number of a port. Yours come behind them.
rules='map(select(.kind == "NetworkPolicy" and .metadata.name == "mushop-agent").spec.egress)[0]'
makes "$rules | length == 3 and all(.to and .ports and all(.ports[]; .port | type == \"number\"))" --set helper=agent
makes "$rules | length == 4 and .[3] == {}" --set helper=agent --values <(echo 'agent: {egress: [{}]}')

# Names that look like numbers stay names.
name=123 makes '[.. | objects | .["app.kubernetes.io/instance"], .secretKeyRef.name?, .secretRef.name?]
  | map(values | type) | unique == ["string"]' --set-string secret=007,helper=agent,agent.secret=007

# What is under "pod" comes on top, and everybody gets it. What is under "agent.pod" is for the agent alone, and wins.
makes 'map(select(.kind == "Deployment").spec.template.spec | .imagePullSecrets[0].name == "mine"
  and .securityContext.fsGroup == 7 and .securityContext.runAsNonRoot
  and .runtimeClassName == ({agent: "gvisor"}[.containers[0].name] // "kata")) | length == 8 and all' \
  --set $services,catalogue=service,helper=agent,agent.secret=mine,agent.pod.runtimeClassName=gvisor \
  --set 'pod.runtimeClassName=kata,pod.imagePullSecrets[0].name=mine,pod.securityContext.fsGroup=7'
[ "$(helm template mushop . --set helper=agent --values <(echo 'pod: {securityContext: {fsGroup: 1000680000}}') |
  grep -c 'fsGroup: 1000680000$')" = 4 ] || wrong "a large number does not stay a whole number"

# A second shop in the same namespace has other names everywhere.
all="$services,catalogue=service,helper=agent,secret=mine,agent.secret=mine"
all+=",url=https://a.example,gateway.name=mine,assistantTools={get_product}"
left=$(helm template cats . --set "$all" | grep mushop |
  grep -v -E '^ *(#|image: |helm.sh/chart: |app.kubernetes.io/(name|part-of): )' || true)
[ -z "$left" ] || wrong "with the name cats there is still: $left"

echo "All settings do what they should."

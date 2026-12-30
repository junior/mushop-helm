# MuShop with Helm

[MuShop](https://github.com/junior/mushop-storefront) is a demo shop for cats. This chart starts it in a
Kubernetes cluster: the pages, and [the program behind them](https://github.com/junior/mushop-api) with its
sample data. With a few settings it also starts an AI agent for the chat, and catalogue, cart, customer
and order as services of their own.

It is a demo: nothing is paid and nothing is sent. Do not use a real password, card or address.

## Start it

You need Helm 3.8 or later, and Kubernetes 1.30 or later.

```sh
helm install mushop oci://ghcr.io/junior/charts/mushop --namespace mushop --create-namespace --wait
kubectl --namespace mushop port-forward service/mushop-api 8080:80
```

Open http://localhost:8080 and sign in as `coolcat` with the password `coolcat`, or register somebody new.
The second command stays with one pod. When that pod is replaced, start the command again. If port 8080 is
taken, use another one, and set `url` to it, too. The links in the chat begin with `url`.

`helm test mushop --namespace mushop` asks whether the pages, catalogue, cart, customer and order answer. If
not, `kubectl --namespace mushop logs mushop-test` says what is missing. http://localhost:8080/api/ shows who
does what in the shop. `helm uninstall mushop --namespace mushop` removes the shop, and
`kubectl delete namespace mushop` also what you have put there yourself.

## Change the settings

[values.yaml](values.yaml) has all settings, each with a sentence about it. Write yours into a file, like the
examples below, and give it to this command. It also brings a newer version of the chart. Do not add Helm's
option `--reuse-values`: it keeps the images of the version before.

```sh
helm upgrade --install mushop oci://ghcr.io/junior/charts/mushop --namespace mushop --create-namespace \
  --wait --values my-shop.yaml
```

Carts, customers and orders are in the memory of the program. They are gone when its pod starts again,
also after most changes here, and everybody is signed out.

### A language model behind the chat

By itself, the chat follows a few rules.
[The example agent](https://github.com/junior/mushop-api/tree/main/examples/agent) takes their place. It works
with any model that can use tools at an OpenAI-compatible `/chat/completions`. The cluster has to reach it, so
`localhost` does not work. Write yours into a file `model.env`, without quotation marks:

```sh
MODEL_URL=https://api.example.com/v1
MODEL_NAME=name-of-the-model
MODEL_KEY=your-key
```

Put it into a Secret, and say so in `my-shop.yaml`:

```sh
kubectl --namespace mushop create secret generic my-model --from-env-file=model.env
```

```yaml
helper: agent
helperRuns: 50 # questions a day, for each copy of the shop
agent:
  secret: my-model
```

Everybody who can open the shop can ask your model, and that can cost money. So set a spending limit where
you get it.

For another model or another key, change `model.env`, delete the Secret with
`kubectl --namespace mushop delete secret my-model`, make it again, and restart the two programs that use it:
`kubectl --namespace mushop rollout restart deployment/mushop-agent deployment/mushop-door`

An agent reads what strangers write, so it does not get your key. A NetworkPolicy lets it call only the shop
and `mushop-door`, a small program that has the key and asks your model and nobody else. The network plugin of
your cluster has to enforce this, and not every one does. The agent can still look up names on the internet.

If the chat gives no answer, see first whether all pods run: `kubectl --namespace mushop get pods`. If one
cannot start, `kubectl --namespace mushop describe pod` says why, for example that there is no Secret with this
name. If all run, or if one starts again and again, one of these two logs says why.
[The example](https://github.com/junior/mushop-api/tree/main/examples/agent#no-key-for-the-agent) has the
meaning of the numbers in them.

```sh
kubectl --namespace mushop logs deployment/mushop-door
kubectl --namespace mushop logs deployment/mushop-agent
```

If the agent says there that the shop does not answer, your cluster probably looks up names in a place that
the chart does not know. This shows it, behind `nameserver`:
`kubectl --namespace mushop exec deployment/mushop-storefront -- cat /etc/resolv.conf`. For 10.96.0.10, this
rule allows it. In OpenShift, it has to name the namespace `openshift-dns` and the port 5353 instead. Your file
can have only one `agent`, so add `egress` to the one with the Secret:

```yaml
agent:
  egress:
    - to: [{ipBlock: {cidr: 10.96.0.10/32}}]
      ports: [{port: 53, protocol: UDP}, {port: 53, protocol: TCP}]
```

If your cluster has a sandbox for pods, like gVisor or Kata Containers, the agent can run in it. Add the name
of its RuntimeClass, also to the same `agent`:

```yaml
agent:
  pod:
    runtimeClassName: gvisor
```

For an agent of your own, `helper` takes its address.
[helper.md](https://github.com/junior/mushop-api/blob/main/docs/helper.md) says what it has to do.

Or keep `helper: agent` and give its image to `agent.image`: then it takes the place of the example. It has to
listen on port 8090 and answer at `/`. It finds the shop in `MUSHOP_MCP`, and with `agent.secret` also the door
in `MODEL_URL` and the name of the model in `MODEL_NAME`, the only one that the door leads to. The door wants no
key: if your framework insists on one, give it any word. Your agent gets nothing else from the Secret, and it
cannot run as root or write to its disk. `agent.resources` gives it 128 MiB of memory. If it has to call something
else, allow it in `agent.egress`.

### Services in place of the sample data

```yaml
catalogue: http://my-catalogue.my-namespace # a service of yours
cart: service # the program itself, in a pod of its own
customer: service
order: service
api:
  replicas: 2
```

[services.md](https://github.com/junior/mushop-api/blob/main/docs/services.md) says what a service of yours has to
answer.

The shop itself can have more than one copy when cart, customer and order are not `sample`. All copies
sign the cookies with the same secret. The chart makes it once and keeps it. A tool that only renders the
chart, like Argo CD, would get a new one every time. For such a tool, make the Secret yourself and write
its name into `secret`:

```sh
kubectl --namespace mushop create secret generic my-secret --from-literal=MUSHOP_SECRET="$(openssl rand -hex 32)"
```

Only the shop may call the agent and the parts that run as `service`. These are NetworkPolicies, too, and the
network plugin of your cluster has to enforce them.

### A public address

Read [SECURITY.md](https://github.com/junior/mushop-api/blob/main/SECURITY.md) first. If your cluster has the Gateway
API and a Gateway that takes routes from this namespace:

```yaml
url: https://shop.example.com
gateway:
  name: my-gateway
  namespace: my-gateway-namespace
assistantTools: [search_catalog, lookup_catalog, get_product]
```

With the last line, AI assistants can look at products but not put a purchase together. Without it, they
can use all tools. No tool of the shop can order.
[kubernetes.md](https://github.com/junior/mushop-api/blob/main/docs/kubernetes.md#which-tools-an-assistant-may-use) says
how this works and where it ends.

If your cluster has another way in, like an Ingress, set only `url`, and send everything to the Service
`mushop-api`, port 80.

### Your own images

```yaml
api:
  image: docker.io/you/mushop-api:1.0
storefront:
  image: docker.io/you/mushop-storefront:1.0
```

Both repositories say how to make them: [the program](https://github.com/junior/mushop-api#make-your-own-images) and
[the pages](https://github.com/junior/mushop-storefront#make-your-own-image). The agent and its door are the same
image. If you have a copy of it, write it into `agent.image` and `door.image`.

## Good to know

- A shop with another name, like `helm install cats ...`, has this name in front of everything:
  `cats-api` in place of `mushop-api`. So several shops can be in one namespace.
- All pods keep to the level `restricted`. This makes the cluster refuse any others:
  `kubectl label namespace mushop pod-security.kubernetes.io/enforce=restricted`
- [mushop-api](https://github.com/junior/mushop-api/tree/main/deploy/kubernetes) has the same as plain files, and a test
  compares the two. Delete what these files have made before you install the chart in the same namespace.
  Otherwise their Services also send visitors to its pods.
- The same chart is on Docker Hub: `oci://registry-1.docker.io/mushop/mushop`. Its images come from ghcr.io all the
  same, unless [your settings](#your-own-images) say something else.
- GitHub signs where the chart comes from. This checks it:
  `gh attestation verify oci://ghcr.io/junior/charts/mushop:0.2.0 --repo junior/mushop-helm`

## Work on it

`helm upgrade --install mushop . --namespace mushop --create-namespace` starts the chart from a checkout. The
tests need `helm`, `kubectl`, `git`, `yq` and `jq`, the last one also `kind` and Docker:

```sh
helm lint --strict .
tests/settings.sh
tests/same.sh
tests/cluster.sh
```

For a new version of mushop-api, change `appVersion` in [Chart.yaml](Chart.yaml) and the images in
[values.yaml](values.yaml). `tests/same.sh` then shows what else is new in its plain files.

GitHub can publish a chart of your own. Fork this repository and switch on its workflows under "Actions".
Then push a tag with the newest version in [CHANGELOG.md](CHANGELOG.md) and a word of yours, like
`v0.2.0-mine.1`, and the chart is `oci://ghcr.io/your-name/charts/mushop` with the version `0.2.0-mine.1`. It
comes only if all tests pass. Push only the tag, because the workflow makes the release itself. If others
cannot get the chart, make it public in its settings on GitHub.

For Docker Hub as well, make a public repository `mushop` there, and a token that may read and write. Then open
"Secrets and variables" and "Actions" in the settings of your fork. Add the token as the secret
`DOCKERHUB_TOKEN`, and your name on Docker Hub as the variable `DOCKERHUB_USERNAME`. For a version that is out
already, run the workflow "Docker Hub" under "Actions".

## License

Apache License 2.0, see [LICENSE](LICENSE).

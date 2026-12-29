# Changelog

## 0.2.0

It starts mushop-api 0.2.0, with a door to your language model. An agent reads what strangers write, so it is
better off without your key and without a way to the internet. A NetworkPolicy lets it call only the shop and
`mushop-door`, a small program that has the key and asks your model and nobody else. The network plugin of your
cluster has to enforce this. The door starts by itself if `helper` is `agent` and `agent.secret` has a name. The
settings from before stay as they are.

This command, as it stands, updates a shop that runs, and keeps your settings:

    helm upgrade mushop oci://ghcr.io/junior/charts/mushop --namespace mushop --wait

With `--values` or `--set`, Helm forgets the settings from before, so give it all of them. Do not add
`--reuse-values`: this version refuses it, because the new settings are missing then.

The shop has carts, new customers and orders in its memory. So they are gone afterwards, unless services of your own
keep them.

New settings:

- `agent.egress`: what else the agent may call. You also need it if your cluster looks up names in an unusual
  place. The README says how you notice.
- `agent.pod`: anything else for the pod of the agent, for example a sandbox like gVisor.
- `door.image` and `door.resources`. If `agent.image` is a copy in a registry of yours, set `door.image`, too, to a
  copy of 0.2.0 or newer. An older one cannot be the door.

After a change to the Secret with the key, restart the door, too.

If `agent.image` is an agent of your own: of the Secret it now gets only `MODEL_NAME`, which has to be in there. The
door gets the rest, and `MODEL_URL` is the address of the door. Your agent reaches only the shop and the door. If it
needs more, allow it in `agent.egress`.

## 0.1.1

It starts mushop-api 0.1.1 and mushop-storefront 3.2.2: products without a brand no longer make an empty line in
the filter. The sample products all have a brand, so you need this version only with a catalogue of your own.
The settings are the same as in 0.1.0.

This command, as it stands, updates a shop that runs, and keeps your settings:

    helm upgrade mushop oci://ghcr.io/junior/charts/mushop --namespace mushop --wait

With `--values` or `--set`, Helm forgets the settings from before, so give it all of them. Do not add
`--reuse-values`: it keeps the old images, too.

The shop has carts, new customers and orders in its memory. So they are gone afterwards, unless services of your own
keep them.

## 0.1.0

The first version. It starts mushop-api 0.1.0 and mushop-storefront 3.2.1.

- One command starts the shop with sample data.
- An AI agent can answer in the chat: the example of mushop-api with a language model of yours, or an agent of
  your own.
- Catalogue, cart, customer and order can each be a service: the program itself in this role, or one of yours.
  Then the shop can have more than one copy.
- A public address through a Gateway, where you can choose the tools that AI assistants may use.
- Images of your own.
- Wrong settings are refused before anything starts, with a message that says where.

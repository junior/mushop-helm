# Changelog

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

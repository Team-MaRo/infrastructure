# infrastructure

A small Kubernetes cluster, `prod`, on Hetzner Cloud - running the k3s distribution - plus
the DNS and registrar configuration around it.
Everything is declarative; there is no application code here.

| Directory | What it does |
|---|---|
| [`tofu/`](tofu/README.md) | Creates and owns the cloud resources - servers, network, firewall, buckets, DNS, registrar delegation - and what is configured inside OpenBao and Zitadel |
| [`cloud-init/`](cloud-init/README.md) | Prepares a node once, at first boot |
| [`ansible/`](ansible/README.md) | Keeps running nodes configured, installs k3s, bootstraps Argo CD |
| [`kubernetes/`](kubernetes/README.md) | What runs on the cluster, deployed by Argo CD from `master` |

They run in that order and do not reach back; what an edit to each layer changes is in
[`AGENTS.md`, "What this is"](AGENTS.md#what-this-is).

**For AI coding agents**, the instructions are in [`AGENTS.md`](AGENTS.md). Claude Code reads
`CLAUDE.md`, which is gitignored; create it once per checkout with
`printf '@AGENTS.md\n' > CLAUDE.md`.

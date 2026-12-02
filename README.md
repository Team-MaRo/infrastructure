# infrastructure

[![License](https://img.shields.io/github/license/Team-MaRo/infrastructure)](LICENSE.txt)
[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.0-4baaaa)][code-of-conduct]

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

## Contributing

Please read [CONTRIBUTING.md][contributing] for details on our code of conduct and the process
for submitting pull requests.

This project uses [Conventional Commits](https://www.conventionalcommits.org/).

## Authors

- **Manuele** - [D3strukt0r](https://github.com/D3strukt0r)

See also the full list of [contributors][gh-contributors] who participated in this project.

## License

This project is licensed under the MIT License - see the [LICENSE.txt](LICENSE.txt) file for
details.

## Acknowledgments

The cluster runs other projects' work: the charts, manifests and images each component deploys
are named in the [component table](kubernetes/README.md) and in the component's own README.

[gh-contributors]: https://github.com/Team-MaRo/infrastructure/contributors
[contributing]: https://github.com/Team-MaRo/.github/blob/master/CONTRIBUTING.md
[code-of-conduct]: https://github.com/Team-MaRo/.github/blob/master/CODE_OF_CONDUCT.md

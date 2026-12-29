---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# CI for contributors' code: a throwaway VM per job in a trusted or untrusted pool

## Context and Problem Statement

With Forgejo as the primary git server ([0026](0026-forgejo.md)), CI runs on Forgejo Actions.
A runner on `prod` would need privileged Docker-in-Docker, so CI runs on machines outside the
cluster: the home lab's compute server (Linux x64) and the admin's Mac while it is connected
(Linux arm64 and macOS arm64). The admin also wants contributors' pull requests to get CI.

Where and how do CI jobs run, so that a contributor's code can never reach secrets, the host or
the house network?

## Decision Drivers

- Contributors' code is untrusted and needs a VM's isolation.
- Signing keys, certificates and deploy credentials must never reach a contributor's job.
- Runner labels do not protect: after approval, a pull request's own workflow chooses `runs-on`
  (Forgejo #13868), and runners cannot be restricted per event or branch.
- The Mac is never a bare host runner.

## Considered Options

- A small orchestrator of our own: one fresh VM per job from a template, an ephemeral runner in
  it, two pools (untrusted and trusted); Proxmox linked clones at home, Tart with Softnet on the
  Mac
- Persistent runners on the hosts, with Docker or LXC isolation
- An existing per-job VM tool: FARM, GARM, forgejo-runner backend plugins
- Lume instead of Tart on the Mac

## Decision Outcome

Chosen option: "an orchestrator of our own, one throwaway VM per job, in two pools", decided
2026-11-20, because untrusted code needs VM isolation and no ready tool fits these hosts.

- **Per job**: poll waiting jobs, check whether the job comes from a fork and which pool it
  belongs to, register an ephemeral runner (Forgejo 15 and later), clone a template VM, hand the
  token in over stdin or the guest agent (not cloud-init), run `forgejo-runner one-job`, destroy
  the VM - also on timeout - and sweep orphans on start.
- **Untrusted pool**: public repositories and fork pull requests; no secrets, read-only token,
  first-time contributors need approval. Network: internet and Forgejo only - an own VLAN with
  the Proxmox firewall at home, Softnet blocking the host and private ranges on the Mac.
- **Trusted pool**: releases and signing in a separate repository or organisation whose runners
  are registered only there, triggered after merge; the VM gets that job's secrets and they
  disappear with it.
- **Home**: Proxmox linked clones on the compute server, with their own pool and storage quota.
- **Mac**: Tart with Softnet. Tart's licence (FSL) was accepted as an exception to
  [0007](0007-self-sufficient-open-source.md)'s preference for open source (FSL is
  source-available) for internal CI only ("the licence is fine for
  internal use"). At most two macOS VMs at a time (Apple's licence). Tested there on 2026-12-29
  with Linux VMs (macOS 26.7.3, Tart 2.43.0, Softnet 0.26.0):
  - **Softnet alone leaves the Mac open**: through the VM's gateway a VM reached its file sharing
    (445) and any other listening port. Closed with `--net-softnet-block="out @host"
    --net-softnet-allow="out proto udp @host port 53"`: internet and DNS work; the Mac, the house
    network, a second VM and a forged IP or hardware address get nothing. If Softnet dies, the VM
    stops too.
  - **A VM can always be removed**: ten of ten rounds, and with an endless job, a VM refusing to
    shut down and `tart run` killed. Ready 5 to 11 s after the clone, gone in under half a second.

### Consequences

- Good, because no job ever runs on a host, and no job sees another job's leftovers.
- Good, because secrets exist only inside a trusted VM for one job.
- Bad, because the orchestrator is code of our own to write and maintain on two hosts.
- Bad, because a job waits for a VM clone and boot; macOS images with Xcode are 50-100 GB.
- Bad, because Softnet runs as root on the Mac and handles untrusted VMs' traffic - a trust
  point to keep updated.
- Bad, because known Tart bugs need handling: stopping can hang on newer macOS (#1447), and
  polling `tart list` leaks kernel objects (#1427).

## Pros and Cons of the Options

### Persistent runners with container isolation

- Good, because nothing to build; forgejo-runner supports Docker and LXC out of the box.
- Bad, because a container shares the host's kernel, and a persistent runner keeps state
  between jobs - not enough for untrusted code.

### Existing per-job VM tools

- Good, because someone else maintains them.
- Bad, because none fits (2026-11-20): FARM supports only Incus, GARM has no Forgejo support
  and immature Tart and Proxmox providers, the runner's backend plugins are alpha with no Tart or
  Proxmox plugin, and Tart's own integrations are for GitLab and GitHub.

### Lume instead of Tart

- Good, because MIT-licensed.
- Bad, because (compared 2026-11-20) telemetry is on by default, commands reach the guest only
  over SSH with default credentials, its registry support is GHCR-shaped, there is no maintained
  Xcode image for current macOS, and isolating host and LAN needs a component Lume does not
  start.

## More Information

- Forgejo Actions runner: https://forgejo.org/docs/latest/admin/actions/runner-installation/ -
  ephemeral runners need Forgejo 15 and runner 12.7 or later.
- Forgejo #13868 (fork pull requests choose `runs-on`):
  https://codeberg.org/forgejo/forgejo/issues/13868
- Tart: https://tart.run/ (2.42.0 of 2026-11-17, FSL-1.1-ALv2, each version Apache-2.0 after two
  years), Softnet: https://github.com/openai/softnet
- Lume: https://github.com/trycua/cua
- Proxmox VE linked clones: https://pve.proxmox.com/wiki/VM_Templates_and_Clones
- GARM: https://github.com/cloudbase/garm
- Where the VMs run: [0006](0006-home-lab-on-proxmox.md), [0082](0082-home-lab-cluster.md).

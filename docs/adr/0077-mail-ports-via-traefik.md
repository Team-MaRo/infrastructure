---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Mail traffic with the client's real address: Traefik TCP entry points with PROXY protocol

## Context and Problem Statement

Stalwart ([0074](0074-stalwart-alone.md)) must be reachable on the mail ports - 25 for other
servers, 465 and 587 for sending, 993 for IMAP - and must see the real client address for spam
checks and rate limits. Web traffic already enters through Traefik on the ingress nodes' host
network, with DNS round-robin over their addresses ([0042](0042-ingress-on-host-network.md)).

How does mail traffic get into the cluster?

## Decision Drivers

- No monthly cost for a load balancer: "i dont want to pay for the load balancer yet" (admin,
  2026-11-19).
- Real client IPs at Stalwart.
- Sending reputation: each sending address needs a matching reverse DNS entry.

## Considered Options

- Traefik TCP entry points with PROXY protocol to Stalwart
- A Hetzner Load Balancer with PROXY protocol
- Stalwart on the host network of one node (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Traefik TCP entry points", decided 2026-11-19. Traefik gets TCP entry points for
25, 465, 587 and 993 and routes them to Stalwart with PROXY protocol v2, so Stalwart sees the
client's address; TLS on 465 and 993 passes through to Stalwart, 25 and 587 (STARTTLS) are plain
TCP routes (Traefik cannot route STARTTLS by name). The firewall opens the ports, the MX names the
ingress nodes, and every ingress node's IP gets reverse DNS for the mail host, no pinning of
outgoing mail to one node (2026-11-24; which nodes are ingress nodes:
[`kubernetes/components/traefik/README.md`, "How
it is set up"](../../kubernetes/components/traefik/README.md#how-it-is-set-up)).

Open until it is built: outgoing mail leaves from the node that runs the sending pod, and not
every node is an ingress node. Either the sending pods run only on ingress nodes, or every node's
address gets a PTR - to be settled when the mail server is built.

### Consequences

- Good, because nothing new to pay for or run; the same nodes and the same Traefik.
- Good, because a node down leaves the others in the MX.
- Bad, because DNS round-robin gives no health checks: a sender trying a dead node retries the
  next MX entry, which mail tolerates better than the web.
- Bad, because outgoing mail leaves from whichever node runs the pod, so every node's address
  must be clean on blocklists, and any pod could reach port 25 out: egress policies that leave
  25/465 to the mail components are to be considered at the build.
- Bad, because a Traefik restart drops open IMAP connections; clients reconnect.

## Pros and Cons of the Options

### Hetzner Load Balancer

- Good, because one address, health checks, and one PTR for sending.
- Bad, because a monthly cost - a later option, decided when the mail plan or a customer-domain
  login needs it.

### Stalwart on a node's host network (researched 2026-11-30 for this record)

- Bad, because it ties Stalwart to one node and needs host ports, which restricted Pod Security
  forbids ([0012](0012-pod-security-restricted.md)).

## More Information

- Stalwart PROXY protocol: <https://stalw.art/docs/server/proxy>
- Stalwart behind Traefik: <https://stalw.art/docs/server/reverse-proxy/traefik/>
- Traefik TCP routers and PROXY protocol:
  <https://doc.traefik.io/traefik/routing/services/#proxy-protocol>
- Hetzner Load Balancer: <https://docs.hetzner.com/cloud/load-balancers/overview/>

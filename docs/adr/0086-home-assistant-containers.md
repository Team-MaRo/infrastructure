---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Home Assistant as containers in the home cluster

## Context and Problem Statement

The small PC in the home lab is the house network node of the home cluster
([0082](0082-home-lab-cluster.md)). It runs Home Assistant and the services around it
(Zigbee2MQTT, Mosquitto, a Matter server, a Thread border router), some of them talking to radio
sticks on USB.

How do Home Assistant and its services run?

The earlier plan had Home Assistant OS in its own VM.

## Decision Drivers

- The admin manages the containers (the admin, 2026-11-20).
- One way of deploying: GitOps like every other home service.

## Considered Options

- Home Assistant and its services as containers in the home cluster
- Home Assistant OS in a VM (the earlier plan)

## Decision Outcome

Chosen option: "containers in the home cluster", because the admin wants to manage the
containers, not Home Assistant OS (2026-11-20). Home Assistant, Zigbee2MQTT, Mosquitto, the Matter
server and the Thread border router run as containers, scheduled on the small PC's node by its
label; the USB radios are passed through to that VM.

### Consequences

- Good, because every house service is deployed and updated like the rest of the home cluster.
- Bad, because Home Assistant Container has no add-ons and no Supervisor: each add-on becomes a
  container of our own, configured and updated by us.

## Pros and Cons of the Options

### Home Assistant OS in a VM

- Good, because add-ons, one-click updates and backups are built in; it is Home Assistant's
  recommended installation.
- Bad, because the containers are managed by Home Assistant, not by the admin.

## More Information

Moves into the component's README once the component exists.

- Home Assistant installation types: https://www.home-assistant.io/installation/ - Core and
  Supervised deprecated in 2025, Container and OS remain:
  https://www.home-assistant.io/blog/2025/05/22/deprecating-core-and-supervised-installation-methods-and-32-bit-systems/
- Zigbee2MQTT: https://www.zigbee2mqtt.io/

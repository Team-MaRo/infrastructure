# RabbitMQ operators

## Purpose

The two operators behind the shared RabbitMQ broker, deployed by the Application
`rabbitmq-operators` (`kubernetes/clusters/prod/rabbitmq-operators.yaml`) into
`rabbitmq-system`:

The version of each is the release manifest pinned in its `kustomization.yaml`
([`cluster-operator/`](cluster-operator/kustomization.yaml),
[`topology-operator/`](topology-operator/kustomization.yaml)).

- **Cluster Operator** (`cluster-operator/`): runs the broker from a `RabbitmqCluster`
  object as a StatefulSet. The broker itself is `kubernetes/components/rabbitmq`.
- **Messaging Topology Operator** (`topology-operator/`): turns `Vhost`, `User`,
  `Permission`, `Policy` and similar objects into the broker's definitions, so every app's vhost
  and user live in Git, in the app's own component. Its webhook certificate comes from
  cert-manager (the `-with-certmanager` manifest).

## Design

- **Pinned release manifests, not a chart**: RabbitMQ publishes no Helm chart for its operators
  (the chart people used was Bitnami's, whose free images are gone). Each manifest sits in its
  own directory because both declare the namespace `rabbitmq-system`, which Kustomize refuses
  twice - `topology-operator/namespace.yaml` deletes the second copy.
- **Both already meet the restricted Pod Security Standard**; the namespace is not exempt.
- **The topology operator trusts the broker's own CA**: the broker has no plain-text listener, so
  the operator declares vhosts and users over HTTPS. Its namespace carries the label
  `trust.d3strukt0r.dev/rabbitmq-ca` (`cluster-operator/namespace.yaml`), trust-manager puts the
  CA there as ConfigMap `rabbitmq-ca`, and `patches/topology-operator-ca.yaml` mounts it and adds
  its directory to Go's `SSL_CERT_DIR`. The volume is optional, so the operator starts before the
  ConfigMap exists. Tested in kind 2026-11-19: Vhost, User and Permission became Ready over HTTPS.
- **Resources** ([`patches/resources.yaml`](patches/resources.yaml), both operators): no CPU
  limit (they throttle an idle node) and the cluster's default CPU request
  ([`kyverno/default-resources.yaml`](../kyverno/default-resources.yaml)); memory by the
  cluster's rule ([`kyverno/README.md`](../kyverno/README.md#default-resources)) instead of
  upstream's far larger requests, which would have reserved most of the room a drained `prod-01`
  needs. The values, upstream's and the measurement are in the patch.
- **No Application finalizer**: the app brings 14 CRDs, and deleting a CRD deletes every object of
  its kind - the broker and every app's definitions.

## Decisions

- [0019](../../../docs/adr/0019-rabbitmq-shared-broker.md) Background work for our apps: one shared
  RabbitMQ instead of database or Valkey queues
- [0024](../../../docs/adr/0024-own-charts-official-images.md) Charts and images: own chart for
  repeated apps, the project's official images over rebundles
- [0052](../../../docs/adr/0052-app-objects-in-app-component.md) Where an app's objects in shared
  services live: in the app's own component

## Runbooks

### Upgrading

Bump the version in the operator's `kustomization.yaml` after reading its release notes, render
(`kubectl kustomize kubernetes/components/rabbitmq-operators`) and diff against the current one.

- **A Cluster Operator upgrade restarts the broker** when the new version changes the
  StatefulSet it generates (its release notes say so). To choose the moment, pause the broker's
  reconciliation first (`rabbitmq.com/pauseReconciliation: "true"` on the `RabbitmqCluster`),
  upgrade, then remove the label at a quiet time.
- **The Cluster Operator's default broker image lags** behind RabbitMQ's releases; the
  broker's image is set in `kubernetes/components/rabbitmq`, independent of the operator.

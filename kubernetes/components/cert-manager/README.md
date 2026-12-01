# cert-manager

## Purpose

`kubernetes/clusters/prod/cert-manager.yaml` deploys cert-manager from its Helm chart
(`https://charts.jetstack.io`, a patch range in the Application's `targetRevision`
([`cert-manager.yaml`](../../clusters/prod/cert-manager.yaml)), so its patch releases arrive by
themselves; values in
`values.yaml`; until 2026-11-17 the pinned release manifest; `ServerSideApply=true` is required,
its CRDs are too large otherwise, and `crds.keep` keeps them if the chart is removed), plus
`kubernetes/components/cert-manager/`: the namespace (`namespace.yaml` - the chart does not
create it, and Argo CD would otherwise prune the one the manifest brought) and two
ClusterIssuers (`cluster-issuers.yaml`): `letsencrypt-staging` (untrusted certificates) for
trying things, `letsencrypt` for anything serving traffic. `external-secret.yaml` brings the
two Cloudflare tokens from OpenBao; `service-monitor.yaml` and `rules.yaml` are its metrics and
alerts.

## Context

The databases' CA certificates are distributed by trust-manager, from the same project
([`../trust-manager/README.md`](../trust-manager/README.md)).

## Design

### How it issues

- **DNS-01 over the Cloudflare API** ([0043](../../../docs/adr/0043-certificates-dns-01.md)):
  cert-manager proves a name by creating an `_acme-challenge` TXT record and deletes it
  afterwards. Every zone's CAA records (since 2026-09-26) allow only Let's Encrypt, which
  cert-manager uses; Cloudflare adds its own CAs for its edge certificates by itself
  ([`tofu/cloudflare/README.md`](../../../tofu/cloudflare/README.md#caa-only-lets-encrypt)).
- **Two tokens, one per Cloudflare account** - a token cannot span accounts. Each issuer
  has two solvers: one selecting `arepazo.ch` (the arepazo account's only zone) with the arepazo
  token, and one without a selector - the fallback for every other zone - with the personal
  token. cert-manager uses the most specific match. A zone added to the arepazo account
  must be added to that `dnsZones` list; the personal account needs nothing.
- **Tokens**: `Zone:DNS:Edit` + `Zone:Zone:Read` on "All zones from an account", no expiry
  (an expiring token would silently stop renewals) and **no client IP filter** - nodes may be
  added or replaced, and a filter on the current node IPs would break cert-manager on any new
  one. They are protected by where they live instead, in
  1Password as [`Cloudflare | cert-manager DNS (prod cluster)`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gb6fdq5kggtselhlpywmmlvake&h=my.1password.com) and
  [`Cloudflare | Arepazo | cert-manager DNS (prod cluster)`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=vnc4tluvl3iy35fxkkavvszkwy&h=my.1password.com), copied into OpenBao `secret/cloudflare-dns` (fields `personal`,
  `arepazo`) with `bao kv put`, and delivered as Secret `cert-manager/cloudflare-api-tokens`
  by an ExternalSecret. ClusterIssuers read their Secrets from cert-manager's own namespace.
- **No email on the ACME accounts**: optional, this repo is public, and Let's Encrypt no
  longer sends expiry mails. cert-manager renews by itself at two thirds of a certificate's
  lifetime - 30 days before expiry for a 90-day certificate.
- **Let's Encrypt's `classic` profile** (no `profile` on the issuers): 90-day certificates, 64
  days from 2027-02-10, 45 days from 2028-02-16 - shorter certificates come by themselves, and
  renewal follows (two thirds of the lifetime). Not the opt-in `shortlived` profile (6 days): every
  site would depend on Let's Encrypt and Cloudflare working within about two days.
- **No ARI** (ACME Renewal Information, RFC 9773 - the CA tells when to renew, e.g. before a mass
  revocation): cert-manager has it only behind the alpha feature gate `ACMEUseARI` (off by
  default, since 1.21, with renewal bugs fixed in its patch releases). Switch it on once it is
  beta, at an upgrade.
- **Its pods run restricted** (non-root, seccomp, no capabilities), so `cert-manager` is not
  in `k3s_psa_exempt_namespaces`.
- **Memory from [`values.yaml`](values.yaml)**, by the cluster's rule
  ([`../kyverno/README.md`](../kyverno/README.md#default-resources)), the measurements next to
  the values; the chart sets no resources. The cainjector gets more, since the LimitRange's
  default limit got it OOM-killed; the controller has its own values, and the webhook stays on
  the LimitRange defaults.

## Runtime

### Metrics and alerts

cert-manager's controller is scraped through a ServiceMonitor (`http-metrics` 9402); the
monitor and the rules get `SkipDryRunOnMissingResource=true` from the shared Component
`shared/monitoring-sync-options`, since the CRD belongs to another Application. Alerts
([`rules.yaml`](rules.yaml)): `CertificateNotReady`, `CertificateRenewalOverdue` (past the
renewal time cert-manager set - independent of the lifetime) and `CertificateExpiringSoon`
(close to expiry, critical).

## Decisions

- [0043](../../../docs/adr/0043-certificates-dns-01.md) TLS certificates including internal names
  and wildcards: Let's Encrypt over DNS-01, CAA limited to it

## Runbooks

### Requesting a certificate

cert-manager gets certificates from Let's Encrypt, proving each name through a temporary
DNS record in Cloudflare - no DNS preparation, and the name need not be reachable.

**For an Ingress, one annotation** - cert-manager's ingress-shim (on by default) then creates
and renews the Certificate itself, named after `secretName`, for the names in `spec.tls`, and
owned by the Ingress, so it goes with it:

```yaml
metadata:
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt
spec:
  tls:
    - hosts: [example.d3strukt0r.dev]
      secretName: example-tls
```

A Helm chart's Ingress gets the annotation through its values. The host list is then written
once, not in a Certificate and the Ingress both.

**A `Certificate` of its own** where there is no Ingress, or where the shim would not fit: an
IngressRoute (Traefik's dashboard), two Ingresses sharing one Secret (Zitadel's `auth-tls` -
each would create its own Certificate for it), or a certificate that is not a website's
(Zitadel's login key):

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: example
  namespace: example
spec:
  secretName: example-tls        # the Secret with tls.crt and tls.key
  dnsNames: [example.d3strukt0r.dev]
  issuerRef:
    kind: ClusterIssuer
    name: letsencrypt
```

```shell
kubectl --context d3strukt0r-prod-admin get certificate -A
kubectl --context d3strukt0r-prod-admin describe challenge -A   # while one hangs
```

**Moving an explicit Certificate to the annotation takes two pushes.** ingress-shim does not
take over a Certificate it did not create (it logs that it refuses to update a non-owned one),
and Argo CD deletes the old one only at the end of the sync that adds the annotation - after
which the shim would not look again for hours. So: first remove the Certificate file (its
Secret stays - cert-manager runs without `--enable-certificate-owner-ref`, and TLS keeps
working), then add the annotation; the shim finds the valid Secret and issues nothing new.
Check before that the certificate is not due for renewal in between
(`kubectl --context d3strukt0r-prod-admin get certificate -A -o custom-columns=NAME:.metadata.name,RENEW:.status.renewalTime`).

### Creating or replacing the Cloudflare tokens

The issuers use one Cloudflare token per account. Creating or replacing them:

1. Cloudflare dashboard → My Profile → API Tokens → Create Token, permissions
   `Zone → DNS → Edit` and `Zone → Zone → Read`, zone resources "All zones from an
   account". Once in the personal login, once in the arepazo login.
2. Store them in 1Password as [`Cloudflare | cert-manager DNS (prod cluster)`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gb6fdq5kggtselhlpywmmlvake&h=my.1password.com) and
   [`Cloudflare | Arepazo | cert-manager DNS (prod cluster)`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=vnc4tluvl3iy35fxkkavvszkwy&h=my.1password.com) (field `credential`).
3. Logged in to OpenBao ("Logging in" in
   [`../openbao/README.md`](../openbao/README.md#logging-in)):

   ```shell
   BAO_ADDR=https://openbao.d3strukt0r.dev bao kv put secret/cloudflare-dns \
     personal="$(op item get 'Cloudflare | cert-manager DNS (prod cluster)' --account my.1password.com --vault Private --fields credential --reveal)" \
     arepazo="$(op item get 'Cloudflare | Arepazo | cert-manager DNS (prod cluster)' --account my.1password.com --vault Private --fields credential --reveal)"
   ```

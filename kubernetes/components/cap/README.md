# Cap

## Purpose

The captcha for every app's forms at `https://cap.d3strukt0r.dev`
(`kubernetes/clusters/prod/cap.yaml`, plain manifests in this directory, the image's 4.x line kept
current by Keel, namespace `cap`): the visitor's browser solves a small computing puzzle, the app
asks Cap whether the solution is genuine. No pictures, and nothing goes to a third party. Why Cap:
[0028](../../../docs/adr/0028-cap-captcha.md). The WordPress sites use it through their chart
([`charts/wordpress`, "Captcha"](../../charts/wordpress/README.md#captcha)); any other app through
one HTTP call ("Using it in an app").

**The rule** (user decision 2026-12-30): whatever someone can send without being logged in gets the
check, nothing after the login does.

## Design

- **A site key per app**, with a secret of its own and the websites that may use it. The browser
  gets a puzzle for the site key (`/<site key>/challenge`), sends the solution (`/redeem`) and
  receives a token; the form carries it to the app, whose server has it checked with the secret
  (`/siteverify`). A token is valid for two hours and once.
- **Only those three paths and the MCP server's are public**
  ([`ingress-route.yaml`](ingress-route.yaml)). The dashboard, its API and the API docs share Cap's
  host and port, so everything else goes through the Zitadel gate ([`ingress.yaml`](ingress.yaml),
  role `infra-admin`, [`../oauth2-proxy/README.md`](../oauth2-proxy/README.md)) and then asks for Cap's
  admin key - it has no Single Sign-On of its own. Scripts with an API key therefore reach it only
  from inside the cluster or through a port-forward.
- **Claude reaches Cap through its MCP server** (`/mcp`, user decision 2026-12-30), after a login over
  OAuth: a program registers itself (`/oauth/register`), the admin approves it in the dashboard -
  behind the gate and the admin key, with full or read-only access -, and the program exchanges the
  code for a token (`/oauth/token`, with PKCE). Anyone can register a program, but that alone opens
  nothing; Cap keeps an unapproved one for an hour, at most 2000 of them. An approved one that is
  not used for 90 days loses its access.
- **Its data is in [valkey-state](../valkey-state/README.md)**, database 5: site keys, the hashes of
  their secrets, tokens, settings, the hourly totals. Its user may do what zot's may, plus the
  channel `cap:live`, over which the dashboard hears of new events. While Valkey is down Cap
  answers 503 and recovers by itself; only its start needs Valkey, so an init container waits until
  the login works. Without it Cap exits and restarts until Valkey is there.
- **Settings in git** ([`settings.json`](settings.json), applied at every start; a change made to
  these in the dashboard goes back at the next one, and a line removed here keeps its last value):
  the three headers of the dashboard's preset "Cloudflare" - it shows that name only when all
  three match. The one that counts is the visitor's address from `CF-Connecting-IP`, which behind
  `cloudflare-only` can only be Cloudflare's: Cap allows 30 puzzles per address in 5 seconds, and
  without it all visitors would share Traefik's. No rule here uses the country, and Cloudflare does
  not send `CF-IPOrg` by itself. And no weekly download of a list of throwaway mail domains, which
  only Cap's account checks use. Update checks and crash reports are off through the environment
  ([`deployment.yaml`](deployment.yaml)). Site keys cannot be in the file: Cap makes their IDs and
  secrets itself.
- **Keel follows the tag `4`**, not a minor: 4.1, 4.2 and 4.3 all came in December 2026, and none
  got a fix after its successor. A new major is a deliberate change.
- **One replica, `Recreate`**: Cap caches its settings per pod. Memory as measured in
  [`deployment.yaml`](deployment.yaml).
- **Restarted by Reloader** when Secret `cap` changes ([`../reloader/README.md`](../reloader/README.md)).
- **An alert for refused visitors** (`CapRefusingVisitors`, [`rules.yaml`](rules.yaml)): three
  refusals within an hour, counted by Traefik. Cap's own statistics cannot tell: with
  `ANALYTICS=redis` its dashboard and its MCP server show 0 for a site key, although the totals are
  right in Valkey (4.3.0).
- **Gatus** asks for a puzzle with d3strukt0r-portfolio's site key
  ([`../gatus/config.yaml`](../gatus/config.yaml)): the answer needs Cloudflare, Traefik, Cap and
  the key in Valkey. An invented key would not notice lost site keys, and `CapRefusingVisitors` does
  not either (Cap answers 404, not 403).

### Privacy

Cap sets no cookies. For the check it sees the visitor's address and browser, and with a token it
keeps the address, country, network and the check's result until the form is sent, two hours at
most. `ANALYTICS=redis` stores hourly totals per site key and nothing about a visitor - enough to see
whether people are being refused.

### Secrets

| OpenBao | Fields | From |
|---|---|---|
| `secret/cap` | `admin-key` (32 characters, what Cap asks for) | 1Password [`Cap \| Prod \| admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=qi3n4pcpu7ukeqwzoivn3aigla&h=my.1password.com) |
| `secret/valkey-apps/cap` | `password` (20 characters) | 1Password [`Valkey \| Prod \| cap`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=5b2uicxi3v6cvdb67z4szv2qee&h=my.1password.com) |

## Decisions

- [0009](../../../docs/adr/0009-versions-update-themselves.md) Keeping versions current: each tool's
  own update mechanism instead of hand-bumped pins
- [0020](../../../docs/adr/0020-valkey-cache-and-state.md) Cache and fast state: two shared Valkey
  instances instead of Redis or one instance
- [0028](../../../docs/adr/0028-cap-captcha.md) Bot protection for every app's forms: one self-hosted
  Cap service instead of hosted or per-app captchas
- [0062](../../../docs/adr/0062-login-gate-oauth2-proxy.md) UIs without their own Zitadel login: an
  oauth2-proxy gate

## Risks

- **The site keys have no backup** (valkey-state has none): "The site keys are lost" below.
- **The image is pushed by hand**, without provenance, and Cap's script runs in visitors' browsers
  on login pages. Every app runs it in a frame that cannot read the page: WordPress through the
  plugin's setting, another app through `window.CAP_ISOLATE = true`.
- **An outage must not lock anyone out**: each app lets a form through while Cap does not answer
  (WordPress: the chart README, "Captcha").

## Runbooks

### Before the first sync

The admin key and the Valkey password must be in OpenBao:

```shell
op item create --account my.1password.com --vault Private --category login --title 'Cap | Prod | admin' \
  --url 'https://cap.d3strukt0r.dev/' --generate-password='letters,digits,symbols,32' >/dev/null
op item create --account my.1password.com --vault Private --category password --title 'Valkey | Prod | cap' \
  --generate-password='letters,digits,symbols,20' >/dev/null
jq -n --arg p "$(op item get 'Cap | Prod | admin' --account my.1password.com --vault Private --fields password --reveal)" \
  'if ($p|length)!=32 then error("1Password lookup failed?") else {"admin-key":$p} end' | bao kv put secret/cap -
jq -n --arg p "$(op item get 'Valkey | Prod | cap' --account my.1password.com --vault Private --fields password --reveal)" \
  'if ($p|length)!=20 then error("1Password lookup failed?") else {password:$p} end' | bao kv put secret/valkey-apps/cap -
```

### Adding an app

In the dashboard, a new project named after the app - keys in one project share block lists and
webhooks - and in it a site key of the same name, limited to its websites. The secret is shown once:
into the app's 1Password item, from there to `secret/<app>-cap` in OpenBao, field `secret-key`. The
site key is public and belongs into the app's configuration. The protection level stays on
"Balanced", never "Strict": that needs more than the isolated frame ("Risks") lets Cap see, so it
would refuse everyone (`instr_isolated`). Then solve it once in a normal browser: one that is
remote-controlled is refused, rightly.

### Connecting Claude

`claude mcp add --scope user --transport http capd https://cap.d3strukt0r.dev/mcp`, then `/mcp` in
Claude Code opens the approval page. Which programs have access, what they last did, and taking it away again:
Instance settings > API and MCP > Connected apps. Site keys are created in the dashboard, not
through Claude: the secret would end up in the conversation. Its tool `send_feedback` sends text to
Cap's maintainers.

### Using it in an app

The page sets `window.CAP_ISOLATE = true` and loads Cap's widget (npm `cap-widget`) with
`data-cap-api-endpoint` set to `https://cap.d3strukt0r.dev/<site key>/`; it puts the token into the
form as `cap-token`. The server then asks once:

```shell
curl -s https://cap.d3strukt0r.dev/<site key>/siteverify -H 'Content-Type: application/json' \
  -d '{"secret":"<secret>","response":"<cap-token>"}'      # {"success":true}
```

Refuse on `"success":false`; let the form through on a timeout or a 5xx. A form without any token is
refused too, unless `http://cap.cap.svc/health` does not answer 200 - without that exception an
outage of Cap stops every form, since the browser gets no token then.

### Cap refuses people

Which site it is, in Grafana's Explore (Loki) - the path starts with the site key:

```logql
{namespace="kube-system", container="traefik"} |= "/redeem" | json | DownstreamStatus="403" | line_format "{{.RequestPath}}"
```

1. On that site key's page Protection, every row of "Bots" on Flag, none on Block; it applies at once.
2. Solve it again in a normal browser. Still refused: empty the site's `captcha.siteKey` and push;
   its forms then work without a check.
3. The reason is not stored here. A local Cap with `ANALYTICS=duckdb` names it on the event
   (`flag_details`).

### The site keys are lost

If valkey-state's volume is lost, Cap runs but knows no site key: Gatus' check "Captcha" goes red and
the apps refuse every protected form (Single Sign-On is not affected). Create each site key anew
("Adding an app"), put its ID into the app's values and its secret into 1Password and OpenBao, and
d3strukt0r-portfolio's into Gatus' check. For a WordPress site in a hurry, an empty
`captcha.siteKey` switches the check off.

### Changing the admin key

The stored secrets are encrypted with it, so Cap needs the old one for one start: set
`ADMIN_KEY_PREVIOUS` in the ExternalSecret beside the new `ADMIN_KEY`, let the pod restart, take it
out again.

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n cap get pods,externalsecrets,certificate
kubectl --context d3strukt0r-prod-admin -n cap logs deploy/cap
curl -s -X POST https://cap.d3strukt0r.dev/0000000000/challenge   # {"error":"Invalid site key or secret"}
```

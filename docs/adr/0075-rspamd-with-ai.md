---
status: proposed
date: 2026-11-14
decision-makers: [D3strukt0r]
---

# Spam filtering: Rspamd in front of Stalwart, asking an AI only about uncertain mail

## Context and Problem Statement

Stalwart ([0074](0074-stalwart-alone.md)) brings its own spam filter, with rules derived from
Rspamd's. Rspamd itself is deeper and has a free module that asks a large language model about a
mail. The alias service ([0076](0076-simplelogin-aliases.md)) also needs a spam verdict it can
read.

Which spam filter, and where does AI come in?

## Decision Drivers

- AI attached to the spam filter eventually: "i want rspamd ... so i can eventually have ai
  attached" (admin, 2026-11-14).
- Nothing paid (2026-11-24): Stalwart's AI classifier is Enterprise-only.
- No volume, no root ([0017](0017-hetzner-volumes-retain.md), [0012](0012-pod-security-restricted.md)).

## Considered Options

- Rspamd as a milter at Stalwart from the start, with its GPT module for uncertain mail
- Stalwart's built-in filter alone
- SpamAssassin (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Rspamd as a milter from the start" (planned 2026-11-14, "from the start" decided
2026-11-24). One Rspamd checks every mail at Stalwart, mailboxes and aliases alike; Stalwart's own
filter is off. Its Bayes and history live in valkey-state ([0020](0020-valkey-cache-and-state.md)).

- **AI only for uncertain mail**: Rspamd's GPT module runs as a postfilter on mail that is neither
  clearly spam nor clearly ham, sending the subject, sender, link domains and displayed text. The
  planned endpoint is an OpenAI-compatible, Swiss-hosted service with open-weight models
  (Infomaniak's) - to verify before use: no storage or training on the mail, price, latency (the
  sender waits during SMTP). Mail text then leaves the cluster.
- **Spam goes to Junk first** (2026-11-19): a Sieve rule files by Rspamd's header; a conservative
  server-wide reject for obvious spam is a second step (rejecting happens in the SMTP conversation,
  so it can only be server-wide).
- **Training from Junk moves**: Stalwart has no hook to feed Rspamd, so a small service of its own
  watches moves to and from Junk and posts the mail to Rspamd's learn endpoints.
- At least Rspamd 4.3.1 (milter and ClamAV module fixes).

### Consequences

- Good, because deeper rules than Stalwart's (fuzzy hashes, reputation, neural), a free LLM
  module and a web UI with scan history.
- Good, because the alias service reads one known header.
- Bad, because Stalwart's built-in per-user learning from Junk moves is lost; the training bridge
  is ours to build and run.
- Bad, because the AI sees mail content and is a hosted service
  ([0007](0007-self-sufficient-open-source.md)): it belongs in any customer agreement, and it is a
  dependency during SMTP.
- Bad, because rspamd.com's fuzzy feed is free only for non-commercial use under 5,000 queries a
  day.

## Pros and Cons of the Options

### Stalwart's filter alone

- Good, because no extra service, per-user learning and Junk training built in, autolearn on.
- Bad, because shallower rules, and its AI classifier is Enterprise-only.

### SpamAssassin (not weighed by the admin; researched 2026-11-30 for this record)

- Good, because long-established.
- Bad, because slower, fewer features than Rspamd, no LLM module; Rspamd replaced it in most new
  setups.

### A local model instead of a hosted one (researched 2026-11-30 for this record)

- The GPT module also speaks to Ollama. Prod has no GPU; the home lab's GPU machine
  ([0084](0084-gpu-outside-k3s.md)) could serve it once it exists, keeping mail text in-house.

## More Information

Moves into the component's README once the component exists.

- Rspamd: <https://rspamd.com/> (Apache-2.0; 4.3.1, 2026-11-22)
- GPT module: <https://docs.rspamd.com/modules/gpt/>
- Stalwart spam filter and LLM classifier: <https://stalw.art/docs/spamfilter/llm/>
- Stalwart milter: <https://stalw.art/docs/mta/filter/milter/>
- SpamAssassin: <https://spamassassin.apache.org/>
- Infomaniak AI: <https://www.infomaniak.com/en/hosting/ai-services>

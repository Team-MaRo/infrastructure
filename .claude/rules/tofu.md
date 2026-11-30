---
paths:
  - "tofu/**"
---

# OpenTofu

Editing here: read [`tofu/README.md`](../../tofu/README.md) and the module's own `README.md`
first, and update the module's README in the same change.

These rules apply:

- Never `tofu destroy`, what a plan may do, `import` blocks, who applies, no values in `.tf`
  files, no secrets in state, one state per module -> "Rules" in
  [`tofu/README.md`](../../tofu/README.md#rules)
- Credentials and the state backend -> "Credentials" in
  [`tofu/README.md`](../../tofu/README.md#credentials)
- 1Password references -> "Conventions" in [`AGENTS.md`](../../AGENTS.md#conventions)

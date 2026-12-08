#!/usr/bin/env bash
# Checks that every proxied name in both Cloudflare accounts gets a valid certificate from its
# origin, the condition for Cloudflare's automatic SSL/TLS to move a zone to strict (README,
# "Design"). Read-only: lists records through the API, then opens one TLS handshake per name.
#
# Each name's CNAMEs are followed through the accounts' own records to the address Cloudflare
# would connect to; a Worker (100::) has no origin and is skipped, a CNAME leaving the accounts
# is checked against its target host. A wildcard is checked with a random label.
#
# Needs: curl, jq, openssl, and terraform.tfvars with both tokens (read, never exported).
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
tfvars="$here/terraform.tfvars"
[ -f "$tfvars" ] || { echo "no $tfvars" >&2; exit 1; }

records=$(mktemp)
trap 'rm -f "$records"' EXIT

# A failed call stops the script: skipping an account or zone silently would report it all ok.
api() {
  local response
  response=$(sed -nE "s/^cloudflare_token_$1 *= *\"(.*)\"/Authorization: Bearer \\1/p" "$tfvars" |
    curl -sS -H @- "https://api.cloudflare.com/client/v4/$2")
  if ! jq -e '.success' <<<"$response" >/dev/null 2>&1; then
    echo "Cloudflare API call failed ($1, $2): $(jq -c '.errors' <<<"$response" 2>/dev/null || echo "$response")" >&2
    exit 2
  fi
  echo "$response"
}

for account in personal arepazo; do
  zones=$(api "$account" "zones?per_page=50")
  for zone in $(jq -r '.result[].id' <<<"$zones"); do
    zone_records=$(api "$account" "zones/$zone/dns_records?per_page=500")
    jq -c '.result[] | select(.type == "A" or .type == "AAAA" or .type == "CNAME")
      | {name, type, content, proxied}' <<<"$zone_records" >> "$records"
  done
done

# The address an origin connection for this name goes to: an IPv4 if the name has one (this
# Mac has no IPv6), "worker" for 100::, or an outside host name.
origin() {
  local name=$1 hops=0 cname
  while [ $hops -lt 5 ]; do
    cname=$(jq -r --arg n "$name" 'select(.name == $n and .type == "CNAME") | .content' "$records" | head -n1)
    [ -n "$cname" ] || break
    name=$cname
    hops=$((hops + 1))
  done
  if jq -e --arg n "$name" 'select(.name == $n and .content == "100::")' "$records" >/dev/null; then
    echo worker
    return
  fi
  local a
  a=$(jq -r --arg n "$name" 'select(.name == $n and .type == "A") | .content' "$records" | head -n1)
  echo "${a:-$name}"
}

failed=0
for name in $(jq -r 'select(.proxied) | .name' "$records" | sort -u); do
  target=$(origin "$name")
  [ "$target" = worker ] && continue
  sni=${name/\*/origin-check-$RANDOM}
  code=$(openssl s_client -connect "$target:443" -servername "$sni" -verify_hostname "$sni" \
    </dev/null 2>/dev/null | sed -nE 's/^Verify return code: ([0-9]+).*/\1/p' | head -n1)
  if [ "${code:-x}" = 0 ]; then
    echo "ok    $name"
  else
    echo "FAIL  $name (origin $target, verify code ${code:-none})"
    failed=1
  fi
done
exit $failed

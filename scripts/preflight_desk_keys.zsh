#!/bin/zsh
# Read-only check that every desk public key named in private config is authorized for the hub account.
# Usage: scripts/preflight_desk_keys.zsh CONFIG [AUTHORIZED_KEYS]
# CONFIG is a private profile.json or sources.json with deskKeys: [{"name":"Desk","key":"ssh-ed25519 AAAA..."}].
# AUTHORIZED_KEYS defaults to this account's ~/.ssh/authorized_keys. Nothing is written.
set -u
config="${1:-}"
auth="${2:-$HOME/.ssh/authorized_keys}"
if [[ -z "$config" || ! -f "$config" ]]; then
  echo "Give the private config that lists the desk public keys." >&2
  exit 2
fi
if [[ ! -f "$auth" ]]; then
  echo "No authorized_keys file at $auth." >&2
  exit 1
fi
/usr/bin/python3 - "$config" "$auth" <<'PY'
import json, sys
config, auth = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(config))
except Exception as e:
    print(f"The private config can't be read: {e}", file=sys.stderr)
    sys.exit(2)
keys = data.get("deskKeys")
if not isinstance(keys, list) or not keys:
    print("The private config lists no desk public keys in deskKeys.", file=sys.stderr)
    sys.exit(2)

def blob(line):
    parts = line.split()
    for i, p in enumerate(parts):
        if p.startswith(("ssh-", "ecdsa-", "sk-")) and i + 1 < len(parts):
            return p + " " + parts[i + 1]
    return None

authorized = set()
for line in open(auth, errors="replace"):
    s = line.strip()
    if not s or s.startswith("#"):
        continue
    b = blob(s)
    if b:
        authorized.add(b)

missing = []
checked = 0
for item in keys:
    if isinstance(item, str):
        name, key = item, item
    elif isinstance(item, dict):
        name, key = item.get("name") or "unnamed desk", item.get("key") or ""
    else:
        missing.append("unreadable desk key entry")
        continue
    b = blob(key)
    checked += 1
    if not b or b not in authorized:
        missing.append(name)

if missing:
    print("Missing desk keys for this hub account: " + ", ".join(missing))
    sys.exit(1)
print(f"All {checked} desk keys are authorized.")
PY

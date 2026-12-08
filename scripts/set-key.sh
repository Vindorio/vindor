#!/usr/bin/env bash
# Save the TypeSafe API key that is on the clipboard to .env, without ever
# printing it, then ask typesafe.ai whether it works.
#
#   1. https://console.typesafe.ai/keys  ->  create a key  ->  copy it
#   2. make key
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v wl-paste >/dev/null; then
  key="$(wl-paste -n 2>/dev/null || true)"
elif command -v xclip >/dev/null; then
  key="$(xclip -selection clipboard -o 2>/dev/null || true)"
elif command -v pbpaste >/dev/null; then
  key="$(pbpaste)"
else
  echo "set-key: no clipboard tool found; write TYPESAFE_API_KEY=... to .env by hand" >&2
  exit 1
fi

# A key is one token: no spaces or newlines, and not short.
if [ -z "$key" ] || [ "${#key}" -lt 20 ] || [[ "$key" =~ [[:space:]] ]]; then
  echo "set-key: the clipboard doesn't hold a key. Copy it from https://console.typesafe.ai/keys, then run make key again." >&2
  exit 1
fi

status="$(curl -s -o /dev/null -w '%{http_code}' https://api.typesafe.ai/v1/models \
  -H "Authorization: Bearer $key" || true)"
case "$status" in
  200) ;;
  401|403)
    echo "set-key: typesafe.ai rejected that key ($status). Nothing saved." >&2
    exit 1 ;;
  *)
    echo "set-key: could not check the key (HTTP $status); saving it anyway." >&2 ;;
esac

umask 077
printf 'TYPESAFE_API_KEY=%s\n' "$key" > .env
echo "set-key: saved to .env (${#key} characters). Restart make run."

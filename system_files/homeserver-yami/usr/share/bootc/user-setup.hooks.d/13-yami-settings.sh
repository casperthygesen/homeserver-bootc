#!/usr/bin/env bash
set -euo pipefail

# The image declares yami settings in /usr/share/yami-bootc/settings.json (key -> JSON value, keys as in `yami-shell config list`).
# They are applied to ~/.config/yami/shell.json at every boot, so a declared key follows the image and a change made in yami's
# settings for it does not last. Every other key stays the user's.
settings=/usr/share/yami-bootc/settings.json

command -v yami-shell >/dev/null || exit 0
[ -f "$settings" ] || exit 0

while IFS= read -r entry; do
    key="$(jq -r '.key' <<<"$entry")"
    value="$(jq -c '.value' <<<"$entry")"
    yami-shell config set "$key" "$value"
done < <(jq -c 'to_entries[]' "$settings")

yami-shell config check
echo "Applied the declared yami settings for $USER"

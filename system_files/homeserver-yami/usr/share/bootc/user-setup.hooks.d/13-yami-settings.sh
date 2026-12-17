#!/usr/bin/env bash
set -euo pipefail

# The image declares yami settings in /usr/share/yami-bootc/settings.json (key -> JSON value, keys as in `yami-shell config list`).
# They are applied to ~/.config/yami/shell.json at every boot, so a declared key follows the image and a change made in yami's
# settings for it does not last. Every other key stays the user's.
# /usr/share/yami-bootc/files.json does the same for yami-files' ~/.config/yami/files.json (keys as in yami's docs, "files.json").
settings=/usr/share/yami-bootc/settings.json
files_declared=/usr/share/yami-bootc/files.json
files_config="$HOME/.config/yami/files.json"

command -v yami-shell >/dev/null || exit 0
[ -f "$settings" ] || exit 0

while IFS= read -r entry; do
    key="$(jq -r '.key' <<<"$entry")"
    value="$(jq -c '.value' <<<"$entry")"
    yami-shell config set "$key" "$value"
done < <(jq -c 'to_entries[]' "$settings")

yami-shell config check

if [ -f "$files_declared" ]; then
    mkdir -p "$(dirname "$files_config")"
    [ -f "$files_config" ] || echo '{}' >"$files_config"
    tmp="$(mktemp "$files_config.XXXXXX")"
    jq -s '.[0] * .[1]' "$files_config" "$files_declared" >"$tmp"
    mv "$tmp" "$files_config"
fi
echo "Applied the declared yami settings for $USER"

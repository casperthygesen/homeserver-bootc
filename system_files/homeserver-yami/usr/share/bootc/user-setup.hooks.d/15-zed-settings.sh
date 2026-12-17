#!/usr/bin/env bash
set -uo pipefail

# Zed starts with an empty editor instead of reopening the last session, so the session autostart on the code workspace (niri.kdl) does
# not load a project. Every other key in the user's settings.json stays as it is. jq cannot read comments or trailing commas: a file with
# them is left untouched and the hook fails.
file="${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json"

mkdir -p "$(dirname "$file")"
[ -s "$file" ] || echo '{}' >"$file"
tmp="$(mktemp "$file.XXXXXX")" || exit 1
if jq '.restore_on_startup = "empty_tab"' "$file" >"$tmp" && chmod --reference="$file" "$tmp" && mv "$tmp" "$file"; then
    exit 0
fi
rm -f "$tmp"
echo "could not set restore_on_startup in $file" >&2
exit 1

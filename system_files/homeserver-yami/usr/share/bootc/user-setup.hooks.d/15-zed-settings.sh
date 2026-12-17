#!/usr/bin/env bash
set -uo pipefail

# Zed starts with an empty editor instead of reopening the last session, so the session autostart on the code workspace (niri.kdl) does
# not load a project. Zed's settings.json is JSON with comments, so jq cannot edit it: the key is replaced in place, or added after the
# first line that starts with the opening brace (Zed accepts the trailing comma). Every other key stays the user's.
file="${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json"
line='"restore_on_startup": "empty_tab"'

if [ ! -s "$file" ]; then
    mkdir -p "$(dirname "$file")" && printf '{\n  %s\n}\n' "$line" >"$file"
elif grep -Eq '"restore_on_startup"[[:space:]]*:' "$file"; then
    sed -i -E 's|("restore_on_startup"[[:space:]]*:[[:space:]]*)"[^"]*"|\1"empty_tab"|' "$file"
elif grep -Eq '^[[:space:]]*\{' "$file"; then
    sed -i -E '0,/^[[:space:]]*\{/s//&\n  '"$line"',/' "$file"
else
    echo "could not set restore_on_startup in $file" >&2
    exit 1
fi

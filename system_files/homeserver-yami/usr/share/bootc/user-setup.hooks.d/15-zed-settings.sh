#!/usr/bin/env bash
set -uo pipefail

# Zed starts with an empty editor instead of reopening the last session, so the session autostart on the code workspace (niri.kdl) does
# not load a project. Zed's settings.json is JSON with comments, so jq cannot edit it: the key is replaced in place, or added after the
# line that holds only the opening brace. Every other key stays the user's.
file="${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json"
line='"restore_on_startup": "empty_tab"'

if [ ! -s "$file" ]; then
    mkdir -p "$(dirname "$file")" && printf '{\n  %s\n}\n' "$line" >"$file"
elif grep -q '^[[:space:]]*"restore_on_startup"' "$file"; then
    sed -i -E "s|^([[:space:]]*)\"restore_on_startup\":.*|\1$line,|" "$file"
elif grep -q '^{$' "$file"; then
    sed -i "0,/^{\$/s||{\n  $line,|" "$file"
else
    echo "could not set restore_on_startup in $file" >&2
    exit 1
fi

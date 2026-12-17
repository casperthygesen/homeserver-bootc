#!/usr/bin/env bash
set -euo pipefail

# Zed starts with an empty editor instead of reopening the last session, so the session autostart on the code workspace (niri.kdl) does
# not load a project. settings.json is JSON with comments and trailing commas, which jq cannot read, so it is edited as text. Every other
# key stays as it is.
file="${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json"
key="restore_on_startup"
value="empty_tab"

mkdir -p "$(dirname "$file")"
[ -s "$file" ] || echo '{}' >"$file"

if grep -Eq "\"$key\"[[:space:]]*:" "$file"; then
    # replace the value of the existing key
    sed -i -E "s/(\"$key\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"/\1\"$value\"/" "$file"
else
    # add the key after the first line that opens the top-level object
    sed -i -E "0,/^[[:space:]]*\{/s//&\n  \"$key\": \"$value\",/" "$file"
fi

#!/usr/bin/env bash
set -euo pipefail

# Zed starts with an empty editor instead of reopening the last session, so the autostart on the code workspace does not load a project.
# settings.json has comments and trailing commas, which jq cannot read: add the key after the first brace unless the user already has it.
file="$HOME/.config/zed/settings.json"
mkdir -p "$(dirname "$file")"
[ -s "$file" ] || echo '{}' >"$file"
grep -q '"restore_on_startup"' "$file" || sed -i '0,/{/s//{\n  "restore_on_startup": "empty_tab",/' "$file"

#!/usr/bin/env bash
set -euo pipefail

# The image declares yami settings in /usr/share/yami-bootc/*.json (key -> JSON value, keys as in yami's docs). They are merged into the
# user's yami files at every boot, so a declared key follows the image and a change to it in yami's settings does not last.
# Every other key stays the user's.
config="${XDG_CONFIG_HOME:-$HOME/.config}/yami"

merge() {
    local declared="$1" file="$config/$2"
    mkdir -p "$config"
    [ -f "$file" ] || echo '{}' >"$file"
    jq -s '.[0] + .[1]' "$file" "$declared" >"$file.tmp"
    mv "$file.tmp" "$file"
}

merge /usr/share/yami-bootc/settings.json shell.json # the shell
merge /usr/share/yami-bootc/files.json files.json    # yami-files

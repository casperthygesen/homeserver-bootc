#!/usr/bin/env bash
set -uo pipefail

# The image declares yami settings in /usr/share/yami-bootc/*.json (key -> JSON value, keys as in yami's docs). They are merged into the
# user's yami files at every boot, so a declared key follows the image and a change to it in yami's settings does not last.
# Every other key stays the user's.
config="$HOME/.config/yami"
legacy="$HOME/.config"
status=0

# $1 declared settings, $2 file in ~/.config/yami, $3 the file yami used before 3.0
merge() {
    local declared="$1" file="$config/$2" old="$legacy/$3" tmp
    mkdir -p "$config"
    # yami reads the old file only while the new one is absent: carry it over first
    if [ ! -f "$file" ]; then
        if [ -f "$old" ]; then cp -p "$old" "$file"; else echo '{}' >"$file"; fi
    fi
    tmp="$(mktemp "$file.XXXXXX")" || { status=1; return; }
    if jq -s '.[0] + .[1]' "$file" "$declared" >"$tmp" && chmod --reference="$file" "$tmp" && mv "$tmp" "$file"; then
        return
    fi
    rm -f "$tmp"
    echo "could not merge $declared into $file" >&2
    status=1
}

merge /usr/share/yami-bootc/settings.json shell.json yami-shell.json # the shell
merge /usr/share/yami-bootc/files.json files.json yami-files.json    # yami-files

# yami floats every new window while its desk mode is on, and the mode is the setting OR a state file that only a toggle writes: a stale
# "1" there beats stacking=false in shell.json. The declared value is written to the state file too.
if stacking="$(jq -r 'if .stacking == null then empty elif .stacking then 1 else 0 end' /usr/share/yami-bootc/settings.json)" && [ -n "$stacking" ]; then
    state="${XDG_STATE_HOME:-$HOME/.local/state}/yami"
    mkdir -p "$state" && echo "$stacking" >"$state/stacking" || status=1
fi
exit "$status"

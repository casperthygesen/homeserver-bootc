#!/usr/bin/env bash
set -euo pipefail

# Includes the image's niri settings (/usr/share/yami-bootc/niri.kdl) in the user's niri config, directly after yami's include line:
# they win over yami's look, and everything the user writes below still wins over them.
niri_kdl=/usr/share/yami-bootc/niri.kdl
config="$HOME/.config/niri/config.kdl"
include="include optional=true \"$niri_kdl\""

command -v yami >/dev/null || exit 0
[ -f "$niri_kdl" ] || exit 0

# yami writes the starting config (with its own include line) when there is none
[ -f "$config" ] || yami niri connect

if grep -qF "$include" "$config"; then
    exit 0
fi
if ! grep -q 'include optional=true ".*yami/niri/yami.kdl"' "$config"; then
    echo "no yami include in $config; leaving it alone"
    exit 0
fi
sed -i "/include optional=true \".*yami\/niri\/yami.kdl\"/a $include" "$config"
echo "Included $niri_kdl in $config"

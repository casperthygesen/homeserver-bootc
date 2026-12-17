#!/usr/bin/bash
set -euo pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

# The laptop camera (Intel IPU6) only works through libcamera and PipeWire. Without this pref Zen reads /dev/video* and lists the raw ipu6
# nodes, which fail with NotReadableError. "default" leaves the user free to change it in about:config.
policies=/opt/zen/distribution/policies.json
test -f "$policies"
jq '.policies.Preferences["media.webrtc.camera.allow-pipewire"] = {"Value": true, "Status": "default"}' "$policies" >"$policies.new"
mv "$policies.new" "$policies"
jq -e '.policies.Preferences["media.webrtc.camera.allow-pipewire"].Value == true' "$policies" >/dev/null

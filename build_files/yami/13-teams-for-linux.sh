#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -ouex pipefail

# Teams for Linux (https://github.com/IsmaelMartinez/teams-for-linux), an Electron wrapper of the Teams web client, from the release tarball.
# The release publishes no signature; the download is checked against the SHA-256 that GitHub records for the release asset.
# The RPM is not used: it has no SIZE tag, which chunkah, the layer splitter of the image build, cannot read.
# The launcher entry is system_files/homeserver-yami/usr/share/applications/teams-for-linux.desktop; the libraries are in packages-added.
TEAMS_FOR_LINUX_VERSION="v2.35.0" # renovate: datasource=github-releases depName=IsmaelMartinez/teams-for-linux

repo="IsmaelMartinez/teams-for-linux"
tarball="teams-for-linux-${TEAMS_FOR_LINUX_VERSION#v}.tar.gz"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/release.json" "https://api.github.com/repos/${repo}/releases/tags/${TEAMS_FOR_LINUX_VERSION}"
curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/teams.tar.gz" "https://github.com/${repo}/releases/download/${TEAMS_FOR_LINUX_VERSION}/${tarball}"

expected="$(jq -r --arg n "$tarball" '.assets[] | select(.name == $n) | .digest' "$tmp/release.json")"
test "$expected" = "sha256:$(sha256sum "$tmp/teams.tar.gz" | cut -d' ' -f1)"

mkdir -p /opt/teams-for-linux
tar -xzf "$tmp/teams.tar.gz" -C /opt/teams-for-linux --strip-components=1
ln -sf /opt/teams-for-linux/teams-for-linux /usr/bin/teams-for-linux
mkdir -p /usr/share/icons/hicolor/256x256/apps
curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o /usr/share/icons/hicolor/256x256/apps/teams-for-linux.png "https://raw.githubusercontent.com/${repo}/${TEAMS_FOR_LINUX_VERSION}/build/icons/256x256.png"
test -x /opt/teams-for-linux/teams-for-linux

echo "::endgroup::"

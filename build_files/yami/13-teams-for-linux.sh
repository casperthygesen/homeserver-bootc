#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -ouex pipefail

# Teams for Linux (https://github.com/IsmaelMartinez/teams-for-linux), an Electron wrapper of the Teams web client. Its release RPM is not
# PGP-signed, so the download is checked against the SHA-512 that the same release publishes in latest-linux.yml.
TEAMS_FOR_LINUX_VERSION="v2.35.0" # renovate: datasource=github-releases depName=IsmaelMartinez/teams-for-linux

base="https://github.com/IsmaelMartinez/teams-for-linux/releases/download/${TEAMS_FOR_LINUX_VERSION}"
rpm_name="teams-for-linux-${TEAMS_FOR_LINUX_VERSION#v}.x86_64.rpm"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/latest-linux.yml" "${base}/latest-linux.yml"
curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/teams-for-linux.rpm" "${base}/${rpm_name}"

expected="$(awk -v n="$rpm_name" '$1 == "-" && $2 == "url:" && $3 == n {found = 1; next} found && $1 == "sha512:" {print $2; exit}' "$tmp/latest-linux.yml")"
test -n "$expected"
actual="$(openssl dgst -sha512 -binary "$tmp/teams-for-linux.rpm" | base64 -w0)"
test "$expected" = "$actual"

dnf -y install "$tmp/teams-for-linux.rpm"
test -x /opt/teams-for-linux/teams-for-linux

echo "::endgroup::"

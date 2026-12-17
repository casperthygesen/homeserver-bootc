#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -ouex pipefail

# yami (https://github.com/Trendorin/yami): the shell and its modules from the release's ready binaries, staged the way a
# distribution package would (stage.sh, docs/PACKAGING.md upstream). --managed turns the in-app updater off: updates arrive
# with the image, through Renovate and bootc upgrade.
YAMI_VERSION="v3.1.0" # renovate: datasource=github-releases depName=Trendorin/yami
# The release key of keys/allowed_signers upstream, kept next to this script so a changed key shows up in a pull request
SIGNER="193045225+Trendorin@users.noreply.github.com"
NIRI_MIN="26.04"

rsync -rlvpK /ctx/system_files/homeserver-yami/ /

command -v ssh-keygen >/dev/null || dnf -y install openssh-clients

base="https://github.com/Trendorin/yami/releases/download/${YAMI_VERSION}"
asset="yami-${YAMI_VERSION#v}-x86_64-linux.tar.gz"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for f in "$asset" SHA256SUMS SHA256SUMS.sig; do
    curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/$f" "${base}/$f"
done

# The checksum list is signed by the release key (namespace yami-release); the archive is then checked against it.
# A missing signature, key or checksum line is an error, never a skipped check.
ssh-keygen -Y verify -f "$(dirname "$0")/allowed_signers" -I "$SIGNER" -n yami-release -s "$tmp/SHA256SUMS.sig" <"$tmp/SHA256SUMS"
(cd "$tmp" && grep -E " \*?${asset}\$" SHA256SUMS | sha256sum -c -)

mkdir "$tmp/x"
tar -xzf "$tmp/$asset" --no-same-owner -C "$tmp/x"
src="$tmp/x/${asset%.tar.gz}"
[[ "$(cat "$src/VERSION")" == "${YAMI_VERSION#v}" ]]
"$src/stage.sh" --prefix /usr --managed

# stage.sh names the greeter user "greeter"; Fedora's greetd runs as "greetd" (etc/greetd/config.toml). Fail when the
# file changes shape, so a new release is looked at instead of silently shipping a login screen that cannot write its log.
tmpfiles=/usr/lib/tmpfiles.d/yami-greet.conf
grep -qE '^d /var/lib/yami-greet/state 0700 greeter greeter -$' "$tmpfiles"
grep -qE '^d /var/lib/yami-greet/log 0755 greeter greeter -$' "$tmpfiles"
sed -i 's/ greeter greeter -$/ greetd greetd -/' "$tmpfiles"

test -x /usr/bin/yami-shell
test -x /usr/libexec/yami/greet-session
test -e /usr/share/yami/package-managed

# The packaged niri has to be one yami supports
niri_version="$(niri --version | awk '{print $2}')"
[[ "$(printf '%s\n%s\n' "$NIRI_MIN" "$niri_version" | sort -V | head -n1)" == "$NIRI_MIN" ]]

echo "::endgroup::"

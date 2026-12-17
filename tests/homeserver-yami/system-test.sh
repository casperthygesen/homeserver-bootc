#!/usr/bin/env bash
set -eo pipefail

trap 'echo "💥 Error on line $LINENO (exit $?): last cmd: $BASH_COMMAND"' ERR

echo "== System testing =="

echo "Running as"
id

echo "Verifying status for custom installed services..."
CORE_SERVICES="bootc-system-setup" # todo: make dynamic
echo "--- core services ---"
for s in $CORE_SERVICES; do
    systemctl is-active --quiet "$s" || {
        echo "Service not active: $s"
        systemctl status "$s" --no-pager || true
        exit 1
    }
done
echo "✅ core services are OK"

# virt-manager connects through this socket; an ordering cycle makes systemd drop it at boot
systemctl is-active --quiet virtqemud.socket || {
    echo "virtqemud.socket is not active"
    sudo -n journalctl -b --no-pager | grep -E 'ordering cycle|virtqemud' || true
    exit 1
}
sudo -n virsh -c qemu:///system list --all >/dev/null
echo "✅ libvirt accepts connections"

# rootless podman needs privileged newuidmap/newgidmap
for f in /usr/bin/newuidmap /usr/bin/newgidmap; do
    [[ "$(stat -c '%u:%g %a' "$f")" == "0:0 4755" ]] || {
        echo "$f must be root:root 4755, got: $(stat -c '%U:%G %a' "$f")"
        exit 1
    }
done
echo "✅ newuidmap/newgidmap are setuid root"

# check if env var ENV_LOAD is loaded
if [ -z "${ENV_LOAD:-}" ]; then
    echo "ENV_LOAD is not set"
    exit 1
fi
echo "✅ ENV_LOAD is set to '$ENV_LOAD'. /etc/profile.d/* is working as intended."

echo "--- boot timing ---"
# wait for startup to finish so systemd-analyze reports final numbers; informational only, never fails the test
timeout 120 systemctl is-system-running --wait || true
systemd-analyze time || true
systemd-analyze critical-chain --no-pager || true
echo "--- 15 slowest units ---"
systemd-analyze blame --no-pager | head -15 || true
echo "--- failed units ---"
systemctl --failed --no-pager || true
echo "--- user-setup hook timings ---"
sudo -n journalctl -u 'bootc-user-setup@*' -o short-precise --no-pager 2>&1 | grep -E "user-setup:|Finished|Failed" | tail -20 || true

echo "--- vscode extensions come with the image ---"
grep -qx 'VSCODE_EXTENSIONS=/usr/share/vscode-extensions' /etc/environment.d/50-vscode.conf
count=$(sudo -n -H -u caspertdk env VSCODE_EXTENSIONS=/usr/share/vscode-extensions code --list-extensions 2>/dev/null | grep -c . || true)
echo "extensions code finds in the image directory: $count"
[ "$count" -gt 0 ] || {
    echo "expected extensions installed in the image, found none"
    exit 1
}

echo "--- signature policy ---"
# our OS images must be signed by the key in the image (docs/signing.md); other images are not covered here
jq -e '.transports.docker["ghcr.io/casperthygesen/homeserver-bootc"][0] | .type == "sigstoreSigned" and .keyPath == "/etc/pki/cosign/cosign.pub" and .signedIdentity.type == "matchRepository"' /etc/containers/policy.json >/dev/null \
    || { echo "no signature requirement for ghcr.io/casperthygesen/homeserver-bootc in /etc/containers/policy.json"; exit 1; }
grep -q 'BEGIN PUBLIC KEY' /etc/pki/cosign/cosign.pub
grep -q 'use-sigstore-attachments: true' /etc/containers/registries.d/ghcr.yaml

echo "--- yami desktop ---"
for b in niri xwayland-satellite greetd yami yami-shell yami-agents yami-files yami-view yami-play yami-shot yami-connect yami-greet; do
    command -v "$b" >/dev/null || {
        echo "missing from PATH: $b"
        exit 1
    }
done
# the image owns the updates: the mark that turns the in-app updater off must be there
test -e /usr/share/yami/package-managed
yami-shell --version
yami-greet --version
niri_version="$(niri --version | awk '{print $2}')"
[ "$(printf '%s\n%s\n' 26.04 "$niri_version" | sort -V | head -n1)" = 26.04 ] || {
    echo "niri $niri_version is older than the 26.04 that yami needs"
    exit 1
}
echo "niri $niri_version"
echo "--- login screen state (informational) ---"
# a black screenshot of the VM needs this to be explained: did greet-session reach niri and yami-greet, or fall back to the text greeter
ls -l /dev/dri 2>&1 || true
sudo -n cat /var/lib/yami-greet/log/last 2>&1 || true
sudo -n tail -n 60 /var/lib/yami-greet/log/greet.log 2>&1 || true
sudo -n journalctl -u greetd.service -b --no-pager 2>&1 | tail -n 40 || true
sudo -n journalctl -t yami-greet -b --no-pager 2>&1 | tail -n 20 || true
sudo -n journalctl -b -p warning --no-pager 2>&1 | grep -iE 'drm|plymouth|niri|greetd|seat' | tail -n 30 || true
loginctl list-sessions --no-pager 2>&1 || true
systemctl status plymouth-quit.service plymouth-quit-wait.service --no-pager 2>&1 | head -n 20 || true

# greetd is the login manager and starts yami's greeter as its own user
[ "$(systemctl get-default)" = graphical.target ]
[ "$(readlink -f /etc/systemd/system/display-manager.service)" = /usr/lib/systemd/system/greetd.service ] || {
    echo "display-manager.service is not greetd"
    exit 1
}
systemctl is-active --quiet greetd.service || {
    systemctl status greetd.service --no-pager || true
    sudo -n journalctl -u greetd.service -b --no-pager | tail -50 || true
    exit 1
}
grep -qx 'command = "/usr/libexec/yami/greet-session"' /etc/greetd/config.toml
grep -qx 'user = "greetd"' /etc/greetd/config.toml
[ "$(stat -c '%U:%G %a' /var/lib/yami-greet/state)" = "greetd:greetd 700" ]
[ "$(stat -c '%U:%G %a' /var/lib/yami-greet/log)" = "greetd:greetd 755" ]
[ "$(stat -c '%U:%G' /var/lib/yami-greet/look)" = "caspertdk:caspertdk" ]
[ "$(sudo -n cat /var/lib/yami-greet/state/last)" = "$(printf 'caspertdk\nniri')" ] || {
    echo "the greeter does not start on the first user and the niri session"
    exit 1
}
# the GPU userspace niri needs
rpm -q mesa-dri-drivers mesa-libEGL libva-intel-media-driver >/dev/null
# the configs greet-session hands to niri at every start (the full one, then the plain fallback)
cfg="$(mktemp --suffix=.kdl)"
yami-greet kdl >"$cfg"
niri validate -c "$cfg"
yami-greet kdl --plain >"$cfg"
niri validate -c "$cfg"
rm -f "$cfg"
# the file dialog of every app is yami-files
grep -qx 'inode/directory=yami-files.desktop' /etc/xdg/mimeapps.list
test -e /usr/share/xdg-desktop-portal/portals/yami.portal
echo "--- KDE is not part of this image ---"
for p in plasma-desktop sddm kwin; do
    ! rpm -q "$p" >/dev/null 2>&1 || {
        echo "KDE package installed: $p"
        exit 1
    }
done
echo "✅ yami desktop is OK"

echo "--- 20 largest installed packages ---"
rpm -qa --queryformat '%{SIZE} %{NAME}\n' | sort -rn | head -20 || true

echo "== System testing finished =="

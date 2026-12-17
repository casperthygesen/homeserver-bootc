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

echo "--- signature policy ---"
# our OS images must be signed by the key in the image (docs/signing.md); other images are not covered here
jq -e '.transports.docker["ghcr.io/casperthygesen/homeserver-bootc"][0] | .type == "sigstoreSigned" and .keyPath == "/etc/pki/cosign/cosign.pub" and .signedIdentity.type == "matchRepository"' /etc/containers/policy.json >/dev/null \
    || { echo "no signature requirement for ghcr.io/casperthygesen/homeserver-bootc in /etc/containers/policy.json"; exit 1; }
grep -q 'BEGIN PUBLIC KEY' /etc/pki/cosign/cosign.pub
grep -q 'use-sigstore-attachments: true' /etc/containers/registries.d/ghcr.yaml

echo "--- yami desktop ---"
yami-shell --version
niri --version
# greetd starts tuigreet, which starts niri
systemctl is-active --quiet greetd.service || {
    systemctl status greetd.service --no-pager || true
    sudo -n journalctl -u greetd.service -b --no-pager | tail -50 || true
    exit 1
}
# niri takes its layout from the system keymap (localectl) when yami's kbLayout is empty
localectl status | grep -Eq 'X11 Layout: +dk$' || {
    echo "system X11 layout is not dk:"
    localectl status
    exit 1
}
# Zen reads the camera through PipeWire (the IPU6 raw nodes do not work)
grep -q 'media.webrtc.camera.allow-pipewire", true' /opt/zen/defaults/pref/camera.js
# Teams for Linux is unpacked from its release tarball
test -x /opt/teams-for-linux/teams-for-linux
# declared yami settings: the user-setup hook writes them into the user's shell.json and files.json
settings_home="$(mktemp -d)"
# a leftover desk-mode state file must not float new windows
mkdir -p "$settings_home/.local/state/yami"
echo 1 >"$settings_home/.local/state/yami/stacking"
HOME="$settings_home" XDG_CONFIG_HOME="$settings_home/.config" XDG_STATE_HOME="$settings_home/.local/state" bash /usr/share/bootc/user-setup.hooks.d/13-yami-settings.sh
[ "$(cat "$settings_home/.local/state/yami/stacking")" = 0 ]
[ "$(HOME="$settings_home" XDG_CONFIG_HOME="$settings_home/.config" yami-shell config get kbLayout)" = '"dk"' ]
[ "$(jq -r .terminal "$settings_home/.config/yami/files.json")" = ghostty ]
rm -rf "$settings_home"
# Zed starts empty: the hook adds restore_on_startup to a settings.json and keeps the other keys; a file with comments is left alone
zed_home="$(mktemp -d)"
mkdir -p "$zed_home/zed"
echo '{"theme": "One Dark"}' >"$zed_home/zed/settings.json"
for _ in 1 2; do XDG_CONFIG_HOME="$zed_home" bash /usr/share/bootc/user-setup.hooks.d/15-zed-settings.sh; done
[ "$(jq -r '[.restore_on_startup, .theme] | join(" ")' "$zed_home/zed/settings.json")" = "empty_tab One Dark" ]
printf '// Zed settings\n{}\n' >"$zed_home/zed/settings.json"
if XDG_CONFIG_HOME="$zed_home" bash /usr/share/bootc/user-setup.hooks.d/15-zed-settings.sh 2>/dev/null; then false; fi
[ "$(cat "$zed_home/zed/settings.json")" = "$(printf '// Zed settings\n{}')" ]
rm -rf "$zed_home"
# the niri config yami writes for a new user is one niri accepts, with the image's own niri settings on top
cfg_home="$(mktemp -d)"
cfg_env=(HOME="$cfg_home" XDG_CONFIG_HOME="$cfg_home/.config" XDG_STATE_HOME="$cfg_home/.local/state" XDG_DATA_HOME="$cfg_home/.local/share")
env "${cfg_env[@]}" yami niri connect
env "${cfg_env[@]}" niri validate
env "${cfg_env[@]}" bash /usr/share/bootc/user-setup.hooks.d/14-yami-niri-include.sh
grep -qF 'include optional=true "/usr/share/yami-bootc/niri.kdl"' "$cfg_home/.config/niri/config.kdl"
env "${cfg_env[@]}" niri validate
rm -rf "$cfg_home"
# the staged-update notifier runs (nothing is staged in the test VM)
/usr/libexec/yami-bootc/notify-staged-update
echo "✅ yami desktop is OK"

echo "--- 20 largest installed packages ---"
rpm -qa --queryformat '%{SIZE} %{NAME}\n' | sort -rn | head -20 || true

echo "== System testing finished =="

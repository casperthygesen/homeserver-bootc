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
for b in niri xwayland-satellite greetd tuigreet niri-session yami yami-shell yami-agents yami-files yami-view yami-play yami-shot ghostty; do
    command -v "$b" >/dev/null || {
        echo "missing from PATH: $b"
        exit 1
    }
done
rpm -q adw-gtk3-theme qt6ct adwaita-icon-theme >/dev/null
rpm -q pipewire-plugin-libcamera libcamera-ipa >/dev/null
# screenshot entries in the launcher
grep -q '^Exec=yami-shell msg screenshot' /usr/share/applications/yami-bootc-screenshot-region.desktop /usr/share/applications/yami-bootc-screenshot-monitor.desktop /usr/share/applications/yami-bootc-screenshot-window.desktop
# launcher entries that run bootc in ghostty
for f in yami-bootc-upgrade yami-bootc-status; do
    grep -q '^Exec=ghostty .*sudo bootc ' "/usr/share/applications/$f.desktop"
done
# a staged OS update reaches the user: marker script (root), user units
test -x /usr/libexec/yami-bootc/note-staged-update
test -x /usr/libexec/yami-bootc/notify-staged-update
/usr/libexec/yami-bootc/note-staged-update
systemctl --global is-enabled yami-bootc-update-notice.path yami-bootc-update-notice.service >/dev/null
grep -q 'note-staged-update' /usr/lib/systemd/system/bootc-fetch-apply-updates.service.d/yami-staged-marker.conf
# the kernel console (tuigreet) uses the large console font, not the 8x16 default
grep -qx 'FONT=ter-v32n' /etc/vconsole.conf
test -f /usr/lib/kbd/consolefonts/ter-v32n.psf.gz
! command -v kitty >/dev/null || {
    echo "kitty is installed; the terminal is ghostty"
    exit 1
}
# niri takes its layout from the system keymap (localectl) when yami's kbLayout is empty
localectl status | grep -Eq 'X11 Layout: +dk$' || {
    echo "system X11 layout is not dk:"
    localectl status
    exit 1
}
# declared yami settings: the user-setup hook writes them into the user's shell.json
settings_home="$(mktemp -d)"
HOME="$settings_home" XDG_CONFIG_HOME="$settings_home/.config" bash /usr/share/bootc/user-setup.hooks.d/13-yami-settings.sh
[ "$(HOME="$settings_home" XDG_CONFIG_HOME="$settings_home/.config" yami-shell config get kbLayout)" = '"dk"' ] || {
    echo "the declared kbLayout did not reach shell.json"
    exit 1
}
[ "$(HOME="$settings_home" XDG_CONFIG_HOME="$settings_home/.config" yami-shell config get fontUi)" = '"sans"' ] || {
    echo "the declared fontUi did not reach shell.json"
    exit 1
}
[ "$(jq -r .terminal "$settings_home/.config/yami/files.json")" = ghostty ] || {
    echo "the declared yami-files terminal did not reach files.json"
    exit 1
}
rm -rf "$settings_home"
# the image owns the updates: the mark that turns the in-app updater off must be there
test -e /usr/share/yami/package-managed
yami-shell --version
# no phone integration
! command -v yami-connect >/dev/null || {
    echo "yami-connect (phone link) is installed"
    exit 1
}
! rpm -q gvfs-mtp >/dev/null 2>&1 || {
    echo "gvfs-mtp (phone file transfer) is installed"
    exit 1
}
# the login screen is tuigreet; yami's own graphical greeter is not part of the image
! command -v yami-greet >/dev/null || {
    echo "yami-greet is installed"
    exit 1
}
niri_version="$(niri --version | awk '{print $2}')"
[ "$(printf '%s\n%s\n' 26.04 "$niri_version" | sort -V | head -n1)" = 26.04 ] || {
    echo "niri $niri_version is older than the 26.04 that yami needs"
    exit 1
}
echo "niri $niri_version"
# greetd is the login manager and starts tuigreet, which starts niri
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
grep -qE '^command = "tuigreet .*--cmd niri-session"$' /etc/greetd/config.toml
grep -qx 'user = "greetd"' /etc/greetd/config.toml
[ "$(stat -c '%U:%G' /var/cache/tuigreet)" = "greetd:greetd" ]
# the GPU userspace niri needs
rpm -q mesa-dri-drivers mesa-libEGL libva-intel-media-driver >/dev/null
# the niri config yami writes for a new user (its own parts included) is one niri accepts
cfg_home="$(mktemp -d)"
HOME="$cfg_home" XDG_CONFIG_HOME="$cfg_home/.config" XDG_STATE_HOME="$cfg_home/.local/state" XDG_DATA_HOME="$cfg_home/.local/share" yami niri connect
HOME="$cfg_home" XDG_CONFIG_HOME="$cfg_home/.config" niri validate
rm -rf "$cfg_home"
# the image's own niri settings (named workspaces, window rules, the Super bind) on top of yami's config
inc_home="$(mktemp -d)"
inc_env=(HOME="$inc_home" XDG_CONFIG_HOME="$inc_home/.config" XDG_STATE_HOME="$inc_home/.local/state" XDG_DATA_HOME="$inc_home/.local/share")
env "${inc_env[@]}" bash /usr/share/bootc/user-setup.hooks.d/14-yami-niri-include.sh
grep -qF 'include optional=true "/usr/share/yami-bootc/niri.kdl"' "$inc_home/.config/niri/config.kdl"
env "${inc_env[@]}" niri validate
rm -rf "$inc_home"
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

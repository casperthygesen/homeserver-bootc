# homeserver-yami

`homeserver-yami.containerfile` builds `homeserver-yami-bootc`: the [homeserver-gui](../homeserver-gui/README.md) image
with niri, greetd and the [yami](https://github.com/Trendorin/yami) desktop shell (a pixel-art shell for Wayland) instead of KDE
Plasma and SDDM. Back to the [main README](../../README.md).

> **Private image**, for the same reason as the home server: it takes the same build secrets (age key, registry and
> pinggy tokens). See [homeserver](../homeserver/README.md#what-is-in-it).

## Overview

```mermaid
flowchart TD
    GUI["homeserver-gui parts<br/>(system files, Zed, trivy-scanner,<br/>harper-pad, yaml-schema-router, Plymouth, dracut)"] --> IMG
    HS["homeserver image<br/>(files, tools, secrets, services)"] --> IMG
    BASE["fedora-bootc"] --> IMG
    subgraph IMG["homeserver-yami image (PRIVATE: same baked secrets)"]
        NIRI["niri + xwayland-satellite<br/>(Fedora packages)"]
        YAMI["yami release binaries<br/>(signature checked, staged into /usr)"]
        GREETD["greetd -> tuigreet -> niri-session"]
        APPS["zen-browser, ghostty, virt-manager,<br/>PipeWire, NetworkManager, TLP"]
    end
    REL[("github.com/Trendorin/yami<br/>release + signed SHA256SUMS")] --> YAMI
    TIMER["bootc-fetch-apply-updates.timer<br/>daily 00:30"] --> UPG["bootc upgrade<br/>(no reboot)"]
    IMG --> UPG
```

## How it differs from homeserver-gui

- **Files and packages:** the system files of `homeserver`, `homeserver-gui` and `homeserver-yami` are copied in that order, so the yami tree wins. The package lists are `system_files/homeserver-yami/usr/local/share/yami-bootc/packages-added` and `packages-removed`: the GUI list without KDE, with niri, greetd and what the shell runs. Optional yami extras (DDC/CI brightness, night light, OCR, sshfs, phone integration, camera access) are left out; add them to the list when needed.
- **Build scripts:** `build_files/yami/` reuses the desktop-independent steps of `build_files/gui/` and replaces the KDE-only one (KGlance). A change in `build_files/gui/` therefore rebuilds both GUI images.

## yami

`build_files/yami/10-yami.sh` installs the release in `YAMI_VERSION` (Renovate bumps it) the way a distribution package does ([upstream packaging notes](https://github.com/Trendorin/yami/blob/main/docs/PACKAGING.md)).

- **Verified:** the checksum list is checked against `build_files/yami/allowed_signers` (the release key), then the archive against the list. A missing signature or checksum fails the build. A new release key shows up as a change to that file in a pull request.
- **Updates come with the image.** `--managed` turns off yami's own updater, and `updateCheck` is off in the declared settings.
- **Login screen:** greetd runs tuigreet (`etc/greetd/config.toml`). yami's own greeter, yami-greet, is not installed: it runs its own niri, which needs a GPU with a GL allocator and has no text fallback, so it does not work on the QEMU test VM. See `usr/lib/tmpfiles.d/tuigreet.conf` for the SELinux reason behind the state directory.
- **SELinux labels under `/var`:** `usr/lib/tmpfiles.d/selinux-labels.conf` (shared by all images) and the GUI images' `alsa-state.conf` fix directories that the image build leaves as `var_t`, which their daemons may not write.
- **Camera:** the laptop camera (Intel IPU6) works through libcamera and PipeWire, not the raw V4L2 nodes. `opt/zen/defaults/pref/camera.js` lets Zen use PipeWire cameras.
- **Teams:** `build_files/yami/13-teams-for-linux.sh` unpacks the release tarball instead of the RPM, which the image build's layer splitter (chunkah) cannot read.
- **niri is Fedora's.** yami's patched build, [yami-niri](https://github.com/Trendorin/yami-niri), is not used: it is compiled with `target-cpu=native`, which does not belong in an image built on a CI runner. Without it there is no tearing for games, no realtime compositor thread and no stream curtain; everything else works on stock niri.
- **Declared settings:** `usr/share/yami-bootc/settings.json` and `files.json` are applied to `~/.config/yami/` at every boot by the user-setup hook `13-yami-settings.sh`, so a declared key follows the image and a local change to it does not last. Every other key stays the user's. The hook also sets the desk-mode state file `~/.local/state/yami/stacking`, because a leftover `1` there floats every new window.
- **Keep awake:** the launcher entries "Keep awake: on/off" start and stop `yami-bootc-keep-awake.service`, which blocks idle lock, screen-off and suspend for meetings and presentations (`usr/libexec/yami-bootc/keep-awake`).
- **niri config:** the dotfile `usr/share/dotfiles/.config/niri/config.kdl` includes yami's part, then `usr/share/yami-bootc/niri.kdl`.
- **Launcher entries:** the other `usr/share/applications/yami-bootc-*.desktop` files add OS upgrade/status and screenshot entries to yami's launcher.
- **Update notice:** `yami-bootc-update-notice.timer` runs `usr/libexec/yami-bootc/notify-staged-update`, which reads `ostree admin status` (instant and no root, unlike `bootc status`) and notifies once per staged or pending deployment and login.
- **Power profiles:** TLP (`tlp-pd`) replaces power-profiles-daemon, as in the GUI image.

## Keeping local changes in git

The image owns what it declares; anything else on a machine is not in git.

| What | Where it is declared | After a local change |
|---|---|---|
| yami settings | `system_files/homeserver-yami/usr/share/yami-bootc/settings.json` | A declared key is re-applied at every boot, so a local change to it does not last. A key that is not declared stays on that machine only. |
| niri workspaces, window rules, binds | `system_files/homeserver-yami/usr/share/yami-bootc/niri.kdl` | `~/.config/niri/config.kdl` is overwritten at boot. |
| Zed settings | `system_files/homeserver-yami/usr/share/dotfiles/.config/zed/settings.json` | `~/.config/zed/settings.json` is overwritten at boot. |
| System keymap, console font | `etc/X11/xorg.conf.d/00-keyboard.conf`, `build_files/yami/21-systemd.sh` | Image only. |

To move a local change into git:

1. List what differs from yami's defaults: `yami-shell config list | grep '^\*'`. Compare it with `settings.json`.
2. Copy new or changed keys into `settings.json` (key to JSON value, as `yami-shell config get KEY` prints it). Put niri rules and binds in `niri.kdl`, with app ids from `niri msg windows`.
3. Open a pull request, merge it, then `bootc upgrade` and reboot.

## CI and tests

Build and E2E runners are chosen in `.github/workflows/build-bootc-image.yaml` and `e2e-test.yaml` (`USE_VM_RUNNER=false` keeps jobs off the runner VM). A pull request builds this image when it touches the yami paths or has the `yami` label.
Local builds work as in [homeserver](../homeserver/README.md#local-build-test) with `-f homeserver-yami.containerfile`.

`tests/homeserver-yami/system-test.sh` runs the GUI image's checks and adds the yami ones; presence of packages and files is not tested, because the build fails without them. `user-test.sh` is the GUI image's. They run in QEMU when a pull request has the `e2e-homeserver-yami` label.

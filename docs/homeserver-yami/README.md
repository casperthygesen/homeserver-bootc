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
    BASE["fedora-bootc:45"] --> IMG
    subgraph IMG["homeserver-yami image (PRIVATE: same baked secrets)"]
        NIRI["niri + xwayland-satellite<br/>(Fedora packages)"]
        YAMI["yami release binaries<br/>shell, files, view, play, shot<br/>(signature checked, staged into /usr)"]
        GREETD["greetd -> tuigreet -> niri-session"]
        APPS["zen-browser, ghostty, virt-manager,<br/>PipeWire, NetworkManager, TLP"]
    end
    REL[("github.com/Trendorin/yami<br/>release + signed SHA256SUMS")] --> YAMI
    TIMER["bootc-fetch-apply-updates.timer<br/>daily 00:30"] --> UPG["bootc upgrade<br/>(no reboot)"]
    IMG --> UPG
```

## How it differs from homeserver-gui

- **Containerfile:** the same `core` and `final` stages. The system files of `homeserver`, `homeserver-gui` and `homeserver-yami` are copied in
  that order, so the yami tree wins. The Terra repository and luciole are not used, and neither is the KDE portal configuration.
- **Packages:** `system_files/homeserver-yami/usr/local/share/yami-bootc/packages-added` and `packages-removed`. It is the GUI list without KDE
  (no Plasma, SDDM, KDE apps, kwallet or plasma-nm) and with niri, greetd with tuigreet, the commands the shell runs (grim, wl-clipboard, cliphist, playerctl,
  brightnessctl, pactl and parec from pulseaudio-utils), mpv-libs for yami-play, the gvfs backends and bsdtar for yami-files, and ghostty. Optional extras (DDC/CI brightness, night light, OCR and QR codes,
  video thumbnails, sshfs, phone integration (yami-connect, Android and iPhone file transfer) and camera access) are left out; add them to the list when needed. Fonts, codecs, virtualization, network and hardware packages are the same as in the GUI image.
- **Build scripts:** `build_files/yami/` runs the desktop-independent steps of `build_files/gui/` (keymap, system files, Zed, trivy-scanner,
  harper-pad, yaml-schema-router, services, initramfs) and replaces the KDE-only one (KGlance). It then installs yami (`10-yami.sh`) and enables greetd.
  A change in `build_files/gui/` therefore rebuilds both GUI images.
- **Hostname:** `yami-homeserver`. The default file manager is yami-files.

## yami

`build_files/yami/10-yami.sh` downloads the release archive of the version in `YAMI_VERSION` (Renovate bumps it) and runs the archive's `stage.sh --prefix /usr --managed`,
the same step a distribution package does ([upstream packaging notes](https://github.com/Trendorin/yami/blob/main/docs/PACKAGING.md)).

- **Verified:** the checksum list is checked against `build_files/yami/allowed_signers` (the release key, namespace `yami-release`), then the archive against the list.
  Any missing signature or checksum fails the build. A new release key shows up as a change to that file in a pull request.
- **Updates come with the image.** `--managed` turns off yami's own updater, so `yami update` and the settings page only report that the package manager owns it.
- **Login screen:** greetd runs `tuigreet --cmd niri-session` as the `greetd` user (`etc/greetd/config.toml`); `usr/lib/tmpfiles.d/tuigreet.conf`
  keeps the last user and session in `/var/lib/greetd`, which greetd's SELinux policy lets the greeter write, and links tuigreet's hardcoded `/var/cache/tuigreet` to it (that path has no SELinux rule, so it is `var_t` and the write fails silently). yami's own graphical greeter, yami-greet, is not installed (the build stages every
  other program with `stage.sh --only`): it runs its own niri, which needs a GPU with a GL allocator, and it has no text fallback while that niri runs without a monitor.
  A text greeter shows up on any display, including the QEMU test VM. yami's login-screen settings do not apply.
- **SELinux labels under `/var`:** the image build leaves some `/var` directories as `var_t`, which the daemon that owns them may not write. `usr/lib/tmpfiles.d/selinux-labels.conf` (shared by all images) restores the policy label on `/var/cache/libvirt` and `/var/cache/bpf`; the GUI images' `alsa-state.conf` creates `/var/lib/alsa`, which `alsa_t` cannot create inside `/var/lib`.
- **Camera:** the laptop camera (Intel IPU6) works through libcamera and PipeWire; the raw `ipu6` V4L2 nodes do not. `opt/zen/defaults/pref/camera.js` sets `media.webrtc.camera.allow-pipewire` to `true` as a default, so Zen lists the libcamera cameras. The two sensors are `ov01a10` (colour) and `ov01a1b` (raw, probably infrared).
- **Teams:** Teams for Linux (an Electron wrapper of the Teams web client, GPL-3.0) is unpacked from the project's release tarball into `/opt` by `build_files/yami/13-teams-for-linux.sh` (the RPM lacks the `SIZE` tag that the image build's layer splitter reads); its libraries are in `packages-added` and its launcher entry is `usr/share/applications/teams-for-linux.desktop`. Renovate bumps the version. The release is not signed, so the build checks the tarball against the SHA-256 that GitHub records for the asset. It runs natively on Wayland and shares the screen through the PipeWire portal.
- **niri is Fedora's** (26.04 or newer, checked at build time). yami's own patched build, [yami-niri](https://github.com/Trendorin/yami-niri), is not in the
  image: it is compiled with `target-cpu=native`, which does not belong in an image built on a CI runner. Without it there is no tearing for games, no realtime compositor thread and
  no stream curtain; everything else works on stock niri.
- **Declared settings:** `/usr/share/yami-bootc/settings.json` lists yami settings (key to JSON value, keys as in `yami-shell config list`). The user-setup hook `13-yami-settings.sh` applies them to `~/.config/yami/shell.json` at every boot with `yami-shell config set`, so a declared key follows the image and a change to it in yami's settings does not last. Every other key stays the user's. The system keymap (`/etc/X11/xorg.conf.d/00-keyboard.conf`, `/etc/vconsole.conf`) is declared in the image the same way. yami's own update check is off (`updateCheck`): the image ships the yami version, and Renovate bumps it. The desk-mode state file `~/.local/state/yami/stacking` is set from the declared `stacking` as well, because yami uses the setting or that file, and a leftover `1` there floats every new window.
- **Keep awake:** the launcher entries "Keep awake: on" and "Keep awake: off" start and stop the user service `yami-bootc-keep-awake.service`. While it runs, it holds niri's `org.freedesktop.ScreenSaver` inhibit (niri then withholds the idle notifications that yami's lock and screen-off timers use) and a logind inhibitor against sleep and lid-close suspend, for meetings and presentations. Stopping it, or ending the desktop session, releases both.
- **Image-owned niri settings:** `/usr/share/yami-bootc/niri.kdl` (named workspaces `web`, `term`, `code`, `meet` with window rules for Zen, ghostty, Zed and Teams for Linux; two ghostty windows start with the session and sit side by side on `term`, Zed starts on `code` and Teams for Linux on `meet`). niri's config itself is a dotfile, `usr/share/dotfiles/.config/niri/config.kdl`: it includes yami's part (`~/.config/yami/niri/yami.kdl`), then `niri.kdl`, which wins over yami's look. The dotfiles sync copies it over `~/.config/niri/config.kdl` at every boot, so a line written there does not last; edit the file in the image instead. yami leaves a config that already includes its `yami.kdl` alone.
- **Zed settings:** `usr/share/dotfiles/.config/zed/settings.json` declares Zed's settings, including `restore_on_startup: empty_tab` so the Zed that starts with the session opens no project. The dotfiles sync copies it over `~/.config/zed/settings.json` at every boot, so a change made in Zed lasts only until then; edit the file in the image instead.
- **Launcher entries:** "OS upgrade (bootc)" and "OS status (bootc)" (`/usr/share/applications/yami-bootc-*.desktop`) open ghostty and run `sudo bootc upgrade` or `sudo bootc status` there; "Screenshot: region / monitor / window" run `yami-shell msg screenshot`. They show up in yami's app launcher.
- **Update notice:** the user timer `yami-bootc-update-notice.timer` runs `/usr/libexec/yami-bootc/notify-staged-update` two minutes after the desktop session starts and every 30 minutes. When `ostree admin status` (instant and no root, unlike `bootc status`) shows a `(staged)` or `(pending)` deployment, it sends one notification per deployment and login: "OS update staged" for `(staged)`, and "Another OS deployment is set for the next boot" for `(pending)` (which ostree also uses after an older boot entry was picked, when no update is waiting).
- **yami-files:** `/usr/share/yami-bootc/files.json` is merged into `~/.config/yami/files.json` by the same hook as `settings.json` (today: `terminal` is ghostty).
- **First login:** yami's autostart entry starts the shell and its first-run setup, which connects it to niri's config. Settings are per user, in `~/.config/yami`.
- **Power profiles:** the image uses TLP (`tlp-pd`) and removes power-profiles-daemon, as the GUI image does.

## Keeping local changes in git

The image owns what it declares; anything else on a machine is not in git.

| What | Where it is declared | After a local change |
|---|---|---|
| yami settings | `system_files/homeserver-yami/usr/share/yami-bootc/settings.json` | A declared key is re-applied at every boot, so a local change to it does not last. A key that is not declared stays on that machine only. |
| niri workspaces, window rules, binds | `system_files/homeserver-yami/usr/share/yami-bootc/niri.kdl` | `~/.config/niri/config.kdl` is overwritten at boot. |
| System keymap, console font | `etc/X11/xorg.conf.d/00-keyboard.conf`, `build_files/yami/21-systemd.sh` | Image only. |

To move a local change into git:

1. List what differs from yami's defaults: `yami-shell config list | grep '^\*'`. Compare it with `settings.json`.
2. Copy new or changed keys into `settings.json` (key to JSON value, as `yami-shell config get KEY` prints it). Put niri rules and binds in `niri.kdl`, with app ids from `niri msg windows`.
3. Open a pull request, merge it, then `bootc upgrade` and reboot.

## CI

The build jobs use the shared `ubuntu-latest` label like homeserver-gui (the runner VM or a GitHub-hosted runner, whichever takes the job; the repository variable `USE_VM_RUNNER=false` keeps them off the VM). The E2E test runs on a GitHub-hosted runner. A pull request builds it when it touches the yami paths or has the `yami` label.
Local builds work as in [homeserver](../homeserver/README.md#local-build-test) with `-f homeserver-yami.containerfile`.

## Tests

`tests/homeserver-yami/system-test.sh` runs the GUI image's checks and adds the yami ones: greetd running, the system keymap, the declared settings reaching `shell.json` and `files.json`, `niri validate` on the config `yami niri connect` writes with the image's `niri.kdl` on top, and the staged-update notifier. Presence of packages and files is not tested; the build fails without them. `user-test.sh` is the GUI image's, and fails when the password check does. They run in QEMU when a pull request has the `e2e-homeserver-yami` label, with a screenshot of the console.

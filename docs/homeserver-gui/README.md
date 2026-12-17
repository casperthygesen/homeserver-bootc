# homeserver-gui

`homeserver-gui.containerfile` builds `homeserver-gui-bootc`: the [home server](../homeserver/README.md) plus a KDE
Plasma desktop. Back to the [main README](../../README.md).

> **Private image**, for the same reason as the home server: it takes the same build secrets (age key, registry and
> pinggy tokens). See [homeserver](../homeserver/README.md#what-is-in-it).

## Overview

```mermaid
flowchart TD
    HS["homeserver image<br/>(files, tools, secrets, services)"] --> IMG
    BASE["fedora-bootc"] --> IMG
    subgraph IMG["homeserver-gui image (PRIVATE: same baked secrets)"]
        KDE["KDE Plasma + SDDM + KDE apps<br/>PipeWire, NetworkManager Wi-Fi, TLP"]
        APPS["Apps<br/>zen-browser, ghostty, VS Code, Zed,<br/>virt-manager, trivy-scanner,<br/>harper-pad, kglance, yaml-schema-router"]
        BOOTX["Boot<br/>Plymouth, Clevis LUKS,<br/>dracut initramfs, graphical.target"]
        NOPING["pinggy.service DISABLED"]
    end
    TIMER["bootc-fetch-apply-updates.timer<br/>daily 00:30"] --> UPG["bootc upgrade<br/>(no reboot)"]
    REG[("ghcr.io")] --> UPG
    IMG --> UPG
    IMG --> FB["First user setup<br/>dotfiles"]
```

## How it differs

- **Files and packages:** `system_files/homeserver/` and `system_files/homeserver-gui/` are both copied in, the GUI tree second. The package lists are `system_files/homeserver-gui/usr/local/share/kde-bootc/packages-added` and `packages-removed`.
- **Extra software:** `build_files/gui/`. Versions use `# renovate:` comments. The kglance RPM is not PGP-signed, so it is checked against the release's `SHA256SUMS`; the other RPMs are checked with their release key.
- **KGlance** is a popup with the clock, the date and the battery on `Meta+Alt+G` (change it in System Settings, Shortcuts).
- **Zed and VS Code do not self-update.** The user-setup dotfiles sync restores the image's copy and settings on every boot, so a self-update or a change made in the editor would be undone. Updates arrive with the image, via Renovate and `bootc upgrade`. Zed is switched off by `etc/environment.d/50-zed.conf`; VS Code by its dotfile settings (`system_files/homeserver/usr/share/dotfiles/`).
- **No pinggy tunnel:** `build_files/gui/21-systemd.sh` disables `pinggy.service`.
- **Updates:** `bootc upgrade` does not reboot, because this is a client machine. The timer drop-ins are in `usr/lib/systemd/system/bootc-fetch-apply-updates.*.d/`.

## CI

Builds and E2E run on the runner VM where the workflows say so (`USE_VM_RUNNER=false` moves them to GitHub-hosted runners) because of disk size, and rechunking (chunkah) uses the same 128 layers.
Local builds work as in [homeserver](../homeserver/README.md#local-build-test) with `-f homeserver-gui.containerfile`.

## Tests

`tests/homeserver-gui/system-test.sh` and `user-test.sh`, run in QEMU when a pull request has the `e2e-homeserver-gui` label, plus
the shared `tests/diagnostics.sh`.

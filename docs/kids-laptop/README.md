# kids-laptop

`kids-laptop.containerfile` builds `kids-laptop-bootc`: a children's laptop with KDE Plasma, Scratch with LEGO WeDo 2.0
and Minecraft, made for a MacBook Pro Retina 15" from 2013 (MacBookPro10,1). It contains no secrets and shares no files
with the home server apart from the image signature setup and the RPM Fusion repository definitions. Back to the
[main README](../../README.md).

## What is in it

| Part | Why |
| --- | --- |
| Broadcom `wl` driver, built for the image's kernel | The BCM4331 Wi-Fi |
| `nouveau` (Mesa) | The GT 650M is a Kepler card, which NVIDIA's current drivers do not support |
| `mbpfan` | Spins the fans up earlier than the firmware does |
| [`scratch-link-bleak`](https://github.com/rril/scratch-link-bleak) | Stands in for Scratch Link, which does not exist for Linux |
| Kamoso, Haruna, Krita, GCompris, KTurtle | Camera, video player, drawing, educational games, first programming |
| RPM Fusion `ffmpeg` and GStreamer plugins, `libva-intel-driver` | H.264/H.265 and other codecs Fedora leaves out |
| Chromium | Scratch, with a policy that lets `scratch.mit.edu` and `turbowarp.org` reach services on this computer |
| Three-hub WeDo extension for [TurboWarp](https://turbowarp.org) | Scratch with three hubs in one project |
| [Prism Launcher](https://prismlauncher.org) (Flathub, installed at boot) | Minecraft Java Edition |

SSH is masked. It upgrades itself at night (`bootc upgrade`) and applies the upgrade at the next reboot.

## Install

1. Make the `kids-laptop-bootc` package public on GitHub, or the laptop cannot pull upgrades without a login.
2. Run the **Create VMDK image** workflow with type `iso`, image `kids-laptop-bootc` and config
   `config-interactive.toml`.
3. Write the ISO to a USB stick, hold <kbd>Option</kbd> while the Mac starts and pick the stick. In the installer,
   create your own user and make it an administrator. Do not create one for the child.
4. Log in and set the child's password: `sudo passwd asger`, or System Settings, Users.
5. Connect to Wi-Fi. Prism Launcher installs within a few minutes.

## Users

| User | What it is |
| --- | --- |
| `asger` | The child's account, created by the image. Not an administrator. Locked until its password is set |
| Yours | The administrator, created in the installer |

`asger` is logged in at startup, without a password. To log in as another user, log out; the login screen then
has `asger` preselected.

The KDE wallet is off, as an automatic login cannot unlock it. Passwords saved in Chromium are therefore not
encrypted on the disk.

## Language

The system language is Danish, with the Danish Macintosh keyboard layout. Pick Danish in the installer too, since its
choice replaces the image's default.

## Look

`asger` gets a dark theme with a teal accent and a dusk wallpaper (`/usr/share/wallpapers/kids-laptop.svg`) at his first
login. It is applied once, so he can change it.

## Graphics clock

A kernel argument sets the NVIDIA card to its highest clock level, `0f`, which the open driver does not do by itself.
This also applies on battery. To try another level until the next restart, list them and write one back:

```bash
sudo sh -c 'cat /sys/kernel/debug/dri/0000:01:00.0/pstate'
echo 0a | sudo tee /sys/kernel/debug/dri/0000:01:00.0/pstate
```

If the screen freezes during startup, pick the previous entry in the boot menu.

## Chromium

Chromium runs through XWayland (`--ozone-platform=x11` in `/etc/chromium/chromium.conf`): as a native Wayland client it
freezes at start on this Mac.

## LEGO WeDo 2.0

1. Open **Scratch (LEGO WeDo)** from the menu.
2. Add the **LEGO Education WeDo 2.0** extension.
3. Press the green button on the hub, then pick it in Scratch. Do not pair it in the Bluetooth settings.

The bridge runs only for `asger`, so WeDo works only in that account. It starts at login, and only that user's
Chromium trusts its certificate. It does not check which web page
connects to it, so any page open in a browser that trusts the certificate could drive the hub.

```bash
systemctl --user status scratch-wedo      # the bridge
journalctl --user -u scratch-wedo -f      # what it sees
wedo-hub-test                             # light up the three hubs at home and run the motor on port A
wedo-hub-test ADDRESS [ADDRESS ...]       # the same for other hubs
wedo-hub-test --list                      # list the hubs in reach
```

### Three hubs in one project

Scratch connects one hub per project. **Scratch (3 LEGO WeDo hubs)**, on the desktop and in the menu of `asger` only,
opens TurboWarp with blocks that take a hub number. It needs the internet for `turbowarp.org`; the extension itself is
served by the user service `scratch-wedo-3-hubs`, which also puts the shortcut in place at login.

1. Open the **WeDo 2.0 x3** block category.
2. Press the green button on one hub, click **connect hub 1** and pick it. Do the same for hubs 2 and 3. Their lights
   turn blue, green and red. Connect them again after reloading the page.

Motor A is the hub's port 1 and motor B its port 2. Projects that use these blocks do not run on `scratch.mit.edu`.

## Minecraft

Sign in to Prism Launcher with the Microsoft account that owns Minecraft Java Edition. Newer Minecraft versions render
with Vulkan and fall back to OpenGL on hardware without it, which is what this laptop should expect; if a version does
not start, choose an older one.

## Temperature

The CPU should not sit near 100 °C. `sensors` shows it; if it stays that high with `mbpfan` running, the fans and heat
sink need cleaning and probably new thermal paste.

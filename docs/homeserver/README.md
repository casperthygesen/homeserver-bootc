# homeserver

`homeserver.containerfile` builds `homeserver-bootc`, the home server image. Back to the [main README](../../README.md).

> **Private image.** The build bakes secrets in: the age key (`/usr/lib/sops/age/keys.txt`), the SSH key decrypted
> from sops, registry credentials and token, and the pinggy token. Keep the package private. The
> [claude-vm](../claude-vm/README.md) image is the one built without secrets.

## Overview

```mermaid
flowchart TD
    BASE["fedora-bootc:45"] --> IMG
    subgraph IMG["homeserver image (PRIVATE: baked secrets)"]
        SEC["Secrets"]
        TOOLS["Tools"]
        SVC["Services (sshd, ...)"]
        PING["pinggy.service<br/>SSH tunnel (token baked in)"]
        COSIGN["cosign policy<br/>/etc/containers/policy.json"]
    end
    IMG --> BOOT
    subgraph BOOT["First boot"]
        SYS["bootc-system-setup.service<br/>hostname, user caspertdk (UID 1010),<br/>subuid/subgid, docker/kvm/libvirt groups"]
        USR["bootc-user-setup@caspertdk<br/>dotfiles, oh-my-bash, Zed"]
        SYS --> USR
    end
    PINGGY["Pinggy"] <--> PING
    ME["You (ssh -J via pinggy)"] --> PINGGY
    ME -->|LAN SSH| SVC
```

## What is in it

- **Packages:** `system_files/homeserver/usr/local/share/bootc/packages-added` and `packages-removed`.
- **Static tools:** `build_files/core/09-utilities.sh` (versions pinned with `# renovate:` comments). Docker CE comes
  from `10-server-docker-ce.sh`.
- **Services:** `system_files/homeserver/etc/systemd/system/` (`pinggy.service`, `libvirt-workaround.service`,
  `swtpm-label-workaround.service`).

## First boot

`bootc-system-setup.service` runs the hooks in `/usr/share/bootc/system-setup.hooks.d/`, then
`bootc-user-setup@caspertdk.service` runs `user-setup.hooks.d/`. The initial password is set by
`10-initial-password.sh`, so change it. Some hooks keep a version variable (for example `ROOTLESS_SETUP_VER`); bump it
to make that hook run again.

## Remote access

```sh
# ~/.ssh/config
Host portableinfo.pinggy
  HostName portableinfo.a.pinggy.link
  User casperthygesen
  Port 21412
  SetEnv TERM=xterm-256color
```

```sh
ssh -J portableinfo.pinggy cthtrifork@192.168.1.136
```

Password login works only from private LAN addresses (`Match Address` in `sshd_config.d/01-local.conf`). Through
Pinggy, sshd sees loopback, so the first hop needs an SSH key. The `-J` second hop starts from the server's own LAN
address, so it can use a password.

### Ghostty

With Ghostty 1.4+, `ghostty +ssh` installs its terminfo on the host on first connect and forwards `COLORTERM`,
`TERM_PROGRAM` and `TERM_PROGRAM_VERSION` (accepted in `sshd_config.d/01-local.conf`). The GUI image's dotfiles already
enable it; don't alias `ssh` to it on the headless image, which has no `ghostty` binary. `SetEnv TERM=xterm-256color`
in `~/.ssh/config` overrides the terminfo, so keep it only for clients without `xterm-ghostty`.

## Update button

The image has no poller. talos-gitops attaches one (`k8s/virtualmachines/vm-upgrade-poll/`) to the KubeVirt VM, and
cloud-init installs it as `vm-upgrade-poll.timer` on every boot. A click starts `bootc-fetch-apply-updates.service`,
which already runs every 10 minutes (`bootc-fetch-apply-updates.timer.d/updates.conf`), so the button only brings the
next upgrade forward; it reboots only if a new image exists. Check with `journalctl -u vm-upgrade-poll`.

## Secrets (sops + age)

Users get their own copy of the age key at `~/sops/age/keys.txt` (`SOPS_AGE_KEY_FILE` and `AGE_PUB` come from
`/etc/profile.d/91-age-sops.sh`).

```sh
sops --encrypt --age "$AGE_PUB" plain > encrypted.sops
sops -d encrypted.sops > plain
```

## Local build test

The build needs the same secrets CI passes (registry, pinggy, creds, age key). Swap the containerfile to build the
other image.

```sh
echo "" > /tmp/PINGGY_TOKEN
echo "${GITHUB_TOKEN}" > /tmp/REGISTRY_TOKEN
cp "${HOME}/.docker/config.json" /tmp/creds
echo "${SOPS_AGE_KEY}" > /tmp/AGE_KEY
mkdir -p /tmp/runner/.cache/dnf /tmp/runner/.cache/tmp

podman build \
  --network=slirp4netns:enable_ipv6=false \
  -f homeserver.containerfile \
  --build-arg REGISTRY_USERNAME="caspertdk" \
  --build-arg REGISTRY_URL=ghcr.io \
  --build-arg PINGGY_HOST="test.com" \
  --build-arg REPOSITORY="https://github.com/casperthygesen/homeserver-bootc" \
  --secret id=registry_token,src=/tmp/REGISTRY_TOKEN \
  --secret id=pinggy_token,src=/tmp/PINGGY_TOKEN \
  --secret id=creds,src=/tmp/creds \
  --secret id=agekey,src=/tmp/AGE_KEY \
  -v /tmp/runner/.cache/dnf:/var/cache/libdnf5:z \
  -v /tmp/runner/.cache/tmp:/runner/cache:z
```

## Tests

`tests/homeserver/system-test.sh` and `user-test.sh` run in QEMU when a pull request has the `e2e-homeserver` label.
Adding the label tests the image already built; it does not rebuild anything.

## Run it on KubeVirt

`publish-homeserver-containerdisk.yaml` (manual dispatch, input `tag`) builds a KubeVirt containerDisk from
`config-homeserver.toml`. The disk holds the baked-in secrets, so keep that package private.
[talos-gitops](https://github.com/casperthygesen/talos-gitops) imports it once into a PVC with CDI; after that the VM
updates itself with `bootc upgrade`.

### Per-deployment config with cloud-init (optional)

cloud-init runs `write_files`, `bootcmd` and `runcmd` from a NoCloud disk, so what differs between installs (extra
disks and their mounts, for example) comes from the deployment instead of the image. Without a `cidata` or `config-2`
disk it stays off. Users, SSH keys, hostname and network stay with the image. In KubeVirt, point
`cloudInitNoCloud.secretRef.name` at a Secret whose `userdata` key holds the `#cloud-config`. The reasons for the
choices are in `system_files/homeserver/etc/cloud/cloud.cfg.d/90-homeserver.cfg`. Same mechanism as the
[claude-vm](../claude-vm/README.md#seeding-with-cloud-init-optional) image.

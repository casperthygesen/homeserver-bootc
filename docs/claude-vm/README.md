# claude-vm

Back to the [main README](../../README.md).

`claude-vm.containerfile` builds `claude-vm-bootc`: a minimal VM that runs
[`claude remote-control`](https://code.claude.com/docs/en/remote-control) as an unprivileged user, so you can drive it from
claude.ai/code or the Claude app. Layout mirrors the home server: `system_files/claude-vm/`, numbered `/etc/tmpfiles.d/`
files and `tests/claude-vm/`.

## Key files

- [Managed settings](../../system_files/claude-vm/etc/claude-code/managed-settings.json): root-owned policy shipped to `/etc/claude-code/`
- [Egress allowlist](../../system_files/claude-vm/usr/share/claude-vm/egress/iron-proxy.yaml): the one list of hosts the agent users may reach
- [AGENTS.md](../../system_files/claude-vm/etc/claude-code/AGENTS.md): guidelines and installed tools for the agent

## Overview

```mermaid
flowchart TB
    YOU["You<br/>claude.ai / app"]
    ANTH["claude.ai"]
    GH["GitHub"]

    subgraph VM["Claude VM"]
        direction TB

        subgraph AGENT["AGENT USER"]
            direction LR
            RC["claude remote-control"]
            SB["Bash sandbox"]
            GIT["git + gh"]
            WRAP["podman wrapper"]
        end

        subgraph CONT["PODMAN USER (separate UID, one per agent)"]
            direction LR
            POD["Rootless podman<br/>API + containers"]
            WS["~/workspace<br/>shared by ACL"]
        end

        subgraph ROOT["ROOT-OWNED"]
            direction LR
            TOK["GitHub App key<br/>+ token refresher"]
            GW["Egress gateway<br/>nftables + dnsmasq + iron-proxy<br/>(allowlist, token swap)"]
            CFG["Managed policy<br/>allowlist, read-only /usr,<br/>updates, SSH"]
        end
    end

    RC --> SB
    RC --> GIT
    RC --> WRAP
    WRAP -->|"unix socket"| POD
    POD --- WS
    TOK -->|"1h token"| GIT

    AGENT ==> GW
    CONT ==> GW
    GW <--> ANTH
    GW --> GH
    ANTH <--> YOU

    linkStyle default stroke:#888,stroke-width:2px
    classDef agent fill:#d8f5d8,stroke:#2e7d32,color:#000
    classDef cont fill:#fff3cd,stroke:#b8860b,color:#000
    classDef locked fill:#fadbd8,stroke:#c0392b,color:#000
    classDef ext fill:#eef,stroke:#667,color:#000
    class RC,SB,GIT,WRAP agent
    class POD,WS cont
    class TOK,GW,CFG locked
    class YOU,ANTH,GH ext
    style AGENT fill:#f2fbf2,stroke:#2e7d32,color:#000
    style CONT fill:#fffaea,stroke:#b8860b,color:#000
    style ROOT fill:#fdf0ee,stroke:#c0392b,color:#000
```

The same VM by behaviour: what the agent can and cannot do, and what is accepted exposure:

```mermaid
flowchart LR
    AG(("AGENT"))

    subgraph CAN["CAN DO"]
        direction TB
        C1["Write ~/workspace and its caches"]
        C2["Clone, push and open PRs<br/>(1h token)"]
        C3["Run containers<br/>(they see only what is mounted)"]
        C4["Reach allowlisted hosts"]
    end

    subgraph CANT["CANNOT DO (kernel or root enforces it)"]
        direction TB
        N1["Read the App key"]
        N2["Mount ~/.claude, ~/.ssh or the token<br/>in a container, with any flag"]
        N3["Run /usr/bin/podman directly"]
        N4["Reach any other host"]
        N5["Change policy, /usr or the allowlist"]
        N6["Touch the other agent's files"]
    end

    subgraph SOFT["ACCEPTED EXPOSURE (not a hard limit)"]
        direction TB
        S1["Bash sandbox is a guardrail<br/>(unix sockets allowed, so it can be sidestepped)"]
        S2["Allowed hosts can leak data"]
        S3["Code the agent runs is untrusted:<br/>downloads, repos, container output"]
    end

    AG --> CAN
    AG -.-x CANT
    AG -.-> SOFT

    linkStyle default stroke:#888,stroke-width:2px
    classDef ok fill:#d8f5d8,stroke:#2e7d32,color:#000
    classDef no fill:#fadbd8,stroke:#c0392b,color:#000
    classDef soft fill:#fff3cd,stroke:#b8860b,color:#000
    class C1,C2,C3,C4 ok
    class N1,N2,N3,N4,N5,N6 no
    class S1,S2,S3 soft
    style CAN fill:#f2fbf2,stroke:#2e7d32,color:#000
    style CANT fill:#fdf0ee,stroke:#c0392b,color:#000
    style SOFT fill:#fffaea,stroke:#b8860b,color:#000
    style AG fill:#eef,stroke:#667,color:#000
```

- **No secrets in the image.** GitHub App keys and Claude logins are seeded by hand on the VM. SSH host keys are generated at first boot.
- **Agent users.** `claude` (service `claude-remote-control`) and the opt-in `claude-rc-personal`
  (`claude-remote-control-rc-personal`) each have their own home, claude.ai login, podman storage, GitHub App and token. Nothing is
  shared between them except the egress gateway. Each service has memory/CPU caps as a percent of VM RAM (see the unit files), so size
  the VM for the sum; override with a drop-in in `/etc/systemd/system/<service>.d/`.
- **SSH:** key-only for `caspertdk` (sudo). The agents have no sudo but can read the system journal (`sysusers.d/claude.conf`).
- **Updates:** `claude-vm-upgrade-check.timer` stages new images (no reboot); `bootc-fetch-apply-updates.timer` applies them at 03:00
  and reboots, which ends running sessions. Drop `--apply` in `bootc-fetch-apply-updates.service.d/override.conf` to only stage.
  The "Update VMs" button poller is attached by talos-gitops, see [the home server doc](../homeserver/README.md); check with
  `journalctl -u vm-upgrade-poll`.
- **Versions** are pinned by `ARG ... # renovate:` lines in the containerfile, in `build_files/claude-vm-utilities.sh` and in
  `build_files/claude-vm/mise.toml`; Renovate bumps them.

## First-boot setup (once per VM, per agent user)

```sh
ssh caspertdk@<vm>

# 1. Seed that user's GitHub App (see "GitHub access"). The key is read from a file or stdin, never an argument.
sudo claude-vm-seed-github-app claude <app-id> <installation-id> ./app-private-key.pem

# 2. Create the commit-signing key and print its public key (see "Signed commits"; `claude` only)
sudo claude-vm-signing-key

# 3. Sign in as the agent user. Remote Control needs a claude.ai login (API keys are not supported).
sudo -iu claude
cd ~/workspace && claude          # /login, trust the folder, then exit
claude remote-control             # answer 'y' to "Enable Remote Control?", then Ctrl-C
exit

# 4. Start the service (enabled, but idle until steps 1 and 3 are done)
sudo systemctl restart claude-remote-control
journalctl -u claude-remote-control -f     # shows the session URL
```

For `claude-rc-personal`, repeat steps 1 and 3 with that user, then `sudo systemctl enable --now claude-remote-control-rc-personal`.
Its `~/.gitconfig` turns commit signing off; set your own `user.name`/`user.email` (and a signing key) there.

Rotate an App key by re-running step 1. Claude logins live in `~/.claude/` and survive upgrades.

## GitHub access

Each agent user acts as its own GitHub App (a bot), so repositories and permissions can differ per user. The App's private key lives
only in `/etc/claude-vm/github-app/<user>/` (root, 0600); `claude-vm-github-token@<user>.timer` turns it into a short-lived
installation token for the egress gateway. **The agent never holds the token**: `gh` and git send the placeholder `proxy-gh-token`
and the gateway swaps the real one in ([Egress gateway](#egress-gateway)). The agent can still do everything the App allows, so
narrow its permissions and repositories.

Create an App per user:

1. GitHub > Settings > Developer settings > GitHub Apps > New. Repository permissions: **Contents** and **Pull requests**
   read/write, **Metadata** read; add **Actions** read to read workflow runs. Leave the rest off (without **Workflows** it
   cannot change `.github/workflows/`). Untick "Webhook active". Never make it a bypass actor in a ruleset.
2. Generate a private key, install the App only on the repositories that user should touch, and note the **App ID** and
   the **installation ID** (the number at the end of `https://github.com/settings/installations/<id>`).
3. `sudo claude-vm-seed-github-app <user> <app-id> <installation-id> ./key.pem`, then delete the `.pem`.

Check with `journalctl -u claude-vm-github-token@<user>` and `sudo -u <user> gh api /installation/repositories`.

## Signed commits

`/etc/gitconfig` signs every commit and tag of `claude` with an SSH key made on the VM by `sudo claude-vm-signing-key`
(`--rotate` replaces it). It has no passphrase, and until it exists commits fail rather than going out unsigned. GitHub shows
"Verified" only if the commit email is verified on the account holding the key.

1. Add the key printed by `claude-vm-signing-key` to your GitHub account as a **Signing Key** (Settings > SSH and GPG keys).
2. Set a commit email verified on your account (your `<id>+<username>@users.noreply.github.com` address works). `claude`
   cannot edit `~/.gitconfig`, so as `caspertdk`, from a directory `claude` can read:

   ```sh
   cd /var/home/claude && sudo -u claude git config --file /var/home/claude/.gitconfig user.email "<your-verified-email>"
   sudo claude-vm-signing-key    # refreshes ~/.ssh/allowed_signers
   ```

If GitHub shows "Unverified" with reason `unknown_key` although the key is on your account, the commit email resolves to
a different account: the number in the noreply address is the account id, and the username part is ignored (get it with
`gh api users/<username> --jq .id`). GitHub does not re-check commits that were already pushed.

Commits are attributed to you and the key signs as you, so if it leaks, delete it on GitHub and run `--rotate`.

## SSH over a free Pinggy tunnel (opt-in)

`claude-pinggy.service` opens an account-less [Pinggy](https://pinggy.io/docs/run_tunnel_on_startup/linux/) TCP tunnel to
sshd, so you can log in without knowing the VM's IP. It ships disabled: `sudo systemctl enable --now claude-pinggy`.

```sh
claude-vm-ssh-address        # on the VM; or ask Claude, or type /ssh-address
```

The address changes whenever the tunnel restarts. The sshd is then on the internet: password login is off and only the keys in
`authorized_keys.pub` work, but disable it when unused (`sudo systemctl disable --now claude-pinggy`).

## Haiku subagents and skills

`/usr/share/claude-vm/agents/*.md` (user-level subagents, all on Haiku, none with edit tools) and `/usr/share/claude-vm/skills/`
are symlinked into `~/.claude/` of both agent accounts by tmpfiles.d, so they follow the image on upgrade. The files describe each one.

`cluster-ops` is a thin relay: the VM has no route to the Talos cluster, so it asks a session in the `claude-k8s-helper` Remote
Control environment. It shares its name with the full agent in the talos-gitops repo; project agents beat user agents, so inside a
talos-gitops worktree the full agent loads and everywhere else this relay does.

## Security model

- **Policy:** `/etc/claude-code/managed-settings.json` has the highest precedence and `claude` cannot change it. Sessions start
  in bypass-permissions mode; the sandbox, deny rules and egress gateway are the limits. Only managed hooks run
  (`allowManagedHooksOnly`), so hooks in cloned repositories are ignored. Keep local policy changes in
  `/etc/claude-code/managed-settings.d/*.json`.
- **Bash sandbox:** required (`bubblewrap`). It limits writes to the paths in the diagram above and cannot read
  `~/.claude/.credentials.json`. `podman` and `podman-compose` are excluded because rootless podman cannot run inside it.
  It is a guardrail, not a hard boundary: the proxy filters by hostname, so broad hosts such as `github.com` can carry data out, and
  MCP servers and hooks are not covered. `allowAllUnixSockets` is on so podman and chromium work in any command shape, at the
  cost that a sandboxed command can reach the agent's own systemd/D-Bus socket and start a process outside the sandbox. UIDs do not
  help there (same user); only the egress gateway (nftables by UID) still applies.
- **A Remote Control session is a shell as the agent user.** Whoever controls your claude.ai session controls the VM. Turn on
  [Require trusted devices](https://code.claude.com/docs/en/remote-control.md#trusted-devices).
- **GitHub Apps:** install each only on the repositories its user should touch (see "GitHub access").
- **Data and terms:** the session transcript is stored on Anthropic's servers while connected. Use your own login and do
  not share it. Do not set `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`: it also disables Remote Control.

## Usage telemetry

Claude Code sends OpenTelemetry metrics to an OTLP endpoint; the settings are the `OTEL_*` entries of
[managed-settings.json](../../system_files/claude-vm/etc/claude-code/managed-settings.json), except the endpoint, which the image does
not know. `OTEL_EXPORTER_OTLP_ENDPOINT` comes from `/etc/claude-code/vm.env`, which the platform running the VM writes at every boot
with cloud-init (read by the remote-control units and by `/etc/profile.d/83-claude-vm-env.sh`). The endpoint's name must resolve
through the VM's resolver; if that resolver filters private answers for public names (DNS rebinding protection), exports fail.
There is no auth; the endpoint is meant to be LAN-only.

## Containers run as a separate UID

`podman` for the agent users is a wrapper that talks to the API of another user (`<agent>-podman`), run by
`claude-vm-podman@<agent>.service`. Containers therefore run as that UID, which the kernel keeps out of the agent's home:
`~/.claude`, `~/.ssh` and the token stay `0700`, so no mount flag can expose them. Podman is outside the Bash sandbox, so a podman
running as the agent could mount anything the agent can read.

- The agent users have no subuid range and cannot execute `/usr/bin/podman` (group `claude-podman-exec`). The socket under
  `/run/claude-vm-podman/<agent>/` is reachable only by its own agent.
- `podman-prepare` gives `<agent>-podman` an ACL on `~/workspace` only (default ACL, so what containers write stays writable for
  the agent). SELinux label separation is off for these containers (`label = false`): file permissions are the boundary.
- Files created with an explicit restrictive mode (`install -d -m 0755`, `cp -p`) shrink the ACL mask and leave `<agent>-podman`
  read-only there; `chmod g+w` fixes a path.
- Residual risk: containers can read and write whatever they mount from `~/workspace`, and a container escape lands as
  `<agent>-podman`. Files they plant are as untrusted as any download, so mount the narrowest folder (read-only if possible) and
  use trusted images.

## Egress gateway

Everything the agent users start, including rootless podman containers, is confined by UID in the kernel to one proxy that enforces a
single allowlist, independent of the sandbox. The config is the code: [`egress.nft`](../../system_files/claude-vm/usr/share/claude-vm/egress.nft)
and [`egress/`](../../system_files/claude-vm/usr/share/claude-vm/egress/) (`iron-proxy.yaml` holds the allowlist).

```mermaid
flowchart LR
    A["Agent<br/>claude / rc-personal"]
    C["Container<br/>podman, rootless"]

    subgraph K["nftables, by UID"]
        direction TB
        D["1 · DNS :53<br/>to dnsmasq"]
        WA["3 · :80/:443, any IP<br/>to its own proxy"]
        WC["3 · :80/:443, any IP<br/>to the containers' proxy"]
        X["everything else is refused<br/>direct IP, other ports, IPv6,<br/>another user's proxy"]
    end

    DNS["dnsmasq 127.0.0.55<br/>2 · allowlisted names only"]
    PA["iron-proxy per agent user<br/>127.0.0.2 / .3<br/>ends TLS, swaps in the token"]
    PC["iron-proxy for containers<br/>127.0.0.4<br/>TLS passed through, no token"]
    T[("GitHub token<br/>root-only")]
    I(("4 · allowlisted<br/>hosts"))

    A --> D
    C --> D
    D --> DNS
    A --> WA --> PA
    C --> WC --> PC
    T -.-> PA
    PA --> I
    PC --> I
    A -.->|refused| X
    C -.->|refused| X
```

- **Only allowlisted names resolve.** Web traffic (80/443) goes to the caller's proxy, whatever address it was sent to, and the proxy
  picks the upstream from the SNI or Host and refuses names off the allowlist (plain HTTP gets a 403, HTTPS a failed TLS connection). Other ports, IPv6 and another user's proxy are
  refused by nftables.
- **The agents' proxies end TLS** with a private CA (trusted system-wide and via `NODE_EXTRA_CA_CERTS`) to swap the GitHub token in. Tools
  with their own trust store fail on every host. **Containers pass TLS through** (`IRON_TLS_MODE=sni-only`), so they need no CA and
  never see a token.
- **One allowlist.** To allow a host, add it to `iron-proxy.yaml`. `managed-settings.json` sets no `sandbox.network.allowedDomains`: the
  gateway enforces the list for every process, so the sandbox only follows the permission mode. `run-remote-control` starts new
  sessions with `--permission-mode bypassPermissions` so git, `gh` and the registries work without prompts; a session started in
  another mode (client selector) gets the prompts back.
- **Blocks** show as a failed TLS connection, a 403 or "connection refused". `sudo claude-vm-egress blocked` summarises them, `claude-vm-egress allowed` lists the hosts.
- Root, `caspertdk`, `bootc upgrade`, dnf and the Pinggy tunnel are not restricted. SSH and git-over-SSH are blocked; use HTTPS remotes.
- A guardrail, not a hard boundary: an allowed host that accepts writes can carry data out.

## Operating notes

- systemd restarts the services (`Restart=always`); an unreachable VM shows as an offline session at claude.ai/code. For push
  notifications, run `/config` once in an interactive `claude` as the agent user.
- `/var` and `/etc` are not re-applied on upgrade (tmpfiles `C` never overwrites). Revoking a key in a later image does not
  reach VMs that already booted: edit `~caspertdk/.ssh/authorized_keys` there. List drift with `ostree admin config-diff`.
- Give parallel agents separate git worktrees. Cap a single container with `podman run --memory/--cpus`.

## Build a disk image

The container image is public (`ghcr.io/casperthygesen/homeserver-bootc/claude-vm-bootc:latest`), so you can build a disk from it
with [bootc-image-builder](https://github.com/osbuild/image-builder); CI does the same with `create-vmdk-image.yaml`. The image only
trusts the maintainer's SSH key, so add a login of your own in `config.toml`:

```toml
[[customizations.filesystem]]
mountpoint = "/"
minsize = "20 GiB"

[[customizations.user]]
name = "me"
key = "ssh-ed25519 AAAA... you@host"
groups = ["wheel"]
```

```sh
mkdir output
sudo podman pull ghcr.io/casperthygesen/homeserver-bootc/claude-vm-bootc:latest
sudo podman run --rm -it --privileged --pull=newer --security-opt label=type:unconfined_t \
  -v ./config.toml:/config.toml:ro -v ./output:/output \
  -v /var/lib/containers/storage:/var/lib/containers/storage \
  quay.io/centos-bootc/bootc-image-builder:latest --type qcow2 --rootfs xfs \
  ghcr.io/casperthygesen/homeserver-bootc/claude-vm-bootc:latest
```

The disk is `output/qcow2/disk.qcow2` (other `--type` values: `raw`, `vmdk`, `vhd`). Boot it, SSH in as your user, and do the
[first-boot setup](#first-boot-setup-once-per-vm-per-agent-user).

## Run it on KubeVirt

`publish-claude-vm-containerdisk.yaml` (manual dispatch, input `tag`) builds a qcow2 from `config-claude-vm.toml` and pushes it as a
KubeVirt containerDisk to `ghcr.io/casperthygesen/homeserver-bootc/claude-vm-containerdisk:<tag>`. The
[talos-gitops](https://github.com/casperthygesen/talos-gitops) cluster imports it once into a PVC with CDI; from then on the VM
updates itself with `bootc upgrade`, so the containerDisk only needs rebuilding for a new VM. The package is private until you make it
public under the repository's Packages settings.

### Seeding with cloud-init (optional)

`/etc/cloud/cloud.cfg.d/90-claude-vm.cfg` makes cloud-init run `write_files` and `runcmd` from a NoCloud disk, so the first-boot setup
can come from a Kubernetes Secret instead of SSH. Without a `cidata` disk cloud-init stays off. Users, SSH keys, hostname and network
stay with the image.

In KubeVirt, point `cloudInitNoCloud.secretRef.name` at a Secret whose `userdata` key holds, for example:

```yaml
#cloud-config
write_files:
  - path: /run/claude-vm-seed.pem
    permissions: "0600"
    content: |
      -----BEGIN RSA PRIVATE KEY-----
      ...
runcmd:
  - [claude-vm-seed-github-app, claude, "<app-id>", "<installation-id>", /run/claude-vm-seed.pem]
  - [rm, -f, /run/claude-vm-seed.pem]
```

cloud-init keeps its own copy of the user data under `/var/lib/cloud/` (root only), so the key is on disk twice; `sudo cloud-init clean`
removes it. The Claude login still needs an interactive `/login`.

## Tests

`tests/claude-vm/` runs in QEMU when a non-draft pull request has the `e2e-claude-vm` label. Not covered, because it needs a logged-in
Claude: sign-in, the Remote Control session, and the sandbox and `SessionStart` hook in a live session.

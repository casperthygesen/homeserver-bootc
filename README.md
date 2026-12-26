# homeserver-bootc

Fedora bootc images for a home server, built and published by GitHub Actions. Full bootc docs: <https://bootc-dev.github.io/bootc/>

## Images

| Containerfile | Description | Details |
| --- | --- | --- |
| `homeserver.containerfile` | Headless home server | [docs/homeserver](docs/homeserver/README.md) |
| `homeserver-gui.containerfile` | Home server with GUI | [docs/homeserver-gui](docs/homeserver-gui/README.md) |
| `homeserver-yami.containerfile` | Home server with GUI, niri and the yami shell instead of KDE Plasma | [docs/homeserver-yami](docs/homeserver-yami/README.md) |
| `kids-laptop.containerfile` | Children's laptop: KDE Plasma, Scratch with LEGO WeDo 2.0, Minecraft | [docs/kids-laptop](docs/kids-laptop/README.md) |
| `claude-vm.containerfile` | VM that runs Claude Code Remote Control | [docs/claude-vm](docs/claude-vm/README.md) |

The first three bake secrets into the image and must stay private. `kids-laptop` and `claude-vm` are built without any.

To build a `claude-vm` disk image yourself, see [docs/claude-vm](docs/claude-vm/README.md#build-a-disk-image).

## Layout

- `build_files/`: build scripts
- `system_files/`: files copied into the images
- `tests/`: image verification scripts, one folder per image
- `docs/`: per-image documentation (not in `system_files/`, which is copied into the images); [docs/signing.md](docs/signing.md) covers image signing
- `.github/workflows/`: build, lint, cleanup and Renovate pipelines

## Commit and PR titles

Titles follow [Conventional Commits](https://www.conventionalcommits.org/) (`type(scope)!: summary`); the `pr-title` workflow checks the PR title and lists the allowed types. Squash merges use it as the commit subject, which the changelog of each image release then lists.

## Filesystem notes

- `/usr` is read-only and managed by the image; prefer it for config.
- `/etc` is editable. Locally modified files drift and stop receiving updates. List them with `ostree admin config-diff`, and revert one by copying it from `/usr/etc`.
- `/var` is only populated on first boot.

See also: [Using toolbox to inspect bootc containers](https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_image_mode_for_rhel_to_build_deploy_and_manage_operating_systems/managing-rhel-bootc-images#using-toolbx-to-inspect-bootc-containers_managing-rhel-bootc-images)

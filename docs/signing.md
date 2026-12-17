# Image signing

The OS images (`homeserver-bootc`, `homeserver-gui-bootc`, `homeserver-yami-bootc`, `claude-vm-bootc` and the `hello` test image under `ghcr.io/casperthygesen/homeserver-bootc/`) are signed with a cosign key pair when they are built on `main`. The hosts refuse an image of ours that is not
signed by it. The KubeVirt disks `homeserver-containerdisk` and `claude-vm-containerdisk` are signed the same way by their publish workflows
(`publish-*-containerdisk.yaml`, run by hand); nothing enforces the signature on them, it lets a consumer verify them. The same scheme signs the images of
[github-runner-bootc](https://github.com/casperthygesen/github-runner-bootc/blob/main/docs/signing.md); keep the two in step.

Why a key and not keyless signing: the host checks signatures with podman's `policy.json`, and its keyless (Fulcio) rule only
accepts an email identity. A GitHub Actions certificate names a workflow, not an email, so it cannot be expressed there.

## How it works

- The `push-latest` job of `build-bootc-image.yaml` (never run for a pull request) signs the pushed digest. The job fails when the key is not set, so a build never ships an image the hosts would reject.
- **Stay on cosign v3 and keep the legacy-format flags** (`--new-bundle-format=false`, `--registry-referrers-mode=legacy`): without them cosign writes a bundle that containers/image cannot read, instead of the `sha256-<digest>.sig` tag that podman and bootc read. `--tlog-upload=false` means the host needs no Rekor.
- The private key is the secret `SIGNING_SECRET` (an unencrypted key, so `COSIGN_PASSWORD` is empty).
- The signature is a tag of the package, so `cleanup-old-images.yml` excludes `sha256-*` tags: deleting one would make the hosts refuse its image.
- cosign is pinned in the workflows (`cosign-release`) and in `build_files/core/09-utilities.sh`; Renovate updates both.

## Set it up (once)

1. On a machine you trust, with cosign v3: `cosign generate-key-pair`. It writes `cosign.key` and `cosign.pub`.
2. Add the contents of `cosign.key` as the secret `SIGNING_SECRET` and delete the local copy. The workflows pass an empty
   `COSIGN_PASSWORD`, so give the key an empty password, or add the password as a secret and use it there.
3. Commit `cosign.pub` (public) to the repository root. It is the key the host policy uses.

## Check a signature

```sh
cosign verify --key cosign.pub --new-bundle-format=false --insecure-ignore-tlog=true ghcr.io/casperthygesen/homeserver-bootc/homeserver-bootc:latest
```

The build verifies each signature right after signing. `tests/verify-cosign.sh` pulls the signed `hello` image on a booted VM, which enforces the policy.

## On the hosts

Every image ships `cosign.pub`, the repository's `policy.json` (`/etc/containers/policy.json`) and
`/etc/containers/registries.d/ghcr.yaml` (so the `.sig` tags are read). The policy requires a signature from that key for
everything under `ghcr.io/casperthygesen/homeserver-bootc` and accepts every other image. `bootc upgrade`, `bootc switch` and `podman pull`
all use it, so an unsigned image of ours, including an older tag from before signing, is refused with "A signature was required, but
no signature exists".

- A host moves to the first release with this policy under its old policy; from then on it enforces it.
- A site that mirrors the images under another registry name is not covered (the policy matches our repository names): copy the
  signatures with the images and add the same entries for the mirror.

## Rotating the key

Generate a new pair, put both public keys in the policy (`keyPaths`), release, then replace the secret and release again, then drop
the old public key.

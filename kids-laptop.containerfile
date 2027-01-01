# syntax=docker/dockerfile:1.29@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# Children's laptop (2013 MacBook Pro): KDE Plasma, Scratch with LEGO WeDo 2.0, Minecraft. Contains no secrets.
FROM quay.io/fedora/fedora-bootc:45 AS base

# Repo hosts, pinned instead of the metalinks
ARG FEDORA_MIRROR=https://dl.fedoraproject.org/pub/fedora
ARG RPMFUSION_MIRROR=https://download1.rpmfusion.org
RUN mkdir -p /etc/dnf/repos.override.d && printf '%s\n' \
      '[fedora]' 'metalink=' "baseurl=${FEDORA_MIRROR}/linux/releases/\$releasever/Everything/\$basearch/os/" \
      '[updates]' 'metalink=' "baseurl=${FEDORA_MIRROR}/linux/updates/\$releasever/Everything/\$basearch/" \
      '[updates-archive]' 'enabled=0' \
      '[rpmfusion-free]' 'metalink=' "baseurl=${RPMFUSION_MIRROR}/free/fedora/releases/\$releasever/Everything/\$basearch/os/" \
      '[rpmfusion-free-updates]' 'metalink=' "baseurl=${RPMFUSION_MIRROR}/free/fedora/updates/\$releasever/\$basearch/" \
      '[rpmfusion-nonfree]' 'metalink=' "baseurl=${RPMFUSION_MIRROR}/nonfree/fedora/releases/\$releasever/Everything/\$basearch/os/" \
      '[rpmfusion-nonfree-updates]' 'metalink=' "baseurl=${RPMFUSION_MIRROR}/nonfree/fedora/updates/\$releasever/\$basearch/" \
    > /etc/dnf/repos.override.d/50-mirror.repo

# The Wi-Fi driver is compiled against kernel-devel, and the repositories only keep the newest one, so move to the
# newest kernel first and drop the base image's (a bootc image has exactly one)
RUN dnf -y upgrade kernel kernel-core kernel-modules kernel-modules-core \
    && old="$(dnf repoquery --installonly --latest-limit=-1 -q)" \
    && { [ -z "$old" ] || dnf -y remove $old; } \
    && kver="$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}')" \
    && find /usr/lib/modules -mindepth 1 -maxdepth 1 ! -name "$kver" -exec rm -rf {} +

# RPM Fusion (codecs, and Broadcom's proprietary wl driver), with the signing keys kept in this repository
FROM base AS rpmfusion
COPY system_files/homeserver-gui/etc/yum.repos.d/rpmfusion-free.repo \
     system_files/homeserver-gui/etc/yum.repos.d/rpmfusion-free-updates.repo \
     system_files/homeserver-gui/etc/yum.repos.d/rpmfusion-nonfree.repo \
     system_files/homeserver-gui/etc/yum.repos.d/rpmfusion-nonfree-updates.repo /etc/yum.repos.d/
COPY system_files/homeserver-gui/etc/pki/rpm-gpg/RPM-GPG-KEY-rpmfusion-free-fedora-45 \
     system_files/homeserver-gui/etc/pki/rpm-gpg/RPM-GPG-KEY-rpmfusion-nonfree-fedora-45 /etc/pki/rpm-gpg/

FROM rpmfusion AS wl
RUN kver="$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}')" \
    && dnf -y install --setopt=install_weak_deps=False "kernel-devel-${kver}" akmods akmod-wl \
    && { akmods --force --kernels "$kver" --kmod wl || { cat /var/cache/akmods/wl/*.log; exit 1; }; } \
    && mkdir /out && cp /var/cache/akmods/wl/kmod-wl-*.rpm /out/

# mbpfan is not packaged by Fedora
FROM base AS mbpfan
# A new version needs the new checksum of the source tarball too
ARG MBPFAN_VERSION=v2.5.0 # renovate: datasource=github-tags depName=linux-on-mac/mbpfan
ARG MBPFAN_SHA256=39abc610472958b8bfc0812072fc6fc9461bcef5bf0b9d6ece854ecea37f87c5
RUN dnf -y install --setopt=install_weak_deps=False gcc make glibc-devel \
    && curl -fsSL --retry 5 -o /tmp/mbpfan.tar.gz \
        "https://github.com/linux-on-mac/mbpfan/archive/refs/tags/${MBPFAN_VERSION}.tar.gz" \
    && echo "${MBPFAN_SHA256}  /tmp/mbpfan.tar.gz" | sha256sum -c - \
    && mkdir /tmp/mbpfan && tar -xzf /tmp/mbpfan.tar.gz -C /tmp/mbpfan --strip-components=1 \
    && make -C /tmp/mbpfan bin/mbpfan \
    && install -D /tmp/mbpfan/bin/mbpfan /out/usr/bin/mbpfan \
    && install -D -m 0644 /tmp/mbpfan/mbpfan.conf /out/etc/mbpfan.conf

FROM rpmfusion AS final

RUN { \
      echo 'VARIANT="Kids laptop bootc OS"'; \
      echo 'VARIANT_ID=com.github.caspertdk.kids-laptop'; \
    } >> /usr/lib/os-release
RUN ln -sf /usr/share/zoneinfo/Europe/Copenhagen /etc/localtime \
    && echo "KEYMAP=dk" >> /etc/vconsole.conf

COPY system_files/kids-laptop/usr/local/share/bootc/ /usr/local/share/bootc/
RUN grep -vE '^#' /usr/local/share/bootc/packages-added | xargs -r dnf -y install --setopt=install_weak_deps=False

# Codecs: Fedora ships no H.264/H.265 decoding. libva-intel-driver decodes video on the Intel chip (Ivy Bridge)
RUN dnf -y install --setopt=install_weak_deps=False --allowerasing \
      ffmpeg gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly gstreamer1-plugin-openh264 \
      mesa-va-drivers-freeworld libva-intel-driver

COPY --from=wl /out/ /tmp/wl/
RUN dnf -y install --setopt=install_weak_deps=False broadcom-wl /tmp/wl/*.rpm \
    && rm -rf /tmp/wl \
    && depmod "$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}')"

# Scratch Link replacement (no official Scratch Link exists for Linux), pinned with hashes
COPY build_files/kids-laptop/requirements.txt /tmp/requirements.txt
RUN python3 -m venv /usr/lib/scratch-wedo \
    && PIP_NO_CACHE_DIR=1 /usr/lib/scratch-wedo/bin/pip install --require-hashes -r /tmp/requirements.txt \
    && rm /tmp/requirements.txt

# Chromium freezes at start as a native Wayland client on this Mac's NVIDIA chip (nouveau). Through XWayland it does not,
# and keeps the GPU, which Scratch needs for WebGL
RUN echo 'CHROMIUM_FLAGS+=" --ozone-platform=x11"' >> /etc/chromium/chromium.conf

COPY --from=mbpfan /out/ /
COPY system_files/kids-laptop/ /

# The laptop refuses an unsigned image of ours (docs/signing.md)
COPY --chmod=0644 cosign.pub /etc/pki/cosign/cosign.pub
COPY --chmod=0644 policy.json /etc/containers/policy.json
COPY --chmod=0644 system_files/homeserver/etc/containers/registries.d/ghcr.yaml /etc/containers/registries.d/ghcr.yaml

# The base image enables sshd; mask it so that nothing, presets included, turns it back on
RUN systemctl mask sshd.service sshd.socket \
    && systemctl set-default graphical.target \
    && systemctl enable sddm.service NetworkManager.service bluetooth.service thermald.service mbpfan.service \
        scratch-wedo-hosts.service kids-flatpaks.service asger-user.service bootc-fetch-apply-updates.timer \
    && systemctl --global enable scratch-wedo.service scratch-wedo-3-hubs.service \
    && rm -f /etc/dnf/repos.override.d/50-mirror.repo /etc/yum.repos.d/rpmfusion-*.repo

# The initramfs has to match the upgraded kernel
RUN kver="$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}')" \
    && DRACUT_NO_XATTR=1 dracut -vf "/usr/lib/modules/$kver/initramfs.img" "$kver" \
    && dnf clean all

# var-tmpfiles is skipped: CI bind-mounts the runner's dnf cache at /var/cache/libdnf5
RUN bootc container lint --skip var-tmpfiles

#!/usr/bin/bash
set -euo pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

# Same services as the GUI image: graphical target, libvirt sockets, TLP, no pinggy
bash /ctx/build_files/gui/21-systemd.sh

# greetd is the login manager (Alias=display-manager.service)
systemctl enable greetd.service

# The kernel console runs at the panel's native resolution; the default 8x16 font makes the tuigreet login tiny on a laptop panel.
# vconsole.conf already holds KEYMAP=dk from the GUI scripts.
echo "FONT=ter-v32n" >> /etc/vconsole.conf
test -f /usr/lib/kbd/consolefonts/ter-v32n.psf.gz

# Notify the user when the nightly upgrade has staged an image (user timer, see yami-bootc/notify-staged-update)
systemctl --global enable yami-bootc-update-notice.timer

# nfs-utils pulls these in for Kerberos NFS, which this image does not use; gssproxy fails at every boot without a Kerberos setup
systemctl mask gssproxy.service auth-rpcgss-module.service

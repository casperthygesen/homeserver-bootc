#!/usr/bin/bash
set -euo pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

# Same services as the GUI image: graphical target, libvirt sockets, TLP, no pinggy
bash /ctx/build_files/gui/21-systemd.sh

# greetd is the login manager (Alias=display-manager.service)
systemctl enable greetd.service

#!/usr/bin/bash
set -euo pipefail

# What the GUI image installs that does not depend on the desktop: the Danish keymap, the homeserver-gui system files
# (Plymouth, dracut, the package repositories) and the editor and tools. The KDE-only step (15-kglance) and VS Code (10-gui-vscode) are left out.
# The yami system files go on top afterwards (10-yami.sh).
for s in 00-default 02-rsync 11-gui-zed-editor 12-yaml-schema-router 13-trivy-scanner 14-harper-pad; do
    bash "/ctx/build_files/gui/$s.sh"
done
# VS Code's environment snippet comes with the homeserver-gui system files
rm -f /etc/environment.d/50-vscode.conf

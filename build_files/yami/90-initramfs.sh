#!/usr/bin/bash
set -euo pipefail

# Plymouth theme and initramfs, as in the GUI image. Runs last, after every package is in.
bash /ctx/build_files/gui/90-initramfs.sh

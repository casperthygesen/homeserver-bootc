#!/usr/bin/env bash
# Prints the boot's failed units and journal warnings, repeats counted, into the e2e job log. The log is public,
# so values that follow a secret-like word are hidden.
set -uo pipefail

echo "== failed units =="
systemctl --failed --no-legend --plain

echo "== journal, priority warning and worse (count, source, message) =="
sudo journalctl -b -p warning --no-pager --no-hostname -o short |
    grep -vE ' audit(\[[0-9]+\])?: ' |
    cut -c17- |
    sed -E 's/\[[0-9]+\]:/:/; s/((token|password|passwd|secret|apikey)[=: ]+)[^ ]+/\1***/Ig' |
    sort | uniq -c | sort -rn | head -n 200

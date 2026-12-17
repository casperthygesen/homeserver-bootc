#!/usr/bin/env bash
set -eo pipefail

trap 'echo "💥 Error on line $LINENO (exit $?): last cmd: $BASH_COMMAND"' ERR

echo "== System testing =="

echo "Running as"
id

echo "Verifying status for custom installed services..."
CORE_SERVICES="pinggy.service bootc-system-setup" # todo: make dynamic
echo "--- core services ---"
for s in $CORE_SERVICES; do
    systemctl is-active --quiet "$s" || {
        echo "Service not active: $s"
        systemctl status "$s" --no-pager || true
        exit 1
    }
done
echo "✅ core services are OK"

# check if env var ENV_LOAD is loaded
if [ -z "${ENV_LOAD:-}" ]; then
    echo "ENV_LOAD is not set"
    exit 1
fi
echo "✅ ENV_LOAD is set to '$ENV_LOAD'. /etc/profile.d/* is working as intended."

echo "--- signature policy ---"
# our OS images must be signed by the key in the image (docs/signing.md); other images are not covered here
jq -e '.transports.docker["ghcr.io/casperthygesen/homeserver-bootc"][0] | .type == "sigstoreSigned" and .keyPath == "/etc/pki/cosign/cosign.pub" and .signedIdentity.type == "matchRepository"' /etc/containers/policy.json >/dev/null \
    || { echo "no signature requirement for ghcr.io/casperthygesen/homeserver-bootc in /etc/containers/policy.json"; exit 1; }
grep -q 'BEGIN PUBLIC KEY' /etc/pki/cosign/cosign.pub
grep -q 'use-sigstore-attachments: true' /etc/containers/registries.d/ghcr.yaml

echo "--- boot timing ---"
# wait for startup to finish so systemd-analyze reports final numbers; informational only, never fails the test
timeout 120 systemctl is-system-running --wait || true
systemd-analyze time || true
systemd-analyze critical-chain --no-pager || true
echo "--- 15 slowest units ---"
systemd-analyze blame --no-pager | head -15 || true
echo "--- failed units ---"
systemctl --failed --no-pager || true
# Why each unit failed. efi.automount fails in QEMU because the BIOS boot makes systemd-gpt-auto-generator mount the ESP
# at /efi; the reason it cannot start is what this shows.
for unit in $(systemctl --failed --no-legend --plain | awk '{print $1}'); do
    systemctl status "$unit" --no-pager -l || true
    sudo -n journalctl -b -u "$unit" --no-pager 2>&1 | tail -n 20 || true
done
echo "--- user-setup hook timings ---"
sudo -n journalctl -u 'bootc-user-setup@*' -o short-precise --no-pager 2>&1 | grep -E "user-setup:|Finished|Failed" | tail -20 || true

echo "--- 20 largest installed packages ---"
rpm -qa --queryformat '%{SIZE} %{NAME}\n' | sort -rn | head -20 || true

echo "== System testing finished =="

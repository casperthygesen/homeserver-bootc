# shellcheck shell=sh
# Settings the platform hosting the VM provides at boot (cloud-init writes the file): the OTLP endpoint of the metrics.
if [ -r /etc/claude-code/vm.env ]; then
    set -a
    # shellcheck disable=SC1091
    . /etc/claude-code/vm.env
    set +a
fi

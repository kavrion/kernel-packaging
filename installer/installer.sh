#!/usr/bin/env bash
set -euo pipefail

# Kavrion installer entry point in the live environment. Runs the configurator
# and, if confirmed, the installer. With X_DRY=1 it only shows the plan.
#   X_SKIP_INSTALLER=1  skips the installer (useful in dev/tests)

if [[ "${X_SKIP_INSTALLER:-0}" == "1" ]]; then
    echo "x-install: skipped"
    exit 0
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/guard.sh"
kavrion_require_live_environment || exit 1
source "$DIR/ui.sh"
source "$DIR/network.sh"

if [[ "${X_DRY:-0}" == "1" ]]; then
    JSON="${X_INSTALL_JSON:-/tmp/x-install.json}"
    [[ -f "$JSON" ]] || printf '{"disk":"/dev/sda","hostname":"kavrion","username":"x","password":"kavrion"}\n' > "$JSON"
    bash "$DIR/install.sh"
    exit 0
fi

echo "== Kavrion Installer =="
echo "Kavrion kernel: ext4 root, systemd-boot + KBI (UEFI only)"
if ! network_setup; then
    echo "installer: no network; connect Ethernet or WiFi and run xinstall again" >&2
    exit 1
fi
INSTALL_JSON="${X_INSTALL_JSON:-${X_CONFIG_OUT:-/tmp/x-install.json}}"
export X_CONFIG_OUT="$INSTALL_JSON" X_INSTALL_JSON="$INSTALL_JSON"
bash "$DIR/configurator.sh" || exit 1
bash "$DIR/install.sh"

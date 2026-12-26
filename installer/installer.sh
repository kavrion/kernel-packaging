#!/usr/bin/env bash
set -euo pipefail

# X installer entry point in the live environment. Runs the configurator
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

echo "== X Installer =="
echo "Kavrion kernel: ext4 root, systemd-boot + KBI (UEFI only)"
if ! command -v xpm >/dev/null 2>&1; then
    echo "installer: xpm is not available in the live environment" >&2
    exit 1
fi
xpm_help="$(xpm --help 2>&1 || true)"
for flag in --scriptlets --no-shell-integration --no-alpm-hooks; do
    if ! grep -q -- "$flag" <<<"$xpm_help"; then
        echo "installer: this live image lacks the native xpm backend ($flag); refusing to continue" >&2
        exit 1
    fi
done
if ! network_setup; then
    echo "installer: no network; connect Ethernet or WiFi and run xinstall again" >&2
    exit 1
fi
INSTALL_JSON="${X_INSTALL_JSON:-${X_CONFIG_OUT:-/tmp/x-install.json}}"
export X_CONFIG_OUT="$INSTALL_JSON" X_INSTALL_JSON="$INSTALL_JSON"
# Start the TUI on a clean screen so console boot logs do not remain above it.
if [[ -t 1 && "${TERM:-dumb}" != "dumb" ]]; then
    printf '\033[2J\033[H'
fi
bash "$DIR/configurator.sh" || exit 1
bash "$DIR/install.sh"

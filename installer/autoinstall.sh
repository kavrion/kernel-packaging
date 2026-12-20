#!/usr/bin/env bash
set -euo pipefail

# Unattended autoinstall. Activates only when the cmdline carries
# kavrion.auto=1 (or xauto=1) and a disk labeled cidata has x-install.json.
#   /dev/disk/by-label/cidata -> x-install.json ({"disk":"/dev/vda", ...})

dbg() {
    printf 'autoinstall: %s\n' "$*" >/dev/ttyS0 2>/dev/null ||
        printf 'autoinstall: %s\n' "$*" >/dev/console 2>/dev/null || true
}

AUTO_REQUESTED=0
if [[ "${KAVRION_AUTO:-0}" == "1" ]] || \
   grep -Eq '(^|[[:space:]])(kavrion\.auto=1|xauto=1)([[:space:]]|$)' /proc/cmdline; then
    AUTO_REQUESTED=1
fi
sanitize_cmdline() {
    sed -E 's/[[:space:]]+(archiso|img_|cow_|initrd=)[^[:space:]]*//g; s/[[:space:]]+/ /g; s/^ //; s/ $//' /proc/cmdline 2>/dev/null || true
}
dbg "cmdline: $(sanitize_cmdline)"
if [[ "$AUTO_REQUESTED" != "1" ]]; then
    dbg "no kavrion.auto=1/xauto=1; skipping"
    exit 0
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=guard.sh
source "$DIR/guard.sh"
if ! kavrion_require_live_environment; then
    dbg "refusing to run autoinstall on an installed system"
    exit 1
fi

fail_auto() {
    dbg "error: $*"
    exit 1
}

udevadm settle || true

CIMNT=/run/cidata
mkdir -p "$CIMNT"
DEV="$(blkid -L cidata 2>/dev/null || true)"
dbg "cidata dev: ${DEV:-none}"
[[ -n "$DEV" ]] || fail_auto "autoinstall requested but no cidata disk was found"
mount -o ro "$DEV" "$CIMNT" || fail_auto "could not mount cidata at $CIMNT"

if [[ -f "$CIMNT/x-install.env" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$CIMNT/x-install.env"
    set +a
fi

JSON="$CIMNT/x-install.json"
if [[ ! -f "$JSON" ]]; then
    JSON="$CIMNT/kavrion-install.json"
fi
if [[ ! -f "$JSON" ]]; then
    umount "$CIMNT" 2>/dev/null || true
    fail_auto "x-install.json missing on cidata"
fi

source "$DIR/ui.sh"
source "$DIR/network.sh"
# WiFi credentials may be supplied in the unattended JSON config.
if [[ -z "${X_WIFI_SSID:-}" ]]; then
    X_WIFI_SSID="$(sed -n 's/.*"wifi_ssid"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$JSON" | head -1)"
fi
if [[ -z "${X_WIFI_PASSWORD:-}" ]]; then
    X_WIFI_PASSWORD="$(sed -n 's/.*"wifi_password"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$JSON" | head -1)"
fi
export X_WIFI_SSID X_WIFI_PASSWORD
export X_AUTO=1
if ! network_setup; then
    umount "$CIMNT" 2>/dev/null || true
    fail_auto "network setup failed in unattended mode"
fi

dbg "unattended install from $DEV"
LOG=/tmp/kavrion-install.log
set +e
if [[ "${X_AUTO_DEBUG:-0}" == "1" ]]; then
    X_INSTALL_JSON="$JSON" bash -x "$DIR/install.sh" 2>&1 | tee "$LOG" /dev/ttyS0
else
    X_INSTALL_JSON="$JSON" bash "$DIR/install.sh" 2>&1 | tee "$LOG" /dev/ttyS0
fi
rc=${PIPESTATUS[0]}
set -e
dbg "install.sh rc=$rc"
if ! umount "$CIMNT"; then
    dbg "error: could not unmount cidata"
    (( rc == 0 )) && rc=1
fi
exit "$rc"

#!/usr/bin/env bash
set -euo pipefail

# Unattended autoinstall. Activates only when the cmdline carries
# kavrion.auto=1 (or xauto=1) and a disk labeled cidata has x-install.json.
#   /dev/disk/by-label/cidata -> x-install.json ({"disk":"/dev/vda", ...})

dbg() {
    printf 'autoinstall: %s\n' "$*" >/dev/ttyS0 2>/dev/null ||
        printf 'autoinstall: %s\n' "$*" >/dev/console 2>/dev/null || true
}

dbg "cmdline: $(cat /proc/cmdline)"
if ! grep -Eq '(^|[[:space:]])(kavrion\.auto=1|xauto=1)([[:space:]]|$)' /proc/cmdline; then
    dbg "no kavrion.auto=1/xauto=1; skipping"
    exit 0
fi

udevadm settle || true

CIMNT=/run/cidata
mkdir -p "$CIMNT"
DEV="$(blkid -L cidata 2>/dev/null || true)"
dbg "cidata dev: ${DEV:-none}"
if [[ -z "$DEV" ]]; then
    dbg "no cidata disk; skipping"
    exit 0
fi
if ! mount -o ro "$DEV" "$CIMNT"; then
    dbg "could not mount cidata at $CIMNT"
    exit 0
fi

JSON="$CIMNT/x-install.json"
if [[ ! -f "$JSON" ]]; then
    JSON="$CIMNT/kavrion-install.json"
fi
if [[ ! -f "$JSON" ]]; then
    dbg "x-install.json missing on cidata; skipping"
    umount "$CIMNT"
    exit 0
fi

if [[ -f "$CIMNT/x-install.env" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$CIMNT/x-install.env"
    set +a
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dbg "unattended install from $DEV"
export X_AUTO=1
LOG=/tmp/kavrion-install.log
set +e
X_INSTALL_JSON="$JSON" bash -x "$DIR/install.sh" 2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}
set -e
dbg "install.sh rc=$rc"
umount "$CIMNT"
exit "$rc"

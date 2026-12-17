#!/usr/bin/env bash
# Headless validation of the installer JSON/plan path and package lists.
set -euo pipefail

PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAIL=0
check() {
    local desc="$1"
    shift
    if "$@"; then
        printf 'ok - %s\n' "$desc"
    else
        printf 'FAIL - %s\n' "$desc"
        FAIL=1
    fi
}

JSON="$TMP/x-install.json"
cat > "$JSON" <<'EOF'
{"disk":"/dev/vda","mode":"wipe","esp_size":"2","hostname":"kavrion","username":"x","password":"kavrion","language":"en","locale":"en_US.UTF-8","keyboard":"us","timezone":"UTC","profile":"full","desktop":"none","virtualization":"no","backend":"xpm","bootloader":"systemd-boot","kernel":"kavrion-kernel","encryption":"no"}
EOF

OUT="$(X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "dry-run reports the xpm backend" grep -q 'package:    xpm' <<< "$OUT"
check "dry-run reports the ext4 root" grep -q 'root:       ext4' <<< "$OUT"
check "dry-run reports the Kavrion kernel" grep -q 'kernel:     kavrion-kernel' <<< "$OUT"

sed 's/"backend":"xpm"/"backend":"pacman"/' "$JSON" > "$TMP/bad-backend.json"
check "pacman backend is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/bad-backend.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"

sed 's/"encryption":"no"/"encryption":"yes"/' "$JSON" > "$TMP/bad-enc.json"
check "LUKS is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/bad-enc.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"

for f in "$PKG"/installer/packages/*.x86_64; do
    while IFS= read -r line; do
        line="${line%%#*}"
        for token in $line; do
            if [[ "$token" == "linux" || "$token" == linux-* && "$token" != "linux-firmware" ]]; then
                echo "FAIL - forbidden kernel package '$token' in $(basename "$f")"
                FAIL=1
            fi
        done
    done < "$f"
done
check "package lists do not request a Linux kernel" test "$FAIL" -eq 0

if [[ "$FAIL" -ne 0 ]]; then
    echo "installer-test: failures detected"
    exit 1
fi
echo "installer-test: OK"

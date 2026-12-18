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
check "dry-run enables NetworkManager by default" grep -q 'network:    NetworkManager enabled' <<< "$OUT"
check "dry-run requires xpm-aur alongside xpm and xpkg" \
    grep -q 'tools:      xpm xpkg xpm-aur' <<< "$OUT"
check "dry-run reports the default AUR tools" \
    grep -q 'aur tools:  xfetch-core-bin xtop-bin (mode: auto)' <<< "$OUT"
OUT_AUR="$(X_AUR_XFETCH=custom-fetch-bin X_AUR_XTOP=custom-top-bin X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "AUR tools can be overridden with X_AUR_XFETCH/X_AUR_XTOP" \
    grep -q 'custom-fetch-bin custom-top-bin' <<< "$OUT_AUR"
OUT_AUR_OFF="$(X_AUR_TOOLS=0 X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "X_AUR_TOOLS=0 is accepted in the plan" grep -q 'mode: 0' <<< "$OUT_AUR_OFF"
check "invalid X_AUR_TOOLS value is rejected" bash -c \
    "! X_AUR_TOOLS=maybe X_INSTALL_JSON='$JSON' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"
OUT_NM_OFF="$(KAVRION_ENABLE_NETWORKMANAGER=0 X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "NetworkManager can be opted out with the environment" \
    grep -q 'network:    NetworkManager masked' <<< "$OUT_NM_OFF"

sed 's/"virtualization":"no"/"virtualization":"no","networkmanager":"no"/' "$JSON" > "$TMP/nm-off.json"
OUT_NM_JSON="$(X_INSTALL_JSON="$TMP/nm-off.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "JSON networkmanager=no masks NetworkManager" \
    grep -q 'network:    NetworkManager masked' <<< "$OUT_NM_JSON"
sed 's/"virtualization":"no"/"virtualization":"no","networkmanager":"maybe"/' "$JSON" > "$TMP/nm-bad.json"
check "invalid networkmanager value is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/nm-bad.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"

if command -v jq >/dev/null 2>&1; then
    jq . "$JSON" > "$TMP/pretty.json"
    OUT_PRETTY="$(X_INSTALL_JSON="$TMP/pretty.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
    check "pretty multi-line JSON config is parsed" grep -q 'hostname:   kavrion' <<< "$OUT_PRETTY"
fi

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

for f in core full desktop-sway desktop-hyprland desktop-niri desktop-kde virtualization; do
    check "package list exists and is non-empty: $f" \
        test -s "$PKG/installer/packages/$f.x86_64"
done
check "core list includes NetworkManager" grep -qx 'networkmanager' "$PKG/installer/packages/core.x86_64"
check "core list includes xpm fallback tools" grep -qx 'iproute2' "$PKG/installer/packages/core.x86_64"

check "installer runs post-install validation" grep -q 'validate_target "\$MNT"' "$PKG/installer/install.sh"
check "validation failure aborts the installation" \
    grep -q 'post-install validation failed' "$PKG/installer/install.sh"
check "system provisioning failures are fatal" \
    bash -c "! grep -q 'system provisioning reported errors' '$PKG/installer/install.sh'"
check "user provisioning failures are fatal" \
    bash -c "! grep -q 'user provisioning reported errors' '$PKG/installer/install.sh'"
check "configurator requests NetworkManager choice" \
    grep -q 'Enable NetworkManager on first boot' "$PKG/installer/configurator.sh"
check "ISO has a bash login hook for xinstall" \
    test -s "$PKG/iso/airootfs/root/.bash_profile"
check "ISO autologin drop-in exists for tty1" \
    test -s "$PKG/iso/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf"
check "installer guard exists and is sourced by xinstall" \
    bash -c "test -s '$PKG/installer/guard.sh' && grep -q 'guard.sh' '$PKG/installer/xinstall'"
check "installer refuses installed systems by default" \
    grep -q 'kavrion_require_live_environment' "$PKG/installer/install.sh"
check "installer requires xpm-aur from the local repo" \
    grep -Fq 'local tools=(xpm xpkg xpm-aur)' "$PKG/installer/install.sh"
check "installer installs AUR tools via xpm-aur as the user" \
    grep -Fq 'xpm-aur -S --aur --needed --noconfirm' "$PKG/installer/install.sh"
check "installer passes the no-alpm-hooks dir through sudo" \
    grep -Fq 'XPM_ALPM_HOOKS_DIRS=/run/xpm/no-alpm-hooks' "$PKG/installer/install.sh"
check "installer declares the AUR sudoers env_keep rule" \
    grep -Fq 'Defaults env_keep += "XPM_ALPM_HOOKS_DIRS"' "$PKG/installer/install.sh"
check "installer removes the temporary AUR sudoers drop-in" \
    grep -Fq 'rm -f "$dropin"' "$PKG/installer/install.sh"
check "AUR tool failure is reported without aborting by default" \
    grep -Fq 'continuing without them' "$PKG/installer/install.sh"
check "validation requires xpm-aur in the package list" \
    grep -Fq 'kavrion-scripts xpm xpkg xpm-aur)' "$PKG/installer/validate.sh"
check "validation requires the xpm-aur executable" \
    grep -Fq '/usr/bin/xpm-aur' "$PKG/installer/validate.sh"
check "validation runs xpm-aur --version" \
    grep -Fq '/usr/bin/xpm-aur --version' "$PKG/installer/validate.sh"
check "validation checks the temporary AUR sudoers drop-in is removed" \
    grep -Fq 'temporary AUR sudoers drop-in removed' "$PKG/installer/validate.sh"
check "build-packages packages xpm-aur" \
    grep -Fq 'build_tool_package xpm-aur' "$PKG/tools/build-packages.sh"
check "xpm-aur declares runtime dependencies" bash -c \
    "grep -Fq 'xpm>=0.1.0-30' '$PKG/tools/build-packages.sh' && grep -Fq 'arch-install-scripts' '$PKG/tools/build-packages.sh' && grep -Fq 'base-devel: build AUR packages' '$PKG/tools/build-packages.sh'"

if [[ "$FAIL" -ne 0 ]]; then
    echo "installer-test: failures detected"
    exit 1
fi
echo "installer-test: OK"

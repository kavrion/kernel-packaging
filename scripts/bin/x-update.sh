#!/usr/bin/env bash
# x:summary=Upgrades the system with xpm and refreshes or stages the Kavrion boot image
# x:args=[]
# x:root=true
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$X_ROOT/install/helpers/pkg.sh"
source "$X_ROOT/install/helpers/xkernel.sh"

die() {
    printf 'x update: %s\n' "$*" >&2
    exit 1
}

# Decide where the boot update will be written before any package is touched:
# a writable ESP (vfat or explicit override) or the offline stage directory.
BOOT_MODE=""
if xkernel_kavrion_installed; then
    command -v objcopy >/dev/null 2>&1 || die "objcopy (binutils) is required to build the KBI; install binutils before updating"
    command -v objdump >/dev/null 2>&1 || die "objdump (binutils) is required to verify the KBI; install binutils before updating"
    esp="$(xkernel_esp_dir)"
    if [[ -n "${X_KERNEL_ESP_DIR:-}" || "${X_KERNEL_ESP_IS_DIR:-0}" == "1" ]]; then
        esp_ok=1
        [[ -d "$esp" && -w "$esp" ]] || die "ESP directory $esp is not writable; refusing to update packages"
    else
        esp_ok=0
        fstype="$(findmnt -no FSTYPE --target "$esp" 2>/dev/null || true)"
        if [[ "$fstype" == "vfat" && -w "$esp" ]]; then
            esp_ok=1
        fi
    fi
    if [[ "$esp_ok" == "1" ]]; then
        BOOT_MODE="esp"
        kbi_parent="$(xkernel_kbi_dir)"
        mkdir -p "$kbi_parent" 2>/dev/null || die "cannot create $kbi_parent; refusing to update packages"
        probe="$kbi_parent/.kavrion-write-test.$$"
        ( : > "$probe" ) 2>/dev/null || die "ESP/KBI directory $kbi_parent is not writable; refusing to update packages"
        rm -f "$probe"
    else
        stage="$(xkernel_stage_dir)"
        pending="$(xkernel_stage_pending_file)"
        mkdir -p "$stage" 2>/dev/null || die "cannot create offline boot stage $stage; refusing to update packages"
        probe="$stage/.kavrion-write-test.$$"
        ( : > "$probe" ) 2>/dev/null || die "offline boot stage $stage is not writable; refusing to update packages"
        rm -f "$probe"
        BOOT_MODE="stage"
        mkdir -p "$(dirname "$pending")" || die "cannot prepare $pending"
    fi
    xkernel_refresh_current >/dev/null 2>&1 || true
fi

x_pkg_upgrade

if xkernel_kavrion_installed; then
    # Point `current` at the newly installed kernel version directory.
    xkernel_refresh_current 1 >/dev/null || true
    current="$(xkernel_kavrion_current_dir)" || die "kavrion-kernel is not installed after upgrade"
    version="$(xkernel_kavrion_version "$current")"
    if [[ "$BOOT_MODE" == "esp" ]]; then
        printf 'x update: syncing verified KBI for %s to the ESP\n' "$version"
        bash "$X_ROOT/bin/x-kernel-sync.sh" || die "kernel/KBI sync failed after package upgrade; previous KBI/boot entry kept intact"
    else
        printf 'x update: ESP is not mounted (Kavrion has no vfat driver); staging the boot update offline\n'
        bash "$X_ROOT/bin/x-kernel-sync.sh" --stage || die "offline KBI staging failed after package upgrade; previous staged boot files kept intact"
        printf 'x update: packages updated and %s=%s staged at %s; apply it from the live/installer medium (mount the target ESP at /boot and run x kernel sync) before rebooting\n' \
            "kavrion-kernel" "$version" "$(xkernel_stage_dir)"
    fi
fi
echo "x update: done"

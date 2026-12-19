#!/usr/bin/env bash
# x:summary=Lists installed Kavrion kernels, KBI images, boot entries and staged updates
# x:args=[]
# x:root=false
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$X_ROOT/install/helpers/xkernel.sh"

current="$(xkernel_kavrion_current_dir 2>/dev/null || true)"
if [[ -z "$current" ]]; then
    echo "kavrion-kernel: not installed"
    exit 0
fi
version="$(xkernel_kavrion_version "$current")"
pkgbase="$(xkernel_kavrion_pkgbase "$current")"
kbi="$(xkernel_kbi_path "$version")"
if xkernel_kbi_valid "$kbi"; then
    echo "$pkgbase $version (KBI: $kbi)"
elif [[ -f "$kbi" ]]; then
    echo "$pkgbase $version (KBI: invalid: $kbi)"
else
    echo "$pkgbase $version (KBI: missing; run 'x kernel sync')"
fi

# Installed version trees, marking the one selected by `current`.
while IFS= read -r dir; do
    [[ -n "$dir" ]] || continue
    marker=""
    if [[ "$(readlink -f "$dir" 2>/dev/null || printf '%s' "$dir")" == "$(readlink -f "$current" 2>/dev/null || printf '%s' "$current")" ]]; then
        marker=" (current)"
    fi
    printf '  installed: %s%s\n' "${dir##*/}" "$marker"
done < <(xkernel_versions)

esp="$(xkernel_esp_dir)"
entry="$esp/loader/entries/kavrion.conf"
default_entry="$(xkernel_loader_default "$esp")"
if [[ -f "$entry" ]]; then
    printf '  boot-entry: default=%s efi=%s\n' \
        "${default_entry:-none}" "$(xkernel_entry_efi "$entry")"
else
    printf '  boot-entry: default=%s efi=missing\n' "${default_entry:-none}"
fi
fallback="$esp/loader/entries/kavrion-previous.conf"
if [[ -f "$fallback" ]]; then
    printf '  fallback: %s -> %s\n' "kavrion-previous.conf" "$(xkernel_entry_efi "$fallback")"
fi
stage="$(xkernel_stage_dir)"
pending="$(xkernel_stage_pending_file)"
if [[ -f "$pending" ]]; then
    staged_ver="$(sed -n 's/^version=//p' "$pending" | head -1)"
    staged_kbi="$(sed -n 's/^kbi=//p' "$pending" | head -1)"
    printf '  staged: %s (pending; apply from live/installer with x kernel sync)\n' \
        "${staged_kbi:-kavrion-${staged_ver:-unknown}.efi}"
elif [[ -d "$stage/EFI/Linux" ]]; then
    printf '  staged: %s (no pending marker)\n' "$stage/EFI/Linux"
fi

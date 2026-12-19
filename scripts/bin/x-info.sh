#!/usr/bin/env bash
# x:summary=Shows Kavrion system and kernel information
# x:args=[]
# x:root=false
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$X_ROOT/install/helpers/xkernel.sh"

echo "system: X Linux / Kavrion"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "distro: ${PRETTY_NAME:-${NAME:-unknown}} ${VERSION_ID:-}"
fi
if [[ -r /etc/kavrion/profile ]]; then
    echo "profile: $(head -1 /etc/kavrion/profile)"
fi
current="$(xkernel_kavrion_current_dir 2>/dev/null || true)"
if [[ -n "$current" ]]; then
    version="$(xkernel_kavrion_version "$current")"
    pkgbase="$(xkernel_kavrion_pkgbase "$current")"
    kbi="$(xkernel_kbi_path "$version")"
    echo "kernel: $pkgbase $version"
    echo "kernel-dir: $current"
    if xkernel_kbi_valid "$kbi"; then
        echo "kbi: $kbi"
        echo "kbi-state: valid"
    elif [[ -f "$kbi" ]]; then
        echo "kbi: $kbi"
        echo "kbi-state: invalid"
    else
        echo "kbi: missing"
        echo "kbi-state: missing"
    fi
    esp="$(xkernel_esp_dir)"
    default_entry="$(xkernel_loader_default "$esp")"
    entry="$esp/loader/entries/kavrion.conf"
    if [[ -f "$entry" ]]; then
        echo "boot-entry: default=${default_entry:-none} efi=$(xkernel_entry_efi "$entry")"
    else
        echo "boot-entry: default=${default_entry:-none} efi=missing"
    fi
    pending="$(xkernel_stage_pending_file)"
    if [[ -f "$pending" ]]; then
        echo "boot-stage: staged pending ($(sed -n 's/^kbi=//p' "$pending" | head -1))"
    fi
else
    echo "kernel: kavrion-kernel not installed"
fi
if command -v xpm >/dev/null 2>&1; then
    echo "package-manager: $(xpm --version 2>/dev/null | head -1)"
fi

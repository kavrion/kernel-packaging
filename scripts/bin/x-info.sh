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
current="$(xkernel_kavrion_current_dir 2>/dev/null || true)"
if [[ -n "$current" ]]; then
    version="$(xkernel_kavrion_version "$current")"
    echo "kernel: $(xkernel_kavrion_pkgbase "$current") $version"
    echo "kernel-dir: $current"
    if [[ -f "$(xkernel_kbi_path "$version")" ]]; then
        echo "kbi: $(xkernel_kbi_path "$version")"
    else
        echo "kbi: missing"
    fi
else
    echo "kernel: kavrion-kernel not installed"
fi
if command -v xpm >/dev/null 2>&1; then
    echo "package-manager: $(xpm --version 2>/dev/null | head -1)"
fi

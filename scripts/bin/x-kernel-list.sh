#!/usr/bin/env bash
# x:summary=Lists the installed Kavrion kernel and KBI boot image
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
if [[ -f "$kbi" ]]; then
    echo "$pkgbase $version (KBI: $kbi)"
else
    echo "$pkgbase $version (KBI: missing; run 'x kernel sync')"
fi

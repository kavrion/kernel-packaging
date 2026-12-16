#!/usr/bin/env bash
# x:summary=Upgrades the system with xpm and refreshes the Kavrion boot image
# x:args=[]
# x:root=true
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$X_ROOT/install/helpers/pkg.sh"
source "$X_ROOT/install/helpers/xkernel.sh"

x_pkg_upgrade
if xkernel_kavrion_installed; then
    bash "$X_ROOT/bin/x-kernel-sync.sh"
fi
echo "x update: done"

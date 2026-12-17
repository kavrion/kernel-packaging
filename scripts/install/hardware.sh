#!/usr/bin/env bash
set -euo pipefail

# Hardware phase (root). Kavrion loads built-in drivers and KMA modules; it
# does not load Linux kernel modules, DKMS or proprietary GPU modules.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

log "hardware: Kavrion built-in drivers active; no Linux module or DKMS setup performed"
if [[ "${X_HW_GPU_HINT:-0}" == "1" ]] && has_cmd lspci; then
    if lspci 2>/dev/null | grep -qiE 'vga.*nvidia|3d.*nvidia'; then
        warn "hardware: NVIDIA GPU detected; userspace Wayland/EGL packages are installed by xpm, not DKMS"
    fi
fi
log "hardware: done"

#!/usr/bin/env bash
set -euo pipefail

# Hardware phase (root). Kavrion loads built-in drivers and KMA modules; it
# does not load Linux kernel modules, DKMS or proprietary GPU modules.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

log "hardware: Kavrion built-in drivers active; no external kernel module or DKMS setup performed"

# Keep the pre-generated udev hardware database authoritative: the Kavrion
# kernel cannot complete systemd-hwdb update inside systemd's timeout.
if has_cmd systemctl; then
    if [[ ! -s /etc/udev/hwdb.bin && -s /usr/lib/udev/hwdb.bin ]]; then
        install -Dm644 /usr/lib/udev/hwdb.bin /etc/udev/hwdb.bin || \
            warn "hardware: could not stage /etc/udev/hwdb.bin"
    fi
    if systemctl cat systemd-hwdb-update.service >/dev/null 2>&1; then
        systemctl mask systemd-hwdb-update.service >/dev/null 2>&1 || \
            warn "hardware: could not mask systemd-hwdb-update.service"
    fi
    if systemctl cat bluetooth.service >/dev/null 2>&1; then
        systemctl enable bluetooth.service >/dev/null 2>&1 || \
            warn "hardware: could not enable bluetooth.service"
    fi
fi

if [[ -s /etc/udev/hwdb.bin ]]; then
    log "hardware: hwdb.bin present"
else
    warn "hardware: /etc/udev/hwdb.bin is missing; run systemd-hwdb update when available"
fi

if [[ "${X_HW_GPU_HINT:-0}" == "1" ]] && has_cmd lspci; then
    if grep -qiE 'vga.*nvidia|3d.*nvidia' <<< "$(lspci 2>/dev/null || true)"; then
        warn "hardware: NVIDIA GPU detected; userspace Wayland/EGL packages are installed by xpm, not DKMS"
    fi
fi
log "hardware: done"

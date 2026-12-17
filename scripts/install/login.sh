#!/usr/bin/env bash
set -euo pipefail

# Login phase (root): base system services.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

if ! has_cmd systemctl; then
    log "login: systemd not present (skip)"
    exit 0
fi

# NetworkManager is enabled by default now that the netlink route provider is
# validated; set X_ENABLE_NETWORKMANAGER=0 to mask it instead.
case "${X_ENABLE_NETWORKMANAGER:-1}" in
    1|yes|true|on)
        if ! systemctl cat NetworkManager.service >/dev/null 2>&1; then
            error "login: NetworkManager.service is not installed"
        fi
        systemctl unmask NetworkManager.service >/dev/null 2>&1 || true
        systemctl enable NetworkManager.service >/dev/null || \
            error "login: failed to enable NetworkManager.service"
        log "login: NetworkManager enabled"
        ;;
    0|no|false|off)
        systemctl mask NetworkManager.service systemd-resolved.service \
            systemd-networkd.service >/dev/null || \
            error "login: failed to mask network services"
        log "login: NetworkManager masked (X_ENABLE_NETWORKMANAGER=0)"
        ;;
    *)
        error "login: invalid X_ENABLE_NETWORKMANAGER value '${X_ENABLE_NETWORKMANAGER}'"
        ;;
esac

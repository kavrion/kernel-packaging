#!/usr/bin/env bash
set -euo pipefail

# Login phase (root): base system services.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

if ! has_cmd systemctl; then
    log "login: systemd not present (skip)"
    exit 0
fi

# Console login on tty1 stays available as a recovery path; serial getty is
# disabled on installed systems (the installer enables the same contract).
if systemctl cat getty@tty1.service >/dev/null 2>&1; then
    systemctl enable getty@tty1.service >/dev/null 2>&1 || \
        warn "login: could not enable getty@tty1.service"
fi
if systemctl cat serial-getty@ttyS0.service >/dev/null 2>&1; then
    systemctl disable serial-getty@ttyS0.service >/dev/null 2>&1 || true
fi

# NetworkManager is enabled by default now that the netlink route provider is
# validated; set X_ENABLE_NETWORKMANAGER=0 to mask it instead.
case "${X_ENABLE_NETWORKMANAGER:-1}" in
    1|yes|true|on)
        if ! systemctl cat NetworkManager.service >/dev/null 2>&1; then
            error "login: NetworkManager.service is not installed"
        fi
        install -d -m 755 /etc/NetworkManager/conf.d
        cat > /etc/NetworkManager/conf.d/10-kavrion-dns.conf <<'EOF'
[main]
dns=default
rc-manager=file
EOF
        systemctl unmask NetworkManager.service >/dev/null 2>&1 || true
        systemctl enable NetworkManager.service >/dev/null || \
            error "login: failed to enable NetworkManager.service"
        log "login: NetworkManager enabled (DHCP + file resolv.conf)"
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

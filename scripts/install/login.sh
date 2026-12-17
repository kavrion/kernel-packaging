#!/usr/bin/env bash
set -euo pipefail

# Login phase (root): base system services.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

if ! has_cmd systemctl; then
    log "login: systemd not present (skip)"
    exit 0
fi

# NetworkManager needs a complete netlink route implementation; until it is
# validated it is opt-in so first boot cannot block on the service.
if [[ "${X_ENABLE_NETWORKMANAGER:-0}" == "1" ]]; then
    if systemctl list-unit-files NetworkManager.service >/dev/null 2>&1; then
        systemctl enable NetworkManager.service >/dev/null 2>&1 || true
        if [[ "$(ps -p 1 -o comm= 2>/dev/null)" == "systemd" ]]; then
            systemctl start NetworkManager.service >/dev/null 2>&1 || true
        fi
        log "login: NetworkManager enabled"
    fi
else
    log "login: NetworkManager enable skipped (set X_ENABLE_NETWORKMANAGER=1 to enable)"
fi

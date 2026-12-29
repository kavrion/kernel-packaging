#!/usr/bin/env bash
set -euo pipefail

# User provisioning entry (runs as the target user, or as root: delegating to
# install/user-seed.sh via runuser).
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

TARGET_USER="$(x_target_user)"
TARGET_HOME="$(x_target_home)"
[[ -n "$TARGET_HOME" ]] || error "could not resolve the home of $TARGET_USER"

log "user: $TARGET_USER ($TARGET_HOME)"

if [[ "$(id -u)" -eq 0 ]]; then
    env X_SKEL_DIR="${X_SKEL_DIR:-/etc/skel}" X_CONFIG_SEED="$X_ROOT/config" \
        KAVRION_DESKTOP="${KAVRION_DESKTOP:-}" KAVRION_KEYMAP="${KAVRION_KEYMAP:-}" \
        KAVRION_LOCALE="${KAVRION_LOCALE:-}" KAVRION_LANG="${KAVRION_LANG:-}" \
        runuser -u "$TARGET_USER" -- bash "$X_ROOT/install/user-seed.sh"
else
    X_SKEL_DIR="${X_SKEL_DIR:-/etc/skel}" X_CONFIG_SEED="$X_ROOT/config" \
        bash "$X_ROOT/install/user-seed.sh"
fi

if [[ "${X_HYPRLAND:-0}" == "1" ]]; then
    if [[ "${X_HYPR_PREINSTALLED:-0}" == "1" ]]; then
        log "user: Hyprland/equisdots preinstalled from the full image; skipping upstream fetch"
    else
        log "user: deploying the upstream Hyprland/equisdots desktop"
        run_as_user env X_HYPR_SKIP_PACKAGES="${X_HYPR_SKIP_PACKAGES:-1}" \
            bash "$X_ROOT/tools/hyprland-install.sh"
    fi
fi

# Optional desktop layer (installed separately, never hardcoded): a package or
# profile may provide this hook.
if [[ -n "${X_DESKTOP_SETUP:-}" && -x "$X_DESKTOP_SETUP" ]]; then
    log "user: running desktop setup $X_DESKTOP_SETUP"
    run_as_user "$X_DESKTOP_SETUP"
fi

log "user provisioned"

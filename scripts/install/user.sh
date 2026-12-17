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
        runuser -u "$TARGET_USER" -- bash "$X_ROOT/install/user-seed.sh"
else
    X_SKEL_DIR="${X_SKEL_DIR:-/etc/skel}" X_CONFIG_SEED="$X_ROOT/config" \
        bash "$X_ROOT/install/user-seed.sh"
fi

# Optional desktop layer (installed separately, never hardcoded): a package or
# profile may provide this hook.
if [[ -n "${X_DESKTOP_SETUP:-}" && -x "$X_DESKTOP_SETUP" ]]; then
    log "user: running desktop setup $X_DESKTOP_SETUP"
    run_as_user "$X_DESKTOP_SETUP"
fi

log "user provisioned"

#!/usr/bin/env bash

# Common helpers for Kavrion provisioning.

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export X_ROOT

log() {
    printf '\033[1;32m[x]\033[0m %s\n' "$*"
}

warn() {
    printf '\033[1;33m[x!]\033[0m %s\n' "$*"
}

error() {
    printf '\033[1;31m[x!!]\033[0m %s\n' "$*" >&2
    exit 1
}

has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

x_require_root() {
    [[ "$(id -u)" -eq 0 ]] || error "root required (run with sudo or as root)."
}

x_target_user() {
    if [[ -n "${SUDO_USER:-}" ]]; then
        printf '%s\n' "$SUDO_USER"
    else
        printf '%s\n' "${USER:-$(id -un)}"
    fi
}

x_target_home() {
    local user
    user="$(x_target_user)"
    if [[ "$user" == "root" ]]; then
        printf '%s\n' "/root"
    else
        getent passwd "$user" | cut -d: -f6
    fi
}

run_privileged() {
    if [[ "${X_DRY_RUN:-0}" == "1" ]]; then
        log "(dry-run) $*"
        return 0
    fi
    if [[ "$(id -u)" -eq 0 ]]; then
        "$@"
    elif has_cmd sudo; then
        sudo "$@"
    else
        error "cannot elevate privileges (sudo missing)"
    fi
}

run_as_user() {
    if [[ "${X_DRY_RUN:-0}" == "1" ]]; then
        log "(dry-run, as user) $*"
        return 0
    fi
    if [[ "$(id -u)" -eq 0 && -n "${SUDO_USER:-}" ]]; then
        runuser -u "$SUDO_USER" -- "$@"
    elif [[ "$(id -u)" -eq 0 ]]; then
        local user
        user="$(x_target_user)"
        runuser -u "$user" -- "$@"
    else
        "$@"
    fi
}

# Translate a console keymap name to an XKB layout/variant pair.
# Sets KAVRION_XKB_LAYOUT and KAVRION_XKB_VARIANT in the caller.
kavrion_xkb_for_keymap() {
    local keymap="${1:-us}"
    local layout variant=""
    case "$keymap" in
        uk) layout="gb" ;;
        br-abnt2) layout="br"; variant="abnt2" ;;
        *) layout="${keymap//-/_}" ;;
    esac
    case "$layout" in
        ""|*[!a-zA-Z0-9_]*) layout="us" ;;
    esac
    # Consumed by the caller (user-seed.sh).
    # shellcheck disable=SC2034
    KAVRION_XKB_LAYOUT="$layout"
    # shellcheck disable=SC2034
    KAVRION_XKB_VARIANT="$variant"
}

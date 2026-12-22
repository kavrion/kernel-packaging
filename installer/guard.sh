#!/usr/bin/env bash
# Refuse to run the live installer against an already installed Kavrion root.
# Set KAVRION_ALLOW_INSTALL_FROM_INSTALLED=1 only for explicit lab workflows.

kavrion_require_live_environment() {
    if [[ "${KAVRION_ALLOW_INSTALL_FROM_INSTALLED:-0}" == "1" ]]; then
        return 0
    fi
    local source="" label=""
    if command -v findmnt >/dev/null 2>&1; then
        source="$(findmnt -no SOURCE / 2>/dev/null || true)"
    fi
    if [[ -n "$source" ]] && command -v blkid >/dev/null 2>&1; then
        label="$(blkid -s LABEL -o value "$source" 2>/dev/null || true)"
    fi
    if [[ "$label" == "kavrion-root" ]] || \
       { [[ -f /etc/kavrion/profile ]] && [[ ! -d /run/archiso ]] && [[ "$label" != "kavrion-live" ]]; }; then
        printf 'xinstall: this system is already installed (root %s, label %s).\n' \
            "${source:-/}" "${label:-unknown}" >&2
        printf 'xinstall: run it from the live/installation medium. On an installed system install software with xpm (for example: sudo xpm install hyprland) and configure the desktop there.\n' >&2
        return 1
    fi
    return 0
}

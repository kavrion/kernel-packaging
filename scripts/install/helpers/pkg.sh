#!/usr/bin/env bash

# pkg — package backend selection for Kavrion provisioning scripts.
#
# xpm is the preferred backend. pacman is kept only as an explicit compatibility
# fallback (X_PKG_BACKEND=pacman) for mixed systems; the Kavrion installer uses
# xpm directly.
#
# Environment:
#   X_PKG_BACKEND     auto|xpm|pacman  (default auto: xpm when installed)
#   X_PKG_XPM_DB      xpm database root (default /var/lib/xpm)
#   X_PKG_PACMAN_DB   pacman database root (default /var/lib/pacman)
#   X_GEN_SKIP        forwarded through sudo for compatibility

x_pkg_have_cmd() { command -v "$1" >/dev/null 2>&1; }
x_pkg_xpm_db() { printf '%s\n' "${X_PKG_XPM_DB:-/var/lib/xpm}"; }
x_pkg_pacman_db() { printf '%s\n' "${X_PKG_PACMAN_DB:-/var/lib/pacman}"; }

x_pkg_warn() { printf '\033[1;33m[x pkg!]\033[0m %s\n' "$*" >&2; }
x_pkg_die() { printf '\033[1;31m[x pkg!!]\033[0m %s\n' "$*" >&2; exit 1; }

x_pkg_available_xpm() {
    case "${X_PKG_BACKEND:-auto}" in
        pacman) return 1 ;;
        xpm)    x_pkg_have_cmd xpm; return $? ;;
    esac
    x_pkg_have_cmd xpm || return 1
    [[ -d "$(x_pkg_xpm_db)/local" ]]
}

x_pkg_available_pacman() { x_pkg_have_cmd pacman; }

x_pkg_backend() {
    if x_pkg_available_xpm; then
        printf 'xpm\n'
    elif x_pkg_available_pacman; then
        printf 'pacman\n'
    else
        printf 'none\n'
    fi
}

x_pkg_run() {
    (( $# > 0 )) || return 1
    local -a cmd=()
    if [[ -n "${X_GEN_SKIP:-}" ]]; then
        cmd=(env "X_GEN_SKIP=$X_GEN_SKIP")
    fi
    cmd+=("$@")
    if declare -F run_privileged >/dev/null 2>&1; then
        run_privileged "${cmd[@]}"
    elif [[ "${X_DRY_RUN:-0}" == "1" ]]; then
        printf '  (dry-run) %s\n' "${cmd[*]}"
    elif [[ "$(id -u)" -eq 0 ]]; then
        "${cmd[@]}"
    elif x_pkg_have_cmd sudo; then
        sudo "${cmd[@]}"
    else
        x_pkg_die "cannot elevate privileges for: $*"
    fi
}

# Safe, idempotent cache refresh for installs with alpm_hooks disabled.
x_pkg_refresh_caches() {
    [[ "${X_DRY_RUN:-0}" == "1" ]] && return 0
    if x_pkg_have_cmd glib-compile-schemas && [[ -d /usr/share/glib-2.0/schemas ]]; then
        glib-compile-schemas /usr/share/glib-2.0/schemas >/dev/null 2>&1 ||             x_pkg_warn "glib-compile-schemas failed"
    fi
    if x_pkg_have_cmd gtk-update-icon-cache && [[ -d /usr/share/icons/hicolor ]]; then
        gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
    fi
    if x_pkg_have_cmd update-desktop-database && [[ -d /usr/share/applications ]]; then
        update-desktop-database -q /usr/share/applications >/dev/null 2>&1 || true
    fi
    if x_pkg_have_cmd update-mime-database && [[ -d /usr/share/mime ]]; then
        update-mime-database /usr/share/mime >/dev/null 2>&1 || true
    fi
    if x_pkg_have_cmd fc-cache; then
        fc-cache -f >/dev/null 2>&1 || true
    fi
}

x_pkg_install() {
    (( $# > 0 )) || x_pkg_die "x_pkg_install: package name required"
    local backend
    backend="$(x_pkg_backend)"
    case "$backend" in
        xpm)
            local -a flags=()
            [[ "${X_PKG_NO_ALPM_HOOKS:-0}" == "1" ]] && flags+=(--no-alpm-hooks)
            x_pkg_run xpm "${flags[@]}" install --needed --no-confirm "$@"
            ;;
        pacman) x_pkg_run pacman -S --needed --noconfirm "$@" ;;
        *)      x_pkg_die "no package manager (xpm/pacman) found" ;;
    esac
    x_pkg_refresh_caches
    export X_PKG_LAST_BACKEND="$backend"
}

x_pkg_remove() {
    local recursive=0 nosave=0 pflag="-R"
    local -a pkgs=() xflags=()
    while (( $# > 0 )); do
        case "$1" in
            -r|--recursive) recursive=1; shift ;;
            -n|--nosave)    nosave=1; shift ;;
            --)             shift; break ;;
            -*)             x_pkg_die "x_pkg_remove: unknown option '$1'" ;;
            *)              pkgs+=("$1"); shift ;;
        esac
    done
    pkgs+=("$@")
    (( ${#pkgs[@]} > 0 )) || x_pkg_die "x_pkg_remove: package name required"
    (( recursive )) && xflags+=(--recursive)
    (( nosave )) && xflags+=(--nosave)
    (( nosave )) && pflag+="n"
    (( recursive )) && pflag+="s"

    local backend
    backend="$(x_pkg_backend)"
    case "$backend" in
        xpm)
            local -a prefix=()
            [[ "${X_PKG_NO_ALPM_HOOKS:-0}" == "1" ]] && prefix+=(--no-alpm-hooks)
            x_pkg_run xpm "${prefix[@]}" remove --no-confirm "${xflags[@]}" "${pkgs[@]}"
            ;;
        pacman) x_pkg_run pacman "$pflag" --noconfirm "${pkgs[@]}" ;;
        *)      x_pkg_die "no package manager (xpm/pacman) found" ;;
    esac
    x_pkg_refresh_caches
    export X_PKG_LAST_BACKEND="$backend"
}

x_pkg_upgrade() {
    local backend
    backend="$(x_pkg_backend)"
    case "$backend" in
        xpm)    x_pkg_run xpm upgrade --no-confirm ;;
        pacman) x_pkg_run pacman -Syu --noconfirm ;;
        *)      x_pkg_die "no package manager (xpm/pacman) found" ;;
    esac
    x_pkg_refresh_caches
    export X_PKG_LAST_BACKEND="$backend"
}

x_pkg_query() {
    local pkg="${1:-}" backend
    [[ -n "$pkg" ]] || return 1
    backend="$(x_pkg_backend)"
    case "$backend" in
        xpm)
            local line
            line="$(xpm query "$pkg" 2>/dev/null \
                | awk -v want="$pkg" '$1 == want { print $1 " " $2; exit }')" || true
            [[ -n "$line" ]] || return 1
            printf '%s\n' "$line"
            ;;
        pacman)
            pacman -Q "$pkg" 2>/dev/null || return 1
            ;;
        *)
            return 1
            ;;
    esac
}

x_pkg_installed() { x_pkg_query "${1:-}" >/dev/null 2>&1; }

x_pkg_available_pkg() {
    local pkg="${1:-}"
    [[ -n "$pkg" ]] || return 1
    if x_pkg_available_xpm; then
        xpm info "$pkg" >/dev/null 2>&1
    elif x_pkg_available_pacman; then
        pacman -Si "$pkg" >/dev/null 2>&1
    else
        return 1
    fi
}

x_pkg_sync() {
    local backend
    backend="$(x_pkg_backend)"
    case "$backend" in
        xpm)    x_pkg_run xpm sync ;;
        pacman) x_pkg_run pacman -Sy ;;
        *)      x_pkg_die "no package manager (xpm/pacman) found" ;;
    esac
    export X_PKG_LAST_BACKEND="$backend"
}

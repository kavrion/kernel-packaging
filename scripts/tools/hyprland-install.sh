#!/usr/bin/env bash
set -euo pipefail

# Non-interactive Hyprland/equisdots desktop setup for X.
#
# The desktop stack lives in the equisdots org and its official installer is
# equisdots/dots. Nothing from equisdots is vendored in this repository: this
# tool clones the upstream repositories at their current refs, prefetches the
# managed clones in parallel, runs the official `dots install` (plugins,
# payload and settings), and applies the X-specific system pieces (packages
# when not skipped, xwww, app configs from xscriptor-colors, SDDM login theme,
# PAM service, fonts, services and PATH setup).
#
# Runs as the TARGET USER (never as root): root operations go through sudo.
#
# Env:
#   X_HYPR_REF        upstream equisdots/dots ref (default: main)
#   X_APP_REF         upstream xscriptor-colors ref (default: main)
#   X_LOGIN_REF       upstream equisdots/login ref (default: X_HYPR_REF)
#   XWWW_VERSION      pinned xwww release tag (default: v0.13.2)
#   X_HYPR_FONT_URL   Hack Nerd Font URL (default: X_APP_REF main)
#   X_HYPR_FONT_SHA256 expected SHA-256 of the font (optional verification)
#   X_HYPR_XWWW_BIN_DIR local dir with xwww + xwww-daemon (offline install)
#   X_HYPR_BASE       equisdots data dir (default: ~/.local/share/equisdots)
#   X_HYPR_DRYRUN     1 = print the upstream plan only
#   X_HYPR_PREFETCH   0 = let `dots install` clone sequentially (default 1)
#   X_HYPR_KEEP_SRC   1 = keep the temporary equisdots/dots clone
#   X_HYPR_SKIP_PACKAGES 1 = skip package installation (used by xinstall)
#   X_HYPR_SKIP_SYSTEM   1 = skip login/PAM/fonts/services (payload only)

source "$(dirname "${BASH_SOURCE[0]}")/../install/helpers/common.sh"
source "$(dirname "${BASH_SOURCE[0]}")/../install/helpers/pkg.sh"

if [[ "$(id -u)" -eq 0 ]]; then
    error "hyprland setup must run as the target user, not root"
fi

X_HYPR_REF="${X_HYPR_REF:-main}"
X_APP_REF="${X_APP_REF:-main}"
X_LOGIN_REF="${X_LOGIN_REF:-$X_HYPR_REF}"
XWWW_VERSION="${XWWW_VERSION:-v0.13.2}"
BASE="${X_HYPR_BASE:-${XDG_DATA_HOME:-$HOME/.local/share}/equisdots}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/x"
CONFIG_DIR="$HOME/.config"
HYPR="$CONFIG_DIR/hypr"
QS="$HYPR/scripts/quickshell"
UPSTREAM_URL="https://github.com/equisdots/dots.git"

root() { sudo "$@"; }

# Clone a repository at a ref. When the ref is a branch/tag name a shallow
# single-branch clone is used; otherwise the default branch is cloned and the
# requested commit/tag is fetched.
git_clone_ref() {
    local url="$1" ref="$2" dest="$3"
    rm -rf "$dest" 2>/dev/null || true
    if git clone -q --depth 1 --branch "$ref" "$url" "$dest" 2>/dev/null; then
        return 0
    fi
    rm -rf "$dest" 2>/dev/null || true
    git clone -q --depth 1 "$url" "$dest" 2>/dev/null || return 1
    if git -C "$dest" fetch -q --depth 1 origin "$ref" 2>/dev/null &&
       git -C "$dest" checkout -q --detach FETCH_HEAD 2>/dev/null; then
        return 0
    fi
    if [[ "$ref" != "main" ]]; then
        warn "ref '$ref' not found for $url"
    fi
    return 0
}

# Prefetch the managed equisdots clones listed by the upstream dots script.
# This changes nothing about how upstream `dots install` deploys the payload;
# it only parallelizes the network fetches so a fresh install is fast. The
# clones keep their .git directory so the installed user can run `dots update`.
prefetch_equisdots_repos() {
    local dots_file="$1" repos_line="" name url tmp
    local -a names=() pids=()
    repos_line="$(sed -n 's/^REPOS=(\(.*\))/\1/p' "$dots_file" | head -1)"
    [[ -n "$repos_line" ]] || return 0
    read -r -a names <<< "$repos_line"
    # timex is installed as a default plugin from its own repo; fetch it too.
    local has_timex=0
    for name in "${names[@]}"; do
        [[ "$name" == "timex" ]] && has_timex=1
    done
    (( has_timex )) || names+=(timex)

    mkdir -p "$BASE" 2>/dev/null || return 0
    local max_jobs=6
    for name in "${names[@]}"; do
        [[ -d "$BASE/$name/.git" ]] && continue
        url="https://github.com/equisdots/$name.git"
        tmp="$BASE/.prefetch-$name.$$"
        rm -rf "$tmp" 2>/dev/null || true
        (
            if ! git clone -q --depth 1 --recurse-submodules --shallow-submodules \
                    "$url" "$tmp" 2>/dev/null; then
                git clone -q --depth 1 "$url" "$tmp" 2>/dev/null || exit 1
            fi
            rm -rf "${BASE:?}/$name" 2>/dev/null || true
            mv "$tmp" "$BASE/$name"
        ) &
        pids+=("$!:$name")
        if (( ${#pids[@]} >= max_jobs )); then
            local entry pid
            entry="${pids[0]}"; pid="${entry%%:*}"
            if ! wait "$pid"; then
                warn "prefetch: ${entry#*:} clone failed (upstream dots will retry)"
            fi
            pids=("${pids[@]:1}")
        fi
    done
    local entry pid
    for entry in "${pids[@]}"; do
        pid="${entry%%:*}"
        if ! wait "$pid"; then
            warn "prefetch: ${entry#*:} clone failed (upstream dots will retry)"
        fi
    done
}

# App configs (kitty/starship/nvim) from the upstream xscriptor-colors repos.
prepare_online_app_configs() {
    local ref="${X_APP_REF:-main}" tmp="$CACHE/appconfigs"
    rm -rf "$tmp" 2>/dev/null || return 0
    mkdir -p "$tmp" 2>/dev/null || return 0
    git_clone_ref https://github.com/xscriptor-colors/terminal.git "$ref" "$tmp/terminal" || \
        warn "app configs: could not clone xscriptor-colors/terminal ($ref)"
    git_clone_ref https://github.com/xscriptor-colors/nvim.git "$ref" "$tmp/nvim" || \
        warn "app configs: could not clone xscriptor-colors/nvim ($ref)"
    mkdir -p "$tmp/x/kitty/themes" "$tmp/x/starship"
    [[ -f "$tmp/terminal/emulators/kitty/config" ]] \
        && cp -a "$tmp/terminal/emulators/kitty/config" "$tmp/x/kitty/kitty.conf"
    [[ -d "$tmp/terminal/emulators/kitty/themes" ]] \
        && cp -a "$tmp/terminal/emulators/kitty/themes/." "$tmp/x/kitty/themes/"
    [[ -d "$tmp/terminal/emulators/kitty/shaders" ]] \
        && cp -a "$tmp/terminal/emulators/kitty/shaders" "$tmp/x/kitty/shaders"
    [[ -d "$tmp/terminal/prompts/starship" ]] \
        && cp -a "$tmp/terminal/prompts/starship/." "$tmp/x/starship/"
    if [[ -d "$tmp/nvim" ]]; then
        cp -a "$tmp/nvim" "$tmp/x/nvim"
        rm -rf "$tmp/x/nvim/.git" "$tmp/x/nvim/.github"
    fi
}

mkdir -p "$CACHE" "$BASE"

if [[ "${X_HYPR_DRYRUN:-0}" == "1" ]]; then
    log "dry-run: clone equisdots/dots ($X_HYPR_REF) upstream + parallel prefetch clones + run official dots install"
    log "dry-run: app configs from xscriptor-colors ($X_APP_REF), xwww $XWWW_VERSION, login theme, PAM, fonts, services"
    exit 0
fi

SRC="$(mktemp -d "$CACHE/equisdots-dots.XXXXXX")"
[[ "${X_HYPR_KEEP_SRC:-0}" != "1" ]] && trap 'rm -rf "$SRC"' EXIT
log "cloning $UPSTREAM_URL (ref $X_HYPR_REF)"
git_clone_ref "$UPSTREAM_URL" "$X_HYPR_REF" "$SRC/dots" || \
    error "could not clone $UPSTREAM_URL at ref $X_HYPR_REF"
DOTS_BIN="$SRC/dots/dots"
[[ -x "$DOTS_BIN" ]] || error "upstream dots script is missing at $DOTS_BIN"

# Prepare upstream app configs while the desktop repos are fetched.
prepare_online_app_configs &
APP_PID=$!

if [[ "${X_HYPR_PREFETCH:-1}" == "1" ]]; then
    log "prefetching equisdots repositories in parallel into $BASE"
    prefetch_equisdots_repos "$DOTS_BIN"
fi
wait "$APP_PID" || true

HYPR_SRC="$BASE/hyprland"
LOGIN_SRC="$BASE/login"
XWWW_SRC="$BASE/dots/scripts/install-xwww.sh"
APP_CFG=""
if [[ -d "$CACHE/appconfigs/terminal" || -d "$CACHE/appconfigs/nvim" ]]; then
    APP_CFG="$CACHE/appconfigs/x"
fi
if [[ -n "$APP_CFG" ]]; then
    KITTY_SRC="$APP_CFG/kitty"
    STARSHIP_SRC="$APP_CFG/starship"
    NVIM_SRC="$APP_CFG/nvim"
else
    KITTY_SRC=""
    STARSHIP_SRC=""
    NVIM_SRC=""
fi

# --- build jobs vs RAM -------------------------------------------------------
# AUR source builds (quickshell-git/swayosd-git/...) can exceed 4 GB with one
# job per core. Limit the jobs on low-RAM machines so the install does not get
# OOM-killed halfway. 8 GB guests still OOMed with one job per core, so the
# -j2 band covers up to 10 GB.
AUR_JOBS=1
if [[ -r /proc/meminfo ]]; then
    MEM_MB="$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"
    if (( MEM_MB < 6000 )); then
        export MAKEFLAGS="-j1"
        export CARGO_BUILD_JOBS=1
        AUR_JOBS=1
        log "low RAM (${MEM_MB} MB): limiting AUR build jobs to 1"
    elif (( MEM_MB < 9000 )); then
        export MAKEFLAGS="-j2"
        export CARGO_BUILD_JOBS=2
        AUR_JOBS=1
        log "low RAM (${MEM_MB} MB): one AUR build at a time (-j2)"
    elif (( MEM_MB < 14000 )); then
        export MAKEFLAGS="-j2"
        export CARGO_BUILD_JOBS=2
        AUR_JOBS=2
        log "RAM ${MEM_MB} MB: building up to 2 AUR bases in parallel (-j2 each)"
    else
        export MAKEFLAGS="-j2"
        export CARGO_BUILD_JOBS=2
        AUR_JOBS=3
        log "RAM ${MEM_MB} MB: building up to 3 AUR bases in parallel (-j2 each)"
    fi
fi

# --- package split: official (repos) vs AUR ---------------------------------
if [[ "${X_HYPR_SKIP_PACKAGES:-0}" == "1" ]]; then
    log "packages: skipped (X_HYPR_SKIP_PACKAGES=1)"
else
OFFICIAL=(
    hyprland hypridle hyprlock hyprpaper hyprpolkitagent hyprpicker
    xdg-desktop-portal xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk xdg-desktop-portal-wlr
    qt5-wayland qt6-wayland qt5ct qt6ct polkit-kde-agent xorg-xwayland
    kitty rofi rofi-emoji dunst cava starship shader-slang
    grim slurp wl-clipboard cliphist brightnessctl ddcutil pamixer
    playerctl libnotify pavucontrol iproute2 pciutils
    networkmanager sddm weston pipewire pipewire-alsa pipewire-pulse wireplumber
    network-manager-applet blueman bluez bluez-utils xdg-utils xdg-user-dirs
    wget curl rsync git base-devel gnome-keyring seahorse kwallet5 libsecret
    noto-fonts noto-fonts-emoji noto-fonts-cjk ttf-hack-nerd ttf-dejavu
    adw-gtk-theme papirus-icon-theme
    nautilus gvfs gvfs-mtp zbar fd ripgrep socat inotify-tools acpi iw
    lm_sensors bc python python-websockets qt6-websockets ffmpeg mpv
    fastfetch satty yq wmctrl power-profiles-daemon easyeffects lsp-plugins
    gpu-screen-recorder qt5-quickcontrols qt5-quickcontrols2
    qt5-graphicaleffects unzip rust radeontop
    quickshell swayosd
)

AUR=(
    bibata-cursor-theme-bin mpvpaper networkmanager-dmenu-git
)

echo "== official packages"
x_pkg_install "${OFFICIAL[@]}" || warn "some official packages failed"

if (( ${#AUR[@]} )); then
    HELPER=""
    has_cmd xpm-aur && HELPER="xpm-aur"
    if [[ -z "$HELPER" ]]; then
        echo "== installing xpm-aur (as root, transactions through xpm)"
        x_pkg_install xpm-aur || warn "xpm-aur installation failed"
        has_cmd xpm-aur && HELPER="xpm-aur"
    fi
    [[ -z "$HELPER" ]] && has_cmd yay && HELPER="yay"
    [[ -z "$HELPER" ]] && has_cmd paru && HELPER="paru"

    if [[ -z "$HELPER" ]]; then
        echo "== installing yay (fallback, as user)"
        x_pkg_install base-devel >/dev/null 2>&1 || true
        YAY_TMP="$(mktemp -d "$CACHE/yay.XXXXXX")"
        git clone -q https://aur.archlinux.org/yay.git "$YAY_TMP/yay"
        (cd "$YAY_TMP/yay" && makepkg -si --noconfirm) || warn "yay build failed"
        rm -rf "$YAY_TMP"
        has_cmd yay && HELPER="yay"
    fi

    if [[ -n "$HELPER" ]]; then
        echo "== aur: ${#AUR[@]} package(s) with $HELPER (jobs: $AUR_JOBS)"
        if [[ "$HELPER" == "xpm-aur" ]]; then
            "$HELPER" -j "$AUR_JOBS" -S --needed --noconfirm "${AUR[@]}" || \
                warn "some AUR packages failed"
        else
            "$HELPER" -S --needed --noconfirm "${AUR[@]}" || \
                warn "some AUR packages failed"
        fi
    else
        warn "no AUR helper available; AUR packages skipped"
    fi
fi
fi

# --- upstream payload: official equisdots/dots install ----------------------
log "payload: running the official installer (equisdots/dots install)"
bash "$DOTS_BIN" install || warn "dots install finished with warnings"

if [[ ! -s "$QS/Shell.qml" ]]; then
    error "equisdots payload is incomplete: $QS/Shell.qml is missing (dots install failed?)"
fi
if [[ ! -f "$HYPR/hyprland.lua" ]]; then
    error "equisdots payload is incomplete: $HYPR/hyprland.lua is missing (dots install failed?)"
fi

# --- X helpers / assets -----------------------------------------------------
# Default wallpaper is an X brand asset (not part of equisdots); seed it in
# the user's picture/hypr wallpaper folders and in the shell cache.
ensure_default_wallpaper() {
    local name="kavrion-default.png"
    local pics="$HOME/Pictures/Wallpapers" hypr_wall="$HYPR/wallpapers"
    local cache="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/wallpaper_picker"
    local src="" cand
    mkdir -p "$pics" "$hypr_wall" "$cache" 2>/dev/null || true
    for cand in \
        "$hypr_wall/$name" \
        "$pics/$name" \
        "$X_ROOT/assets/$name" \
        "/usr/share/kavrion/scripts/assets/$name"; do
        if [[ -s "$cand" ]]; then src="$cand"; break; fi
    done
    if [[ -n "$src" ]]; then
        [[ -s "$pics/$name" ]] || cp -f "$src" "$pics/$name" 2>/dev/null || \
            warn "wallpaper: could not copy default to $pics/$name"
        [[ -s "$hypr_wall/$name" ]] || cp -f "$src" "$hypr_wall/$name" 2>/dev/null || \
            warn "wallpaper: could not copy default to $hypr_wall/$name"
    else
        warn "wallpaper: default image not found; cache left unchanged"
    fi
    if [[ ! -s "$cache/current_wallpaper.png" ]]; then
        local fallback="$src"
        [[ -n "$fallback" ]] || fallback="$pics/$name"
        if [[ -n "$fallback" && -s "$fallback" ]]; then
            cp -f "$fallback" "$cache/current_wallpaper.png" 2>/dev/null || true
            chmod 644 "$cache/current_wallpaper.png" 2>/dev/null || true
            log "wallpaper: seeded cache $cache/current_wallpaper.png"
        fi
    fi
}
ensure_default_wallpaper

# kitty custom shaders: the upstream config already wires custom_shaders; make
# sure the keys are present (idempotent) and warn when the shader compiler is
# missing, since kitty disables custom_shaders silently in that case.
ensure_kitty_shader_config() {
    local conf="$CONFIG_DIR/kitty/kitty.conf" added=0
    [[ -f "$conf" ]] || return 0
    if ! grep -qE '^[[:space:]]*custom_shaders[[:space:]]' "$conf"; then
        printf '\ncustom_shaders x-trail\n' >> "$conf"
        added=1
    fi
    if ! grep -qE '^[[:space:]]*cursor_trail[[:space:]]' "$conf"; then
        printf 'cursor_trail 12\n' >> "$conf"
        added=1
    fi
    if ! grep -qE '^[[:space:]]*cursor_trail_start_threshold[[:space:]]' "$conf"; then
        printf 'cursor_trail_start_threshold 0\n' >> "$conf"
        added=1
    fi
    [[ "$added" -eq 1 ]] && log "kitty shaders: enabled the neon trail in kitty.conf"
    if [[ -d "$CONFIG_DIR/kitty/shaders" ]] && ! has_cmd slangc; then
        warn "kitty shaders: slangc missing (shader-slang); kitty will ignore custom_shaders"
    fi
    return 0
}

sync_tree() { # src dst [extra rsync args...] : src/. -> dst/ , no-op if src missing
    local src="$1" dst="$2"; shift 2
    [[ -d "$src" ]] || return 0
    mkdir -p "$dst" 2>/dev/null || true
    if has_cmd rsync; then
        rsync -a "$@" "$src/" "$dst/" || warn "sync failed: $src -> $dst"
    else
        cp -a "$src/." "$dst/" || warn "copy failed: $src -> $dst"
    fi
    return 0
}

# --- xwww wallpaper daemon (davinci needs it) -------------------------------
if ! has_cmd xwww-daemon; then
    XWWW_PREBUILT="${X_HYPR_XWWW_BIN_DIR:-${XWWW_PREBUILT_DIR:-}}"
    if [[ -n "$XWWW_PREBUILT" && -x "$XWWW_PREBUILT/xwww" && -x "$XWWW_PREBUILT/xwww-daemon" ]]; then
        echo "== xwww (prebuilt local binaries)"
        root install -Dm755 "$XWWW_PREBUILT/xwww" "$XWWW_PREBUILT/xwww-daemon" /usr/local/bin/ || \
            warn "xwww: could not install prebuilt binaries"
    elif [[ -x "$XWWW_SRC" ]]; then
        echo "== xwww (pinned $XWWW_VERSION)"
        XWWW_VERSION="$XWWW_VERSION" bash "$XWWW_SRC" || warn "xwww installation failed (wallpaper daemon)"
    else
        warn "xwww installer not found; install it later with: dots system"
    fi
fi

# --- app configs from upstream xscriptor-colors -----------------------------
if [[ -n "$KITTY_SRC" && -d "$KITTY_SRC" ]]; then
    echo "== kitty config"
    sync_tree "$KITTY_SRC" "$CONFIG_DIR/kitty" --exclude '.git*'
    ensure_kitty_shader_config
fi
if [[ -n "$STARSHIP_SRC" && -d "$STARSHIP_SRC" ]]; then
    echo "== starship config"
    sync_tree "$STARSHIP_SRC" "$CONFIG_DIR/equisdots/starship" --exclude '.git*'
fi
if [[ -n "$NVIM_SRC" && -d "$NVIM_SRC" ]]; then
    echo "== nvim config"
    sync_tree "$NVIM_SRC" "$CONFIG_DIR/nvim" --exclude '.git*' --exclude '.github/'
fi

# Palette artifacts for the freshly deployed app configs.
if [[ -x "$BASE/theme-sync/theme-sync.sh" ]] && has_cmd python3 && has_cmd jq; then
    echo "== theme-sync (palette artifacts)"
    bash "$BASE/theme-sync/theme-sync.sh" || warn "theme-sync finished with warnings"
fi

mkdir -p "$HOME/Pictures/Screenshots" "$HOME/Pictures/Wallpapers" "$HYPR/wallpapers"

if [[ "${X_HYPR_SKIP_SYSTEM:-0}" == "1" ]]; then
    log "system pieces skipped (X_HYPR_SKIP_SYSTEM=1)"
    exit 0
fi

# --- fonts -----------------------------------------------------------------
FONT="$HOME/.local/share/fonts/HackNerdFont-Regular.ttf"
SYSTEM_FONT=""
for cand in /usr/share/fonts/HackNerdFont-Regular.ttf \
            /usr/share/fonts/TTF/HackNerdFont-Regular.ttf \
            /usr/share/fonts/hack-nerd/HackNerdFont-Regular.ttf; do
    [[ -s "$cand" ]] && { SYSTEM_FONT="$cand"; break; }
done
if [[ -z "$SYSTEM_FONT" && -d /usr/share/fonts ]]; then
    SYSTEM_FONT="$(find /usr/share/fonts -iname 'HackNerdFont-Regular.ttf' -print -quit 2>/dev/null || true)"
fi
if [[ ! -f "$FONT" && -n "$SYSTEM_FONT" && -s "$SYSTEM_FONT" ]]; then
    mkdir -p "$HOME/.local/share/fonts"
    cp -f "$SYSTEM_FONT" "$FONT" 2>/dev/null || true
fi
if [[ ! -f "$FONT" ]]; then
    echo "== font"
    mkdir -p "$HOME/.local/share/fonts"
    FONT_REF="${X_FONT_REF:-$X_APP_REF}"
    FONT_URL="${X_HYPR_FONT_URL:-https://raw.githubusercontent.com/xscriptor-colors/terminal/${FONT_REF}/assets/fonts/HackNerdFont/HackNerdFont-Regular.ttf}"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --max-time 20 -o "$FONT" "$FONT_URL" || warn "font download failed ($FONT_URL)"
    elif command -v wget >/dev/null 2>&1; then
        wget -q --timeout=20 -T 20 -O "$FONT" "$FONT_URL" || warn "font download failed ($FONT_URL)"
    else
        warn "neither curl nor wget available for font download"
    fi
    if [[ -f "$FONT" && -n "${X_HYPR_FONT_SHA256:-}" ]]; then
        actual="$(sha256sum "$FONT" | cut -d' ' -f1)"
        if [[ "$actual" != "$X_HYPR_FONT_SHA256" ]]; then
            warn "font checksum mismatch (expected $X_HYPR_FONT_SHA256, got $actual); removing"
            rm -f "$FONT"
        fi
    fi
    fc-cache -f >/dev/null 2>&1 || true
fi
if [[ -f "$FONT" ]]; then
    root bash -c "cp '$FONT' /usr/share/fonts/ 2>/dev/null; fc-cache -f >/dev/null 2>&1 || true" || true
fi

# --- SDDM login theme (upstream equisdots/login) ----------------------------
echo "== sddm login theme"
if [[ -x "$LOGIN_SRC/install.sh" ]]; then
    bash "$LOGIN_SRC/install.sh" || warn "login theme installation failed"
else
    log "login repo missing; cloning equisdots/login ($X_LOGIN_REF)"
    mkdir -p "$BASE"
    if git_clone_ref https://github.com/equisdots/login.git "$X_LOGIN_REF" "$BASE/login"; then
        bash "$BASE/login/install.sh" || warn "login theme installation failed"
    else
        warn "could not clone equisdots/login; skipping the SDDM theme"
    fi
fi

# --- PAM: quickshell lock screen --------------------------------------------
echo "== PAM (quickshell lock)"
PAM_SRC="$HYPR_SRC/config/pam.d/quickshell"
if [[ -f /etc/pam.d/quickshell ]] && grep -q "system-auth" /etc/pam.d/quickshell 2>/dev/null; then
    log "PAM service 'quickshell' already configured"
elif [[ -f "$PAM_SRC" ]]; then
    [[ -f /etc/pam.d/quickshell ]] && root cp /etc/pam.d/quickshell /etc/pam.d/quickshell.backup || true
    root tee /etc/pam.d/quickshell < "$PAM_SRC" >/dev/null || true
fi

# --- services ---------------------------------------------------------------
echo "== services"
root systemctl enable NetworkManager.service 2>/dev/null || true
hypr_sddm="${X_HYPR_ENABLE_SDDM:-auto}"
if [[ "$hypr_sddm" == "1" || "$hypr_sddm" == "true" ]] || \
   { [[ "$hypr_sddm" == "auto" ]] && has_cmd sddm; }; then
    root systemctl enable sddm.service 2>/dev/null || true
fi
root systemctl enable power-profiles-daemon.service 2>/dev/null || true
# swayosd-libinput-backend connects to the seat/D-Bus at boot and fails in a
# loop on Kavrion (the shell already renders its own OSD and swayosd-server is
# not autostarted). Keep the system unit masked like the installer does.
root systemctl disable swayosd-libinput-backend.service 2>/dev/null || true
root systemctl mask swayosd-libinput-backend.service 2>/dev/null || true
root systemctl enable bluetooth.service 2>/dev/null || true
root systemctl --global enable pipewire pipewire-pulse wireplumber 2>/dev/null || true
systemctl --user enable easyeffects.service 2>/dev/null || true

# --- NVIDIA fallback --------------------------------------------------------
# The X hardware phase owns the driver setup. Only when a GPU is present and
# no driver got installed, delegate to the upstream equisdots NVIDIA setup
# (read-only: it is the repo's own installer). When the driver is already
# there, complete the equisdots GPU-mode feature (envycontrol + sudoers rule)
# only if it is missing.
if [[ "${X_HYPR_SKIP_NVIDIA:-0}" != "1" ]] && has_cmd lspci && grep -qiE 'vga.*nvidia|3d.*nvidia' <<< "$(lspci 2>/dev/null || true)"; then
    nvidia_installed=0
    if has_cmd xpm; then
        for nvidia_pkg in nvidia nvidia-dkms nvidia-open nvidia-open-dkms; do
            if xpm query "$nvidia_pkg" 2>/dev/null | awk -v want="$nvidia_pkg" '$1 == want { found = 1 } END { exit !found }'; then
                nvidia_installed=1
                break
            fi
        done
    fi
    if [[ "$nvidia_installed" -eq 0 ]]; then
        warn "NVIDIA GPU without a driver: falling back to the equisdots NVIDIA setup"
        bash "$HYPR_SRC/install.sh" --nvidia-only -y || warn "NVIDIA fallback failed; run: sudo bash $HYPR_SRC/install.sh --nvidia-only"
    elif ! has_cmd envycontrol; then
        GPU_HELPER=""
        has_cmd xpm-aur && GPU_HELPER="xpm-aur"
        [[ -z "$GPU_HELPER" ]] && has_cmd yay && GPU_HELPER="yay"
        [[ -z "$GPU_HELPER" ]] && has_cmd paru && GPU_HELPER="paru"
        if [[ -n "$GPU_HELPER" ]]; then
            log "NVIDIA: installing envycontrol (gpu-mode.sh)"
            "$GPU_HELPER" -S --needed --noconfirm envycontrol || warn "envycontrol installation failed"
            if has_cmd envycontrol; then
                root tee /etc/sudoers.d/99-gpu-mode >/dev/null <<'EOF'
%wheel ALL=(ALL) NOPASSWD: /usr/bin/envycontrol -s *
EOF
                root chmod 440 /etc/sudoers.d/99-gpu-mode || true
            fi
        else
            warn "NVIDIA: envycontrol missing and no AUR helper; gpu-mode.sh will not switch modes"
        fi
    fi
fi

# --- ~/.local/bin on PATH ---------------------------------------------------
ensure_local_bin_path() {
    local line='export PATH="$HOME/.local/bin:$PATH"' rc added=0
    for rc in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
        [[ -f "$rc" ]] || continue
        if ! grep -q '\.local/bin' "$rc"; then
            printf '\n# equisdots: local bin\n%s\n' "$line" >> "$rc"
            log "PATH: ~/.local/bin added to $rc"
            added=1
        fi
    done
    if [[ "$added" -eq 0 && ! -f "$HOME/.profile" ]]; then
        printf '# equisdots: local bin\n%s\n' "$line" > "$HOME/.profile"
        log "PATH: created ~/.profile with ~/.local/bin"
    fi
}
ensure_local_bin_path

ensure_zsh_starship_init() {
    local rc="$HOME/.zshrc"
    [[ -f "$rc" ]] || return 0
    if grep -qF "starship init zsh" "$rc" 2>/dev/null; then
        return 0
    fi
    {
        printf '\n# x: starship prompt\n'
        printf 'command -v starship >/dev/null 2>&1 && eval "$(starship init zsh)"\n'
    } >> "$rc"
    log "starship: init line added to $rc"
}
ensure_zsh_starship_init

echo "hyprland setup complete. Reboot and select Hyprland in SDDM."
log "user-level commands available: dots, theme-sync, davinci, timex, xturing (~/.local/bin)"
log "recovery from a TTY: x setup --user (re-deploy) / dots install (payload update)"

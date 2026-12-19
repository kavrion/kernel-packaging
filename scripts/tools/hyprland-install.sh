#!/usr/bin/env bash
set -euo pipefail

# Non-interactive Hyprland/equisdots desktop setup for X Linux.
#
# The desktop stack moved to the equisdots org (hyprland, shell, palettes,
# theme-sync, davincix, timex, login) and its official installer is
# equisdots/dots. This tool is the X-specific non-interactive orchestrator:
#
#   OFFLINE (default on an installed system): the whole equisdots snapshot
#     ships inside x-scripts at $X_HYPR_CONFIG/equisdots (regenerated with
#     packaging/vendor-config.sh) and is placed exactly like `dots install`
#     does (configs, shell, palettes, engines, wrappers, login theme, PAM).
#   ONLINE (dev checkout, snapshot absent or X_HYPR_ONLINE=1): clones
#     equisdots/dots to the cache, runs `dots install` (the official placement:
#     repos, plugins, settings) and fetches the app configs (kitty/starship/
#     nvim) from xscriptor-colors.
#
# NVIDIA is owned by the X hardware phase (hardware/nvidia.sh). This tool only
# falls back to the upstream equisdots NVIDIA setup (hyprland/install.sh
# --nvidia-only) when an NVIDIA GPU is present and no driver is installed, so
# the full `dots system` phase (and its nvidia-dkms choice) never runs here.
# Nothing in the equisdots org is modified: repos are used read-only.
#
# Runs as the TARGET USER (never as root): root operations go through sudo.
#
# Env:
#   X_HYPR_CONFIG     packaged config tree (default: /usr/share/x/config)
#   X_HYPR_SOURCE     snapshot root override (tests/dev; $X_HYPR_SOURCE/equisdots)
#   X_HYPR_REF        pinned tag/commit of the equisdots/dots fallback (default: v1.0.0)
#   X_HYPR_ONLINE     1 = ignore the bundled snapshot; install the pinned online stack
#   X_APP_REF         pinned ref for app configs (kitty/starship/nvim; default: v1.0.0)
#   X_HYPR_FONT_URL   pinned Hack Nerd Font URL (defaults to X_APP_REF tag)
#   X_HYPR_FONT_SHA256 expected SHA-256 of the font (optional verification)
#   X_HYPR_XWWW_BIN_DIR local dir with xwww + xwww-daemon (offline install)
#   XWWW_VERSION      pinned xwww release tag (default: v0.13.2)
#   X_HYPR_BASE       equisdots data dir (default: ~/.local/share/equisdots)
#   X_HYPR_DRYRUN     1 = resolve the source and print the plan only
#   X_HYPR_OFFLINE    1 = force offline mode (never clone; error if no snapshot)
#   X_HYPR_KEEP_SRC   1 = keep the temporary equisdots/dots clone

source "$(dirname "${BASH_SOURCE[0]}")/../install/helpers/common.sh"
source "$(dirname "${BASH_SOURCE[0]}")/../install/helpers/pkg.sh"

if [[ "$(id -u)" -eq 0 ]]; then
    error "hyprland setup must run as the target user, not root"
fi

X_HYPR_REF="${X_HYPR_REF:-v1.0.0}"
X_APP_REF="${X_APP_REF:-v1.0.0}"
XWWW_VERSION="${XWWW_VERSION:-v0.13.2}"
X_HYPR_CONFIG="${X_HYPR_CONFIG:-/usr/share/x/config}"
BASE="${X_HYPR_BASE:-${XDG_DATA_HOME:-$HOME/.local/share}/equisdots}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/x"
CONFIG_DIR="$HOME/.config"
HYPR="$CONFIG_DIR/hypr"
QS="$HYPR/scripts/quickshell"
BIN="$HOME/.local/bin"
UPSTREAM_URL="https://github.com/equisdots/dots.git"

root() { sudo "$@"; }

# Clone a repository at a pinned tag/branch/commit (not an unpinned moving
# branch when a tag or commit is available).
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
        rm -rf "$dest" 2>/dev/null || true
        warn "pinned ref '$ref' not found for $url"
        return 1
    fi
    return 0
}

# Online mode also fetches the app configs (the snapshot is skipped). The
# normalized layout mirrors packaging/vendor-config.sh: kitty/, starship/, nvim/.
prepare_online_app_configs() {
    local ref="${X_APP_REF:-v1.0.0}" tmp="$CACHE/appconfigs"
    APP_CFG=""
    rm -rf "$tmp" 2>/dev/null || return 0
    mkdir -p "$tmp" 2>/dev/null || return 0
    if ! git_clone_ref https://github.com/xscriptor-colors/terminal.git "$ref" "$tmp/terminal"; then
        warn "app configs: could not clone xscriptor-colors/terminal ($ref)"
        return 0
    fi
    git_clone_ref https://github.com/xscriptor-colors/nvim.git "$ref" "$tmp/nvim" \
        || warn "app configs: could not clone xscriptor-colors/nvim ($ref)"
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
    APP_CFG="$tmp/x"
}

mkdir -p "$CACHE"

# --- resolve the payload source (offline snapshot first) -------------------
PAYLOAD="${X_HYPR_SOURCE:-$X_HYPR_CONFIG}"
MODE=""
CFG=""
SRC=""
DOTS_BIN=""

if [[ "${X_HYPR_ONLINE:-0}" == "1" && "${X_HYPR_OFFLINE:-0}" == "1" ]]; then
    error "X_HYPR_ONLINE and X_HYPR_OFFLINE are mutually exclusive"
fi

if [[ "${X_HYPR_ONLINE:-0}" == "1" ]]; then
    MODE="online"
    log "online mode requested (X_HYPR_ONLINE=1); ignoring the bundled snapshot"
elif [[ -d "$PAYLOAD/equisdots/hyprland" ]]; then
    CFG="$PAYLOAD"
    MODE="offline"
    log "offline payload found in packaged tree: $CFG/equisdots"
elif [[ "${X_HYPR_OFFLINE:-0}" == "1" ]]; then
    error "offline mode requested but no equisdots snapshot at $PAYLOAD/equisdots"
else
    MODE="online"
fi

# Dry-run resolves the mode and prints the plan without touching the network.
if [[ "${X_HYPR_DRYRUN:-0}" == "1" ]]; then
    if [[ "$MODE" == "offline" ]]; then
        log "dry-run: install deps + deploy the equisdots snapshot from $CFG (offline) + login/PAM/services"
    else
        log "dry-run: clone equisdots/dots + install deps + deploy the payload + app configs + login/PAM/services"
    fi
    exit 0
fi

if [[ "$MODE" == "online" ]]; then
    SRC="$(mktemp -d "$CACHE/equisdots-dots.XXXXXX")"
    [[ "${X_HYPR_KEEP_SRC:-0}" != "1" ]] && trap 'rm -rf "$SRC"' EXIT
    log "cloning $UPSTREAM_URL (pinned ref $X_HYPR_REF)"
    git_clone_ref "$UPSTREAM_URL" "$X_HYPR_REF" "$SRC/dots" || \
        error "could not clone $UPSTREAM_URL at pinned ref $X_HYPR_REF"
    DOTS_BIN="$SRC/dots/dots"
fi

# Payload paths per mode. The offline tree mirrors the ~/.local/share/equisdots
# layout of `dots install` (equisdots/<repo>).
if [[ "$MODE" == "offline" ]]; then
    HYPR_SRC="$CFG/equisdots/hyprland"
    LOGIN_SRC="$CFG/equisdots/login"
    XWWW_SRC="$CFG/equisdots/dots/scripts/install-xwww.sh"
    KITTY_SRC="$CFG/kitty"
    STARSHIP_SRC="$CFG/starship"
    NVIM_SRC="$CFG/nvim"
else
    prepare_online_app_configs
    HYPR_SRC="$BASE/hyprland"
    LOGIN_SRC="$BASE/login"
    XWWW_SRC="$BASE/dots/scripts/install-xwww.sh"
    if [[ -n "$APP_CFG" ]]; then
        KITTY_SRC="$APP_CFG/kitty"
        STARSHIP_SRC="$APP_CFG/starship"
        NVIM_SRC="$APP_CFG/nvim"
    else
        KITTY_SRC=""
        STARSHIP_SRC=""
        NVIM_SRC=""
    fi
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
        # Two independent source builds at -j2 each fit in the 9-14 GB band.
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
    hyprland hypridle hyprpolkitagent xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk xdg-desktop-portal-wlr qt5-wayland qt6-wayland
    qt5ct qt6ct polkit-kde-agent xorg-xwayland
    rofi rofi-emoji jq imagemagick librsvg
    kitty starship shader-slang
    dunst grim slurp wl-clipboard cliphist brightnessctl ddcutil pamixer
    playerctl hyprpicker libnotify iproute2 pciutils rust pavucontrol
    networkmanager sddm pipewire pipewire-alsa pipewire-pulse wireplumber
    network-manager-applet blueman bluez bluez-utils xdg-utils xdg-user-dirs
    wget curl rsync git base-devel gnome-keyring seahorse kwallet5 libsecret
    noto-fonts noto-fonts-emoji noto-fonts-cjk adw-gtk-theme papirus-icon-theme
    nautilus gvfs gvfs-mtp cava zbar fd ripgrep socat inotify-tools acpi iw
    lm_sensors bc python python-websockets qt6-websockets ffmpeg fastfetch
    satty yq wmctrl power-profiles-daemon easyeffects lsp-plugins
    gpu-screen-recorder qt5-quickcontrols qt5-quickcontrols2
    qt5-graphicaleffects unzip
)

AUR=(
    quickshell-git swayosd-git bibata-cursor-theme mpvpaper
    networkmanager-dmenu-git
)

# The config targets quickshell-git/swayosd-git; drop the official releases
# first so the AUR versions can be installed without conflicts. (The upstream
# list also names rofi-wayland, which no longer exists: the official rofi 2.x
# is Wayland-capable and is what this tool installs.)
x_pkg_remove quickshell swayosd 2>/dev/null || true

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
        # Hand the whole set to the helper in one transaction. xpm-aur can
        # build independent AUR bases concurrently (and resolve their shared
        # dependencies once) instead of paying a chroot bootstrap per package.
        echo "== aur: ${#AUR[@]} package(s) with $HELPER (jobs: $AUR_JOBS)"
        if [[ "$HELPER" == "xpm-aur" ]]; then
            "$HELPER" -j "$AUR_JOBS" -S --needed --noconfirm "${AUR[@]}" ||                 warn "some AUR packages failed"
        else
            "$HELPER" -S --needed --noconfirm "${AUR[@]}" ||                 warn "some AUR packages failed"
        fi
    else
        warn "no AUR helper available; AUR packages skipped"
    fi
fi

fi

# --- user payload: mirror `dots install` (offline) or delegate to dots -----
# Every deploy step is best-effort: a failure is warned and the run continues
# so the user-level commands (~/.local/bin) always end up available.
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

# Stage a vendored repo into BASE unless a managed (git) clone already exists.
stage_repo() { # name [source-name]
    local name="$1" srcname="${2:-$1}"
    local src="$CFG/equisdots/$srcname" dst="$BASE/$name"
    [[ -d "$src" ]] || return 0
    if [[ -d "$dst/.git" ]]; then
        log "payload: keeping the managed clone of $name"
        return 0
    fi
    sync_tree "$src" "$dst" --exclude '.git*' --exclude 'docs/'
}

# engine/meta wrappers in ~/.local/bin (same contract as `dots install`).
# Written right after staging so the commands survive a later deploy failure.
write_wrappers() {
    mkdir -p "$BIN" 2>/dev/null || return 0
    cat > "$BIN/theme-sync" <<WRAP
#!/usr/bin/env bash
# equisdots · theme-sync wrapper (engine lives in its own repo)
exec "$BASE/theme-sync/theme-sync.sh" "\$@"
WRAP
    cat > "$BIN/davinci" <<WRAP
#!/usr/bin/env bash
# equisdots · davinci wrapper (kernel lives in its own repo)
exec "$BASE/davinci/davinci.sh" "\$@"
WRAP
    # Compatibility alias for the old wrapper name.
    cat > "$BIN/davincix" <<WRAP
#!/usr/bin/env bash
# equisdots · davincix compatibility wrapper
exec "$BASE/davinci/davinci.sh" "\$@"
WRAP
    cat > "$BIN/dots" <<WRAP
#!/usr/bin/env bash
# equisdots · dots wrapper (meta installer lives in its own repo)
exec "$BASE/dots/dots" "\$@"
WRAP
    cat > "$BIN/timex" <<WRAP
#!/usr/bin/env bash
# equisdots · timex wrapper (engine lives in its own repo)
exec "$BASE/timex/core/timex.sh" "\$@"
WRAP
    chmod +x "$BIN/theme-sync" "$BIN/davinci" "$BIN/davincix" "$BIN/dots" "$BIN/timex" 2>/dev/null || true
}

deploy_offline_plugin() { # id src-dir
    local id="$1" src="$2" srcid defaults
    [[ -f "$src/plugin.json" ]] || return 0
    if has_cmd jq; then
        srcid="$(jq -r '.id // empty' "$src/plugin.json" 2>/dev/null || true)"
        [[ -z "$srcid" || "$srcid" == "$id" ]] || {
            warn "plugin $id: manifest declares id '$srcid'; skipping"
            return 0
        }
    fi
    log "plugin $id: UI -> $QS/ui/plugins/$id"
    sync_tree "$src" "$QS/ui/plugins/$id" --delete --exclude '.git*' --exclude 'docs/'
    mkdir -p "$HYPR/plugins/$id" 2>/dev/null || return 0
    cp -f "$src/plugin.json" "$HYPR/plugins/$id/plugin.json"
    if [[ -f "$src/hypr.lua" ]]; then
        cp -f "$src/hypr.lua" "$HYPR/plugins/$id/hypr.lua"
    fi
    if [[ -d "$src/scripts" ]]; then
        sync_tree "$src/scripts" "$HYPR/plugins/$id/scripts" --exclude '.git*'
        find "$HYPR/plugins/$id/scripts" -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
    fi
    if has_cmd jq; then
        defaults="$(jq -r '.defaults // empty' "$src/plugin.json" 2>/dev/null || true)"
        if [[ -n "$defaults" && -f "$src/$defaults" ]]; then
            cp -f "$src/$defaults" "$HYPR/plugins/$id/defaults.json" 2>/dev/null || true
            [[ -f "$HYPR/plugins/$id/settings.json" ]] ||                 cp -f "$src/$defaults" "$HYPR/plugins/$id/settings.json" 2>/dev/null || true
        fi
    fi
    log "plugin $id: runtime -> $HYPR/plugins/$id"
}

offline_payload() {
    log "payload: staging the equisdots snapshot into $BASE"
    mkdir -p "$BASE" 2>/dev/null || true
    # Migrate the old davincix directory name to the upstream davinci layout.
    if [[ -d "$BASE/davincix" && ! -d "$BASE/davinci" ]]; then
        mv "$BASE/davincix" "$BASE/davinci" 2>/dev/null || true
    fi
    stage_repo dots
    stage_repo hyprland
    stage_repo shell
    stage_repo palettes
    stage_repo theme-sync
    stage_repo davinci davincix
    stage_repo timex
    stage_repo login
    write_wrappers
    find "$BASE/timex" -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
    find "$BASE/davinci" -name '*.sh' -exec chmod +x {} + 2>/dev/null || true

    # hyprland: config + app configs + scripts (mirrors dots sync_repo)
    log "hyprland: config -> $HYPR"
    sync_tree "$HYPR_SRC/config/hypr" "$HYPR" --exclude 'docs/' --exclude '.git*'
    local c
    for c in rofi dunst cava; do
        sync_tree "$HYPR_SRC/config/$c" "$CONFIG_DIR/$c" --exclude '.git*'
    done
    mkdir -p "$HYPR/scripts" 2>/dev/null || true
    sync_tree "$HYPR_SRC/scripts" "$HYPR/scripts" --exclude '.git*'
    chmod +x "$HYPR/scripts"/*.sh 2>/dev/null || true

    # Purge legacy artifacts from the pre-equisdots layout.
    rm -rf "$HYPR/scripts/themesync"
    rm -f "$HYPR/scripts/theme-sync.sh" "$HYPR/scripts/sddm-colors.sh" \
          "$HYPR/sddm-colors.sh" "$HYPR/sddm-colors.qml"

    # Monthly dotfiles check (systemd --user timer, user-level).
    if [[ -x "$HYPR/scripts/dotfiles-update.sh" ]] && has_cmd systemctl; then
        bash "$HYPR/scripts/dotfiles-update.sh" --install-timer >/dev/null 2>&1 || true
    fi

    # shell: Quickshell UI -> quickshell/ (palettes are a frozen contract and
    # survive under dock/; rsync --delete purges stale shell files when present).
    log "shell: quickshell -> $QS"
    sync_tree "$BASE/shell" "$QS" --delete --exclude '.git*' --exclude 'docs/' \
        --exclude 'dock/' --exclude 'ui/plugins/' --exclude 'plugins-registry.json'
    find "$QS" -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
    local pdir id
    for pdir in "$BASE"/*; do
        [[ -f "$pdir/plugin.json" ]] || continue
        id="$(basename "$pdir")"
        deploy_offline_plugin "$id" "$pdir" || true
    done

    # palettes -> quickshell/dock/palettes (the old index.json is regenerated
    # from the palettes repo, which is now the owner of the ordered list).
    log "palettes -> $QS/dock/palettes"
    mkdir -p "$QS/dock/palettes" 2>/dev/null || true
    rm -f "$QS/dock/palettes/index.json"
    cp -f "$BASE/palettes"/*.json "$QS/dock/palettes/" 2>/dev/null || true

    # settings.json is ALWAYS default_settings.json + the user's values.
    if [[ ! -f "$HYPR/settings.json" && -f "$HYPR/default_settings.json" ]]; then
        cp "$HYPR/default_settings.json" "$HYPR/settings.json" 2>/dev/null || true
        log "settings.json seeded from default_settings.json"
    fi
    if [[ -f "$HYPR/settings.json" && -f "$HYPR/default_settings.json" ]] \
       && has_cmd jq; then
        local tmp
        tmp="$(mktemp)"
        if jq --slurpfile def "$HYPR/default_settings.json" '
            (if (has("dock") and (has("bar") | not)) then .bar = .dock else . end)
            | del(.dock, .serpbar, .openGuideAtStartup, .topbarHelpIcon, .monitors)
            | $def[0] * .
        ' "$HYPR/settings.json" > "$tmp" 2>/dev/null; then
            mv "$tmp" "$HYPR/settings.json"
        else
            rm -f "$tmp"
            warn "settings.json could not be migrated (left untouched)"
        fi
    fi
}

# kitty custom shaders: the vendored snapshot ships shaders/ next to the
# config (which already wires custom_shaders/cursor_trail). Ensure the keys are
# present (idempotent) and warn when the shader compiler is missing, since kitty
# disables custom_shaders silently in that case.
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

if [[ "$MODE" == "offline" ]]; then
    offline_payload
else
    log "payload: running the official installer (equisdots/dots install)"
    bash "$DOTS_BIN" install || warn "dots install finished with warnings"
fi

# The shell imports `sdk` from core/ (equisdots/plugin-sdk/qml); the snapshot
# vendors it at shell/core/sdk. Keep a small fallback error visible if a
# refreshed snapshot ever loses it.
if [[ ! -s "$QS/core/sdk/PluginHost.qml" || ! -s "$QS/core/sdk/qmldir" ]]; then
    warn "quickshell plugin SDK missing under $QS/core/sdk (copy equisdots/plugin-sdk/qml into the snapshot)"
fi

# dots deploys the plugin install registry from equisdots/plugins; offline
# snapshots without the hub still need a valid (empty) registry so the shell
# Plugins page does not warn.
ensure_plugins_registry() {
    local reg="$QS/plugins-registry.json" tmp=""
    mkdir -p "$QS" 2>/dev/null || true
    if [[ -s "$BASE/plugins/registry.json" ]]; then
        cp -f "$BASE/plugins/registry.json" "$reg" 2>/dev/null || true
        return 0
    fi
    if has_cmd jq; then
        tmp="$(mktemp)"
        local entries='[]' pdir
        for pdir in "$BASE"/*; do
            [[ -f "$pdir/plugin.json" ]] || continue
            if jq -e '.id | type == "string" and length > 0' "$pdir/plugin.json" >/dev/null 2>&1; then
                entries="$(jq --argjson e "$(jq -c '{id, name, version, author, description, type}' "$pdir/plugin.json")" '. + [$e]' <<<"$entries")"
            fi
        done
        if jq -n --argjson entries "$entries" '{version: 1, plugins: $entries}' > "$tmp" 2>/dev/null; then
            mv -f "$tmp" "$reg"
            log "plugins: registry seeded from local plugin manifests -> $reg"
            return 0
        fi
        rm -f "$tmp"
    fi
    if [[ ! -s "$reg" ]] || { has_cmd jq && ! jq -e . "$reg" >/dev/null 2>&1; }; then
        warn "plugins-registry.json is invalid or missing; seeding an empty registry"
        cat > "$reg" <<'EOF'
{
  "version": 1,
  "plugins": []
}
EOF
    fi
}
ensure_plugins_registry

# Default wallpaper: the shell's glass/lock surfaces read
# ~/.cache/quickshell/wallpaper_picker/current_wallpaper.png, and init.sh
# picks a file from ~/.config/hypr/wallpapers on first session. Seed both a
# default image in Pictures/Wallpapers + hypr/wallpapers and the cache copy so
# a fresh desktop has no missing-file warnings.
ensure_default_wallpaper() {
    local name="kavrion-default.png"
    local pics="$HOME/Pictures/Wallpapers" hypr_wall="$HYPR/wallpapers"
    local cache="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/wallpaper_picker"
    local src="" cand
    mkdir -p "$pics" "$hypr_wall" "$cache" 2>/dev/null || true
    for cand in \
        "$hypr_wall/$name" \
        "${X_HYPR_CONFIG:-/usr/share/x/config}/equisdots/hyprland/config/hypr/wallpapers/$name" \
        "$PAYLOAD/equisdots/hyprland/config/hypr/wallpapers/$name"; do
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

# --- xwww wallpaper daemon (davinci needs it) -------------------------------
# Offline installs may provide a trusted local directory with the two
# binaries; otherwise the pinned installer downloads and verifies its release
# (source build fallback) into /usr/local/bin.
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

# --- app configs from the snapshot (kitty/starship/nvim) --------------------
if [[ -n "$KITTY_SRC" && -d "$KITTY_SRC" ]]; then
    echo "== kitty config"
    sync_tree "$KITTY_SRC" "$CONFIG_DIR/kitty" --exclude '.git*'
    ensure_kitty_shader_config
fi
if [[ -n "$STARSHIP_SRC" && -d "$STARSHIP_SRC" ]]; then
    echo "== starship config"
    # Canonical root expected by theme-sync (~/.config/equisdots/starship).
    sync_tree "$STARSHIP_SRC" "$CONFIG_DIR/equisdots/starship" --exclude '.git*'
fi
if [[ -n "$NVIM_SRC" && -d "$NVIM_SRC" ]]; then
    echo "== nvim config"
    sync_tree "$NVIM_SRC" "$CONFIG_DIR/nvim" --exclude '.git*' --exclude '.github/'
fi

# Palette artifacts for the freshly deployed app configs (offline snapshot or
# online clones; theme-sync is present in both after the payload step).
if [[ -x "$BASE/theme-sync/theme-sync.sh" ]] && has_cmd python3 && has_cmd jq; then
    echo "== theme-sync (palette artifacts)"
    bash "$BASE/theme-sync/theme-sync.sh" || warn "theme-sync finished with warnings"
fi

mkdir -p "$HOME/Pictures/Screenshots" "$HOME/Pictures/Wallpapers" "$HYPR/wallpapers"

# --- version state ----------------------------------------------------------
if [[ -f "$HYPR_SRC/updates.json" ]] && has_cmd jq; then
    V="$(jq -r '.version // empty' "$HYPR_SRC/updates.json" 2>/dev/null || true)"
fi
V="${V:-x-1}"
mkdir -p "$HOME/.local/state"
printf 'LOCAL_VERSION="%s"\n' "$V" > "$HOME/.local/state/equisdots-version"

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

# --- SDDM login theme (equisdots/login) -------------------------------------
echo "== sddm login theme"
if [[ -x "$LOGIN_SRC/install.sh" ]]; then
    bash "$LOGIN_SRC/install.sh" || warn "login theme installation failed"
elif [[ "$MODE" == "online" ]]; then
    log "login repo not found; cloning equisdots/login..."
    mkdir -p "$BASE"
    if git_clone_ref https://github.com/equisdots/login.git "${X_LOGIN_REF:-$X_HYPR_REF}" "$BASE/login" 2>/dev/null; then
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
if has_cmd lspci && grep -qiE 'vga.*nvidia|3d.*nvidia' <<< "$(lspci 2>/dev/null || true)"; then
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
# The dots/timex/davincix/theme-sync wrappers live in ~/.local/bin; make them
# reachable from interactive shells and TTY logins even when the desktop did
# not start (so the stack can be repaired with: dots install / x setup --user).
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

# zsh: the full profile ships grml-zsh-config, whose own /etc/skel/.zshrc was
# seeded at useradd time, so the X seed never lands. Append the starship init
# line idempotently (preserves grml's setup; no-op without starship).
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
log "user-level commands available: dots, theme-sync, davinci, davincix, timex (~/.local/bin)"
log "recovery from a TTY: x setup --user (re-deploy) / dots install (payload update)"

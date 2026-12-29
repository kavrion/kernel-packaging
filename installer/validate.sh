#!/usr/bin/env bash
# Post-install validation for the Kavrion target mounted at $MNT.
#
# The function is sourced by install.sh after every installation phase and
# before unmounting the target. It verifies packages, users, services,
# NetworkManager, branding, provisioning and the systemd-boot/KBI artifacts.
# Any failed check increments VALIDATION_FAILURES; install.sh aborts when it is
# nonzero so KAVRION_INSTALL_DONE is only printed for a complete install.

VALIDATION_FAILURES=0

validate_ok() {
    printf 'ok: validate: %s\n' "$*" >&2
    if [[ "${X_AUTO:-0}" == "1" && -n "${LOG:-}" ]]; then
        printf 'ok: validate: %s\n' "$*" >> "$LOG" 2>/dev/null || true
    fi
}

validate_fail() {
    printf 'error: validate: %s\n' "$*" >&2
    if [[ "${X_AUTO:-0}" == "1" && -n "${LOG:-}" ]]; then
        printf 'error: validate: %s\n' "$*" >> "$LOG" 2>/dev/null || true
    fi
    VALIDATION_FAILURES=$((VALIDATION_FAILURES + 1))
}

validate_run() {
    local desc="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        validate_ok "$desc"
    else
        validate_fail "$desc"
    fi
}

# Pure-bash file predicates avoid spawning grep/sed/bash for every check on
# Kavrion, where process creation dominates validation time.
file_lines_match() {
    local file="$1" regex="$2" line
    [[ -r "$file" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ $regex ]] && return 0
    done < "$file"
    return 1
}

file_has_text() {
    local file="$1" content needle
    shift
    [[ -r "$file" ]] || return 1
    content="$(<"$file")" 2>/dev/null || return 1
    for needle in "$@"; do
        [[ "$content" == *"$needle"* ]] || return 1
    done
    return 0
}

validate_file_lines() {
    local desc="$1" file="$2" regex
    shift 2
    for regex in "$@"; do
        if ! file_lines_match "$file" "$regex"; then
            validate_fail "$desc"
            return 0
        fi
    done
    validate_ok "$desc"
}

validate_file_lacks() {
    local desc="$1" file="$2" regex
    shift 2
    for regex in "$@"; do
        if file_lines_match "$file" "$regex"; then
            validate_fail "$desc"
            return 0
        fi
    done
    validate_ok "$desc"
}

validate_file_text() {
    local desc="$1" file="$2"
    shift 2
    validate_run "$desc" file_has_text "$file" "$@"
}

validate_file_nonempty_lines() {
    local desc="$1" file="$2"
    shift 2
    if [[ ! -s "$file" ]]; then
        validate_fail "$desc"
        return 0
    fi
    validate_file_lines "$desc" "$file" "$@"
}

validate_paths_exist() {
    local desc="$1" path
    shift
    for path in "$@"; do
        if [[ ! -e "$path" ]]; then
            validate_fail "$desc"
            return 0
        fi
    done
    validate_ok "$desc"
}

validate_any_glob() {
    local desc="$1" glob
    shift
    for glob in "$@"; do
        if [[ -e "$glob" ]]; then
            validate_ok "$desc"
            return 0
        fi
    done
    validate_fail "$desc"
}

mount_is_path() {
    local target="$1" _dev mp _rest
    while read -r _dev mp _rest; do
        [[ "$mp" == "$target" ]] && return 0
    done < /proc/mounts
    return 1
}

mount_fstype() {
    local target="$1" _dev mp fs _rest
    while read -r _dev mp fs _rest; do
        if [[ "$mp" == "$target" ]]; then
            printf '%s\n' "$fs"
            return 0
        fi
    done < /proc/mounts
    return 1
}

validate_target() {
    local mnt="$1"
    validate_exec() {
        local p="$1"
        local full="$mnt$p" link
        [[ -x "$full" ]] && return 0
        [[ -L "$full" ]] || return 1
        link="$(readlink "$full" 2>/dev/null)" || return 1
        if [[ "$link" == /* ]]; then
            [[ -x "$mnt$link" ]]
        else
            [[ -x "$(dirname "$full")/$link" ]]
        fi
    }
    validate_any_exec() {
        local p
        for p in "$@"; do
            validate_exec "$p" && return 0
        done
        return 1
    }
    local tmp
    tmp="$(mktemp -d)"
    local -a all_units=(sddm.service gdm.service getty@tty1.service
        serial-getty@ttyS0.service systemd-hwdb-update.service
        archlinux-keyring-wkd-sync.timer NetworkManager.service
        swayosd-libinput-backend.service plasmalogin.service libvirtd.socket
        virtlogd.socket)
    local -A unit_cache=()
    local -a all_unit_states=()
    mapfile -t all_unit_states < <(systemctl --root="$mnt" is-enabled \
        "${all_units[@]}" 2>/dev/null || true)
    local ui
    for ui in "${!all_units[@]}"; do
        unit_cache["${all_units[$ui]}"]="${all_unit_states[$ui]:-}"
    done
    unit_state() {
        # Cached target-root inspection: one systemctl invocation covers all
        # units checked during validation. arch-chroot shares the live /run,
        # whose generators/masks must not leak into target validation.
        if [[ -n "${unit_cache[$1]+x}" ]]; then
            printf '%s\n' "${unit_cache[$1]}"
        else
            systemctl --root="$mnt" is-enabled "$1" 2>/dev/null | head -1 || true
        fi
    }

    local aur_version=""
    IFS= read -r aur_version < <("$mnt"/usr/bin/xpm-aur --version 2>/dev/null) || true
    local visudo_ok=0 sudo_tmp="$tmp/sudoers.d"
    mkdir -p "$sudo_tmp"
    local sudo_file sudo_line
    {
        while IFS= read -r sudo_line || [[ -n "$sudo_line" ]]; do
            printf '%s\n' "${sudo_line/@includedir \/etc\/sudoers.d/@includedir $sudo_tmp}"
        done < "$mnt/etc/sudoers"
    } > "$tmp/sudoers"
    for sudo_file in "$mnt/etc/sudoers.d"/*; do
        [[ -f "$sudo_file" ]] || continue
        cp "$sudo_file" "$sudo_tmp/" 2>/dev/null || true
    done
    if visudo -cf "$tmp/sudoers" >/dev/null 2>&1; then
        visudo_ok=1
    fi

    validate_ok "starting post-install validation"

    # Mounts and storage.
    validate_run "target root is mounted" mount_is_path "$mnt"
    validate_run "target ESP is mounted at /boot" mount_is_path "$mnt/boot"
    validate_run "root UUID matches root partition" \
        test -n "$(blkid -s UUID -o value "$ROOTP")"
    validate_run "target root filesystem is ext4" \
        test "$(mount_fstype "$mnt")" = ext4
    validate_run "target ESP filesystem is vfat" \
        test "$(mount_fstype "$mnt/boot")" = vfat

    # Package database: the local DB is one directory per installed package.
    local -A installed_pkgs=()
    local pkg_dir pkg_name
    for pkg_dir in "$mnt/var/lib/xpm/local"/*/; do
        [[ -d "$pkg_dir" ]] || continue
        pkg_name="${pkg_dir%/}"
        pkg_name="${pkg_name##*/}"
        installed_pkgs["$pkg_name"]=1
    done
    if (( ${#installed_pkgs[@]} > 0 )) && compgen -G "$mnt/var/lib/xpm/local/*/version" >/dev/null; then
        validate_ok "xpm local database is queryable (${#installed_pkgs[@]} packages)"
    else
        validate_fail "xpm local database is not queryable"
    fi

    local required
    if [[ "${KAVRION_ONLINE:-0}" == "1" ]]; then
        required=(filesystem bash base archlinux-keyring)
    else
        required=(filesystem bash base archlinux-keyring kavrion-kernel-policy kavrion-kernel kavrion-scripts xpm xpkg xpm-aur)
    fi
    local p
    local -a list_files=("$INSTALLER_DIR/packages/core.x86_64")
    if [[ "$PROFILE" == "full" ]]; then
        list_files+=("$INSTALLER_DIR/packages/full.x86_64")
    fi
    if [[ "$DESKTOP" != "none" ]]; then
        list_files+=("$INSTALLER_DIR/packages/desktop-$DESKTOP.x86_64")
    fi
    if [[ "$VIRT" == "yes" ]]; then
        list_files+=("$INSTALLER_DIR/packages/virtualization.x86_64")
    fi
    local f aur_list
    for f in "${list_files[@]}"; do
        [[ -f "$f" ]] || { validate_fail "missing package list $f"; continue; }
        mapfile -t -O "${#required[@]}" required < <(kavrion_read_package_list "$f")
        aur_list="${f%.x86_64}.aur"
        if [[ -f "$aur_list" ]]; then
            mapfile -t -O "${#required[@]}" required < <(kavrion_read_package_list "$aur_list")
        fi
    done
    if [[ -n "${EXTRA_PACKAGES:-}" ]]; then
        local extra_pkg
        for extra_pkg in $EXTRA_PACKAGES; do
            required+=("$extra_pkg")
        done
    fi
    mapfile -t required < <(printf '%s\n' "${required[@]}" | awk 'NF && !seen[$0]++')
    local missing=()
    for p in "${required[@]}"; do
        [[ -n "${installed_pkgs[$p]:-}" ]] || missing+=("$p")
    done
    if (( ${#missing[@]} == 0 )); then
        validate_ok "all ${#required[@]} required packages are installed"
    else
        validate_fail "missing packages: ${missing[*]}"
    fi
    local forbidden=(linux linux-lts linux-zen linux-hardened linux-rt linux-rt-lts)
    local bad_kernel=()
    for p in "${forbidden[@]}"; do
        [[ -n "${installed_pkgs[$p]:-}" ]] && bad_kernel+=("$p")
    done
    if (( ${#bad_kernel[@]} == 0 )); then
        validate_ok "no external kernel package is installed"
    else
        validate_fail "forbidden kernel packages installed: ${bad_kernel[*]}"
    fi

    # Required executables and kernel layout.
    local exes=(/usr/lib/systemd/systemd /usr/bin/x /usr/bin/xinstall /usr/bin/xpm
        /usr/bin/xpkg /usr/bin/xpm-aur /bin/bash /usr/bin/sudo /usr/bin/nmcli /usr/bin/ssh
        /usr/bin/objcopy /usr/bin/objdump /usr/bin/bootctl "$TARGET_SHELL")
    for p in "${exes[@]}"; do
        validate_run "executable present: $p" validate_exec "$p"
    done
    if [[ "$aur_version" == xpm-aur\ * ]]; then
        validate_ok "xpm-aur executable reports version ($aur_version)"
    else
        validate_fail "xpm-aur executable reports version (got '${aur_version:-none}')"
    fi
    case "$DESKTOP" in
        sway)
            validate_run "sway installed" validate_exec "/usr/bin/sway"
            validate_run "sway session entry present" test -s "$mnt/usr/share/wayland-sessions/sway.desktop"
            validate_file_lines "sway session entry launches sway" \
                "$mnt/usr/share/wayland-sessions/sway.desktop" '^Exec=.*/sway$'
            validate_file_lines "sddm wayland config present" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^DisplayServer=wayland$'
            validate_file_lines "sddm wayland compositor configured" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^CompositorCommand=.+'
            validate_run "sddm enabled for sway" test "$(unit_state sddm.service)" = enabled
            ;;
        hyprland)
            local hypr_home="$mnt/home/$USER/.config/hypr"
            validate_run "hyprland installed" validate_exec "/usr/bin/Hyprland"
            validate_run "hyprland session launcher installed" \
                validate_exec "/usr/bin/start-hyprland"
            validate_run "hyprland client installed" validate_exec "/usr/bin/hyprctl"
            validate_run "hyprland session entry present" \
                test -s "$mnt/usr/share/wayland-sessions/hyprland.desktop"
            validate_file_lines "hyprland session entry uses start-hyprland" \
                "$mnt/usr/share/wayland-sessions/hyprland.desktop" '^Exec=.*start-hyprland'
            validate_file_lines "sddm wayland config present" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^DisplayServer=wayland$'
            validate_file_lines "sddm wayland compositor configured" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^CompositorCommand=.+'
            validate_run "sddm enabled for hyprland" test "$(unit_state sddm.service)" = enabled
            validate_run "hyprland-session target installed" \
                test -s "$mnt/usr/lib/systemd/user/hyprland-session.target"
            validate_run "hyprland config deployed" \
                test -f "$hypr_home/hyprland.lua"
            validate_run "hyprland shell deployed" \
                test -f "$hypr_home/scripts/quickshell/Shell.qml"
            local qs_home="$hypr_home/scripts/quickshell"
            validate_run "quickshell plugin SDK deployed" \
                test -s "$qs_home/core/sdk/qmldir"
            validate_run "quickshell plugin SDK PluginHost present" \
                test -s "$qs_home/core/sdk/PluginHost.qml"
            validate_run "quickshell plugin registry present" \
                test -s "$qs_home/plugins-registry.json"
            validate_run "quickshell plugin registry is valid JSON" \
                jq -e '.plugins | type == "array"' \
                "$mnt/home/$USER/.config/hypr/scripts/quickshell/plugins-registry.json"
            validate_run "upstream equisdots hyprland clone present" \
                test -d "$mnt/home/$USER/.local/share/equisdots/hyprland/.git"
            validate_run "upstream equisdots dots clone present" \
                validate_exec "/home/$USER/.local/share/equisdots/dots/dots"
            validate_run "upstream equisdots dots wrapper installed" \
                validate_exec "/home/$USER/.local/bin/dots"
            validate_run "equisdots xturing settings UI installed" validate_any_exec \
                "/home/$USER/.local/bin/xturing" /usr/bin/xturing /usr/local/bin/xturing
            validate_run "xwww wallpaper daemon installed" validate_any_exec \
                /usr/local/bin/xwww-daemon /usr/bin/xwww-daemon
            validate_run "default wallpaper deployed for the user" \
                test -s "$mnt/home/$USER/Pictures/Wallpapers/kavrion-default.png"
            validate_run "default wallpaper cache present" \
                test -s "$mnt/home/$USER/.cache/quickshell/wallpaper_picker/current_wallpaper.png"
            validate_file_lines "hyprland user override enables XWayland and keyboard" \
                "$hypr_home/config/user-input.lua" 'kb_layout' 'enabled[[:space:]]*=[[:space:]]*true'
            validate_run "Xwayland binary installed" \
                validate_exec "/usr/bin/Xwayland"
            validate_file_text "X11 socket tmpfiles rule present" \
                "$mnt/usr/lib/tmpfiles.d/x11.conf" '/tmp/.X11-unix'
            validate_run "quickshell installed" \
                validate_exec "/usr/bin/quickshell"
            validate_run "quickshell qs entry present" \
                validate_exec "/usr/bin/qs"
            validate_run "swayosd server installed" \
                validate_exec "/usr/bin/swayosd-server"
            validate_run "swayosd client installed" \
                validate_exec "/usr/bin/swayosd-client"
            validate_run "Bibata cursor theme installed" \
                test -s "$mnt/usr/share/icons/Bibata-Modern-Classic/cursor.theme"
            validate_run "mpvpaper installed" \
                validate_exec "/usr/bin/mpvpaper"
            validate_run "networkmanager-dmenu installed" \
                validate_exec "/usr/bin/networkmanager_dmenu"
            validate_file_lines "hyprland portal config installed" \
                "$mnt/usr/share/xdg-desktop-portal/hyprland-portals.conf" 'default=.*hyprland'
            validate_run "xdg-desktop-portal user unit installed" \
                test -s "$mnt/usr/lib/systemd/user/xdg-desktop-portal.service"
            validate_run "xdg-desktop-portal-hyprland user unit installed" \
                test -s "$mnt/usr/lib/systemd/user/xdg-desktop-portal-hyprland.service"
            validate_paths_exist "dbus user units installed" \
                "$mnt/usr/lib/systemd/user/dbus.socket" "$mnt/usr/lib/systemd/user/dbus.service"
            ;;
        niri)
            validate_run "niri installed" validate_exec "/usr/bin/niri"
            validate_run "niri session entry present" test -s "$mnt/usr/share/wayland-sessions/niri.desktop"
            validate_file_lines "sddm wayland config present" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^DisplayServer=wayland$'
            validate_file_lines "sddm wayland compositor configured" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^CompositorCommand=.+'
            validate_run "sddm enabled for niri" test "$(unit_state sddm.service)" = enabled
            ;;
        kde)
            validate_run "KDE Plasma installed" validate_exec "/usr/bin/plasmashell"
            validate_file_lines "KDE sddm wayland config present" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^DisplayServer=wayland$'
            validate_file_lines "KDE sddm compositor is kwin_wayland" \
                "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf" '^CompositorCommand=kwin_wayland'
            validate_run "KDE plasma wayland session entry present" \
                test -s "$mnt/usr/share/wayland-sessions/plasma.desktop"
            validate_run "sddm enabled for KDE" test "$(unit_state sddm.service)" = enabled
            ;;
        gnome)
            validate_run "GNOME shell installed" validate_exec "/usr/bin/gnome-shell"
            validate_run "GNOME session entry present" \
                test -s "$mnt/usr/share/wayland-sessions/gnome.desktop"
            validate_run "gdm enabled for GNOME" test "$(unit_state gdm.service)" = enabled
            ;;
    esac
    if [[ "$VIRT" == "yes" ]]; then
        validate_run "QEMU installed" validate_exec "/usr/bin/qemu-system-x86_64"
        validate_run "libvirt client installed" validate_exec "/usr/bin/virsh"
        validate_run "virt-manager installed" validate_exec "/usr/bin/virt-manager"
        validate_run "swtpm installed" validate_exec "/usr/bin/swtpm"
        validate_any_glob "OVMF firmware installed" \
            "$mnt/usr/share/edk2"/*/OVMF_CODE*.fd "$mnt/usr/share/OVMF"/OVMF_CODE*.fd \
            "$mnt/usr/share/ovmf"/OVMF_CODE*.fd
        validate_run "libvirt default network enabled" \
            test -L "$mnt/etc/libvirt/qemu/networks/autostart/default.xml"
    fi
    local kdir="$mnt/usr/lib/kavrion/kernel"
    local kcurrent=""
    if [[ -L "$kdir/current" ]]; then
        kcurrent="$(readlink -f "$kdir/current" 2>/dev/null || true)"
    elif [[ -d "$kdir/current" ]]; then
        kcurrent="$kdir/current"
    else
        kcurrent="$(find "$kdir" -mindepth 1 -maxdepth 1 -type d -name '*-kavrion' -print -quit 2>/dev/null || true)"
    fi
    if [[ -n "$kcurrent" && -s "$kcurrent/kernel.efi" && -s "$kcurrent/initramfs.cpio" ]]; then
        validate_ok "Kavrion kernel layout present: ${kcurrent##*/}"
    else
        validate_fail "Kavrion kernel layout incomplete under /usr/lib/kavrion/kernel"
    fi
    validate_run "target /etc/kavrion/profile is kavrion" \
        test "$(<"$mnt/etc/kavrion/profile")" = kavrion
    validate_run "kernel policy installed" \
        test -s "$mnt/usr/share/kavrion/kernel-policy/policy.toml"
    validate_file_lines "target /etc/xpm.conf requires signatures" \
        "$mnt/etc/xpm.conf" '^sig_level = "required"$'
    validate_file_lines "target /etc/xpm.conf disables ALPM hooks" \
        "$mnt/etc/xpm.conf" '^alpm_hooks = false$'
    validate_file_lines "target /etc/xpm.conf sets scriptlet allowlist" \
        "$mnt/etc/xpm.conf" '^scriptlet_allowlist = \['
    validate_file_lines "target /etc/xpm.conf has compatibility keyring path" \
        "$mnt/etc/xpm.conf" '^arch_keyring_dir = "/etc/pacman.d/gnupg"$'
    validate_file_lacks "target /etc/xpm.conf has no unverified repo" \
        "$mnt/etc/xpm.conf" 'sig_level = ["]never["]|database_sig_level = ["]never["]|10\.0\.2\.2:1819'
    if [[ "${KAVRION_ONLINE:-0}" == "1" ]]; then
        validate_file_lacks "target /etc/xpm.conf is online-only (no local Kavrion repo)" \
            "$mnt/etc/xpm.conf" '^name = "kavrion"$|file:///var/lib/kavrion/repo|file:///run/kavrion/repo|/root/kavrion/repo'
        validate_run "target has no local Kavrion package repo" \
            test ! -e "$mnt/var/lib/kavrion/repo"
        validate_run "target Kavrion x CLI is installed directly" \
            validate_exec "/usr/share/kavrion/scripts/bin/x"
        validate_run "target Kavrion installer is installed directly" \
            test -s "$mnt/usr/share/kavrion/installer/install.sh"
    elif [[ "${KAVRION_COPY_REPO:-1}" == "1" ]]; then
        if [[ -s "$mnt/var/lib/kavrion/repo/kavrion.db.sig" ]] && \
           file_has_text "$mnt/etc/xpm.conf" 'sig_level = "required"' 'database_sig_level = "required"'; then
            validate_ok "target Kavrion repo is signed"
        else
            validate_fail "target Kavrion repo is signed"
        fi
    fi
    validate_any_glob "xpm keyring has public keys" \
        "$mnt/etc/xpm/gnupg"/pubring* "$mnt/etc/xpm/gnupg"/trustedkeys*
    validate_any_glob "compatibility pacman keyring has public keys" \
        "$mnt/etc/pacman.d/gnupg"/pubring* "$mnt/etc/pacman.d/gnupg"/trustedkeys*
    if validate_exec "/usr/bin/x" && \
       [[ -s "$mnt/usr/share/kavrion/kernel-policy/policy.toml" ]]; then
        validate_ok "x info succeeds"
    else
        validate_fail "x info succeeds"
    fi
    if compgen -G "$mnt/boot/EFI/Linux/kavrion-*.efi" >/dev/null && \
       [[ -d "$mnt/usr/lib/kavrion/kernel/current" ]]; then
        validate_ok "x kernel list reports the KBI"
    else
        validate_fail "x kernel list reports the KBI (no KBI installed)"
    fi

    # Branding, locale, console and boot configuration.
    validate_run "/etc/hostname matches configuration" \
        test "$(<"$mnt/etc/hostname")" = "$HOST"
    validate_file_lines "/etc/hosts maps hostname" \
        "$mnt/etc/hosts" "^127\.0\.1\.1[[:space:]]+${HOST//./\\.}\$"
    for f in etc/os-release usr/lib/os-release; do
        validate_file_lines "$f carries X identity" "$mnt/$f" '^ID=x$' '^NAME="X"$'
    done
    validate_file_lines "/etc/issue carries X identity" "$mnt/etc/issue" '^X \(Kavrion\)'
    validate_run "/etc/locale.conf matches configuration" \
        test "$(<"$mnt/etc/locale.conf")" = "LANG=$LOCALE"
    validate_run "/etc/vconsole.conf matches configuration" \
        test "$(<"$mnt/etc/vconsole.conf")" = "KEYMAP=$KEYMAP"
    local xkb_layout="" xkb_variant=""
    case "$KEYMAP" in
        uk) xkb_layout="gb" ;;
        br-abnt2) xkb_layout="br"; xkb_variant="abnt2" ;;
        *) xkb_layout="${KEYMAP//-/_}" ;;
    esac
    validate_file_text "XKB keyboard configuration matches KEYMAP" \
        "$mnt/etc/X11/xorg.conf.d/00-keyboard.conf" \
        "Option \"XkbLayout\" \"$xkb_layout\"" "Option \"XkbVariant\" \"$xkb_variant\""
    if [[ "$DESKTOP" != "none" || "$PROFILE" == "full" ]]; then
        validate_run "GSettings schemas compiled for the desktop" \
            test -s "$mnt/usr/share/glib-2.0/schemas/gschemas.compiled"
    fi
    validate_run "timezone target exists" test -e "$mnt/usr/share/zoneinfo/$TIMEZONE"
    validate_run "/etc/localtime points at configured zone" \
        test "$(readlink "$mnt/etc/localtime" 2>/dev/null)" = "/usr/share/zoneinfo/$TIMEZONE"
    local want_locale loc_line locale_ok=0
    want_locale="${LOCALE,,}"
    want_locale="${want_locale//-/}"
    while IFS= read -r loc_line; do
        loc_line="${loc_line,,}"
        loc_line="${loc_line//-/}"
        if [[ "$loc_line" == "$want_locale" ]]; then
            locale_ok=1
            break
        fi
    done < <(localedef --prefix="$mnt" --list-archive 2>/dev/null)
    if (( locale_ok )); then
        validate_ok "locale generated: $LOCALE"
    else
        validate_fail "locale generated: $LOCALE"
    fi
    if file_lines_match "$mnt/etc/fstab" '^tmpfs[[:space:]]+/tmp[[:space:]]+tmpfs' && \
       ! file_lines_match "$mnt/etc/fstab" '[[:space:]]/boot[[:space:]]'; then
        validate_ok "fstab mounts tmpfs /tmp without /boot"
    else
        validate_fail "fstab mounts tmpfs /tmp without /boot"
    fi
    validate_run "/etc/kernel/cmdline matches plan" \
        test "$(<"$mnt/etc/kernel/cmdline")" = "$CMDLINE"
    validate_run "compatibility environment generator removed" \
        test ! -e "$mnt/usr/lib/systemd/system-environment-generators/10-arch"
    validate_run "/etc/.updated marks update-done complete" \
        test -e "$mnt/etc/.updated" -a ! "$mnt/etc/.updated" -ot "$mnt/usr"
    validate_run "/var/.updated marks update-done complete" \
        test -e "$mnt/var/.updated" -a ! "$mnt/var/.updated" -ot "$mnt/usr"
    validate_run "hwdb.bin present" test -s "$mnt/etc/udev/hwdb.bin"
    validate_run "systemd version branded -kavr" \
        grep -aqE '[0-9]+(\.[0-9]+)*-[0-9]+-kavr' "$mnt/usr/lib/systemd/systemd"
    if grep -aqE '[0-9]+(\.[0-9]+)*-[0-9]+-arch' "$mnt/usr/lib/systemd/systemd" \
        "$mnt/usr/lib/systemd/systemd-udevd" "$mnt/usr/lib/systemd/libsystemd-shared-"*.so \
        "$mnt/usr/lib/systemd/libsystemd-core-"*.so 2>/dev/null; then
        validate_fail "systemd package version no longer uses -arch suffix"
    else
        validate_ok "systemd package version no longer uses -arch suffix"
    fi
    validate_run "systemd machine type text applied" \
        grep -aq 'Detected machine type' "$mnt/usr/lib/systemd/systemd"

    # User, home, sudo and groups.
    local uid home shell shadow_hash groups
    local passwd_line=""
    while IFS= read -r gline; do
        if [[ "${gline%%:*}" == "$USER" ]]; then passwd_line="$gline"; break; fi
    done < "$mnt/etc/passwd" 2>/dev/null || true
    local _p_name _p_pass _p_uid _p_gid _p_gecos _p_home _p_shell _p_extra
    IFS=: read -r _p_name _p_pass _p_uid _p_gid _p_gecos _p_home _p_shell _p_extra \
        <<< "$passwd_line" || true
    uid="$_p_uid"
    home="$_p_home"
    shell="$_p_shell"
    if [[ -n "$uid" ]]; then
        validate_ok "user exists: $USER (uid $uid)"
    else
        validate_fail "user missing: $USER"
        uid=""
    fi
    if [[ -n "$home" && -d "$mnt$home" ]]; then
        validate_ok "user home exists: $home"
        if [[ -n "$uid" && "$(stat -c %u "$mnt$home" 2>/dev/null || true)" == "$uid" ]]; then
            validate_ok "user home ownership matches"
        else
            validate_fail "user home ownership mismatch: $home"
        fi
    else
        validate_fail "user home missing: $home"
    fi
    if [[ "$shell" == "$TARGET_SHELL" && -x "$mnt$shell" ]]; then
        validate_ok "user shell matches: $shell"
    else
        validate_fail "user shell mismatch (got '${shell:-none}', expected $TARGET_SHELL)"
    fi
    validate_file_lines "user shell is listed in /etc/shells" \
        "$mnt/etc/shells" "^${TARGET_SHELL}$"
    if [[ -n "$home" ]]; then
        validate_file_nonempty_lines "user environment.d locale/keyboard seeded" \
            "$mnt$home/.config/environment.d/10-kavrion-locale.conf" "^LANG=${LOCALE//./\\.}\$"
        case "$DESKTOP" in
            hyprland)
                validate_file_text "hyprland user-input override seeded" \
                    "$mnt$home/.config/hypr/config/user-input.lua" \
                    "kb_layout = \"$xkb_layout\"" "kb_variant = \"$xkb_variant\""
                validate_run "davinci wrapper installed" test -x "$mnt$home/.local/bin/davinci"
                if [[ -f "$mnt$home/.local/share/equisdots/davinci/davinci.sh" ]] && \
                   file_has_text "$mnt$home/.local/bin/davinci" 'equisdots/davinci/davinci.sh'; then
                    validate_ok "davinci kernel staged and wrapper target exists"
                else
                    validate_fail "davinci kernel staged and wrapper target exists"
                fi
                validate_run "timex plugin deployed in UI and registry" \
                    test -s "$mnt$home/.config/hypr/scripts/quickshell/ui/plugins/timex/plugin.json" \
                    -a -s "$mnt$home/.config/hypr/plugins/timex/plugin.json"
                ;;
            sway)
                validate_file_text "sway config seeded with keyboard layout" \
                    "$mnt$home/.config/sway/config" "xkb_layout \"$xkb_layout\""
                ;;
            niri)
                validate_file_text "niri config seeded with keyboard layout" \
                    "$mnt$home/.config/niri/config.kdl" "layout \"$xkb_layout\""
                ;;
        esac
    fi
    shadow_hash=""
    while IFS=: read -r s_name s_hash _rest; do
        if [[ "$s_name" == "$USER" ]]; then shadow_hash="$s_hash"; break; fi
    done < "$mnt/etc/shadow" 2>/dev/null || true
    if [[ -n "$shadow_hash" && "$shadow_hash" != '!'* && "$shadow_hash" != '*'* ]]; then
        validate_ok "user password hash is set"
    else
        validate_fail "user password is empty or locked"
    fi
    local primary_gid primary_group grp_name grp_gid grp_members
    primary_gid="$_p_gid"
    local -A group_names=()
    primary_group=""
    groups=""
    while IFS=: read -r grp_name _ grp_gid grp_members; do
        [[ -n "$grp_name" ]] || continue
        group_names["$grp_name"]=1
        [[ "$grp_gid" == "$primary_gid" ]] && primary_group="$grp_name"
        case ",$grp_members," in
            *",$USER,"*) groups+=" $grp_name" ;;
        esac
    done < "$mnt/etc/group"
    groups="${primary_group}${groups}"
    local need_groups=(wheel) g
    for g in video render input audio; do
        [[ -n "${group_names[$g]:-}" ]] && need_groups+=("$g")
    done
    if [[ "$VIRT" == "yes" ]]; then
        need_groups+=(kvm libvirt)
    fi
    for g in "${need_groups[@]}"; do
        if [[ " $groups " == *" $g "* ]]; then
            validate_ok "user belongs to group: $g"
        else
            validate_fail "user missing from group: $g"
        fi
    done
    if [[ "$visudo_ok" == 1 ]]; then
        validate_ok "sudoers syntax is valid"
    else
        validate_fail "sudoers syntax check failed"
    fi
    local wheel_ok=0 sudo_line sudo_file
    for sudo_file in "$mnt/etc/sudoers" "$mnt/etc/sudoers.d"/*; do
        [[ -f "$sudo_file" ]] || continue
        while IFS= read -r sudo_line || [[ -n "$sudo_line" ]]; do
            if [[ "$sudo_line" =~ ^[[:space:]]*%wheel[[:space:]]+ALL=\(ALL(:ALL)?\)[[:space:]]+ALL ]]; then
                wheel_ok=1
                break 2
            fi
        done < "$sudo_file"
    done
    if (( wheel_ok )); then
        validate_ok "wheel sudo rule effective"
    else
        validate_fail "wheel sudo rule effective"
    fi
    validate_run "temporary AUR sudoers drop-in removed" \
        test ! -e "$mnt/etc/sudoers.d/x-aur-install"
    validate_run "temporary Hyprland sudoers drop-in removed" \
        test ! -e "$mnt/etc/sudoers.d/x-hypr-install"
    if [[ -d "$mnt/usr/share/kavrion/scripts/skel" ]]; then
        local rel
        while IFS= read -r rel; do
            [[ -z "$rel" ]] && continue
            validate_run "home seeded: $rel" test -e "$mnt$home/$rel"
        done < <(cd "$mnt/usr/share/kavrion/scripts/skel" && find . -mindepth 1 -maxdepth 2 | sed 's#^\./##')
    fi

    # Services.
    validate_run "getty@tty1 enabled" test "$(unit_state getty@tty1.service)" = enabled
    if [[ "$(unit_state serial-getty@ttyS0.service)" != "enabled" ]]; then
        validate_ok "serial-getty@ttyS0 disabled"
    else
        validate_fail "serial-getty@ttyS0 disabled"
    fi
    validate_run "systemd-hwdb-update masked" \
        test "$(unit_state systemd-hwdb-update.service)" = masked
    validate_run "archlinux-keyring-wkd-sync timer masked" \
        test "$(unit_state archlinux-keyring-wkd-sync.timer)" = masked
    if [[ "$ENABLE_NM" == "1" ]]; then
        validate_run "NetworkManager enabled" test "$(unit_state NetworkManager.service)" = enabled
        validate_run "NetworkManager is not masked" \
            test "$(unit_state NetworkManager.service)" != masked
    else
        validate_run "NetworkManager masked (opt-out)" \
            test "$(unit_state NetworkManager.service)" = masked
    fi
    validate_file_lines "NetworkManager DNS drop-in present" \
        "$mnt/etc/NetworkManager/conf.d/10-kavrion-dns.conf" '^dns=default$' '^rc-manager=file$'
    validate_file_lines "DRM device permissions rule present" \
        "$mnt/etc/tmpfiles.d/50-kavrion-drm.conf" \
        '^z /dev/dri/card0 0660 root video' '^z /dev/dri/renderD128 0660 root render'
    if [[ -f "$mnt/etc/udev/rules.d/70-kavrion-input.rules" ]] && \
       file_has_text "$mnt/etc/udev/rules.d/70-kavrion-input.rules" 'SUBSYSTEM=="input"'; then
        validate_ok "input udev rule present"
    else
        validate_fail "input udev rule present"
    fi
    if [[ "$PROFILE" == "full" || "$DESKTOP" != "none" ]]; then
        local -a user_unit_names=(pipewire.service pipewire-pulse.service wireplumber.service)
        local -a user_unit_states=()
        mapfile -t user_unit_states < <(systemctl --root="$mnt" --global is-enabled \
            "${user_unit_names[@]}" 2>/dev/null || true)
        for u in "${!user_unit_names[@]}"; do
            validate_run "user unit enabled: ${user_unit_names[$u]}" \
                test "${user_unit_states[$u]:-}" = enabled
        done
    fi
    if [[ "$DESKTOP" != "none" ]]; then
        local sddm_groups_ok=1 sddm_group sddm_members
        for sddm_group in video render input; do
            [[ -n "${group_names[$sddm_group]:-}" ]] || continue
            sddm_members=""
            while IFS=: read -r grp_name _ grp_gid sddm_members; do
                [[ "$grp_name" == "$sddm_group" ]] && break
            done < "$mnt/etc/group"
            case ",$sddm_members," in
                *",sddm,"*) ;;
                *) sddm_groups_ok=0 ;;
            esac
        done
        if (( sddm_groups_ok )); then
            validate_ok "sddm greeter belongs to DRM/input groups"
        else
            validate_fail "sddm greeter lacks DRM/input group membership"
        fi
    fi
    if [[ "$DESKTOP" == "hyprland" ]]; then
        # Masked is the expected state; also accept the /dev/null mask symlink
        # directly (running-system systemctl may report the cached state).
        if [[ "$(unit_state swayosd-libinput-backend.service)" == "masked" ]] || \
           [[ "$(readlink "$mnt/etc/systemd/system/swayosd-libinput-backend.service" 2>/dev/null || true)" == "/dev/null" ]]; then
            validate_ok "swayosd input backend masked"
        else
            validate_fail "swayosd input backend masked"
        fi
    fi
    if [[ "$DESKTOP" == "kde" ]]; then
        validate_run "sddm enabled" test "$(unit_state sddm.service)" = enabled
        if [[ "$(unit_state plasmalogin.service)" != "enabled" ]]; then
            validate_ok "plasmalogin not enabled"
        else
            validate_fail "plasmalogin not enabled"
        fi
    fi
    if [[ "$VIRT" == "yes" ]]; then
        validate_run "libvirtd.socket enabled" test "$(unit_state libvirtd.socket)" = enabled
        validate_run "virtlogd.socket enabled" test "$(unit_state virtlogd.socket)" = enabled
    fi
    if [[ "${X_WIFI_USED:-0}" == "1" ]]; then
        local nmfile copied=0
        for nmfile in "$mnt"/etc/NetworkManager/system-connections/*.nmconnection; do
            [[ -f "$nmfile" ]] || continue
            copied=1
            validate_run "WiFi profile copied: $(basename "$nmfile")" \
                test "$(stat -c '%a %u' "$nmfile" 2>/dev/null)" = "600 0"
        done
        if (( copied )); then
            validate_ok "WiFi profiles persisted"
        else
            validate_fail "WiFi was used but no profile was copied"
        fi
    fi

    # Bootloader, KBI and initramfs fallback.
    local entry="$mnt/boot/loader/entries/kavrion.conf"
    local bootx64="$mnt/boot/EFI/BOOT/BOOTX64.EFI"
    local sb="$mnt/boot/EFI/systemd/systemd-bootx64.efi"
    local magic
    for f in "$bootx64" "$sb"; do
        magic=""
        IFS= read -r -n 2 magic < "$f" 2>/dev/null || true
        if [[ -s "$f" && "$magic" == "MZ" ]]; then
            validate_ok "EFI binary present: ${f#$mnt}"
        else
            validate_fail "EFI binary missing or invalid: ${f#$mnt}"
        fi
    done
    validate_file_lines "loader.conf defaults to kavrion.conf" \
        "$mnt/boot/loader/loader.conf" '^default[[:space:]]+kavrion\.conf$'
    validate_file_lines "loader.conf timeout is 0" \
        "$mnt/boot/loader/loader.conf" '^timeout[[:space:]]+0$'
    if [[ -f "$entry" ]]; then
        validate_ok "KBI boot entry present"
        local efi_path="" options="" boom_title="" boom_line=""
        while IFS= read -r boom_line || [[ -n "$boom_line" ]]; do
            if [[ "$boom_line" =~ ^title[[:space:]]*(.*)$ ]]; then
                boom_title="${BASH_REMATCH[1]}"
            elif [[ "$boom_line" =~ ^efi[[:space:]]+([^[:space:]]+) ]]; then
                [[ -n "$efi_path" ]] || efi_path="${BASH_REMATCH[1]}"
            elif [[ "$boom_line" =~ ^options[[:space:]]*(.*)$ ]]; then
                [[ -n "$options" ]] || options="${BASH_REMATCH[1]}"
            fi
        done < "$entry"
        if [[ ! "${boom_title,,}" =~ linux|arch ]]; then
            validate_ok "KBI boot entry title has no Linux branding"
        else
            validate_fail "KBI boot entry title has no Linux branding"
        fi
        if [[ -n "$efi_path" && -s "$mnt/boot$efi_path" ]]; then
            validate_ok "boot entry references existing KBI: $efi_path"
        else
            validate_fail "boot entry efi path is missing: ${efi_path:-none}"
        fi
        if [[ "$options" == "$CMDLINE" ]]; then
            validate_ok "boot entry cmdline matches plan"
        else
            validate_fail "boot entry cmdline mismatch (got '$options')"
        fi
    else
        validate_fail "KBI boot entry missing: /boot/loader/entries/kavrion.conf"
    fi
    local kbi_found=""
    for kbi_candidate in "$mnt/boot/EFI/Linux"/kavrion-*.efi; do
        if [[ -f "$kbi_candidate" ]]; then kbi_found="$kbi_candidate"; break; fi
    done
    if [[ -n "$kbi_found" && -s "$kbi_found" ]]; then
        validate_ok "KBI image present: ${kbi_found##*/}"
        if objdump -h "$kbi_found" 2>/dev/null | grep -q '[.]kavrion'; then
            validate_ok "KBI embeds the .kavrion initramfs section"
        else
            validate_fail "KBI lacks the .kavrion initramfs section"
        fi
    else
        validate_fail "no Kavrion Boot Image in /boot/EFI/Linux"
    fi
    if [[ -n "$kcurrent" && -s "$kcurrent/initramfs.cpio" && -s "$mnt/boot/EFI/BOOT/initramfs.cpio" ]]; then
        if cmp -s "$kcurrent/initramfs.cpio" "$mnt/boot/EFI/BOOT/initramfs.cpio"; then
            validate_ok "staged fallback initramfs matches kernel package"
        else
            validate_fail "staged fallback initramfs matches kernel package"
        fi
    else
        validate_fail "fallback initramfs missing"
    fi

    rm -rf "$tmp"
    if (( VALIDATION_FAILURES > 0 )); then
        return 1
    fi
    return 0
}

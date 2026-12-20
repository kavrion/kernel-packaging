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
    printf 'ok: validate: %s\n' "$*" | tee -a "${LOG:-/dev/null}" >&2
}

validate_fail() {
    printf 'error: validate: %s\n' "$*" | tee -a "${LOG:-/dev/null}" >&2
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

validate_target() {
    local mnt="$1"
    local chroot_cmd=(arch-chroot "$mnt")
    local tmp
    tmp="$(mktemp -d)"
    local packages_file="$tmp/packages"
    unit_state() {
        # Inspect the target root directly; arch-chroot shares the live /run,
        # whose generators/masks must not leak into target validation.
        systemctl --root="$mnt" is-enabled "$1" 2>/dev/null | head -1 || true
    }

    validate_ok "starting post-install validation"

    # Mounts and storage.
    validate_run "target root is mounted" mountpoint -q "$mnt"
    validate_run "target ESP is mounted at /boot" mountpoint -q "$mnt/boot"
    validate_run "root UUID matches root partition" \
        test -n "$(blkid -s UUID -o value "$ROOTP")"
    validate_run "target root filesystem is ext4" \
        test "$(findmnt -no FSTYPE -T "$mnt" 2>/dev/null)" = ext4
    validate_run "target ESP filesystem is vfat" \
        test "$(findmnt -no FSTYPE -T "$mnt/boot" 2>/dev/null)" = vfat

    # Package database.
    local installed_ok=0
    if "${chroot_cmd[@]}" xpm --no-color query --format tsv > "$tmp/raw" 2>/dev/null; then
        installed_ok=1
    elif "${chroot_cmd[@]}" xpm --no-color query > "$tmp/raw" 2>/dev/null; then
        installed_ok=1
    fi
    if (( installed_ok )); then
        awk '{ print $1 }' "$tmp/raw" | sort -u > "$packages_file"
        validate_ok "xpm local database is queryable ($(wc -l < "$packages_file") packages)"
    else
        validate_fail "xpm local database is not queryable"
        : > "$packages_file"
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
        grep -Fxq "$p" "$packages_file" || missing+=("$p")
    done
    if (( ${#missing[@]} == 0 )); then
        validate_ok "all ${#required[@]} required packages are installed"
    else
        validate_fail "missing packages: ${missing[*]}"
    fi
    local forbidden=(linux linux-lts linux-zen linux-hardened linux-rt linux-rt-lts)
    local bad_kernel=()
    for p in "${forbidden[@]}"; do
        grep -Fxq "$p" "$packages_file" && bad_kernel+=("$p")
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
        validate_run "executable present: $p" "${chroot_cmd[@]}" test -x "$p"
    done
    local aur_version=""
    aur_version="$("${chroot_cmd[@]}" /usr/bin/xpm-aur --version 2>/dev/null | head -1 || true)"
    if [[ "$aur_version" == xpm-aur\ * ]]; then
        validate_ok "xpm-aur executable reports version ($aur_version)"
    else
        validate_fail "xpm-aur executable reports version (got '${aur_version:-none}')"
    fi
    case "$DESKTOP" in
        sway)
            validate_run "sway installed" "${chroot_cmd[@]}" test -x /usr/bin/sway
            validate_run "sway session entry present" test -s "$mnt/usr/share/wayland-sessions/sway.desktop"
            validate_run "sway session entry launches sway" \
                grep -Eq '^Exec=.*/sway$' "$mnt/usr/share/wayland-sessions/sway.desktop"
            validate_run "sddm wayland config present" \
                grep -q '^DisplayServer=wayland$' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "sddm wayland compositor configured" \
                grep -Eq '^CompositorCommand=.+' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "sddm enabled for sway" test "$(unit_state sddm.service)" = enabled
            ;;
        hyprland)
            local hypr_home="$mnt/home/$USER/.config/hypr"
            validate_run "hyprland installed" "${chroot_cmd[@]}" test -x /usr/bin/Hyprland
            validate_run "hyprland session launcher installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/start-hyprland
            validate_run "hyprland client installed" "${chroot_cmd[@]}" test -x /usr/bin/hyprctl
            validate_run "hyprland session entry present" \
                test -s "$mnt/usr/share/wayland-sessions/hyprland.desktop"
            validate_run "hyprland session entry uses start-hyprland" \
                grep -Eq '^Exec=.*start-hyprland' "$mnt/usr/share/wayland-sessions/hyprland.desktop"
            validate_run "sddm wayland config present" \
                grep -q '^DisplayServer=wayland$' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "sddm wayland compositor configured" \
                grep -Eq '^CompositorCommand=.+' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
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
                "${chroot_cmd[@]}" python3 -c \
                "import json; d=json.load(open('/home/$USER/.config/hypr/scripts/quickshell/plugins-registry.json')); assert isinstance(d.get('plugins'), list)"
            validate_run "quickshell software backend fallback configured" \
                grep -Eq 'QT_QUICK_BACKEND.*software' "$hypr_home/autostart.lua"
            validate_run "quickshell startup helper deployed" \
                test -x "$hypr_home/scripts/quickshell-start.sh"
            validate_run "hyprland software-safe blur default configured" bash -c \
                "grep -q 'is_software' '$hypr_home/settings.lua' && grep -q 'is_software' '$hypr_home/layers.lua'"
            validate_run "default wallpaper deployed for the user" \
                test -s "$mnt/home/$USER/Pictures/Wallpapers/kavrion-default.png"
            validate_run "default wallpaper cache present" \
                test -s "$mnt/home/$USER/.cache/quickshell/wallpaper_picker/current_wallpaper.png"
            validate_run "hyprland enables XWayland" bash -c \
                "sed -n '/xwayland[[:space:]]*=/,/}/p' '$hypr_home/settings.lua' | grep -Eq 'enabled[[:space:]]*=[[:space:]]*true'"
            validate_run "Xwayland binary installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/Xwayland
            validate_run "X11 socket tmpfiles rule present" \
                grep -q '/tmp/.X11-unix' "$mnt/usr/lib/tmpfiles.d/x11.conf"
            validate_run "quickshell installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/quickshell
            validate_run "quickshell qs entry present" \
                "${chroot_cmd[@]}" test -x /usr/bin/qs
            validate_run "swayosd server installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/swayosd-server
            validate_run "swayosd client installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/swayosd-client
            validate_run "Bibata cursor theme installed" \
                test -s "$mnt/usr/share/icons/Bibata-Modern-Classic/cursor.theme"
            validate_run "mpvpaper installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/mpvpaper
            validate_run "networkmanager-dmenu installed" \
                "${chroot_cmd[@]}" test -x /usr/bin/networkmanager_dmenu
            validate_run "hyprland portal config installed" \
                grep -Eq 'default=.*hyprland' "$mnt/usr/share/xdg-desktop-portal/hyprland-portals.conf"
            validate_run "xdg-desktop-portal user unit installed" \
                test -s "$mnt/usr/lib/systemd/user/xdg-desktop-portal.service"
            validate_run "xdg-desktop-portal-hyprland user unit installed" \
                test -s "$mnt/usr/lib/systemd/user/xdg-desktop-portal-hyprland.service"
            validate_run "dbus user units installed" bash -c \
                "test -e '$mnt/usr/lib/systemd/user/dbus.socket' && test -e '$mnt/usr/lib/systemd/user/dbus.service'"
            ;;
        niri)
            validate_run "niri installed" "${chroot_cmd[@]}" test -x /usr/bin/niri
            validate_run "niri session entry present" test -s "$mnt/usr/share/wayland-sessions/niri.desktop"
            validate_run "sddm wayland config present" \
                grep -q '^DisplayServer=wayland$' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "sddm wayland compositor configured" \
                grep -Eq '^CompositorCommand=.+' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "sddm enabled for niri" test "$(unit_state sddm.service)" = enabled
            ;;
        kde)
            validate_run "KDE Plasma installed" "${chroot_cmd[@]}" test -x /usr/bin/plasmashell
            validate_run "KDE sddm wayland config present" \
                grep -q '^DisplayServer=wayland$' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "KDE sddm compositor is kwin_wayland" \
                grep -Eq '^CompositorCommand=kwin_wayland' "$mnt/etc/sddm.conf.d/10-kavrion-wayland.conf"
            validate_run "KDE plasma wayland session entry present" \
                test -s "$mnt/usr/share/wayland-sessions/plasma.desktop"
            validate_run "sddm enabled for KDE" test "$(unit_state sddm.service)" = enabled
            ;;
        gnome)
            validate_run "GNOME shell installed" "${chroot_cmd[@]}" test -x /usr/bin/gnome-shell
            validate_run "GNOME session entry present" \
                test -s "$mnt/usr/share/wayland-sessions/gnome.desktop"
            validate_run "gdm enabled for GNOME" test "$(unit_state gdm.service)" = enabled
            ;;
    esac
    if [[ "$VIRT" == "yes" ]]; then
        validate_run "QEMU installed" "${chroot_cmd[@]}" test -x /usr/bin/qemu-system-x86_64
        validate_run "libvirt client installed" "${chroot_cmd[@]}" test -x /usr/bin/virsh
        validate_run "virt-manager installed" "${chroot_cmd[@]}" test -x /usr/bin/virt-manager
        validate_run "swtpm installed" "${chroot_cmd[@]}" test -x /usr/bin/swtpm
        validate_run "OVMF firmware installed" bash -c \
            "find '$mnt/usr/share' -name 'OVMF_CODE*.fd' -print -quit 2>/dev/null | grep -q ."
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
        test "$(cat "$mnt/etc/kavrion/profile" 2>/dev/null)" = kavrion
    validate_run "kernel policy installed" \
        test -s "$mnt/usr/share/kavrion/kernel-policy/policy.toml"
    validate_run "target /etc/xpm.conf requires signatures" \
        grep -Eq '^sig_level = "required"$' "$mnt/etc/xpm.conf"
    validate_run "target /etc/xpm.conf disables ALPM hooks" \
        grep -Eq '^alpm_hooks = false$' "$mnt/etc/xpm.conf"
    validate_run "target /etc/xpm.conf sets scriptlet allowlist" \
        grep -Eq '^scriptlet_allowlist = \[' "$mnt/etc/xpm.conf"
    validate_run "target /etc/xpm.conf has compatibility keyring path" \
        grep -Eq '^arch_keyring_dir = "/etc/pacman.d/gnupg"$' "$mnt/etc/xpm.conf"
    validate_run "target /etc/xpm.conf has no unverified repo" \
        bash -c "! grep -Eq 'sig_level = \"never\"|database_sig_level = \"never\"|10\\.0\\.2\\.2:1819' '$mnt/etc/xpm.conf'"
    if [[ "${KAVRION_ONLINE:-0}" == "1" ]]; then
        validate_run "target /etc/xpm.conf is online-only (no local Kavrion repo)" bash -c \
            "! grep -Eq '^name = \"kavrion\"$|file:///var/lib/kavrion/repo|file:///run/kavrion/repo|/root/kavrion/repo' '$mnt/etc/xpm.conf'"
        validate_run "target has no local Kavrion package repo" \
            test ! -e "$mnt/var/lib/kavrion/repo"
        validate_run "target Kavrion x CLI is installed directly" \
            test -x "$mnt/usr/share/kavrion/scripts/bin/x"
        validate_run "target Kavrion x config is installed" \
            test -d "$mnt/usr/share/x/config"
        validate_run "target Kavrion installer is installed directly" \
            test -s "$mnt/usr/share/kavrion/installer/install.sh"
    elif [[ "${KAVRION_COPY_REPO:-1}" == "1" ]]; then
        validate_run "target Kavrion repo is signed" bash -c \
            "grep -A5 '^name = \"kavrion\"$' '$mnt/etc/xpm.conf' | grep -q '^sig_level = \"required\"$' && grep -A5 '^name = \"kavrion\"$' '$mnt/etc/xpm.conf' | grep -q '^database_sig_level = \"required\"$' && test -s '$mnt/var/lib/kavrion/repo/kavrion.db.sig'"
    fi
    validate_run "xpm keyring has public keys" bash -c \
        "compgen -G '$mnt/etc/xpm/gnupg/pubring*' >/dev/null || compgen -G '$mnt/etc/xpm/gnupg/trustedkeys*' >/dev/null"
    validate_run "compatibility pacman keyring has public keys" bash -c \
        "compgen -G '$mnt/etc/pacman.d/gnupg/pubring*' >/dev/null || compgen -G '$mnt/etc/pacman.d/gnupg/trustedkeys*' >/dev/null"
    validate_run "x info succeeds" "${chroot_cmd[@]}" /usr/bin/x info
    local kernel_list_output=""
    if kernel_list_output="$("${chroot_cmd[@]}" /usr/bin/x kernel list 2>/dev/null)" \
        && grep -q '(KBI:' <<<"$kernel_list_output"; then
        validate_ok "x kernel list reports the KBI"
    else
        validate_fail "x kernel list reports the KBI (got '${kernel_list_output:-no output}')"
    fi

    # Branding, locale, console and boot configuration.
    validate_run "/etc/hostname matches configuration" \
        test "$(cat "$mnt/etc/hostname" 2>/dev/null)" = "$HOST"
    validate_run "/etc/hosts maps hostname" bash -c \
        "grep -Eq '^127\.0\.1\.1[[:space:]]+${HOST//./\\.}\$' '$mnt/etc/hosts'"
    for f in etc/os-release usr/lib/os-release; do
        validate_run "$f carries X identity" bash -c \
            "grep -q '^ID=x\$' '$mnt/$f' && grep -q '^NAME=\"X\"\$' '$mnt/$f'"
    done
    validate_run "/etc/issue carries X identity" bash -c \
        "grep -q '^X (Kavrion)' '$mnt/etc/issue'"
    validate_run "/etc/locale.conf matches configuration" \
        test "$(cat "$mnt/etc/locale.conf" 2>/dev/null)" = "LANG=$LOCALE"
    validate_run "/etc/vconsole.conf matches configuration" \
        test "$(cat "$mnt/etc/vconsole.conf" 2>/dev/null)" = "KEYMAP=$KEYMAP"
    local xkb_layout="" xkb_variant=""
    case "$KEYMAP" in
        uk) xkb_layout="gb" ;;
        br-abnt2) xkb_layout="br"; xkb_variant="abnt2" ;;
        *) xkb_layout="${KEYMAP//-/_}" ;;
    esac
    validate_run "XKB keyboard configuration matches KEYMAP" bash -c \
        "grep -q 'Option \"XkbLayout\" \"$xkb_layout\"' '$mnt/etc/X11/xorg.conf.d/00-keyboard.conf' && grep -q 'Option \"XkbVariant\" \"$xkb_variant\"' '$mnt/etc/X11/xorg.conf.d/00-keyboard.conf'"
    if [[ "$DESKTOP" != "none" || "$PROFILE" == "full" ]]; then
        validate_run "GSettings schemas compiled for the desktop" \
            test -s "$mnt/usr/share/glib-2.0/schemas/gschemas.compiled"
    fi
    validate_run "timezone target exists" test -e "$mnt/usr/share/zoneinfo/$TIMEZONE"
    validate_run "/etc/localtime points at configured zone" bash -c \
        "test \"\$(readlink '$mnt/etc/localtime')\" = '/usr/share/zoneinfo/$TIMEZONE'"
    local want_locale
    want_locale="$(printf '%s' "$LOCALE" | tr 'A-Z' 'a-z' | tr -d '-')"
    if "${chroot_cmd[@]}" locale -a 2>/dev/null | tr 'A-Z' 'a-z' | tr -d '-' | grep -Fxq "$want_locale"; then
        validate_ok "locale generated: $LOCALE"
    else
        validate_fail "locale generated: $LOCALE"
    fi
    validate_run "fstab mounts tmpfs /tmp without /boot" bash -c \
        "grep -Eq '^tmpfs[[:space:]]+/tmp[[:space:]]+tmpfs' '$mnt/etc/fstab' && ! grep -Eq '[[:space:]]/boot[[:space:]]' '$mnt/etc/fstab'"
    validate_run "/etc/kernel/cmdline matches plan" \
        test "$(cat "$mnt/etc/kernel/cmdline" 2>/dev/null)" = "$CMDLINE"
    validate_run "compatibility environment generator removed" \
        test ! -e "$mnt/usr/lib/systemd/system-environment-generators/10-arch"
    validate_run "/etc/.updated marks update-done complete" bash -c \
        "test -e '$mnt/etc/.updated' && ! test '$mnt/etc/.updated' -ot '$mnt/usr'"
    validate_run "/var/.updated marks update-done complete" bash -c \
        "test -e '$mnt/var/.updated' && ! test '$mnt/var/.updated' -ot '$mnt/usr'"
    validate_run "hwdb.bin present" test -s "$mnt/etc/udev/hwdb.bin"
    validate_run "systemd version branded -kavr" bash -c \
        "grep -aoE '[0-9]+(\\.[0-9]+)+-[0-9]+-kavr' '$mnt/usr/lib/systemd/systemd' | grep -q -- '-kavr'"
    validate_run "systemd package version no longer uses -arch suffix" bash -c \
        "! grep -aoE '[0-9]+(\\.[0-9]+)+-[0-9]+-arch' '$mnt/usr/lib/systemd/systemd' '$mnt/usr/lib/systemd/systemd-udevd' '$mnt/usr/lib/systemd/libsystemd-shared-'*.so '$mnt/usr/lib/systemd/libsystemd-core-'*.so 2>/dev/null | grep -q -- '-arch'"
    validate_run "systemd machine type text applied" \
        grep -aq 'Detected machine type' "$mnt/usr/lib/systemd/systemd"

    # User, home, sudo and groups.
    local uid home shell shadow_hash groups
    if uid="$("${chroot_cmd[@]}" id -u "$USER" 2>/dev/null)"; then
        validate_ok "user exists: $USER (uid $uid)"
    else
        validate_fail "user missing: $USER"
        uid=""
    fi
    home="$("${chroot_cmd[@]}" getent passwd "$USER" 2>/dev/null | cut -d: -f6 || true)"
    shell="$("${chroot_cmd[@]}" getent passwd "$USER" 2>/dev/null | cut -d: -f7 || true)"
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
    if [[ -n "$home" ]]; then
        validate_run "user environment.d locale/keyboard seeded" bash -c \
            "test -s '$mnt$home/.config/environment.d/10-kavrion-locale.conf' && grep -q '^LANG=$LOCALE\$' '$mnt$home/.config/environment.d/10-kavrion-locale.conf'"
        case "$DESKTOP" in
            hyprland)
                validate_run "hyprland user-keyboard override seeded" bash -c \
                    "grep -q 'kb_layout = \"$xkb_layout\"' '$mnt$home/.config/hypr/config/user-keyboard.lua' && grep -q 'kb_variant = \"$xkb_variant\"' '$mnt$home/.config/hypr/config/user-keyboard.lua'"
                validate_run "hyprland settings no longer hardcodes es layout" bash -c \
                    "! grep -Eq 'kb_layout[[:space:]]*=[[:space:]]*\"]es\"' '$mnt$home/.config/hypr/settings.lua'"
                validate_run "davinci wrapper installed" test -x "$mnt$home/.local/bin/davinci"
                validate_run "davinci kernel staged and wrapper target exists" bash -c \
                    "test -f '$mnt$home/.local/share/equisdots/davinci/davinci.sh' && grep -q 'equisdots/davinci/davinci.sh' '$mnt$home/.local/bin/davinci'"
                validate_run "davincix compatibility wrapper is valid" bash -c \
                    "! test -e '$mnt$home/.local/bin/davincix' || grep -q 'davinci.sh' '$mnt$home/.local/bin/davincix'"
                validate_run "timex plugin deployed in UI and registry" bash -c \
                    "test -s '$mnt$home/.config/hypr/scripts/quickshell/ui/plugins/timex/plugin.json' && test -s '$mnt$home/.config/hypr/plugins/timex/plugin.json' && test -f '$mnt$home/.config/hypr/plugins/timex/hypr.lua'"
                validate_run "volume listener does not call masked swayosd" bash -c \
                    "! grep -q 'swayosd-client' '$mnt$home/.config/hypr/scripts/volume_listener.sh'"
                ;;
            sway)
                validate_run "sway config seeded with keyboard layout" bash -c \
                    "grep -q 'xkb_layout \"$xkb_layout\"' '$mnt$home/.config/sway/config'"
                ;;
            niri)
                validate_run "niri config seeded with keyboard layout" bash -c \
                    "grep -q 'layout \"$xkb_layout\"' '$mnt$home/.config/niri/config.kdl'"
                ;;
        esac
    fi
    shadow_hash="$("${chroot_cmd[@]}" getent shadow "$USER" 2>/dev/null | cut -d: -f2 || true)"
    if [[ -n "$shadow_hash" && "$shadow_hash" != '!'* && "$shadow_hash" != '*'* ]]; then
        validate_ok "user password hash is set"
    else
        validate_fail "user password is empty or locked"
    fi
    groups="$("${chroot_cmd[@]}" id -nG "$USER" 2>/dev/null || true)"
    local need_groups=(wheel) g
    for g in video render input audio; do
        "${chroot_cmd[@]}" getent group "$g" >/dev/null 2>&1 && need_groups+=("$g")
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
    if "${chroot_cmd[@]}" visudo -cf /etc/sudoers >/dev/null 2>&1; then
        validate_ok "sudoers syntax is valid"
    else
        validate_fail "sudoers syntax check failed"
    fi
    validate_run "wheel sudo rule effective" bash -c \
        "grep -REq '^[[:space:]]*%wheel[[:space:]]+ALL=\(ALL(:ALL)?\)[[:space:]]+ALL' '$mnt/etc/sudoers' '$mnt/etc/sudoers.d' 2>/dev/null"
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
    validate_run "NetworkManager DNS drop-in present" bash -c \
        "grep -q '^dns=default\$' '$mnt/etc/NetworkManager/conf.d/10-kavrion-dns.conf' && grep -q '^rc-manager=file\$' '$mnt/etc/NetworkManager/conf.d/10-kavrion-dns.conf'"
    validate_run "DRM device permissions rule present" bash -c \
        "grep -q '^z /dev/dri/card0 0660 root video' '$mnt/etc/tmpfiles.d/50-kavrion-drm.conf' && grep -q '^z /dev/dri/renderD128 0660 root render' '$mnt/etc/tmpfiles.d/50-kavrion-drm.conf'"
    validate_run "input udev rule present" bash -c \
        "test -f '$mnt/etc/udev/rules.d/70-kavrion-input.rules' && grep -q 'SUBSYSTEM==\"input\"' '$mnt/etc/udev/rules.d/70-kavrion-input.rules'"
    if [[ "$PROFILE" == "full" || "$DESKTOP" != "none" ]]; then
        for u in pipewire.service pipewire-pulse.service wireplumber.service; do
            validate_run "user unit enabled: $u" \
                "${chroot_cmd[@]}" systemctl --global is-enabled "$u"
        done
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
    for f in "$bootx64" "$sb"; do
        if [[ -s "$f" && "$(head -c 2 "$f" 2>/dev/null)" == "MZ" ]]; then
            validate_ok "EFI binary present: ${f#$mnt}"
        else
            validate_fail "EFI binary missing or invalid: ${f#$mnt}"
        fi
    done
    validate_run "loader.conf defaults to kavrion.conf" \
        grep -Eq '^default[[:space:]]+kavrion\.conf$' "$mnt/boot/loader/loader.conf"
    validate_run "loader.conf timeout is 0" \
        grep -Eq '^timeout[[:space:]]+0$' "$mnt/boot/loader/loader.conf"
    if [[ -f "$entry" ]]; then
        validate_ok "KBI boot entry present"
        validate_run "KBI boot entry title has no Linux branding" bash -c \
            "! grep -Eiq 'linux|arch' <(sed -n 's/^title[[:space:]]*//p' '$entry')"
        local efi_path options
        efi_path="$(awk '$1 == "efi" { print $2; exit }' "$entry")"
        options="$(sed -n 's/^options[[:space:]]*//p' "$entry" | head -1)"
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
    local kbi_found
    kbi_found="$(find "$mnt/boot/EFI/Linux" -maxdepth 1 -type f -name 'kavrion-*.efi' -print -quit 2>/dev/null || true)"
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
        local pkg_hash boot_hash
        pkg_hash="$(sha256sum "$kcurrent/initramfs.cpio" | cut -d' ' -f1)"
        boot_hash="$(sha256sum "$mnt/boot/EFI/BOOT/initramfs.cpio" | cut -d' ' -f1)"
        if [[ -n "$pkg_hash" && "$pkg_hash" == "$boot_hash" ]]; then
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

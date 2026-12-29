#!/usr/bin/env bash
# Desktop system configuration helpers for the Kavrion installer.
#
# Writes the XKB/keyboard configuration derived from the installer KEYMAP and
# the SDDM Wayland + session desktop files for graphical desktops. Sourced by
# install.sh; kept separate so the logic is testable without a disk.

# Map an installer keymap (vconsole name) to an XKB layout and variant.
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
    KAVRION_XKB_LAYOUT="$layout"
    KAVRION_XKB_VARIANT="$variant"
}

# kavrion_write_xkb_system ROOT KEYMAP
# Writes /etc/X11/xorg.conf.d/00-keyboard.conf under ROOT.
kavrion_write_xkb_system() {
    local root="${1%/}" keymap="${2:-us}"
    kavrion_xkb_for_keymap "$keymap"
    mkdir -p "$root/etc/X11/xorg.conf.d"
    cat > "$root/etc/X11/xorg.conf.d/00-keyboard.conf" <<EOF
# Written by the Kavrion installer from the selected KEYMAP ($keymap).
Section "InputClass"
    Identifier "system-keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "$KAVRION_XKB_LAYOUT"
    Option "XkbVariant" "$KAVRION_XKB_VARIANT"
EndSection
EOF
    chmod 0644 "$root/etc/X11/xorg.conf.d/00-keyboard.conf"
}

# kavrion_write_wayland_session ROOT DESKTOP
# Ensures the standard Wayland session entry exists for DESKTOP.
kavrion_write_wayland_session() {
    local root="${1%/}" desktop="$2"
    local dir="$root/usr/share/wayland-sessions"
    local name="" exec_line=""
    case "$desktop" in
        hyprland) name="hyprland.desktop"; exec_line="/usr/bin/start-hyprland" ;;
        sway)     name="sway.desktop"; exec_line="/usr/bin/sway" ;;
        niri)
            name="niri.desktop"
            if [[ -x "$root/usr/bin/niri-session" ]]; then
                exec_line="/usr/bin/niri-session"
            else
                exec_line="/usr/bin/niri"
            fi
            ;;
        kde)      name="plasma.desktop"; exec_line="/usr/bin/startplasma-wayland" ;;
        gnome)    name="gnome.desktop"; exec_line="/usr/bin/gnome-session" ;;
        *) return 0 ;;
    esac
    mkdir -p "$dir"
    cat > "$dir/$name" <<EOF
[Desktop Entry]
Name=$desktop
Comment=Kavrion $desktop session
Exec=$exec_line
Type=Application
DesktopNames=$desktop
EOF
    chmod 0644 "$dir/$name"
}

# kavrion_write_sddm_wayland ROOT DESKTOP KEYMAP
# Writes the SDDM Wayland fragment (DisplayServer=wayland + CompositorCommand)
# for non-GNOME desktops. GNOME uses GDM and does not need SDDM.
kavrion_write_sddm_wayland() {
    local root="${1%/}" desktop="$2" keymap="${3:-us}"
    case "$desktop" in
        hyprland|sway|niri|kde) ;;
        *) return 0 ;;
    esac
    kavrion_xkb_for_keymap "$keymap"
    local compositor="weston --shell=kiosk"
    if [[ "$desktop" == "kde" ]]; then
        compositor="kwin_wayland --drm --no-lockscreen --no-global-shortcuts"
    else
        mkdir -p "$root/usr/lib/kavrion"
        cat > "$root/usr/lib/kavrion/weston-greeter" <<'WESTON_WRAPPER'
#!/bin/sh
# Poke the runtime directory after weston creates its Wayland socket: Kavrion's
# tmpfs inotify does not deliver an event for the socket bind itself, which
# leaves SDDM's WaylandSocketWatcher waiting until timeout. The poker runs in a
# background subshell and the wrapper execs weston so SDDM can terminate the
# compositor process cleanly when the greeter session ends.
runtime="${XDG_RUNTIME_DIR:-/tmp}"
(
    i=0
    while [ "$i" -lt 200 ]; do
        for sock in "$runtime"/wayland-*; do
            if [ -S "$sock" ]; then
                j=0
                while [ "$j" -lt 10 ]; do
                    : > "$runtime/.kavrion-wayland-ready" 2>/dev/null || true
                    rm -f "$runtime/.kavrion-wayland-ready" 2>/dev/null || true
                    sleep 0.1
                    j=$((j + 1))
                done
                exit 0
            fi
        done
        sleep 0.05
        i=$((i + 1))
    done
) >/dev/null 2>&1 &
exec weston --shell=kiosk "$@"
WESTON_WRAPPER
        chmod 0755 "$root/usr/lib/kavrion/weston-greeter"
        compositor="/usr/lib/kavrion/weston-greeter"
    fi
    mkdir -p "$root/etc/sddm.conf.d"
    cat > "$root/etc/sddm.conf.d/10-kavrion-wayland.conf" <<EOF
# Written by the Kavrion installer: Wayland greeter/session configuration.
[General]
DisplayServer=wayland
GreeterEnvironment=XKB_DEFAULT_LAYOUT=$KAVRION_XKB_LAYOUT,XKB_DEFAULT_VARIANT=$KAVRION_XKB_VARIANT
InputMethod=

[Wayland]
CompositorCommand=$compositor
EnableHiDPI=true
EOF
    chmod 0644 "$root/etc/sddm.conf.d/10-kavrion-wayland.conf"
}

# kavrion_write_desktop_system ROOT DESKTOP KEYMAP
kavrion_write_desktop_system() {
    local root="${1%/}" desktop="$2" keymap="${3:-us}"
    kavrion_write_xkb_system "$root" "$keymap"
    kavrion_write_wayland_session "$root" "$desktop"
    kavrion_write_sddm_wayland "$root" "$desktop" "$keymap"
}

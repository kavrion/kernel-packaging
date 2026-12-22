#!/usr/bin/env bash
# Start the Quickshell desktop shell once at Hyprland session startup.
#
# Kept as a small script so autostart.lua does not depend on nested shell
# quoting. QT_QUICK_BACKEND defaults to the software renderer: on Kavrion /
# Mesa kms_swrast/llvmpipe the Qt OpenGL backend blocks the shell.
set -u

# Stop a leftover shell from a previous session before replacing it.
pkill -f '^([^ ]*/)?(qs|quickshell) -p .*quickshell/Shell[.]qml' 2>/dev/null || true

BIN="$(command -v quickshell 2>/dev/null || command -v qs 2>/dev/null || true)"
if [ -z "$BIN" ]; then
    exit 0
fi

export QT_QUICK_BACKEND="${QT_QUICK_BACKEND:-software}"
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland;xcb}"
export QT_LOGGING_RULES="${QT_LOGGING_RULES:-qt.qpa.wayland.textinput.warning=false}"

# When Hyprland is started outside a display manager, WAYLAND_DISPLAY may not
# be exported to children; use the socket it just created in XDG_RUNTIME_DIR.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        for sock in "$XDG_RUNTIME_DIR"/wayland-*; do
            if [ -S "$sock" ]; then
                WAYLAND_DISPLAY="${sock##*/}"
                export WAYLAND_DISPLAY
                break 2
            fi
        done
        sleep 0.5
    done
fi

if [ -z "${WAYLAND_DISPLAY:-}" ]; then
    exit 0
fi

exec "$BIN" -p "${QS_SHELL_PATH:-$HOME/.config/hypr/scripts/quickshell/Shell.qml}"

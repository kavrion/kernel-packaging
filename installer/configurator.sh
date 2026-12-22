#!/usr/bin/env bash
set -euo pipefail

# X installer configurator (text). Collects install options and writes the
# JSON config used by install.sh.
#   X_CONFIG_OUT  output path (default /tmp/x-install.json)

source "$(dirname "${BASH_SOURCE[0]}")/ui.sh"

OUT="${X_CONFIG_OUT:-/tmp/x-install.json}"
DRY="${X_DRY:-0}"

# Optional kernel parameters (automation/headless installs, e.g.
# console=ttyS0). Kept out of the interactive prompts; install.sh validates
# the value again before using it.
KERNEL_PARAMS="${X_INSTALL_KERNEL_PARAMS:-}"
if [[ -n "$KERNEL_PARAMS" && ! "$KERNEL_PARAMS" =~ ^[A-Za-z0-9_=.,:/@%+-]+([[:space:]][A-Za-z0-9_=.,:/@%+-]+)*$ ]]; then
    echo "configurator: invalid X_INSTALL_KERNEL_PARAMS" >&2
    exit 1
fi

valid_hostname() { [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]]; }
valid_user() { [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; }
valid_secret() { ! [[ "$1" =~ [\"\\] ]]; }
valid_packages() {
    [[ -z "$1" || "$1" =~ ^[A-Za-z0-9][A-Za-z0-9@._+:-]*([[:space:]][A-Za-z0-9][A-Za-z0-9@._+:-]*)*$ ]]
}

# Disk list (real install targets only). Floppies, optical drives, loop and
# memory devices are never installable, and the live medium must not be
# offered: selecting it would erase the installer itself.
LIVE_SRC="$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null || true)"
LIVE_DISK=""
if [[ -n "$LIVE_SRC" ]]; then
    LIVE_DISK="$(lsblk -no PKNAME "$LIVE_SRC" 2>/dev/null | head -1 || true)"
fi
mapfile -t DISKS < <(
    lsblk -dno NAME,SIZE,TYPE 2>/dev/null | awk -v live="$LIVE_DISK" '
        $3 == "disk" &&
        $1 !~ /^(fd|sr|loop|zram|ram|dm-)/ &&
        (live == "" || $1 != live) {
            print "/dev/" $1 " (" $2 ")"
        }'
)

if (( ${#DISKS[@]} == 0 )); then
    echo "configurator: no disks found" >&2
    exit 1
fi
DISK=""
select_one DISK "Select the installation disk" "${DISKS[@]}"
DISK="${DISK%% *}"

# Install mode: wipe the disk or install into its free space (dualboot).
MODE=""
select_one MODE "Install mode" \
    "Wipe the disk (delete everything)" \
    "Dualboot (use free space, keep existing OS)"
if [[ "$MODE" == Dualboot* ]]; then MODE="dualboot"; else MODE="wipe"; fi

# EFI System Partition size for full-disk installs. Dualboot always reuses the
# existing ESP, so this prompt is skipped there. The automatic default is 2
# GiB; manual sizing covers the useful range up to 10 GiB.
ESP_SIZE="2"
if [[ "$MODE" == "wipe" ]]; then
    ESP_CHOICE=""
    select_one ESP_CHOICE "EFI System Partition size" \
        "Auto (2 GiB, recommended)" \
        "Manual (choose 4, 6, 8 or 10 GiB)"
    if [[ "$ESP_CHOICE" == Manual* ]]; then
        ESP_MANUAL=""
        select_one ESP_MANUAL "Manual EFI System Partition size" \
            "4 GiB" "6 GiB" "8 GiB" "10 GiB"
        ESP_SIZE="${ESP_MANUAL%% *}"
    fi
fi

# Language -> system locale.
LANG_OPTIONS=("English" "Español" "Deutsch" "Français")
LANG_LABEL=""
select_one LANG_LABEL "System language" "${LANG_OPTIONS[@]}"
case "$LANG_LABEL" in
    Español)  LANG_CODE="es"; LOCALE="es_ES.UTF-8" ;;
    Deutsch)  LANG_CODE="de"; LOCALE="de_DE.UTF-8" ;;
    Français) LANG_CODE="fr"; LOCALE="fr_FR.UTF-8" ;;
    *)        LANG_CODE="en"; LOCALE="en_US.UTF-8" ;;
esac

# Keyboard layout (vconsole).
KB_OPTIONS=("us" "es" "de" "fr" "uk" "latam" "br-abnt2")
select_one KEYMAP "Keyboard layout" "${KB_OPTIONS[@]}"

# Timezone (curated subset).
TZ_OPTIONS=("UTC" "Europe/Madrid" "Europe/London" "Europe/Berlin" "America/Mexico_City"
            "America/Argentina/Buenos_Aires" "America/Los_Angeles" "Asia/Tokyo")
select_one TIMEZONE "Timezone" "${TZ_OPTIONS[@]}"

HOST=""
while [[ -z "$HOST" ]]; do
    ask_value HOST "Hostname (default: x)"
    HOST="${HOST:-x}"
    valid_hostname "$HOST" || { echo "invalid hostname"; HOST=""; }
done

USER=""
while [[ -z "$USER" ]]; do
    ask_value USER "Username"
    valid_user "$USER" || { echo "invalid username"; USER=""; }
done

PASS=""
PASS2="x"
while [[ -z "$PASS" || "$PASS" != "$PASS2" ]]; do
    ask_password PASS "User password"
    ask_password PASS2 "Repeat the password"
    if ! valid_secret "$PASS"; then
        echo "password cannot contain double quote or backslash"
        PASS=""; PASS2="x"
    elif [[ -n "$PASS" && "$PASS" != "$PASS2" ]]; then
        echo "passwords do not match"
    fi
done

# Package profile.
PROFILE=""
select_one PROFILE "Package profile" "Full (all packages)" "Core (minimal system)"
if [[ "$PROFILE" == Core* ]]; then PROFILE="core"; else PROFILE="full"; fi

# Desktop environment.
DESKTOP=""
select_one DESKTOP "Desktop environment" \
    "None (console only)" \
    "Sway (Wayland)" \
    "Hyprland (Wayland)" \
    "Niri (Wayland)" \
    "KDE Plasma" \
    "GNOME"
case "$DESKTOP" in
    Sway*)     DESKTOP="sway" ;;
    Hyprland*) DESKTOP="hyprland" ;;
    Niri*)     DESKTOP="niri" ;;
    KDE*)      DESKTOP="kde" ;;
    GNOME*)    DESKTOP="gnome" ;;
    *)         DESKTOP="none" ;;
esac

EXTRA_PACKAGES="${X_INSTALL_EXTRA_PACKAGES-__ask__}"
if [[ "$EXTRA_PACKAGES" == "__ask__" ]]; then
    EXTRA_PACKAGES=""
    while :; do
        ask_value EXTRA_PACKAGES "Extra packages to install now (space-separated, optional)"
        if valid_packages "$EXTRA_PACKAGES"; then
            break
        fi
        echo "invalid package name (use names like firefox git neovim)"
    done
fi
if ! valid_packages "$EXTRA_PACKAGES"; then
    echo "configurator: invalid X_INSTALL_EXTRA_PACKAGES" >&2
    exit 1
fi

# Optional virtualization stack (QEMU/KVM + libvirt + virt-manager).
VIRT="no"
confirm_yes "Install the virtualization stack (QEMU/KVM + libvirt + virt-manager)?" n && VIRT="yes"

# NetworkManager is enabled by default on the installed system.
NETWORKMANAGER="yes"
nm_env="${KAVRION_ENABLE_NETWORKMANAGER:-}"
if [[ -n "$nm_env" ]]; then
    case "${nm_env,,}" in
        0|no|false|off) NETWORKMANAGER="no" ;;
        1|yes|true|on) NETWORKMANAGER="yes" ;;
        *)
            echo "configurator: invalid KAVRION_ENABLE_NETWORKMANAGER value '$nm_env' (use yes/no)" >&2
            exit 1
            ;;
    esac
else
    confirm_yes "Enable NetworkManager on first boot?" y || NETWORKMANAGER="no"
fi

required_root_gib() {
    local gib=10
    [[ "$PROFILE" == "full" ]] && gib=$((gib + 5))
    [[ "$DESKTOP" != "none" ]] && gib=$((gib + 15))
    [[ "$VIRT" == "yes" ]] && gib=$((gib + 6))
    printf '%s' "$gib"
}

REQUIRED_ROOT_GIB="$(required_root_gib)"
DISK_BYTES="$(blockdev --getsize64 "$DISK" 2>/dev/null || lsblk -bno SIZE "$DISK" 2>/dev/null | head -1 || true)"
if [[ "$DISK_BYTES" =~ ^[0-9]+$ ]]; then
    DISK_GIB=$((DISK_BYTES / 1024 / 1024 / 1024))
    if [[ "$MODE" == "wipe" ]]; then
        AVAILABLE_ROOT_GIB=$((DISK_GIB - ESP_SIZE))
        if (( AVAILABLE_ROOT_GIB < REQUIRED_ROOT_GIB )); then
            echo "configurator: disk $DISK is too small: ${DISK_GIB} GiB total leaves ${AVAILABLE_ROOT_GIB} GiB for root after the ${ESP_SIZE} GiB ESP" >&2
            echo "configurator: profile=$PROFILE desktop=$DESKTOP virt=$VIRT needs at least ${REQUIRED_ROOT_GIB} GiB root (disk of at least $((REQUIRED_ROOT_GIB + ESP_SIZE)) GiB)" >&2
            exit 1
        fi
    elif command -v sgdisk >/dev/null 2>&1; then
        local_start="$(sgdisk -F "$DISK" 2>/dev/null || true)"
        local_end="$(sgdisk -E "$DISK" 2>/dev/null || true)"
        if [[ "$local_start" =~ ^[0-9]+$ && "$local_end" =~ ^[0-9]+$ && "$local_end" -gt "$local_start" ]]; then
            local_ssz="$(blockdev --getss "$DISK" 2>/dev/null || echo 512)"
            FREE_GIB=$(( (local_end - local_start + 1) * local_ssz / 1024 / 1024 / 1024 ))
            if (( FREE_GIB < REQUIRED_ROOT_GIB )); then
                echo "configurator: free region on $DISK is ${FREE_GIB} GiB; profile=$PROFILE desktop=$DESKTOP virt=$VIRT needs at least ${REQUIRED_ROOT_GIB} GiB root" >&2
                exit 1
            fi
        fi
    fi
fi

echo
echo "X uses an ext4 root filesystem, systemd-boot and a Kavrion Boot Image (Kavrion kernel)."
echo "LUKS, btrfs and NVIDIA proprietary modules are not supported by the Kavrion kernel yet."
if [[ "$MODE" == "wipe" ]]; then
    echo "Root space required: ${REQUIRED_ROOT_GIB} GiB + ${ESP_SIZE} GiB ESP."
else
    echo "Root space required: ${REQUIRED_ROOT_GIB} GiB in the free region (existing ESP reused)."
fi

if [[ "$DRY" == "1" ]]; then
    printf '{"disk":"%s","mode":"%s","esp_size":"%s","hostname":"%s","username":"%s","language":"%s","locale":"%s","keyboard":"%s","timezone":"%s","profile":"%s","extra_packages":"%s","bootloader":"systemd-boot","kernel":"kavrion-kernel","kernel_params":"%s","encryption":"no","desktop":"%s","virtualization":"%s","networkmanager":"%s","backend":"xpm"}\n' \
        "$DISK" "$MODE" "$ESP_SIZE" "$HOST" "$USER" "$LANG_CODE" "$LOCALE" "$KEYMAP" "$TIMEZONE" "$PROFILE" "$EXTRA_PACKAGES" "$KERNEL_PARAMS" "$DESKTOP" "$VIRT" "$NETWORKMANAGER"
    exit 0
fi

if [[ "$MODE" == "dualboot" ]]; then
    if ! confirm_yes "Dualboot: X will be installed into the free space of $DISK; existing partitions and the ESP are preserved. Continue?" n; then
        echo "configurator: cancelled, dropping to a shell"
        exit 1
    fi
else
    if ! confirm_yes "WARNING: everything on $DISK will be erased. Continue?" n; then
        echo "configurator: cancelled, dropping to a shell"
        exit 1
    fi
fi

cat > "$OUT" <<EOF
{"disk":"$DISK","mode":"$MODE","esp_size":"$ESP_SIZE","hostname":"$HOST","username":"$USER","password":"$PASS","language":"$LANG_CODE","locale":"$LOCALE","keyboard":"$KEYMAP","timezone":"$TIMEZONE","profile":"$PROFILE","extra_packages":"$EXTRA_PACKAGES","backend":"xpm","bootloader":"systemd-boot","kernel":"kavrion-kernel","kernel_params":"$KERNEL_PARAMS","encryption":"no","desktop":"$DESKTOP","virtualization":"$VIRT","networkmanager":"$NETWORKMANAGER"}
EOF
chmod 600 "$OUT"
echo "configuration written to $OUT"

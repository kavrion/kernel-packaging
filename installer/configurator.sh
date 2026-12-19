#!/usr/bin/env bash
set -euo pipefail

# Kavrion installer configurator (text). Collects install options and writes
# the JSON config used by install.sh.
#   X_CONFIG_OUT  output path (default /tmp/x-install.json)

source "$(dirname "${BASH_SOURCE[0]}")/ui.sh"

OUT="${X_CONFIG_OUT:-/tmp/x-install.json}"
DRY="${X_DRY:-0}"

KERNEL_PARAMS="${X_INSTALL_KERNEL_PARAMS:-}"
if [[ -n "$KERNEL_PARAMS" && ! "$KERNEL_PARAMS" =~ ^[A-Za-z0-9_=.,:/@%+-]+([[:space:]][A-Za-z0-9_=.,:/@%+-]+)*$ ]]; then
    echo "configurator: invalid X_INSTALL_KERNEL_PARAMS" >&2
    exit 1
fi

valid_hostname() { [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]]; }
valid_user() { [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; }
valid_secret() { ! [[ "$1" =~ [\"\\] ]]; }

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

DISK=""
while [[ -z "$DISK" ]]; do
    if (( ${#DISKS[@]} == 0 )); then
        echo "configurator: no disks found" >&2
        exit 1
    fi
    select_one DISK "Select the installation disk" "${DISKS[@]}"
    DISK="${DISK%% *}"
done

MODE=""
select_one MODE "Install mode" \
    "Wipe the disk (delete everything)" \
    "Dualboot (use free space, keep existing OS)"
[[ "$MODE" == Dualboot* ]] && MODE="dualboot" || MODE="wipe"

ESP_SIZE="2"
if [[ "$MODE" == "wipe" ]]; then
    ESP_CHOICE=""
    select_one ESP_CHOICE "EFI System Partition size" \
        "Auto (2 GiB, recommended)" \
        "Manual (choose 4, 6, 8 or 10 GiB)"
    if [[ "$ESP_CHOICE" == Manual* ]]; then
        ESP_SIZE=""
        while [[ ! "$ESP_SIZE" =~ ^([1-9]|10)$ ]]; do
            select_one ESP_SIZE "Manual EFI System Partition size" \
                "4 GiB" "6 GiB" "8 GiB" "10 GiB"
            ESP_SIZE="${ESP_SIZE%% *}"
        done
    fi
fi

LANG_OPTIONS=("English" "Espanol" "Deutsch" "Francais")
LANG_LABEL=""
select_one LANG_LABEL "System language" "${LANG_OPTIONS[@]}"
case "$LANG_LABEL" in
    Espanol)  LANG_CODE="es"; LOCALE="es_ES.UTF-8" ;;
    Deutsch)  LANG_CODE="de"; LOCALE="de_DE.UTF-8" ;;
    Francais) LANG_CODE="fr"; LOCALE="fr_FR.UTF-8" ;;
    *)        LANG_CODE="en"; LOCALE="en_US.UTF-8" ;;
esac

KB_OPTIONS=("us" "es" "de" "fr" "uk" "latam" "br-abnt2")
KEYMAP=""
while [[ -z "$KEYMAP" ]]; do
    select_one KEYMAP "Keyboard layout" "${KB_OPTIONS[@]}"
done

TZ_OPTIONS=("UTC" "Europe/Madrid" "Europe/London" "Europe/Berlin" "America/Mexico_City"
            "America/Argentina/Buenos_Aires" "America/Los_Angeles" "Asia/Tokyo")
TIMEZONE=""
while [[ -z "$TIMEZONE" ]]; do
    select_one TIMEZONE "Timezone" "${TZ_OPTIONS[@]}"
done

HOST=""
while [[ -z "$HOST" ]]; do
    ask_value HOST "Hostname (default: kavrion)"
    HOST="${HOST:-kavrion}"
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

PROFILE=""
select_one PROFILE "Package profile" "Full (all packages)" "Core (minimal system)"
[[ "$PROFILE" == Core* ]] && PROFILE="core" || PROFILE="full"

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

VIRT="no"
confirm_yes "Install the virtualization stack (QEMU/KVM + libvirt + virt-manager)?" n && VIRT="yes"

NETWORKMANAGER="yes"
if [[ "${KAVRION_ENABLE_NETWORKMANAGER:-yes}" =~ ^(0|no|false|off)$ ]]; then
    NETWORKMANAGER="no"
else
    confirm_yes "Enable NetworkManager on first boot?" y || NETWORKMANAGER="no"
fi

echo
echo "Kavrion uses an ext4 root filesystem, systemd-boot and a Kavrion Boot Image."
echo "LUKS and btrfs are not supported by the Kavrion kernel yet."

if [[ "$DRY" == "1" ]]; then
    printf '{"disk":"%s","mode":"%s","esp_size":"%s","hostname":"%s","username":"%s","language":"%s","locale":"%s","keyboard":"%s","timezone":"%s","profile":"%s","bootloader":"systemd-boot","kernel":"kavrion-kernel","kernel_params":"%s","encryption":"no","desktop":"%s","virtualization":"%s","networkmanager":"%s","backend":"xpm"}\n' \
        "$DISK" "$MODE" "$ESP_SIZE" "$HOST" "$USER" "$LANG_CODE" "$LOCALE" "$KEYMAP" "$TIMEZONE" "$PROFILE" "$KERNEL_PARAMS" "$DESKTOP" "$VIRT" "$NETWORKMANAGER"
    exit 0
fi

if [[ "$MODE" == "dualboot" ]]; then
    if ! confirm_yes "Dualboot: Kavrion will be installed into the free space of $DISK; existing partitions and the ESP are preserved. Continue?" n; then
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
{"disk":"$DISK","mode":"$MODE","esp_size":"$ESP_SIZE","hostname":"$HOST","username":"$USER","password":"$PASS","language":"$LANG_CODE","locale":"$LOCALE","keyboard":"$KEYMAP","timezone":"$TIMEZONE","profile":"$PROFILE","backend":"xpm","bootloader":"systemd-boot","kernel":"kavrion-kernel","kernel_params":"$KERNEL_PARAMS","encryption":"no","desktop":"$DESKTOP","virtualization":"$VIRT","networkmanager":"$NETWORKMANAGER"}
EOF
chmod 600 "$OUT"
echo "configuration written to $OUT"

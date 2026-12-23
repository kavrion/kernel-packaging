#!/usr/bin/env bash
set -Eeuo pipefail
umask 022

# Kavrion installer: partitions (GPT ESP + ext4 root), installs Arch userland
# packages online with xpm (official mirrors + AUR via xpm-aur), installs the
# Kavrion kernel/scripts/tools directly from the live medium, configures users
# and boot (systemd-boot + Kavrion Boot Image) and runs the provisioning CLI.
#
# Online mode is the default for the Kavrion ISO: no local package repository
# or bundled .xp packages are required or embedded.
#
#   X_INSTALL_JSON  config path (default /tmp/x-install.json)
#   X_DRY=1         validate and print the plan only
#   X_AUTO=1        unattended mode (autoinstall.sh)
#   KAVRION_ONLINE  1/0/auto (auto when direct kernel assets are present)
#   KAVRION_KERNEL_DIR  direct kernel assets (default /usr/share/kavrion/kernel)
#   KAVRION_ARCH_REPO_URL  optional custom Arch repository URL (tests/offline)
#   KAVRION_OFFLINE=1 skip the online network check
#   KAVRION_ENABLE_NETWORKMANAGER=0|1 override NetworkManager enablement
#     (default: enabled; the JSON "networkmanager" field also selects it)
#   KAVRION_REPO_DIR  legacy local signed Kavrion repository (not used online)
#   KAVRION_REPO_PUBLIC_KEY  public key for a legacy signed Kavrion repository
#
# Signature verification is required for official Arch packages and, when a
# legacy local repository is configured, for that repository too. There is no
# insecure/unverified fallback.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/ui.sh"
source "$DIR/network.sh"
source "$DIR/xpm_conf.sh"
source "$DIR/desktop.sh"
source "$DIR/validate.sh"
source "$DIR/guard.sh"
export INSTALLER_DIR="$DIR"

JSON="${X_INSTALL_JSON:-/tmp/x-install.json}"
DRY="${X_DRY:-0}"
MNT=/mnt
LOG="${X_INSTALL_LOG:-/tmp/kavrion-install.log}"
PSEUDO_MOUNTED=0
AUR_SUDOERS_DROPIN=""
AUR_RESOLV_CREATED=0
declare -a AUR_PACKAGES=()

log() { printf '\033[1;34m::\033[0m %s\n' "$*" >&2; }
ok() { printf 'ok: %s\n' "$*" >&2; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

target_systemctl() {
    systemctl --root="$MNT" "$@"
}

online_kernel_dir() {
    local root="${KAVRION_KERNEL_DIR:-/usr/share/kavrion/kernel}"
    local dir=""
    if [[ -L "$root/current" ]]; then
        dir="$(readlink -f "$root/current" 2>/dev/null || true)"
    elif [[ -d "$root/current" ]]; then
        dir="$root/current"
    fi
    if [[ -n "$dir" && -s "$dir/kernel.efi" && -s "$dir/initramfs.cpio" ]]; then
        printf '%s\n' "$dir"
        return 0
    fi
    dir="$(find "$root" -mindepth 1 -maxdepth 1 -type d -name '*-kavrion' -print -quit 2>/dev/null || true)"
    if [[ -n "$dir" && -s "$dir/kernel.efi" && -s "$dir/initramfs.cpio" ]]; then
        printf '%s\n' "$dir"
        return 0
    fi
    return 1
}

KAVRION_KERNEL_DIR="${KAVRION_KERNEL_DIR:-/usr/share/kavrion/kernel}"
KAVRION_SCRIPTS_DIR="${KAVRION_SCRIPTS_DIR:-/usr/share/kavrion/scripts}"
KAVRION_X_CONFIG_DIR="${KAVRION_X_CONFIG_DIR:-/usr/share/x/config}"
case "${KAVRION_ONLINE:-auto}" in
    1|yes|true|on) KAVRION_ONLINE=1 ;;
    0|no|false|off) KAVRION_ONLINE=0 ;;
    auto|"")
        if online_kernel_dir >/dev/null 2>&1; then
            KAVRION_ONLINE=1
        else
            KAVRION_ONLINE=0
        fi
        ;;
    *) die "invalid KAVRION_ONLINE value '${KAVRION_ONLINE}' (use 1, 0 or auto)" ;;
esac
if [[ "$KAVRION_ONLINE" == "1" ]]; then
    KAVRION_REPO_DIR=""
else
    if [[ -z "${KAVRION_REPO_DIR:-}" ]]; then
        for candidate in /run/kavrion/repo /root/kavrion/repo /usr/share/kavrion/repo /var/lib/kavrion/repo; do
            if [[ -d "$candidate" && -f "$candidate/kavrion.db" ]]; then
                KAVRION_REPO_DIR="$candidate"
                break
            fi
        done
        KAVRION_REPO_DIR="${KAVRION_REPO_DIR:-/run/kavrion/repo}"
    fi
fi
export KAVRION_ONLINE

jget() {
    if command -v jq >/dev/null 2>&1; then
        jq -r --arg key "$1" '.[$key] // empty' "$JSON" 2>/dev/null | head -1
    else
        sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$JSON" | head -1
    fi
}

mkdir -p "$(dirname "$LOG")" 2>/dev/null || true
if [[ "${X_AUTO:-0}" == "1" ]]; then
    : >> "$LOG"
else
    : > "$LOG"
    exec > >(tee -a "$LOG") 2>&1
fi
[[ -f "$JSON" ]] || die "$JSON does not exist (run the configurator)"

DISK="$(jget disk)"
HOST="$(jget hostname)"
USER="$(jget username)"
PASS="$(jget password)"
LANG_CODE="$(jget language)"; LANG_CODE="${LANG_CODE:-en}"
LOCALE="$(jget locale)"; LOCALE="${LOCALE:-en_US.UTF-8}"
KEYMAP="$(jget keyboard)"; KEYMAP="${KEYMAP:-us}"
TIMEZONE="$(jget timezone)"; TIMEZONE="${TIMEZONE:-UTC}"
PROFILE="$(jget profile)"; PROFILE="${PROFILE:-full}"
EXTRA_PACKAGES="$(jget extra_packages)"
DESKTOP="$(jget desktop)"; DESKTOP="${DESKTOP:-none}"
BACKEND="$(jget backend)"; BACKEND="${X_INSTALL_BACKEND:-${BACKEND:-xpm}}"
KERNEL="$(jget kernel)"; KERNEL="${KERNEL:-kavrion-kernel}"
BOOT="$(jget bootloader)"; BOOT="${BOOT:-systemd-boot}"
ENC="$(jget encryption)"; ENC="${ENC:-no}"
VIRT="$(jget virtualization)"; VIRT="${VIRT:-no}"
AUR_TOOLS="${X_AUR_TOOLS:-auto}"
case "${AUR_TOOLS,,}" in
    auto|1|yes|true|on|0|no|false|off) ;;
    *) die "invalid X_AUR_TOOLS value '$AUR_TOOLS' (use auto, 1 or 0)" ;;
esac
AUR_XFETCH="${X_AUR_XFETCH-xfetch-core-bin}"
AUR_XTOP="${X_AUR_XTOP-xtop-bin}"
NETWORKMANAGER="$(jget networkmanager)"
if [[ -n "${KAVRION_ENABLE_NETWORKMANAGER:-}" ]]; then
    NETWORKMANAGER="$KAVRION_ENABLE_NETWORKMANAGER"
fi
NETWORKMANAGER="${NETWORKMANAGER:-yes}"
case "${NETWORKMANAGER,,}" in
    yes|1|true|on) ENABLE_NM=1 ;;
    no|0|false|off) ENABLE_NM=0 ;;
    *) die "invalid networkmanager value '$NETWORKMANAGER' (use yes/no)" ;;
esac
MODE="$(jget mode)"; MODE="${MODE:-wipe}"
ESP_SIZE="$(jget esp_size)"; ESP_SIZE="${ESP_SIZE:-2}"
MIN_SIZE="$(jget min_size)"; MIN_SIZE="${MIN_SIZE:-8}"
KERNEL_PARAMS="$(jget kernel_params)"
XPM_BIN="${XPM_BIN:-xpm}"

[[ -n "$DISK" && -n "$HOST" && -n "$USER" ]] || die "incomplete JSON config"
[[ "$BACKEND" == "xpm" ]] || die "invalid backend '$BACKEND' (Kavrion installs with xpm)"
[[ "$KERNEL" == "kavrion-kernel" ]] || die "unsupported kernel '$KERNEL' (Kavrion uses kavrion-kernel)"
[[ "$BOOT" == "systemd-boot" ]] || die "unsupported bootloader '$BOOT' (Kavrion uses systemd-boot)"
[[ "$ENC" == "no" ]] || die "LUKS is not supported by the Kavrion kernel yet"
[[ "$MODE" == "wipe" || "$MODE" == "dualboot" ]] || die "invalid mode '$MODE'"
[[ "$ESP_SIZE" =~ ^([1-9]|10)$ ]] || die "esp_size must be 1..10 GiB"
[[ "$MIN_SIZE" =~ ^[0-9]+$ ]] || die "min_size must be a number of GiB"
[[ "$PROFILE" == "full" || "$PROFILE" == "core" ]] || die "invalid profile '$PROFILE'"
case "$DESKTOP" in none|sway|hyprland|niri|kde|gnome) ;; *) die "invalid desktop '$DESKTOP'" ;; esac
case "$VIRT" in yes|no) ;; *) die "invalid virtualization '$VIRT'" ;; esac
[[ "$HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]] || die "invalid hostname"
[[ "$USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "invalid username"
[[ -n "$PASS" ]] || die "empty password"
if [[ -n "$KERNEL_PARAMS" && ! "$KERNEL_PARAMS" =~ ^[A-Za-z0-9_=.,:/@%+-]+([[:space:]][A-Za-z0-9_=.,:/@%+-]+)*$ ]]; then
    die "kernel_params contains unsupported characters"
fi
if [[ -n "$EXTRA_PACKAGES" && ! "$EXTRA_PACKAGES" =~ ^[A-Za-z0-9][A-Za-z0-9@._+:-]*([[:space:]][A-Za-z0-9][A-Za-z0-9@._+:-]*)*$ ]]; then
    die "extra_packages contains unsupported characters"
fi
declare -a EXTRA_PKGS=()
if [[ -n "$EXTRA_PACKAGES" ]]; then
    read -r -a EXTRA_PKGS <<< "$EXTRA_PACKAGES"
fi

required_root_gib() {
    local gib=10
    if [[ "$PROFILE" == "full" ]]; then
        gib=$((gib + 5))
    fi
    if [[ "$DESKTOP" != "none" ]]; then
        gib=$((gib + 15))
    fi
    if [[ "$VIRT" == "yes" ]]; then
        gib=$((gib + 6))
    fi
    printf '%s' "$gib"
}
REQUIRED_ROOT_GIB="$(required_root_gib)"

if [[ "$DRY" == "1" ]]; then
    echo "install plan:"
    echo "  disk:       $DISK ($MODE)"
    echo "  esp:        ${ESP_SIZE} GiB"
    echo "  root:       ext4 (no LUKS; Kavrion kernel supports ext4 only)"
    echo "  hostname:   $HOST"
    echo "  user:       $USER"
    echo "  locale/key: $LOCALE / $KEYMAP / $TIMEZONE"
    echo "  profile:    $PROFILE  desktop: $DESKTOP  virt: $VIRT"
    echo "  space:      ${REQUIRED_ROOT_GIB} GiB root + ${ESP_SIZE} GiB ESP"
    [[ -n "$EXTRA_PACKAGES" ]] && echo "  extra pkgs: $EXTRA_PACKAGES"
    if [[ "$ENABLE_NM" == "1" ]]; then
        echo "  network:    NetworkManager enabled"
    else
        echo "  network:    NetworkManager masked"
    fi
    if [[ "$KAVRION_ONLINE" == "1" ]]; then
        echo "  package:    xpm (online userland mirrors; direct Kavrion kernel/scripts/tools)"
        echo "  signatures: required (userland packages)"
        echo "  kernel src: direct live assets (no local package repo)"
    else
        echo "  package:    xpm (userland mirrors + signed Kavrion repo $KAVRION_REPO_DIR)"
        echo "  signatures: required (Kavrion repo + userland packages)"
    fi
    echo "  tools:      xpm xpkg xpm-aur"
    echo "  aur tools:  ${AUR_XFETCH:-none} ${AUR_XTOP:-none} (mode: ${AUR_TOOLS,,})"
    echo "  kernel:     $KERNEL (systemd-boot + KBI)"
    echo "  extra args: ${KERNEL_PARAMS:-none}"
    exit 0
fi

[[ "$(id -u)" -eq 0 ]] || die "requires root"
kavrion_require_live_environment || exit 1
[[ -b "$DISK" ]] || die "$DISK is not a block device"
if [[ "$DISK" =~ ^/dev/(fd|sr|loop|zram|ram|dm-) ]]; then
    die "$DISK is not an installable disk"
fi
[[ -d /sys/firmware/efi ]] || die "Kavrion boots through UEFI only; boot the installer in UEFI mode"
command -v "$XPM_BIN" >/dev/null 2>&1 || die "xpm is not available in the live environment"
if [[ "$KAVRION_ONLINE" == "1" ]]; then
    online_kernel_dir >/dev/null || die "missing direct Kavrion kernel assets under $KAVRION_KERNEL_DIR (kernel.efi + initramfs.cpio)"
    [[ -d "$KAVRION_SCRIPTS_DIR" ]] || die "missing Kavrion scripts directory $KAVRION_SCRIPTS_DIR"
    [[ -f "$KAVRION_SCRIPTS_DIR/bin/x" ]] || die "missing Kavrion x CLI under $KAVRION_SCRIPTS_DIR/bin"
    [[ -d "$KAVRION_SCRIPTS_DIR/config" ]] || die "missing Kavrion config under $KAVRION_SCRIPTS_DIR/config"
    command -v xpkg >/dev/null 2>&1 || die "xpkg is not available in the live environment"
    command -v xpm-aur >/dev/null 2>&1 || die "xpm-aur is not available in the live environment"
else
    [[ -d "$KAVRION_REPO_DIR" && -f "$KAVRION_REPO_DIR/kavrion.db" ]] || \
        die "missing local Kavrion repository at $KAVRION_REPO_DIR (kavrion.db)"
fi
command -v sgdisk >/dev/null 2>&1 || die "sgdisk (gptfdisk) is not available in the live environment"
command -v mkfs.vfat >/dev/null 2>&1 || die "mkfs.vfat (dosfstools) is not available in the live environment"
command -v mkfs.ext4 >/dev/null 2>&1 || die "mkfs.ext4 (e2fsprogs) is not available in the live environment"
command -v gpg >/dev/null 2>&1 || die "gpg (gnupg) is not available in the live environment"
command -v objcopy >/dev/null 2>&1 || die "objcopy (binutils) is not available in the live environment"
command -v objdump >/dev/null 2>&1 || die "objdump (binutils) is not available in the live environment"

if [[ "$MODE" == "wipe" ]]; then
    disk_bytes="$(blockdev --getsize64 "$DISK" 2>/dev/null || true)"
    disk_gib=0
    if [[ "$disk_bytes" =~ ^[0-9]+$ ]]; then
        disk_gib=$((disk_bytes / 1024 / 1024 / 1024))
    fi
    available_root_gib=$((disk_gib - ESP_SIZE))
    if (( available_root_gib < REQUIRED_ROOT_GIB )); then
        die "disk $DISK is too small: ${disk_gib} GiB total leaves ${available_root_gib} GiB for root after the ${ESP_SIZE} GiB ESP; profile='$PROFILE' desktop='$DESKTOP' virt='$VIRT' needs at least ${REQUIRED_ROOT_GIB} GiB root (use a disk of at least $((REQUIRED_ROOT_GIB + ESP_SIZE)) GiB)"
    fi
elif (( MIN_SIZE < REQUIRED_ROOT_GIB )); then
    MIN_SIZE="$REQUIRED_ROOT_GIB"
fi

# Refuse unsigned repositories before touching the disk. The default signing
# level is required and there is no insecure fallback.
preflight_kavrion_repo() {
    local repo="$KAVRION_REPO_DIR" key="" candidate
    [[ "$KAVRION_ONLINE" != "1" ]] || return 0
    [[ -f "$repo/kavrion.db" ]] || die "missing local Kavrion repository at $repo (kavrion.db)"
    if [[ -n "${KAVRION_REPO_PUBLIC_KEY:-}" ]]; then
        key="$KAVRION_REPO_PUBLIC_KEY"
    else
        for candidate in "$repo/kavrion.pub" "$repo/kavrion.asc" "$repo/kavrion.gpg" \
                         "$repo/trustedkeys.gpg" "$repo/signing.pub"; do
            if [[ -s "$candidate" ]]; then
                key="$candidate"
                break
            fi
        done
    fi
    [[ -s "$key" ]] || die "signed Kavrion repository requires its public key at $repo/kavrion.pub (or set KAVRION_REPO_PUBLIC_KEY)"
    [[ -s "$repo/kavrion.db.sig" ]] || die "Kavrion repository database is unsigned (missing $repo/kavrion.db.sig); build it with tools/build-packages.sh and KAVRION_REPO_SIGN_KEY"
    [[ -s "$repo/kavrion.files.sig" ]] || die "Kavrion files database is unsigned (missing $repo/kavrion.files.sig)"
    local pkg
    for pkg in "$repo"/*.xp; do
        [[ -e "$pkg" ]] || continue
        [[ -s "$pkg.sig" ]] || die "packages in the Kavrion repository are not signed: missing ${pkg##*/}.sig"
    done
}
if [[ "$KAVRION_ONLINE" != "1" ]]; then
    preflight_kavrion_repo
fi

partdev() {
    local name="${1##*/}"
    if [[ "$name" =~ [0-9]$ ]]; then
        printf '%sp' "$1"
    else
        printf '%s' "$1"
    fi
}

live_disk() {
    local src pk=""
    src="$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null || true)"
    if [[ -n "$src" ]]; then
        pk="$(lsblk -no PKNAME "$src" 2>/dev/null | head -1 || true)"
    fi
    if [[ -n "$pk" ]]; then
        printf '/dev/%s\n' "$pk"
    fi
}

LIVE="$(live_disk)"

cleanup() {
    local rc=$?
    if [[ -n "${AUR_SUDOERS_DROPIN:-}" ]]; then
        rm -f "$AUR_SUDOERS_DROPIN" 2>/dev/null || true
        AUR_SUDOERS_DROPIN=""
    fi
    cleanup_aur_resolv_conf || true
    unbind_pseudo || true
    if mountpoint -q "$MNT"; then
        sync
        local tries=0
        while (( tries < 3 )); do
            umount -R "$MNT" 2>/dev/null && break
            sleep 0.2
            tries=$((tries + 1))
        done
        if mountpoint -q "$MNT"; then
            umount -Rl "$MNT" 2>/dev/null || true
        fi
    fi
    rm -f /tmp/kavrion-xpm.conf /tmp/kavrion-target-xpm.conf 2>/dev/null || true
    if (( rc != 0 )); then
        printf '\nInstallation failed (rc=%s). Log: %s\n' "$rc" "$LOG" >&2
        if [[ "${X_AUTO:-0}" == "1" ]]; then
            sync
            poweroff -f 2>/dev/null || true
        fi
    fi
}
trap cleanup EXIT

bind_pseudo() {
    mkdir -p "$MNT/dev" "$MNT/dev/pts" "$MNT/dev/shm" "$MNT/proc" "$MNT/sys" "$MNT/run" "$MNT/tmp"
    mount --make-rprivate "$MNT" 2>/dev/null || true
    PSEUDO_MOUNTED=1
    # Use fresh mounts instead of recursively binding live /sys: an rbind would
    # bring the live cgroup2 mount under the target and keep /mnt busy forever.
    mount -t proc proc "$MNT/proc" 2>/dev/null || true
    mount -t sysfs sysfs "$MNT/sys" 2>/dev/null || true
    mount -t devtmpfs devtmpfs "$MNT/dev" -o mode=0755,nosuid 2>/dev/null || true
    mount -t devpts devpts "$MNT/dev/pts" -o mode=0620,gid=5,nosuid,noexec 2>/dev/null || true
    mount -t tmpfs shm "$MNT/dev/shm" -o mode=1777,nosuid,nodev 2>/dev/null || true
    mount -t tmpfs tmpfs "$MNT/tmp" -o mode=1777,strictatime,nodev,nosuid 2>/dev/null || true
}

unbind_pseudo() {
    [[ "$PSEUDO_MOUNTED" == "1" ]] || return 0
    mount --make-rprivate "$MNT" 2>/dev/null || true
    local p tries failed=0
    for p in run tmp dev/shm dev/pts dev sys proc; do
        tries=0
        while mountpoint -q "$MNT/$p"; do
            if umount "$MNT/$p" 2>/dev/null; then
                continue
            fi
            tries=$((tries + 1))
            if (( tries >= 5 )); then
                warn "could not cleanly unmount $MNT/$p; using lazy unmount"
                if umount -l "$MNT/$p" 2>/dev/null; then
                    failed=1
                    break
                fi
                failed=1
                break
            fi
            sleep 0.1
        done
    done
    PSEUDO_MOUNTED=0
    return "$failed"
}

target_path_in_mnt() {
    case "${1:-}" in
        "$MNT"|"$MNT"/*) return 0 ;;
        *) return 1 ;;
    esac
}

process_uses_target() {
    local proc="$1" link target fd arg
    for link in root cwd exe; do
        target="$(readlink "$proc/$link" 2>/dev/null || true)"
        target_path_in_mnt "$target" && return 0
    done
    for fd in "$proc"/fd/*; do
        target="$(readlink "$fd" 2>/dev/null || true)"
        target_path_in_mnt "$target" && return 0
    done
    if grep -qsE "(^|[[:space:]])${MNT}/" "$proc/maps" 2>/dev/null; then
        return 0
    fi
    # Live helpers such as gpg-agent/scdaemon started with
    # --homedir /mnt/... keep a Unix socket bound on the target (the socket fd
    # resolves to socket:[inode], not a path), which keeps the mount busy.
    local -a args=()
    mapfile -d '' -t args < <(cat "$proc/cmdline" 2>/dev/null) || true
    for arg in "${args[@]}"; do
        target_path_in_mnt "${arg#--homedir=}" && return 0
    done
    return 1
}

copy_keyring_public() {
    local src="$1" dest="$2" copied=0 name
    [[ -d "$src" ]] || return 1
    mkdir -p "$dest"
    chmod 700 "$dest" 2>/dev/null || true
    for name in pubring.kbx pubring.gpg trustdb.gpg trustedkeys.gpg gpg.conf common.conf; do
        if [[ -f "$src/$name" ]]; then
            cp -f "$src/$name" "$dest/$name"
            copied=1
        fi
    done
    (( copied ))
}

keyring_has_public() {
    compgen -G "$1/pubring*" >/dev/null 2>&1 || compgen -G "$1/trustedkeys*" >/dev/null 2>&1
}

import_public_certs() {
    local src="$1" dest="$2" tmp
    [[ -d "$src" ]] || return 1
    tmp="$(mktemp)"
    if gpg --batch --no-tty --homedir "$src" --export > "$tmp" 2>/dev/null &&
       [[ -s "$tmp" ]] &&
       gpg --batch --no-tty --homedir "$dest" --import "$tmp" >/dev/null 2>&1; then
        rm -f "$tmp"
        return 0
    fi
    rm -f "$tmp"
    return 1
}

repo_public_key() {
    local candidate
    if [[ -n "${KAVRION_REPO_PUBLIC_KEY:-}" ]]; then
        printf '%s\n' "$KAVRION_REPO_PUBLIC_KEY"
        return 0
    fi
    for candidate in "$KAVRION_REPO_DIR/kavrion.pub" "$KAVRION_REPO_DIR/kavrion.asc" \
                     "$KAVRION_REPO_DIR/kavrion.gpg" "$KAVRION_REPO_DIR/trustedkeys.gpg" \
                     "$KAVRION_REPO_DIR/signing.pub"; do
        if [[ -s "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

import_arch_keyring() {
    local dest="$1"
    local arch_key="/usr/share/pacman/keyrings/archlinux.gpg"
    local arch_trust="/usr/share/pacman/keyrings/archlinux-trusted"
    [[ -f "$arch_key" ]] || return 1
    gpg --batch --yes --no-tty --homedir "$dest" --import "$arch_key" >/dev/null 2>&1 || return 1
    if [[ -f "$arch_trust" ]]; then
        gpg --batch --yes --no-tty --homedir "$dest" --import-ownertrust "$arch_trust" >/dev/null 2>&1 || true
    fi
    return 0
}

prepare_keyrings() {
    local mnt="$1"
    local xpm_gpg="$mnt/etc/xpm/gnupg"
    local pac_gpg="$mnt/etc/pacman.d/gnupg"
    local key
    install -d -m 700 "$xpm_gpg" "$pac_gpg"

    # Arch keyring for official package verification (new xpm uses it as a
    # secondary trust store and rotates it into /etc/xpm/gnupg on sync).
    if ! copy_keyring_public /etc/pacman.d/gnupg "$pac_gpg"; then
        import_arch_keyring "$pac_gpg" || true
    fi
    if ! keyring_has_public "$pac_gpg"; then
        if command -v pacman-key >/dev/null 2>&1; then
            pacman-key --gpgdir "$pac_gpg" --init >/dev/null 2>&1 || true
            pacman-key --gpgdir "$pac_gpg" --populate archlinux >/dev/null 2>&1 || true
        fi
    fi
    keyring_has_public "$pac_gpg" || die "no userland keyring available for target $pac_gpg"

    # Native xpm keyring: inherit the live keyring when present, otherwise
    # start from the Arch public keyring. Arch keys are merged so older xpm
    # builds that only read gpg_dir can still verify official packages.
    if ! copy_keyring_public /etc/xpm/gnupg "$xpm_gpg"; then
        copy_keyring_public "$pac_gpg" "$xpm_gpg" || true
    fi
    import_public_certs /etc/pacman.d/gnupg "$xpm_gpg" || true
    import_public_certs "$pac_gpg" "$xpm_gpg" || true
    import_arch_keyring "$xpm_gpg" || true

    if [[ "${KAVRION_ONLINE:-0}" != "1" ]]; then
        key="$(repo_public_key)" || die "signed Kavrion repository requires its public key at $KAVRION_REPO_DIR/kavrion.pub (or set KAVRION_REPO_PUBLIC_KEY)"
        [[ -s "$key" ]] || die "Kavrion repository public key is missing or empty: $key"
        gpg --batch --no-tty --homedir "$xpm_gpg" --import "$key" >/dev/null 2>&1 || \
            die "failed to import Kavrion repository public key $key into $xpm_gpg"
    fi
    keyring_has_public "$xpm_gpg" || die "xpm keyring at $xpm_gpg has no public keyring after import"
    # Do not leave a live gpg-agent/keyboxd attached to the target mount.
    gpgconf --homedir "$xpm_gpg" --kill all >/dev/null 2>&1 || true
    gpgconf --homedir "$pac_gpg" --kill all >/dev/null 2>&1 || true
}

refresh_target_keyring() {
    local mnt="$1"
    local keyring="$mnt/usr/share/pacman/keyrings/archlinux.gpg"
    if [[ -f "$keyring" ]]; then
        gpg --batch --no-tty --homedir "$mnt/etc/xpm/gnupg" --import "$keyring" >/dev/null 2>&1 || \
            warn "could not import $keyring into the xpm keyring"
    fi
    if [[ -x "$mnt/usr/bin/pacman-key" && -x "$mnt/usr/bin/gpg" && -f "$keyring" ]]; then
        if ! arch-chroot "$mnt" pacman-key --gpgdir /etc/pacman.d/gnupg --populate archlinux >/dev/null 2>&1; then
            warn "userland keyring refresh failed in the target; keeping the copied keyring"
        fi
    fi
    gpgconf --homedir "$mnt/etc/xpm/gnupg" --kill all >/dev/null 2>&1 || true
    gpgconf --homedir "$mnt/etc/pacman.d/gnupg" --kill all >/dev/null 2>&1 || true
}

stop_target_processes() {
    # A lingering gpg-agent/chroot helper with cwd, root or open files under
    # the target keeps the mount busy after validation. Terminate only
    # processes clearly attached to the target tree, escalating to KILL.
    local round proc pid found
    for round in 1 2 3 4 5; do
        found=0
        for proc in /proc/[0-9]*; do
            pid="${proc##*/}"
            [[ "$pid" == "1" || "$pid" == "$$" || "$pid" == "$PPID" ]] && continue
            if process_uses_target "$proc"; then
                found=1
                if (( round <= 2 )); then
                    kill -TERM "$pid" 2>/dev/null || true
                else
                    kill -KILL "$pid" 2>/dev/null || true
                fi
            fi
        done
        (( found == 0 )) && return 0
        sleep 0.2
    done
}

log_target_holders() {
    local proc pid link target self_ns ns
    self_ns="$(readlink /proc/self/ns/mnt 2>/dev/null || true)"
    printf 'target holders for %s (self=%s parent=%s mntns=%s):\n' "$MNT" "$$" "$PPID" "$self_ns"
    findmnt -R "$MNT" 2>/dev/null || true
    grep -E " $MNT(/| )" /proc/self/mountinfo 2>/dev/null || true
    grep -E " $MNT/" /proc/net/unix 2>/dev/null | head -20 || true
    for proc in /proc/[0-9]*; do
        pid="${proc##*/}"
        ns="$(readlink "$proc/ns/mnt" 2>/dev/null || true)"
        if [[ -n "$ns" && "$ns" != "$self_ns" ]] && grep -qsE " $MNT(/| )" "$proc/mountinfo" 2>/dev/null; then
            printf '  ns pid=%s mntns=%s cmd=' "$pid" "$ns"
            tr '\0' ' ' <"$proc/cmdline" 2>/dev/null || true
            printf '\n'
        fi
        for link in root cwd exe; do
            target="$(readlink "$proc/$link" 2>/dev/null || true)"
            if target_path_in_mnt "$target"; then
                printf '  pid=%s %s=%s cmd=' "$pid" "$link" "$target"
                tr '\0' ' ' <"$proc/cmdline" 2>/dev/null || true
                printf '\n'
            fi
        done
        for link in "$proc"/fd/*; do
            target="$(readlink "$link" 2>/dev/null || true)"
            if target_path_in_mnt "$target"; then
                printf '  pid=%s fd=%s %s cmd=' "$pid" "${link##*/}" "$target"
                tr '\0' ' ' <"$proc/cmdline" 2>/dev/null || true
                printf '\n'
            fi
        done
    done
}

unmount_target() {
    local tries=0 home
    mount --make-rprivate "$MNT" 2>/dev/null || true
    for home in "$MNT/etc/xpm/gnupg" "$MNT/etc/pacman.d/gnupg"; do
        if [[ -d "$home" ]]; then
            gpgconf --homedir "$home" --kill all >/dev/null 2>&1 || true
        fi
    done
    : >/tmp/kavrion-umount.err
    while (( tries < 10 )); do
        stop_target_processes
        sync
        if mountpoint -q "$MNT/boot"; then
            umount "$MNT/boot" 2>>/tmp/kavrion-umount.err && continue
        elif umount "$MNT" 2>>/tmp/kavrion-umount.err; then
            rm -f /tmp/kavrion-umount.err
            return 0
        elif ! mountpoint -q "$MNT"; then
            rm -f /tmp/kavrion-umount.err
            return 0
        fi
        tries=$((tries + 1))
        if (( tries == 3 || tries == 7 )); then
            log_target_holders
        fi
        sleep 0.3
    done
    log_target_holders
    warn "target filesystems busy ($(tr '\n' ' ' </tmp/kavrion-umount.err 2>/dev/null)); retrying with a lazy unmount after sync"
    sync
    if umount -Rl "$MNT" 2>>/tmp/kavrion-umount.err; then
        rm -f /tmp/kavrion-umount.err
        return 0
    fi
    return 1
}

target_free_mib() {
    df -Pm "$MNT" 2>/dev/null | awk 'NR == 2 { print $4 }'
}

require_target_space() {
    local need_mib="$1" what="$2" avail
    avail="$(target_free_mib || true)"
    if [[ "$avail" =~ ^[0-9]+$ ]] && (( avail < need_mib )); then
        die "not enough free space on $DISK for $what: ${avail} MiB available, need at least ${need_mib} MiB (target $MNT)"
    fi
    if [[ "$avail" =~ ^[0-9]+$ ]]; then
        log "free space on $MNT before $what: ${avail} MiB"
    fi
}

xpm_install() {
    local flag="$1"
    shift
    echo "== xpm $flag $*" | tee -a "$LOG"
    XPM_KAVRION=0 XPM_EXTRACT_WORKERS=1 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color \
        --scriptlets="$flag" --no-alpm-hooks install --needed "$@"
}

reread_partitions() {
    local disk="$1"
    blockdev --rereadpt "$disk" >/dev/null 2>&1 || partprobe "$disk" >/dev/null 2>&1 || true
    udevadm settle 2>/dev/null || sleep 1
}

wait_for_block() {
    local dev="$1" tries=0
    while (( tries < 50 )); do
        [[ -b "$dev" ]] && return 0
        sleep 0.1
        tries=$((tries + 1))
    done
    return 1
}

prepare_disk() {
    if [[ -n "$LIVE" && "$DISK" == "$LIVE" ]]; then
        die "the selected disk contains the running live medium"
    fi
    # Prevent target mounts from propagating into systemd service mount
    # namespaces (which would keep /mnt busy and break clean unmounting).
    mount --make-rprivate / 2>/dev/null || true
    if [[ "$MODE" == "dualboot" ]]; then
        local ptype
        ptype="$(blkid -p -s PTTYPE -o value "$DISK" 2>/dev/null || true)"
        [[ "$ptype" == "gpt" ]] || die "dualboot requires a GPT disk (found: ${ptype:-unknown})"
        EFI=""
        while read -r dev parttype; do
            [[ -z "$dev" || "$dev" == "$DISK" ]] && continue
            if [[ "${parttype,,}" == c12a7328-f81f-11d2-ba4b-00a0c93ec93b ]]; then
                EFI="$dev"; break
            fi
        done < <(lsblk -ln -o PATH,PARTTYPE "$DISK" 2>/dev/null)
        [[ -b "$EFI" ]] || die "no EFI System Partition found on $DISK"
        local start end ssz free_gib
        start="$(sgdisk -F "$DISK" 2>/dev/null || true)"
        end="$(sgdisk -E "$DISK" 2>/dev/null || true)"
        [[ "$start" =~ ^[0-9]+$ && "$end" =~ ^[0-9]+$ && "$end" -gt "$start" ]] || \
            die "no usable free space on $DISK"
        ssz="$(blockdev --getss "$DISK" 2>/dev/null || echo 512)"
        free_gib=$(( (end - start + 1) * ssz / 1024 / 1024 / 1024 ))
        (( free_gib >= MIN_SIZE )) || die "free region is ${free_gib} GiB, need at least ${MIN_SIZE} GiB"
        local -A before=()
        local dev
        while read -r dev; do
            [[ -n "$dev" ]] && before["$dev"]=1
        done < <(lsblk -ln -o PATH "$DISK" 2>/dev/null)
        sgdisk -n "0:${start}:${end}" -t 0:8300 "$DISK"
        reread_partitions "$DISK"
        ROOTP=""
        local tries=0
        while (( tries < 50 )) && [[ -z "$ROOTP" ]]; do
            local -a added=()
            local -A seen=()
            while read -r dev; do
                [[ -z "$dev" || "$dev" == "$DISK" ]] && continue
                [[ -n "${before[$dev]:-}" || -n "${seen[$dev]:-}" ]] && continue
                seen["$dev"]=1
                added+=("$dev")
            done < <(lsblk -ln -o PATH "$DISK" 2>/dev/null)
            if (( ${#added[@]} == 1 )) && [[ -b "${added[0]}" ]]; then
                ROOTP="${added[0]}"
                break
            fi
            sleep 0.1
            tries=$((tries + 1))
        done
        [[ -b "$ROOTP" ]] || die "new dualboot root partition did not appear on $DISK"
        echo "   reusing ESP $EFI; root partition $ROOTP (~${free_gib} GiB free)"
    else
        sgdisk --zap-all "$DISK"
        sgdisk -n 1:0:+"${ESP_SIZE}G" -t 1:ef00 -n 2:0:0 -t 2:8300 "$DISK"
        reread_partitions "$DISK"
        EFI="$(partdev "$DISK")1"
        ROOTP="$(partdev "$DISK")2"
        wait_for_block "$EFI" || die "ESP partition device not found ($EFI)"
        wait_for_block "$ROOTP" || die "root partition device not found ($ROOTP)"
        mkfs.vfat -F32 "$EFI" >/dev/null
    fi
    [[ -b "$EFI" && -b "$ROOTP" ]] || die "partition devices not found ($EFI, $ROOTP)"
    # Kavrion's ext4 parser has no journal replay and rejects images that need
    # recovery (INCOMPAT_RECOVER). Create the root without a journal so a clean
    # sync/unmount always leaves a mountable filesystem. Explicitly request the
    # dynamic revision and ext4 feature set: tools key kernel compatibility off
    # uname -r (0.1.0-kavrion) and otherwise downgrade to a revision-0 image.
    # Omit metadata_csum so mke2fs initializes every block-group bitmap and
    # inode table instead of leaving INODE_UNINIT/BLOCK_UNINIT groups that the
    # current ext4-ro writer cannot allocate from.
    mkfs.ext4 -F -L kavrion-root -E revision=1 \
        -O sparse_super,large_file,filetype,resize_inode,dir_index,ext_attr,extent,huge_file,flex_bg,64bit,dir_nlink,extra_isize,^has_journal \
        "$ROOTP" >/dev/null
    if command -v dumpe2fs >/dev/null 2>&1; then
        local root_features
        root_features="$(dumpe2fs -h "$ROOTP" 2>/dev/null || true)"
        if grep -Eq '(^|[[:space:]])has_journal([[:space:]]|$)' <<<"$root_features"; then
            die "target root ext4 unexpectedly has a journal; Kavrion cannot replay it"
        fi
    fi
    mkdir -p "$MNT"
    mount "$ROOTP" "$MNT"
    # Keep target mounts private: shared propagation from the live root makes
    # recursive teardown fail with EBUSY after arch-chroot leaves mounts behind.
    mount --make-rprivate "$MNT" 2>/dev/null || true
    mkdir -p "$MNT/boot"
    mount "$EFI" "$MNT/boot"
    mount --make-rprivate "$MNT/boot" 2>/dev/null || true
}

install_online_direct_assets() {
    local mnt="$1"
    local kdir_src kdir_base kdir_dest tool tool_path
    local policy_src="/usr/share/kavrion/kernel-policy/policy.toml"
    local src_scripts="${KAVRION_SCRIPTS_DIR:-/usr/share/kavrion/scripts}"
    local src_config="${KAVRION_X_CONFIG_DIR:-/usr/share/x/config}"

    install -d -m 0755 \
        "$mnt/usr/bin" \
        "$mnt/usr/share/kavrion/scripts" \
        "$mnt/usr/share/kavrion/installer" \
        "$mnt/usr/share/x/config" \
        "$mnt/usr/share/kavrion/kernel-policy" \
        "$mnt/usr/lib/kavrion/kernel-policy" \
        "$mnt/usr/lib/kavrion/kernel" \
        "$mnt/etc/kavrion"

    for tool in xpm xpkg xpm-aur; do
        tool_path="$(command -v "$tool" 2>/dev/null || true)"
        [[ -n "$tool_path" && -x "$tool_path" ]] || die "$tool is not available in the live environment"
        install -m 0755 "$tool_path" "$mnt/usr/bin/$tool"
    done

    [[ -d "$src_scripts" ]] || die "missing live Kavrion scripts directory $src_scripts"
    cp -a "$src_scripts/." "$mnt/usr/share/kavrion/scripts/"
    cp -a "$DIR/." "$mnt/usr/share/kavrion/installer/"
    if [[ -d "$src_config" ]]; then
        cp -a "$src_config/." "$mnt/usr/share/x/config/"
    elif [[ -d "$src_scripts/config" ]]; then
        cp -a "$src_scripts/config/." "$mnt/usr/share/x/config/"
    else
        die "missing Kavrion x config directory (expected $src_config or $src_scripts/config)"
    fi
    find "$mnt/usr/share/kavrion/scripts" "$mnt/usr/share/kavrion/installer" \
        -type f \( -name '*.sh' -o -name 'x' -o -name 'xinstall' \) \
        -exec chmod 0755 {} +
    ln -sfn /usr/share/kavrion/scripts/bin/x "$mnt/usr/bin/x"
    ln -sfn /usr/share/kavrion/installer/xinstall "$mnt/usr/bin/xinstall"

    if [[ -f "$policy_src" ]]; then
        install -m 0644 "$policy_src" "$mnt/usr/share/kavrion/kernel-policy/policy.toml"
    elif [[ -f "$DIR/../policy/policy.toml" ]]; then
        install -m 0644 "$DIR/../policy/policy.toml" "$mnt/usr/share/kavrion/kernel-policy/policy.toml"
    else
        die "missing Kavrion kernel policy.toml in the live environment"
    fi
    printf 'schema=1\npolicy=policy.toml\n' > "$mnt/usr/lib/kavrion/kernel-policy/schema.txt"
    if [[ -f /usr/lib/kavrion/kernel-policy/README ]]; then
        install -m 0644 /usr/lib/kavrion/kernel-policy/README "$mnt/usr/lib/kavrion/kernel-policy/README"
    else
        printf 'Kavrion kernel policy (data only).\n' > "$mnt/usr/lib/kavrion/kernel-policy/README"
    fi
    chmod 0644 "$mnt/usr/lib/kavrion/kernel-policy/schema.txt" "$mnt/usr/lib/kavrion/kernel-policy/README"
    printf 'kavrion\n' > "$mnt/etc/kavrion/profile"

    kdir_src="$(online_kernel_dir)" || die "missing direct Kavrion kernel assets under $KAVRION_KERNEL_DIR"
    kdir_base="$(basename "$kdir_src")"
    kdir_dest="$mnt/usr/lib/kavrion/kernel/$kdir_base"
    mkdir -p "$kdir_dest"
    cp -a "$kdir_src/." "$kdir_dest/"
    [[ -s "$kdir_dest/kernel.efi" && -s "$kdir_dest/initramfs.cpio" ]] || \
        die "direct Kavrion kernel assets are incomplete under $kdir_src"
    [[ -f "$kdir_dest/version" ]] || printf '%s\n' "${kdir_base%-kavrion}" > "$kdir_dest/version"
    [[ -f "$kdir_dest/pkgbase" ]] || printf 'kavrion-kernel\n' > "$kdir_dest/pkgbase"
    [[ -f "$kdir_dest/abi" ]] || printf '1\n' > "$kdir_dest/abi"
    [[ -f "$kdir_dest/arch" ]] || printf 'x86_64\n' > "$kdir_dest/arch"
    [[ -f "$kdir_dest/module-abi" ]] || printf 'KMA 1\n' > "$kdir_dest/module-abi"
    chmod 0644 "$kdir_dest/kernel.efi" "$kdir_dest/initramfs.cpio" \
        "$kdir_dest/version" "$kdir_dest/pkgbase" "$kdir_dest/abi" \
        "$kdir_dest/arch" "$kdir_dest/module-abi"
    ln -sfn "$kdir_base" "$mnt/usr/lib/kavrion/kernel/current"
    log "installed direct Kavrion assets: kernel=$kdir_base scripts+installer+xpm/xpkg/xpm-aur (no local package repo)"
}

finalize_installed_packages() {
    local mnt="$1"
    refresh_target_keyring "$mnt"
    rm -f "$mnt/var/lib/xpm/transaction.lock" 2>/dev/null || true
    arch-chroot "$mnt" ldconfig
    arch-chroot "$mnt" systemd-sysusers
    arch-chroot "$mnt" systemd-tmpfiles --create
    arch-chroot "$mnt" systemd-machine-id-setup
    arch-chroot "$mnt" systemd-hwdb update
    if [[ "$DESKTOP" != "none" || "$PROFILE" == "full" ]]; then
        if ! arch-chroot "$mnt" bash -c '
            if command -v glib-compile-schemas >/dev/null 2>&1 && [ -d /usr/share/glib-2.0/schemas ]; then
                glib-compile-schemas /usr/share/glib-2.0/schemas || exit 1
            fi
            if command -v gtk-update-icon-cache >/dev/null 2>&1 && [ -d /usr/share/icons/hicolor ]; then
                gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
            fi
            if command -v update-desktop-database >/dev/null 2>&1 && [ -d /usr/share/applications ]; then
                update-desktop-database -q /usr/share/applications || true
            fi
            if command -v update-mime-database >/dev/null 2>&1 && [ -d /usr/share/mime ]; then
                update-mime-database /usr/share/mime || true
            fi
            if command -v gdk-pixbuf-query-loaders >/dev/null 2>&1; then
                gdk-pixbuf-query-loaders --update-cache || true
            fi
            if command -v fc-cache >/dev/null 2>&1; then
                fc-cache -f || true
            fi
        '; then
            warn "desktop cache finalizers failed in the target"
        fi
    fi
    if [[ ! -s "$mnt/etc/udev/hwdb.bin" ]]; then
        [[ -s "$mnt/usr/lib/udev/hwdb.bin" ]] || die "systemd-hwdb update produced no hwdb.bin"
        install -Dm644 "$mnt/usr/lib/udev/hwdb.bin" "$mnt/etc/udev/hwdb.bin"
    fi
    target_systemctl mask systemd-hwdb-update.service >/dev/null
    arch-chroot "$mnt" journalctl --update-catalog >/dev/null
    if arch-chroot "$mnt" test -x /usr/bin/update-ca-trust; then
        arch-chroot "$mnt" update-ca-trust
    fi
}

install_packages_online() {
    XPM_CONF=/tmp/kavrion-xpm.conf
    XPM_CACHE="${X_XPM_CACHE:-$MNT/var/cache/xpm/pkg}"
    mkdir -p "$XPM_CACHE" "$MNT/var/lib/xpm" "$MNT/etc/xpm/gnupg" "$MNT/var/log"
    prepare_keyrings "$MNT"
    kavrion_write_xpm_conf "$XPM_CONF" "$MNT" "" "${KAVRION_ARCH_REPO_URL:-}"

    echo "== xpm sync (official userland repositories online)" | tee -a "$LOG"
    XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color \
        --scriptlets=skip --no-alpm-hooks sync || die "xpm sync failed (online userland repositories)"
    # Extract filesystem/bash onto the target filesystem before mounting
    # pseudo filesystems over /mnt/{dev,proc,sys,tmp,run}: otherwise package
    # directory attributes would be applied to those mount roots.
    xpm_install skip filesystem bash
    bind_pseudo
    xpm_install skip archlinux-keyring
    if [[ -f "$MNT/usr/share/pacman/keyrings/archlinux.gpg" ]]; then
        gpg --batch --no-tty --homedir "$MNT/etc/xpm/gnupg" \
            --import "$MNT/usr/share/pacman/keyrings/archlinux.gpg" >/dev/null 2>&1 || \
            die "could not import the installed archlinux-keyring into /etc/xpm/gnupg"
    fi
    xpm_install auto base
    install_online_direct_assets "$MNT"

    local -a lists=("$DIR/packages/core.x86_64")
    if [[ "$PROFILE" == "full" ]]; then
        lists+=("$DIR/packages/full.x86_64")
    fi
    if [[ "$DESKTOP" != "none" ]]; then
        lists+=("$DIR/packages/desktop-$DESKTOP.x86_64")
    fi
    if [[ "$VIRT" == "yes" ]]; then
        lists+=("$DIR/packages/virtualization.x86_64")
    fi
    local -a pkgs=()
    local f aur_list
    for f in "${lists[@]}"; do
        [[ -f "$f" ]] || die "missing package list $f"
        mapfile -t -O "${#pkgs[@]}" pkgs < <(kavrion_read_package_list "$f")
    done
    for f in "${lists[@]}"; do
        aur_list="${f%.x86_64}.aur"
        [[ -f "$aur_list" ]] || continue
        mapfile -t -O "${#AUR_PACKAGES[@]}" AUR_PACKAGES < <(kavrion_read_package_list "$aur_list")
    done
    mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | awk 'NF && !seen[$0]++')
    mapfile -t AUR_PACKAGES < <(printf '%s\n' "${AUR_PACKAGES[@]}" | awk 'NF && !seen[$0]++')
    if (( ${#pkgs[@]} > 0 )); then
        echo "== xpm install profile packages (${#pkgs[@]})" | tee -a "$LOG"
        xpm_install auto "${pkgs[@]}"
    fi
    if (( ${#EXTRA_PKGS[@]} > 0 )); then
        echo "== xpm install user-requested packages (${#EXTRA_PKGS[@]})" | tee -a "$LOG"
        xpm_install auto "${EXTRA_PKGS[@]}"
    fi

    unbind_pseudo || die "failed to unmount temporary pseudo filesystems under $MNT"
    finalize_installed_packages "$MNT"

    # Online mode persists no local Kavrion package repository: the target
    # keeps official Arch repositories and installs/updates from the network.
    kavrion_write_xpm_conf /tmp/kavrion-target-xpm.conf "/" "" ""
    install -Dm644 /tmp/kavrion-target-xpm.conf "$MNT/etc/xpm.conf"
    rm -rf -- "$MNT/var/cache/xpm/pkg"/* 2>/dev/null || true
}

install_packages() {
    if [[ "${KAVRION_ONLINE:-0}" == "1" ]]; then
        install_packages_online
        return 0
    fi
    local repo_url="file://${KAVRION_REPO_DIR}"
    XPM_CONF=/tmp/kavrion-xpm.conf
    XPM_CACHE="${X_XPM_CACHE:-$MNT/var/cache/xpm/pkg}"
    mkdir -p "$XPM_CACHE" "$MNT/var/lib/xpm" "$MNT/etc/xpm/gnupg" "$MNT/var/log"
    prepare_keyrings "$MNT"
    kavrion_write_xpm_conf "$XPM_CONF" "$MNT" "$repo_url" "${KAVRION_ARCH_REPO_URL:-}"

    echo "== xpm sync (userland repositories + signed Kavrion repo)" | tee -a "$LOG"
    XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color \
        --scriptlets=skip --no-alpm-hooks sync
    xpm_install skip filesystem bash
    bind_pseudo
    xpm_install skip archlinux-keyring
    if [[ -f "$MNT/usr/share/pacman/keyrings/archlinux.gpg" ]]; then
        gpg --batch --no-tty --homedir "$MNT/etc/xpm/gnupg" \
            --import "$MNT/usr/share/pacman/keyrings/archlinux.gpg" >/dev/null 2>&1 || \
            die "could not import the installed archlinux-keyring into /etc/xpm/gnupg"
    fi
    xpm_install auto base
    xpm_install skip kavrion-kernel-policy
    mkdir -p "$MNT/etc/kavrion"
    printf 'kavrion\n' > "$MNT/etc/kavrion/profile"

    local tools=(xpm xpkg xpm-aur) tool
    for tool in "${tools[@]}"; do
        if ! XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color info "$tool" >/dev/null 2>&1; then
            die "package '$tool' is missing from the local Kavrion repository"
        fi
    done
    xpm_install auto "${tools[@]}"
    xpm_install skip kavrion-kernel kavrion-scripts

    local kdir version_dir
    kdir="$MNT/usr/lib/kavrion/kernel"
    [[ -d "$kdir" ]] || die "kavrion-kernel package did not create $kdir"
    version_dir="$(find "$kdir" -mindepth 1 -maxdepth 1 -type d -name '*-kavrion' -printf '%f\n' | head -1 || true)"
    [[ -n "$version_dir" ]] || die "kavrion-kernel package installed no <version>-kavrion directory"
    ln -sfn "$version_dir" "$kdir/current"

    local -a lists=("$DIR/packages/core.x86_64")
    if [[ "$PROFILE" == "full" ]]; then
        lists+=("$DIR/packages/full.x86_64")
    fi
    if [[ "$DESKTOP" != "none" ]]; then
        lists+=("$DIR/packages/desktop-$DESKTOP.x86_64")
    fi
    if [[ "$VIRT" == "yes" ]]; then
        lists+=("$DIR/packages/virtualization.x86_64")
    fi
    local -a pkgs=()
    local f
    for f in "${lists[@]}"; do
        [[ -f "$f" ]] || die "missing package list $f"
        mapfile -t -O "${#pkgs[@]}" pkgs < <(kavrion_read_package_list "$f")
    done
    # AUR packages live in sibling *.aur lists and are installed with xpm-aur
    # (never by xpm), as normal user transactions through xpm.
    for f in "${lists[@]}"; do
        local aur_list="${f%.x86_64}.aur"
        [[ -f "$aur_list" ]] || continue
        mapfile -t -O "${#AUR_PACKAGES[@]}" AUR_PACKAGES < <(kavrion_read_package_list "$aur_list")
    done
    mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | awk 'NF && !seen[$0]++')
    mapfile -t AUR_PACKAGES < <(printf '%s\n' "${AUR_PACKAGES[@]}" | awk 'NF && !seen[$0]++')
    if (( ${#pkgs[@]} > 0 )); then
        echo "== xpm install profile packages (${#pkgs[@]})" | tee -a "$LOG"
        xpm_install auto "${pkgs[@]}"
    fi
    if (( ${#EXTRA_PKGS[@]} > 0 )); then
        echo "== xpm install user-requested packages (${#EXTRA_PKGS[@]})" | tee -a "$LOG"
        xpm_install auto "${EXTRA_PKGS[@]}"
    fi

    unbind_pseudo || die "failed to unmount temporary pseudo filesystems under $MNT"
    refresh_target_keyring "$MNT"
    rm -f "$MNT/var/lib/xpm/transaction.lock" 2>/dev/null || true
    arch-chroot "$MNT" ldconfig
    arch-chroot "$MNT" systemd-sysusers
    arch-chroot "$MNT" systemd-tmpfiles --create
    arch-chroot "$MNT" systemd-machine-id-setup
    arch-chroot "$MNT" systemd-hwdb update
    # alpm_hooks is disabled in production; run the safe, idempotent cache
    # finalizers the Arch hooks would normally execute for desktop packages.
    if [[ "$DESKTOP" != "none" || "$PROFILE" == "full" ]]; then
        if ! arch-chroot "$MNT" bash -c '
            if command -v glib-compile-schemas >/dev/null 2>&1 && [ -d /usr/share/glib-2.0/schemas ]; then
                glib-compile-schemas /usr/share/glib-2.0/schemas || exit 1
            fi
            if command -v gtk-update-icon-cache >/dev/null 2>&1 && [ -d /usr/share/icons/hicolor ]; then
                gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
            fi
            if command -v update-desktop-database >/dev/null 2>&1 && [ -d /usr/share/applications ]; then
                update-desktop-database -q /usr/share/applications || true
            fi
            if command -v update-mime-database >/dev/null 2>&1 && [ -d /usr/share/mime ]; then
                update-mime-database /usr/share/mime || true
            fi
            if command -v gdk-pixbuf-query-loaders >/dev/null 2>&1; then
                gdk-pixbuf-query-loaders --update-cache || true
            fi
            if command -v fc-cache >/dev/null 2>&1; then
                fc-cache -f || true
            fi
        '; then
            warn "desktop cache finalizers failed in the target"
        fi
    fi
    # Generate the hardware database during installation (with the live
    # kernel) and mask the first-boot rebuild: the Kavrion kernel does not
    # complete systemd-hwdb update within systemd's 90 s timeout yet, and
    # /etc is newer than /usr after installation so the unit would rerun.
    if [[ ! -s "$MNT/etc/udev/hwdb.bin" ]]; then
        [[ -s "$MNT/usr/lib/udev/hwdb.bin" ]] || die "systemd-hwdb update produced no hwdb.bin"
        install -Dm644 "$MNT/usr/lib/udev/hwdb.bin" "$MNT/etc/udev/hwdb.bin"
    fi
    target_systemctl mask systemd-hwdb-update.service >/dev/null
    arch-chroot "$MNT" journalctl --update-catalog >/dev/null
    if arch-chroot "$MNT" test -x /usr/bin/update-ca-trust; then
        arch-chroot "$MNT" update-ca-trust
    fi

    # Persist a small local Kavrion repository for offline kernel upgrades.
    local target_repo_url=""
    if [[ "${KAVRION_COPY_REPO:-1}" == "1" ]]; then
        local repo_size_mb
        repo_size_mb="$(du -sm "$KAVRION_REPO_DIR" | awk '{print $1}')"
        (( repo_size_mb <= 512 )) || \
            die "local Kavrion repo is ${repo_size_mb} MiB (limit 512 MiB); set KAVRION_COPY_REPO=0 to skip"
        rm -rf "$MNT/var/lib/kavrion/repo"
        mkdir -p "$MNT/var/lib/kavrion/repo"
        cp -a "$KAVRION_REPO_DIR/." "$MNT/var/lib/kavrion/repo/"
        [[ -f "$MNT/var/lib/kavrion/repo/kavrion.db" ]] || \
            die "copied Kavrion repository is missing kavrion.db"
        target_repo_url="file:///var/lib/kavrion/repo"
    else
        warn "local Kavrion repository not copied (KAVRION_COPY_REPO=0)"
    fi
    kavrion_write_xpm_conf /tmp/kavrion-target-xpm.conf "/" "$target_repo_url" ""
    install -Dm644 /tmp/kavrion-target-xpm.conf "$MNT/etc/xpm.conf"
}

brand_systemd_binary() {
    local main="$MNT/usr/lib/systemd/systemd"
    local bin token branded escaped f
    local -a bins=()
    [[ -f "$main" ]] || die "target systemd binary is missing"
    bins=("$main")
    for f in "$MNT/usr/lib/systemd/systemd-udevd" \
             "$MNT"/usr/lib/systemd/libsystemd-shared-*.so \
             "$MNT"/usr/lib/systemd/libsystemd-core-*.so; do
        [[ -f "$f" ]] && bins+=("$f")
    done
    local branded_any=0
    for bin in "${bins[@]}"; do
        token="$(grep -aoE '[0-9]+(\.[0-9]+)+-[0-9]+-arch' "$bin" | head -1 || true)"
        if [[ -n "$token" ]]; then
            branded="${token%-arch}-kavr"
            escaped="$(printf '%s' "$token" | sed 's/[.[\*^$()+?{|]/\\&/g')"
            sed -i "s/${escaped}/${branded}/g" "$bin"
            grep -aq "$branded" "$bin" || die "systemd version patch did not apply in $bin ($token -> $branded)"
            branded_any=1
        elif ! grep -aq -- '-kavr' "$bin"; then
            die "could not find a versioned -arch token in $bin to brand"
        fi
        if [[ "$bin" == "$main" ]]; then
            sed -i 's/Detected architecture /Detected machine type /g' "$bin"
            grep -aq 'Detected machine type' "$bin" || die "systemd machine text patch did not apply in $bin"
        fi
    done
    if (( branded_any )); then
        log "systemd binaries branded (-arch -> -kavr)"
    else
        log "systemd version is already branded"
    fi
}

configure_system() {
    local root_uuid
    root_uuid="$(blkid -s UUID -o value "$ROOTP")"
    [[ -n "$root_uuid" ]] || die "could not read root UUID"
    CMDLINE="root=UUID=$root_uuid rw"
    [[ -n "$KERNEL_PARAMS" ]] && CMDLINE="$CMDLINE $KERNEL_PARAMS"
    mkdir -p "$MNT/etc/kernel"
    printf '%s\n' "$CMDLINE" > "$MNT/etc/kernel/cmdline"

    # kavrion-init mounts the ext4 root directly and systemd-boot reads the ESP
    # at boot; the Kavrion kernel has no vfat driver, so /boot must not be in
    # fstab. Root does not need a remount entry either.
    cat > "$MNT/etc/fstab" <<'EOF'
# Root is mounted by kavrion-init; the ESP is read by the firmware/systemd-boot.
tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0
EOF
    arch-chroot "$MNT" test -f "/usr/share/zoneinfo/$TIMEZONE" || \
        die "unknown timezone '$TIMEZONE' (missing in target zoneinfo)"
    arch-chroot "$MNT" ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
    arch-chroot "$MNT" test -f /etc/locale.gen || die "target /etc/locale.gen is missing"
    local locale_pattern="${LOCALE//./\\.}"
    arch-chroot "$MNT" bash -c \
        "sed -i 's/^#[[:space:]]*${LOCALE}[[:space:]]/${LOCALE} /' /etc/locale.gen && \
         grep -Eq '^${locale_pattern}[[:space:]]' /etc/locale.gen && locale-gen >/dev/null" || \
        die "locale-gen failed or locale '$LOCALE' is unavailable"
    printf 'LANG=%s\n' "$LOCALE" > "$MNT/etc/locale.conf"
    printf 'KEYMAP=%s\n' "$KEYMAP" > "$MNT/etc/vconsole.conf"
    kavrion_write_desktop_system "$MNT" "$DESKTOP" "$KEYMAP"
    printf '%s\n' "$HOST" > "$MNT/etc/hostname"
    rm -f "$MNT/etc/os-release"
    cat > "$MNT/etc/os-release" <<'EOF'
NAME="X"
PRETTY_NAME="X"
ID=x
ID_LIKE=arch
VERSION="rolling"
ANSI_COLOR="38;2;0;200;255"
HOME_URL="https://xscriptor.io/x"
EOF
    cat > "$MNT/usr/lib/os-release" <<'EOF'
NAME="X"
PRETTY_NAME="X"
ID=x
ID_LIKE=arch
VERSION="rolling"
ANSI_COLOR="38;2;0;200;255"
HOME_URL="https://xscriptor.io/x"
EOF
    printf 'X (Kavrion) (\\l)\n' > "$MNT/etc/issue"
    if ! grep -qE "^127\.0\.1\.1[[:space:]]+$HOST\$" "$MNT/etc/hosts" 2>/dev/null; then
        printf '127.0.1.1 %s\n' "$HOST" >> "$MNT/etc/hosts"
    fi

    local shell=/usr/bin/zsh
    arch-chroot "$MNT" test -x "$shell" || shell=/bin/bash
    export TARGET_SHELL="$shell"
    if arch-chroot "$MNT" id -u "$USER" >/dev/null 2>&1; then
        arch-chroot "$MNT" usermod -s "$shell" -aG wheel "$USER"
    else
        arch-chroot "$MNT" useradd -m -G wheel -s "$shell" "$USER"
    fi
    printf '%s:%s\n' "$USER" "$PASS" | arch-chroot "$MNT" chpasswd
    [[ -f "$MNT/etc/sudoers" ]] || die "target /etc/sudoers is missing (sudo package not installed)"
    sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' "$MNT/etc/sudoers"
    if ! grep -Eq '^[[:space:]]*%wheel[[:space:]]+ALL=\(ALL(:ALL)?\)[[:space:]]+ALL' "$MNT/etc/sudoers"; then
        mkdir -p "$MNT/etc/sudoers.d"
        printf '%%wheel ALL=(ALL:ALL) ALL\n' > "$MNT/etc/sudoers.d/10-wheel"
        chmod 0440 "$MNT/etc/sudoers.d/10-wheel"
    fi
    arch-chroot "$MNT" visudo -cf /etc/sudoers >/dev/null || die "sudoers validation failed"
    local grp
    for grp in video render input audio; do
        if arch-chroot "$MNT" getent group "$grp" >/dev/null 2>&1; then
            arch-chroot "$MNT" usermod -aG "$grp" "$USER"
        else
            warn "group '$grp' is not present in the target; skipping membership"
        fi
    done
    if [[ "$VIRT" == "yes" ]]; then
        arch-chroot "$MNT" groupadd -f kvm
        arch-chroot "$MNT" groupadd -f libvirt
        arch-chroot "$MNT" usermod -aG kvm,libvirt "$USER"
    fi

    rm -f "$MNT/usr/lib/systemd/system-environment-generators/10-arch"
    target_systemctl mask archlinux-keyring-wkd-sync.timer >/dev/null
    brand_systemd_binary
    mkdir -p "$MNT/etc/NetworkManager/conf.d"
    cat > "$MNT/etc/NetworkManager/conf.d/10-kavrion-dns.conf" <<'EOF'
[main]
dns=default
rc-manager=file
EOF
    mkdir -p "$MNT/etc/tmpfiles.d"
    cat > "$MNT/etc/tmpfiles.d/50-kavrion-drm.conf" <<'EOF'
z /dev/dri 0755 root video -
z /dev/dri/card0 0660 root video -
z /dev/dri/renderD128 0660 root render -
EOF
    [[ -f "$DIR/70-kavrion-input.rules" ]] || die "installer input udev rule is missing"
    install -Dm644 "$DIR/70-kavrion-input.rules" "$MNT/etc/udev/rules.d/70-kavrion-input.rules"
    if [[ "$ENABLE_NM" == "1" ]]; then
        arch-chroot "$MNT" test -f /usr/lib/systemd/system/NetworkManager.service || \
            die "NetworkManager package is not installed"
        target_systemctl unmask NetworkManager.service >/dev/null 2>&1 || true
        target_systemctl enable NetworkManager.service >/dev/null || \
            die "could not enable NetworkManager.service in the target"
        # NetworkManager owns resolv.conf at runtime (dns=default,
        # rc-manager=file); never leave a live-medium nameserver behind.
        rm -f "$MNT/etc/resolv.conf"
    else
        target_systemctl mask NetworkManager.service \
            systemd-resolved.service systemd-networkd.service >/dev/null
    fi
    target_systemctl enable getty@tty1.service >/dev/null || \
        die "could not enable getty@tty1.service in the target"
    target_systemctl disable serial-getty@ttyS0.service >/dev/null || true
    if [[ -f "$MNT/usr/lib/systemd/user/pipewire.service" ]]; then
        target_systemctl --global enable pipewire pipewire-pulse wireplumber >/dev/null
    else
        log "pipewire user units not installed; skipping global enable"
    fi
    if [[ "$DESKTOP" != "none" ]]; then
        if arch-chroot "$MNT" test -f /usr/lib/systemd/system/bluetooth.service; then
            target_systemctl enable bluetooth.service >/dev/null
        fi
    fi
    if [[ "$DESKTOP" == "hyprland" ]]; then
        # The SwayOSD libinput backend fails in a restart loop on Kavrion
        # (seat/D-Bus Connection refused); the shell draws its own OSD and
        # swayosd-server is not autostarted. Mask the system unit so boot has
        # no failed unit.
        if arch-chroot "$MNT" test -f /usr/lib/systemd/system/swayosd-libinput-backend.service; then
            target_systemctl disable swayosd-libinput-backend.service >/dev/null 2>&1 || true
            target_systemctl mask swayosd-libinput-backend.service >/dev/null
        fi
        arch-chroot "$MNT" test -s /usr/lib/systemd/user/xdg-desktop-portal.service || \
            die "xdg-desktop-portal user unit is not installed for the Hyprland desktop"
        arch-chroot "$MNT" test -s /usr/lib/systemd/user/xdg-desktop-portal-hyprland.service || \
            die "xdg-desktop-portal-hyprland user unit is not installed for the Hyprland desktop"
        arch-chroot "$MNT" test -s /usr/share/xdg-desktop-portal/hyprland-portals.conf || \
            die "hyprland portals.conf is not installed for the Hyprland desktop"
    fi
    case "$DESKTOP" in
        hyprland|sway|niri|kde)
            if arch-chroot "$MNT" test -f /usr/lib/systemd/system/plasmalogin.service; then
                target_systemctl disable plasmalogin.service >/dev/null 2>&1 || true
            fi
            arch-chroot "$MNT" test -f /usr/lib/systemd/system/sddm.service || \
                die "sddm is not installed for the $DESKTOP desktop"
            target_systemctl enable sddm.service >/dev/null
            ;;
        gnome)
            arch-chroot "$MNT" test -f /usr/lib/systemd/system/gdm.service || \
                die "gdm is not installed for the GNOME desktop"
            target_systemctl enable gdm.service >/dev/null
            ;;
    esac
    if [[ "$VIRT" == "yes" ]]; then
        arch-chroot "$MNT" test -f /usr/lib/systemd/system/libvirtd.socket || \
            die "libvirt is not installed for the virtualization profile"
        target_systemctl enable libvirtd.socket virtlogd.socket >/dev/null
        mkdir -p "$MNT/etc/libvirt/qemu/networks/autostart"
        if [[ -f "$MNT/etc/libvirt/qemu/networks/default.xml" ]]; then
            ln -sfn ../default.xml "$MNT/etc/libvirt/qemu/networks/autostart/default.xml"
        fi
    fi
    network_persist_to_target "$MNT"
}

xpm_aur_prepare_user_env() {
    arch-chroot "$MNT" install -d -m 755 /run/xpm/no-alpm-hooks || return 1
    # A lock left behind by an interrupted root transaction must not make the
    # user-facing helper fail with EACCES; new xpm uses flock and repairs tight
    # modes, but removing a stale lock before an install is still safe.
    rm -f "$MNT/var/lib/xpm/transaction.lock" 2>/dev/null || true
    local dropin="$MNT/etc/sudoers.d/x-aur-install"
    mkdir -p "$MNT/etc/sudoers.d"
    AUR_SUDOERS_DROPIN="$dropin"
    cat > "$dropin" <<'EOF'
%wheel ALL=(ALL) NOPASSWD: ALL
Defaults env_keep += "XPM_ALPM_HOOKS_DIRS"
EOF
    chmod 0440 "$dropin"
    if ! arch-chroot "$MNT" visudo -cf /etc/sudoers >/dev/null 2>&1 || \
       ! arch-chroot "$MNT" visudo -cf /etc/sudoers.d/x-aur-install >/dev/null 2>&1; then
        rm -f "$dropin"
        AUR_SUDOERS_DROPIN=""
        return 1
    fi
    return 0
}

xpm_aur_cleanup_user_env() {
    if [[ -n "${AUR_SUDOERS_DROPIN:-}" ]]; then
        rm -f "$AUR_SUDOERS_DROPIN"
        AUR_SUDOERS_DROPIN=""
    fi
    rm -f "$MNT/var/lib/xpm/transaction.lock" 2>/dev/null || true
}

cleanup_aur_caches() {
    rm -rf -- "$MNT/var/lib/archbuild/xpm-aur" \
        "$MNT/home/$USER/.cache/xpm-aur" 2>/dev/null || true
    rm -rf -- "$MNT/var/cache/xpm/pkg"/* 2>/dev/null || true
}

# Runs xpm-aur as the normal target user; every transaction goes through xpm.
xpm_aur_install_as_user() {
    # Parallel AUR builds (Qt + Rust LTO) can exhaust small VMs/hosts; keep
    # two jobs on normal machines and serialize under 12 GiB of RAM.
    local -a job_args=()
    local mem_kb=0
    mem_kb="$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null || true)"
    if [[ "$mem_kb" =~ ^[0-9]+$ ]] && (( mem_kb < 12 * 1024 * 1024 )); then
        job_args=(--jobs 1)
    fi
    arch-chroot "$MNT" runuser -u "$USER" -- env \
        HOME="/home/$USER" USER="$USER" LOGNAME="$USER" \
        PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
        XPM_ALPM_HOOKS_DIRS=/run/xpm/no-alpm-hooks \
        /usr/bin/xpm-aur -S --aur --needed --noconfirm "${job_args[@]}" "$@" \
        2>&1 | tee -a "$LOG"
    return "${PIPESTATUS[0]}"
}

aur_is_offline() {
    [[ "${KAVRION_ONLINE:-0}" == "1" ]] && return 1
    [[ "${KAVRION_OFFLINE:-0}" == "1" || "${KAVRION_ARCH_REPO_URL:-}" == file:* ]]
}

aur_local_prebuilt_available() {
    local pkg="$1"
    [[ "${KAVRION_ONLINE:-0}" == "1" ]] && return 1
    local repo="${KAVRION_REPO_DIR:-}"
    [[ -n "$repo" && -d "$repo" ]] || return 1
    compgen -G "$repo/$pkg-*.xp" >/dev/null 2>&1
}

# AUR stages run inside arch-chroot, which only bind-mounts the live
# resolv.conf when the target already has the file. NetworkManager-enabled
# installs remove the copied resolv.conf in configure_system(), so restore a
# temporary copy for the online AUR probes/installs and remove it afterwards.
prepare_aur_resolv_conf() {
    if [[ "$ENABLE_NM" == "1" && ! -e "$MNT/etc/resolv.conf" && ! -L "$MNT/etc/resolv.conf" && -r /etc/resolv.conf ]]; then
        mkdir -p "$MNT/etc"
        if cp -L /etc/resolv.conf "$MNT/etc/resolv.conf"; then
            AUR_RESOLV_CREATED=1
        else
            return 1
        fi
    fi
    return 0
}

cleanup_aur_resolv_conf() {
    if [[ "${AUR_RESOLV_CREATED:-0}" == "1" ]]; then
        rm -f "$MNT/etc/resolv.conf" 2>/dev/null || true
        AUR_RESOLV_CREATED=0
    fi
}

install_desktop_aur_packages() {
    local -a aur_pkgs=("${AUR_PACKAGES[@]}")
    (( ${#aur_pkgs[@]} > 0 )) || { log "no AUR desktop packages requested"; return 0; }
    require_target_space 8192 "desktop AUR packages"
    local -a missing=()
    local p
    for p in "${aur_pkgs[@]}"; do
        if ! arch-chroot "$MNT" /usr/bin/xpm query "$p" >/dev/null 2>&1; then
            missing+=("$p")
        fi
    done
    if (( ${#missing[@]} == 0 )); then
        ok "desktop AUR packages already satisfied: ${aur_pkgs[*]}"
        return 0
    fi

    local -a prebuilt=()
    local prebuilt_all=1
    for p in "${missing[@]}"; do
        if aur_local_prebuilt_available "$p"; then
            prebuilt+=("$p")
        else
            prebuilt_all=0
        fi
    done

    local use_prebuilt=0
    if aur_is_offline; then
        use_prebuilt=1
    else
        arch-chroot "$MNT" test -x /usr/bin/xpm-aur || \
            die "xpm-aur is not executable in the target; cannot install AUR desktop packages (${missing[*]})"
        arch-chroot "$MNT" test -x /usr/bin/sudo || \
            die "sudo is missing in the target; cannot install AUR desktop packages (${missing[*]})"
        if arch-chroot "$MNT" test -x /usr/bin/curl; then
            if ! arch-chroot "$MNT" /usr/bin/curl -fsS --max-time 12 -o /dev/null \
                "https://aur.archlinux.org/rpc/v5/info?arg0=${missing[0]}" >/dev/null 2>&1; then
                if (( prebuilt_all )); then
                    warn "AUR is unreachable; using signed prebuilt .xp copies from the Kavrion repo"
                    use_prebuilt=1
                else
                    die "AUR is unreachable; cannot install desktop AUR packages (${missing[*]})"
                fi
            fi
        fi
    fi

    if (( use_prebuilt )); then
        if (( ! prebuilt_all )); then
            local -a unavailable=()
            for p in "${missing[@]}"; do
                aur_local_prebuilt_available "$p" || unavailable+=("$p")
            done
            die "desktop AUR packages not available offline in the signed Kavrion repo: ${unavailable[*]} (use an online install or add signed prebuilt .xp packages)"
        fi
        echo "== xpm install signed prebuilt AUR extras (${prebuilt[*]})" | tee -a "$LOG"
        xpm_install skip "${prebuilt[@]}"
    else
        xpm_aur_prepare_user_env || die "could not prepare the temporary sudoers drop-in for xpm-aur"
        local rc=0
        set +e
        xpm_aur_install_as_user "${missing[@]}"
        rc=$?
        set -e
        xpm_aur_cleanup_user_env
        if (( rc != 0 )); then
            die "xpm-aur failed to install desktop AUR packages (${missing[*]}, rc=$rc)"
        fi
    fi

    local -a still_missing=()
    for p in "${missing[@]}"; do
        if ! arch-chroot "$MNT" /usr/bin/xpm query "$p" >/dev/null 2>&1; then
            still_missing+=("$p")
        fi
    done
    (( ${#still_missing[@]} == 0 )) || \
        die "desktop AUR packages missing from the xpm database after install: ${still_missing[*]}"
    ok "desktop AUR packages installed: ${missing[*]}"
}

install_aur_tools() {
    local mode="${AUR_TOOLS,,}"
    require_target_space 4096 "AUR tools"
    local strict=0
    if [[ "${KAVRION_AUR_TOOLS_STRICT:-0}" == "1" ]]; then
        strict=1
    fi
    local -a aur_pkgs=()
    if [[ -n "$AUR_XFETCH" ]]; then
        aur_pkgs+=("$AUR_XFETCH")
    fi
    if [[ -n "$AUR_XTOP" ]]; then
        aur_pkgs+=("$AUR_XTOP")
    fi

    case "$mode" in
        0|no|false|off)
            log "AUR tools skipped (X_AUR_TOOLS=$AUR_TOOLS)"
            return 0
            ;;
    esac
    if (( ${#aur_pkgs[@]} == 0 )); then
        log "AUR tools skipped (X_AUR_XFETCH/X_AUR_XTOP are empty)"
        return 0
    fi
    if [[ "$mode" == "auto" ]] && aur_is_offline; then
        log "AUR tools skipped (offline/custom userland repository); xpm-aur remains installed"
        return 0
    fi
    if ! arch-chroot "$MNT" test -x /usr/bin/xpm-aur; then
        if (( strict )); then
            die "xpm-aur is not executable in the target; cannot install AUR tools (${aur_pkgs[*]})"
        fi
        warn "xpm-aur is missing from the target; skipping AUR tools (${aur_pkgs[*]})"
        return 0
    fi
    if ! arch-chroot "$MNT" test -x /usr/bin/sudo; then
        warn "sudo is missing in the target; skipping AUR tools (${aur_pkgs[*]})"
        if (( strict )); then
            die "sudo is missing; cannot install AUR tools (${aur_pkgs[*]})"
        fi
        return 0
    fi
    if arch-chroot "$MNT" test -x /usr/bin/curl; then
        if ! arch-chroot "$MNT" /usr/bin/curl -fsS --max-time 12 -o /dev/null \
            https://aur.archlinux.org/ >/dev/null 2>&1; then
            if [[ "$mode" == "auto" ]]; then
                warn "AUR is unreachable; skipping AUR tools (${aur_pkgs[*]}); xpm-aur remains installed"
                return 0
            fi
            warn "AUR probe failed; attempting AUR tools because X_AUR_TOOLS=$AUR_TOOLS"
        fi
    fi
    if ! xpm_aur_prepare_user_env; then
        warn "could not prepare the temporary sudoers drop-in; skipping AUR tools (${aur_pkgs[*]})"
        if (( strict )); then
            die "temporary sudoers drop-in failed validation"
        fi
        return 0
    fi

    local aur_rc=0 p
    local -a missing_aur=()
    set +e
    xpm_aur_install_as_user "${aur_pkgs[@]}"
    aur_rc=$?
    set -e
    xpm_aur_cleanup_user_env

    if (( aur_rc != 0 )); then
        if (( strict )); then
            die "xpm-aur failed to install AUR tools (${aur_pkgs[*]}, rc=$aur_rc)"
        fi
        warn "xpm-aur failed to install AUR tools (${aur_pkgs[*]}, rc=$aur_rc); continuing without them"
        warn "xpm-aur is installed; after boot run as $USER: xpm-aur -S --aur ${aur_pkgs[*]}"
        return 0
    fi
    for p in "${aur_pkgs[@]}"; do
        if ! arch-chroot "$MNT" /usr/bin/xpm query "$p" >/dev/null 2>&1; then
            missing_aur+=("$p")
        fi
    done
    if (( ${#missing_aur[@]} > 0 )); then
        warn "xpm-aur reported success but xpm does not list: ${missing_aur[*]}"
        if (( strict )); then
            die "AUR tools missing from the xpm database: ${missing_aur[*]}"
        fi
        return 0
    fi
    ok "AUR tools installed via xpm-aur: ${aur_pkgs[*]}"
}

provision_system() {
    arch-chroot "$MNT" test -x /usr/bin/x || die "kavrion-scripts is missing (/usr/bin/x)"
    arch-chroot "$MNT" env X_PKG_BACKEND=xpm X_HW_AUTO=0 \
        X_ENABLE_NETWORKMANAGER="$ENABLE_NM" \
        KAVRION_DESKTOP="$DESKTOP" KAVRION_KEYMAP="$KEYMAP" \
        KAVRION_LOCALE="$LOCALE" KAVRION_LANG="$LANG_CODE" \
        /usr/bin/x setup || die "system provisioning failed"
    local -a user_env=(HOME="/home/$USER" "USER=$USER" "LOGNAME=$USER"
        X_PKG_BACKEND=xpm X_HW_AUTO=0
        KAVRION_DESKTOP="$DESKTOP" KAVRION_KEYMAP="$KEYMAP"
        KAVRION_LOCALE="$LOCALE" KAVRION_LANG="$LANG_CODE")
    local hypr_dropin=""
    if [[ "$DESKTOP" == "hyprland" ]]; then
        hypr_dropin="$MNT/etc/sudoers.d/x-hypr-install"
        mkdir -p "$MNT/etc/sudoers.d"
        printf '%%wheel ALL=(ALL) NOPASSWD: ALL\n' > "$hypr_dropin"
        chmod 0440 "$hypr_dropin"
        if ! arch-chroot "$MNT" visudo -cf /etc/sudoers.d/x-hypr-install >/dev/null 2>&1; then
            rm -f "$hypr_dropin"
            die "temporary Hyprland sudoers drop-in failed validation"
        fi
        AUR_SUDOERS_DROPIN="$hypr_dropin"
        user_env+=(X_HYPRLAND=1 X_HYPR_SKIP_PACKAGES="${X_HYPR_SKIP_PACKAGES:-1}"
            X_HYPR_CONFIG=/usr/share/x/config)
    fi
    if ! arch-chroot "$MNT" runuser -u "$USER" -- env "${user_env[@]}" \
        /usr/bin/x setup --user; then
        rm -f "$hypr_dropin"
        AUR_SUDOERS_DROPIN=""
        die "user provisioning failed"
    fi
    if [[ -n "$hypr_dropin" ]]; then
        rm -f "$hypr_dropin"
        AUR_SUDOERS_DROPIN=""
    fi
}

finalize_update_state() {
    # Mark /etc and /var as fully updated relative to /usr so systemd's
    # ConditionNeedsUpdate skips the first-boot ldconfig/sysusers/tmpfiles
    # units (they rebuild state that the installer already generated).
    arch-chroot "$MNT" touch /usr || die "could not touch /usr in the target"
    if arch-chroot "$MNT" test -x /usr/lib/systemd/systemd-update-done; then
        arch-chroot "$MNT" /usr/lib/systemd/systemd-update-done >/dev/null || \
            die "systemd-update-done failed"
    else
        warn "systemd-update-done is missing; writing .updated stamps directly"
    fi
    local stamp usr_ns
    for stamp in etc/.updated var/.updated; do
        if ! arch-chroot "$MNT" test -f "/$stamp"; then
            usr_ns="$(arch-chroot "$MNT" python3 -c \
                'import os; print(os.stat("/usr").st_mtime_ns)' 2>/dev/null || true)"
            if [[ -n "$usr_ns" ]]; then
                printf 'TIMESTAMP_NSEC=%s\n' "$usr_ns" > "$MNT/$stamp"
            else
                : > "$MNT/$stamp"
            fi
        fi
        chmod 0644 "$MNT/$stamp"
        if ! arch-chroot "$MNT" test "/$stamp" -nt /usr; then
            touch "$MNT/$stamp"
        fi
    done
    if arch-chroot "$MNT" test "/etc/.updated" -nt /usr && \
       arch-chroot "$MNT" test "/var/.updated" -nt /usr; then
        ok "update-done stamps are newer than /usr"
    else
        die "could not mark /etc and /var as updated"
    fi
}

install_boot() {
    local boot_log=/tmp/kavrion-bootctl.log saved_fallback=""
    if [[ "$MODE" == "dualboot" && -f "$MNT/boot/EFI/BOOT/BOOTX64.EFI" ]]; then
        saved_fallback="$(mktemp)"
        cp -a "$MNT/boot/EFI/BOOT/BOOTX64.EFI" "$saved_fallback"
    fi
    if ! arch-chroot "$MNT" bootctl --esp-path=/boot --efi-boot-option-description="X" install >"$boot_log" 2>&1; then
        warn "bootctl install failed; using explicit boot files ($(tr '\n' ' ' < "$boot_log"))"
    fi
    if [[ -n "$saved_fallback" ]]; then
        cp -a "$saved_fallback" "$MNT/boot/EFI/BOOT/BOOTX64.EFI"
        rm -f "$saved_fallback"
    fi
    local sb="$MNT/boot/EFI/systemd/systemd-bootx64.efi"
    if [[ ! -s "$sb" ]]; then
        local src="$MNT/usr/lib/systemd/boot/efi/systemd-bootx64.efi"
        [[ -s "$src" ]] || die "systemd-boot binary not found in the target"
        mkdir -p "$(dirname "$sb")"
        cp -f "$src" "$sb"
    fi
    local bootx64="$MNT/boot/EFI/BOOT/BOOTX64.EFI"
    if [[ ! -s "$bootx64" ]]; then
        mkdir -p "$(dirname "$bootx64")"
        cp -f "$sb" "$bootx64"
    fi
    [[ -s "$sb" && -s "$bootx64" ]] || die "systemd-boot installation is incomplete"
    # Inside arch-chroot the mount table still shows the target at /mnt, so
    # findmnt cannot see /boot as a vfat mountpoint. The installer already
    # mounted and verified the vfat ESP at $MNT/boot; tell x kernel sync to
    # trust the chroot path explicitly.
    arch-chroot "$MNT" env X_KERNEL_ESP_IS_DIR=1 /usr/bin/x kernel sync --cmdline "$CMDLINE" || \
        die "x kernel sync failed"
    local kbi
    kbi="$(find "$MNT/boot/EFI/Linux" -maxdepth 1 -type f -name 'kavrion-*.efi' -print -quit 2>/dev/null || true)"
    [[ -n "$kbi" ]] || die "no Kavrion Boot Image was produced in $MNT/boot/EFI/Linux"
    ok "bootloader: systemd-boot + $(basename "$kbi")"
}

log "== Kavrion installer: disk=$DISK mode=$MODE profile=$PROFILE desktop=$DESKTOP nm=$ENABLE_NM"
if [[ "$KAVRION_ONLINE" == "1" ]]; then
    if ! network_online; then
        log "network dropped; reconnecting before touching $DISK"
        if ! network_setup; then
            die "network is required for the online install; run xinstall again when online"
        fi
    fi
fi
prepare_disk
log "== disk ready: ESP=$EFI root=$ROOTP"
install_packages
log "== configuring the system"
configure_system
log "== desktop AUR packages via xpm-aur"
prepare_aur_resolv_conf || die "could not prepare target resolv.conf for AUR stages"
install_desktop_aur_packages
log "== AUR tools via xpm-aur"
install_aur_tools
cleanup_aur_caches
cleanup_aur_resolv_conf
log "== provisioning X scripts"
provision_system
log "== installing systemd-boot and Kavrion Boot Image"
install_boot
log "== finalizing update state"
finalize_update_state
log "== validating the installed system"
validate_target "$MNT" || die "post-install validation failed ($VALIDATION_FAILURES failed check(s)); log: $LOG"
ok "post-install validation passed"

stop_target_processes
if ! unbind_pseudo; then
    die "failed to unmount pseudo filesystems under $MNT"
fi
sync
unmount_target || die "failed to unmount target filesystems"
trap - EXIT
log "installation complete. Reboot and remove the installation medium."
echo "KAVRION_INSTALL_DONE"
if [[ "${X_AUTO:-0}" == "1" ]] && \
   { [[ "${X_POWEROFF:-0}" == "1" ]] || grep -Eq '(^|[[:space:]])(kavrion\.poweroff=1|xfull\.poweroff=1)([[:space:]]|$)' /proc/cmdline; }; then
    sync
    poweroff -f
fi

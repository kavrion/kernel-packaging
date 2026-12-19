#!/usr/bin/env bash
set -Eeuo pipefail
umask 022

# Kavrion installer: partitions (GPT ESP + ext4 root), installs the system with
# xpm from Arch repositories plus the local Kavrion repository (built with
# xpkg), configures users and boot (systemd-boot + Kavrion Boot Image) and runs
# the Kavrion provisioning scripts.
#
#   X_INSTALL_JSON  config path (default /tmp/x-install.json)
#   X_DRY=1         validate and print the plan only
#   X_AUTO=1        unattended mode (autoinstall.sh)
#   KAVRION_REPO_DIR  local Kavrion repository (default /run/kavrion/repo)
#   X_KAVRION_SIGLEVEL signature level for Arch repos (default required)
#   KAVRION_ARCH_REPO_URL  file:///https:// Arch repository URL (offline/tests)
#   KAVRION_OFFLINE=1 skip the online network check
#   X_KAVRION_INSECURE=1 allow sig_level=never when no keyring exists
#   KAVRION_ENABLE_NETWORKMANAGER=0|1 override NetworkManager enablement
#     (default: enabled; the JSON "networkmanager" field also selects it)

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/ui.sh"
source "$DIR/network.sh"
source "$DIR/validate.sh"
source "$DIR/guard.sh"
INSTALLER_DIR="$DIR"

JSON="${X_INSTALL_JSON:-/tmp/x-install.json}"
DRY="${X_DRY:-0}"
if [[ -z "${KAVRION_REPO_DIR:-}" ]]; then
    for candidate in /run/kavrion/repo /root/kavrion/repo /usr/share/kavrion/repo /var/lib/kavrion/repo; do
        if [[ -d "$candidate" && -f "$candidate/kavrion.db" ]]; then
            KAVRION_REPO_DIR="$candidate"
            break
        fi
    done
    KAVRION_REPO_DIR="${KAVRION_REPO_DIR:-/run/kavrion/repo}"
fi
MNT=/mnt
LOG="${X_INSTALL_LOG:-/tmp/kavrion-install.log}"
PSEUDO_MOUNTED=0
AUR_SUDOERS_DROPIN=""

log() { printf '\033[1;34m::\033[0m %s\n' "$*" | tee -a "$LOG" >&2; }
ok() { printf 'ok: %s\n' "$*" | tee -a "$LOG" >&2; }
warn() { printf 'warning: %s\n' "$*" | tee -a "$LOG" >&2; }
die() { printf 'error: %s\n' "$*" | tee -a "$LOG" >&2; exit 1; }

jget() {
    if command -v jq >/dev/null 2>&1; then
        jq -r --arg key "$1" '.[$key] // empty' "$JSON" 2>/dev/null | head -1
    else
        sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$JSON" | head -1
    fi
}

[[ -f "$JSON" ]] || die "$JSON does not exist (run the configurator)"
mkdir -p "$(dirname "$LOG")"
: > "$LOG"

DISK="$(jget disk)"
HOST="$(jget hostname)"
USER="$(jget username)"
PASS="$(jget password)"
LANG_CODE="$(jget language)"; LANG_CODE="${LANG_CODE:-en}"
LOCALE="$(jget locale)"; LOCALE="${LOCALE:-en_US.UTF-8}"
KEYMAP="$(jget keyboard)"; KEYMAP="${KEYMAP:-us}"
TIMEZONE="$(jget timezone)"; TIMEZONE="${TIMEZONE:-UTC}"
PROFILE="$(jget profile)"; PROFILE="${PROFILE:-full}"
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
SIG_LEVEL="${X_KAVRION_SIGLEVEL:-required}"

[[ -n "$DISK" && -n "$HOST" && -n "$USER" ]] || die "incomplete JSON config"
[[ "$BACKEND" == "xpm" ]] || die "invalid backend '$BACKEND' (Kavrion installs with xpm)"
[[ "$KERNEL" == "kavrion-kernel" ]] || die "unsupported kernel '$KERNEL' (Kavrion uses kavrion-kernel)"
[[ "$BOOT" == "systemd-boot" ]] || die "unsupported bootloader '$BOOT' (Kavrion uses systemd-boot)"
[[ "$ENC" == "no" ]] || die "LUKS is not supported by the Kavrion kernel yet"
[[ "$MODE" == "wipe" || "$MODE" == "dualboot" ]] || die "invalid mode '$MODE'"
[[ "$ESP_SIZE" =~ ^([1-9]|10)$ ]] || die "esp_size must be 1..10 GiB"
[[ "$MIN_SIZE" =~ ^[0-9]+$ ]] || die "min_size must be a number of GiB"
[[ "$PROFILE" == "full" || "$PROFILE" == "core" ]] || die "invalid profile '$PROFILE'"
case "$DESKTOP" in none|sway|hyprland|niri|kde) ;; *) die "invalid desktop '$DESKTOP'" ;; esac
case "$VIRT" in yes|no) ;; *) die "invalid virtualization '$VIRT'" ;; esac
[[ "$HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]] || die "invalid hostname"
[[ "$USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "invalid username"
[[ -n "$PASS" ]] || die "empty password"
if [[ -n "$KERNEL_PARAMS" && ! "$KERNEL_PARAMS" =~ ^[A-Za-z0-9_=.,:/@%+-]+([[:space:]][A-Za-z0-9_=.,:/@%+-]+)*$ ]]; then
    die "kernel_params contains unsupported characters"
fi

if [[ "$DRY" == "1" ]]; then
    echo "install plan:"
    echo "  disk:       $DISK ($MODE)"
    echo "  esp:        ${ESP_SIZE} GiB"
    echo "  root:       ext4 (no LUKS; Kavrion kernel supports ext4 only)"
    echo "  hostname:   $HOST"
    echo "  user:       $USER"
    echo "  locale/key: $LOCALE / $KEYMAP / $TIMEZONE"
    echo "  profile:    $PROFILE  desktop: $DESKTOP  virt: $VIRT"
    if [[ "$ENABLE_NM" == "1" ]]; then
        echo "  network:    NetworkManager enabled"
    else
        echo "  network:    NetworkManager masked"
    fi
    echo "  package:    xpm (Arch mirrors + Kavrion repo $KAVRION_REPO_DIR)"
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
[[ -d "$KAVRION_REPO_DIR" && -f "$KAVRION_REPO_DIR/kavrion.db" ]] || \
    die "missing local Kavrion repository at $KAVRION_REPO_DIR (kavrion.db)"
command -v sgdisk >/dev/null 2>&1 || die "sgdisk (gptfdisk) is not available in the live environment"
command -v mkfs.vfat >/dev/null 2>&1 || die "mkfs.vfat (dosfstools) is not available in the live environment"
command -v mkfs.ext4 >/dev/null 2>&1 || die "mkfs.ext4 (e2fsprogs) is not available in the live environment"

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
    unbind_pseudo || true
    if mountpoint -q "$MNT"; then
        umount -R "$MNT" 2>/dev/null || umount -Rl "$MNT" 2>/dev/null || true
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
    mkdir -p "$MNT/dev" "$MNT/dev/pts" "$MNT/proc" "$MNT/sys" "$MNT/run"
    PSEUDO_MOUNTED=1
    mount --rbind /dev "$MNT/dev"
    mount --rbind /proc "$MNT/proc"
    mount --rbind /sys "$MNT/sys"
    mount --rbind /run "$MNT/run"
}

unbind_pseudo() {
    [[ "$PSEUDO_MOUNTED" == "1" ]] || return 0
    local p tries failed=0
    for p in run sys proc dev; do
        tries=0
        while mountpoint -q "$MNT/$p"; do
            if umount -R "$MNT/$p" 2>/dev/null; then
                break
            fi
            tries=$((tries + 1))
            if (( tries >= 5 )); then
                if umount -Rl "$MNT/$p" 2>/dev/null; then
                    break
                fi
                failed=1
                break
            fi
            sleep 0.2
        done
    done
    PSEUDO_MOUNTED=0
    return "$failed"
}

write_xpm_conf() {
    local file="$1" root="$2" cache="$3" repo_url="$4" sig="$5"
    local prefix="${root%/}"
    [[ "$prefix" == "/" ]] && prefix=""
    {
        printf '[options]\n'
        printf 'root_dir = "%s"\n' "$root"
        printf 'db_path = "%s/var/lib/xpm"\n' "$prefix"
        printf 'cache_dir = "%s"\n' "$cache"
        printf 'log_file = "%s/var/log/xpm.log"\n' "$prefix"
        printf 'gpg_dir = "%s/etc/xpm/gnupg"\n' "$prefix"
        printf 'mirror_pacman = false\n'
        printf 'shell_integration = false\n'
        printf 'sig_level = "%s"\n' "$sig"
        printf 'database_sig_level = "optional"\n'
        printf 'architecture = "x86_64"\n'
        printf 'color = false\n'
        printf 'parallel_downloads = 10\n'
        if [[ -n "$repo_url" ]]; then
            printf '\n[[repo]]\n'
            printf 'name = "kavrion"\n'
            printf 'server = [\n    "%s",\n]\n' "$repo_url"
            printf 'sig_level = "never"\n'
            printf 'database_sig_level = "never"\n'
        fi
        if [[ -n "${KAVRION_ARCH_REPO_URL:-}" ]]; then
            printf '\n[[repo]]\n'
            printf 'name = "arch"\n'
            printf 'server = [\n    "%s",\n]\n' "$KAVRION_ARCH_REPO_URL"
            printf 'sig_level = "%s"\n' "$sig"
            printf 'database_sig_level = "never"\n'
        else
            local repo mirror
            local mirrors=(
                "${X_KAVRION_ARCH_MIRROR:-https://geo.mirror.pkgbuild.com/\$repo/os/\$arch}"
                "https://mirror.rackspace.com/archlinux/\$repo/os/\$arch"
                "https://mirrors.kernel.org/archlinux/\$repo/os/\$arch"
            )
            for repo in core extra; do
                printf '\n[[repo]]\n'
                printf 'name = "%s"\n' "$repo"
                printf 'server = [\n'
                for mirror in "${mirrors[@]}"; do
                    printf '    "%s",\n' "$mirror"
                done
                printf ']\n'
                printf 'sig_level = "%s"\n' "$sig"
                printf 'database_sig_level = "optional"\n'
            done
        fi
    } > "$file"
}

prepare_keyring() {
    local target="$1" copied=0 name live_dir
    mkdir -p "$target"
    chmod 700 "$target" 2>/dev/null || true
    for live_dir in /etc/xpm/gnupg /etc/pacman.d/gnupg; do
        [[ -d "$live_dir" ]] || continue
        for name in pubring.gpg pubring.kbx trustdb.gpg trustedkeys.gpg gpg.conf common.conf; do
            if [[ -f "$live_dir/$name" ]]; then
                cp -f "$live_dir/$name" "$target/$name"
                copied=1
            fi
        done
        (( copied )) && break
    done
    if (( copied == 0 )) && command -v pacman-key >/dev/null 2>&1; then
        pacman-key --gpgdir "$target" --init >/dev/null 2>&1 || true
        pacman-key --gpgdir "$target" --populate archlinux >/dev/null 2>&1 || true
        if compgen -G "$target/trustedkeys*" >/dev/null 2>&1 ||
           compgen -G "$target/pubring*" >/dev/null 2>&1; then
            copied=1
        fi
    fi
    if (( copied == 0 )); then
        if [[ "${X_KAVRION_INSECURE:-0}" == "1" ]]; then
            SIG_LEVEL="never"
            warn "no host keyring available; X_KAVRION_INSECURE=1 forces sig_level=never"
        else
            die "no keyring available for xpm; prepare /etc/xpm/gnupg or set X_KAVRION_INSECURE=1"
        fi
    fi
}

xpm_install() {
    local flag="$1"
    shift
    echo "== xpm $flag $*" | tee -a "$LOG"
    XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color \
        --scriptlets="$flag" --no-alpm-hooks install --needed "$@"
}

reread_partitions() {
    local disk="$1"
    partprobe "$disk" >/dev/null 2>&1 || blockdev --rereadpt "$disk" >/dev/null 2>&1 || true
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
    mkfs.ext4 -F -L kavrion-root "$ROOTP" >/dev/null
    mkdir -p "$MNT"
    mount "$ROOTP" "$MNT"
    mkdir -p "$MNT/boot"
    mount "$EFI" "$MNT/boot"
}

install_packages() {
    local repo_url="file://${KAVRION_REPO_DIR}"
    XPM_CONF=/tmp/kavrion-xpm.conf
    XPM_CACHE="${X_XPM_CACHE:-$MNT/var/cache/xpm/pkg}"
    mkdir -p "$XPM_CACHE" "$MNT/var/lib/xpm" "$MNT/etc/xpm/gnupg" "$MNT/var/log"
    prepare_keyring "$MNT/etc/xpm/gnupg"
    write_xpm_conf "$XPM_CONF" "$MNT" "$XPM_CACHE" "$repo_url" "$SIG_LEVEL"

    bind_pseudo
    echo "== xpm sync (Arch core/extra + local Kavrion repo)" | tee -a "$LOG"
    XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color \
        --scriptlets=skip --no-alpm-hooks sync
    xpm_install skip filesystem bash
    xpm_install skip archlinux-keyring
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
        while IFS= read -r line; do
            line="${line%%#*}"
            for token in $line; do
                [[ -n "$token" ]] && pkgs+=("$token")
            done
        done < "$f"
    done
    mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | awk 'NF && !seen[$0]++')
    if (( ${#pkgs[@]} > 0 )); then
        echo "== xpm install profile packages (${#pkgs[@]})" | tee -a "$LOG"
        xpm_install auto "${pkgs[@]}"
    fi

    rm -f "$MNT/var/lib/xpm/transaction.lock" 2>/dev/null || true
    arch-chroot "$MNT" ldconfig
    arch-chroot "$MNT" systemd-sysusers
    arch-chroot "$MNT" systemd-tmpfiles --create
    arch-chroot "$MNT" systemd-machine-id-setup
    arch-chroot "$MNT" systemd-hwdb update
    # Generate the hardware database during installation (with the live
    # kernel) and mask the first-boot rebuild: the Kavrion kernel does not
    # complete systemd-hwdb update within systemd's 90 s timeout yet, and
    # /etc is newer than /usr after installation so the unit would rerun.
    if [[ ! -s "$MNT/etc/udev/hwdb.bin" ]]; then
        [[ -s "$MNT/usr/lib/udev/hwdb.bin" ]] || die "systemd-hwdb update produced no hwdb.bin"
        install -Dm644 "$MNT/usr/lib/udev/hwdb.bin" "$MNT/etc/udev/hwdb.bin"
    fi
    arch-chroot "$MNT" systemctl mask systemd-hwdb-update.service >/dev/null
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
    write_xpm_conf /tmp/kavrion-target-xpm.conf "/" "/var/cache/xpm/pkg" \
        "$target_repo_url" "$SIG_LEVEL"
    install -Dm644 /tmp/kavrion-target-xpm.conf "$MNT/etc/xpm.conf"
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
    printf '%s\n' "$HOST" > "$MNT/etc/hostname"
    rm -f "$MNT/etc/os-release"
    cat > "$MNT/etc/os-release" <<'EOF'
NAME="Kavrion"
PRETTY_NAME="Kavrion"
ID=kavrion
VERSION="rolling"
ANSI_COLOR="38;2;0;200;255"
HOME_URL="https://kavrion.org/"
EOF
    cat > "$MNT/usr/lib/os-release" <<'EOF'
NAME="Kavrion"
PRETTY_NAME="Kavrion"
ID=kavrion
VERSION="rolling"
ANSI_COLOR="38;2;0;200;255"
HOME_URL="https://kavrion.org/"
EOF
    printf 'Kavrion \\r (\\l)\n' > "$MNT/etc/issue"
    if ! grep -qE "^127\.0\.1\.1[[:space:]]+$HOST\$" "$MNT/etc/hosts" 2>/dev/null; then
        printf '127.0.1.1 %s\n' "$HOST" >> "$MNT/etc/hosts"
    fi

    local shell=/usr/bin/zsh
    arch-chroot "$MNT" test -x "$shell" || shell=/bin/bash
    TARGET_SHELL="$shell"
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
    arch-chroot "$MNT" systemctl mask archlinux-keyring-wkd-sync.timer >/dev/null
    [[ -f "$MNT/usr/lib/systemd/systemd" ]] || die "target systemd binary is missing"
    sed -i 's/262\.2-1-arch/262.2-1-kavr/g' "$MNT/usr/lib/systemd/systemd"
    sed -i 's/Detected architecture /Detected machine type /g' "$MNT/usr/lib/systemd/systemd"
    grep -aq '262.2-1-kavr' "$MNT/usr/lib/systemd/systemd" || die "systemd version patch did not apply"
    grep -aq 'Detected machine type' "$MNT/usr/lib/systemd/systemd" || die "systemd machine text patch did not apply"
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
        arch-chroot "$MNT" systemctl unmask NetworkManager.service >/dev/null 2>&1 || true
        arch-chroot "$MNT" systemctl enable NetworkManager.service >/dev/null
    else
        arch-chroot "$MNT" systemctl mask NetworkManager.service \
            systemd-resolved.service systemd-networkd.service >/dev/null
    fi
    arch-chroot "$MNT" systemctl enable getty@tty1.service >/dev/null
    arch-chroot "$MNT" systemctl disable serial-getty@ttyS0.service >/dev/null || true
    if [[ -f "$MNT/usr/lib/systemd/user/pipewire.service" ]]; then
        arch-chroot "$MNT" systemctl --global enable pipewire pipewire-pulse wireplumber >/dev/null
    else
        log "pipewire user units not installed; skipping global enable"
    fi
    if [[ "$DESKTOP" == "hyprland" ]]; then
        # The SwayOSD libinput backend fails in a restart loop on Kavrion
        # (seat/D-Bus Connection refused); the shell draws its own OSD and
        # swayosd-server is not autostarted. Mask the system unit so boot has
        # no failed unit.
        if arch-chroot "$MNT" test -f /usr/lib/systemd/system/swayosd-libinput-backend.service; then
            arch-chroot "$MNT" systemctl disable swayosd-libinput-backend.service >/dev/null 2>&1 || true
            arch-chroot "$MNT" systemctl mask swayosd-libinput-backend.service >/dev/null
        fi
        if arch-chroot "$MNT" test -f /usr/lib/systemd/system/bluetooth.service; then
            arch-chroot "$MNT" systemctl enable bluetooth.service >/dev/null
        fi
        arch-chroot "$MNT" test -s /usr/lib/systemd/user/xdg-desktop-portal.service || \
            die "xdg-desktop-portal user unit is not installed for the Hyprland desktop"
        arch-chroot "$MNT" test -s /usr/lib/systemd/user/xdg-desktop-portal-hyprland.service || \
            die "xdg-desktop-portal-hyprland user unit is not installed for the Hyprland desktop"
        arch-chroot "$MNT" test -s /usr/share/xdg-desktop-portal/hyprland-portals.conf || \
            die "hyprland portals.conf is not installed for the Hyprland desktop"
    fi
    if [[ "$DESKTOP" == "kde" ]]; then
        if arch-chroot "$MNT" test -f /usr/lib/systemd/system/plasmalogin.service; then
            arch-chroot "$MNT" systemctl disable plasmalogin.service >/dev/null || true
        fi
        arch-chroot "$MNT" test -f /usr/lib/systemd/system/sddm.service || \
            die "sddm is not installed for the KDE desktop"
        arch-chroot "$MNT" systemctl enable sddm.service >/dev/null
    fi
    if [[ "$VIRT" == "yes" ]]; then
        arch-chroot "$MNT" test -f /usr/lib/systemd/system/libvirtd.socket || \
            die "libvirt is not installed for the virtualization profile"
        arch-chroot "$MNT" systemctl enable libvirtd.socket virtlogd.socket >/dev/null
    fi
    network_persist_to_target "$MNT"
}

install_aur_tools() {
    local mode="${AUR_TOOLS,,}"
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
    if [[ "$mode" == "auto" ]] && \
       { [[ "${KAVRION_OFFLINE:-0}" == "1" ]] || [[ "${KAVRION_ARCH_REPO_URL:-}" == file:* ]]; }; then
        log "AUR tools skipped (offline/custom Arch repository); xpm-aur remains installed"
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
    if ! arch-chroot "$MNT" install -d -m 755 /run/xpm/no-alpm-hooks; then
        warn "could not prepare /run/xpm/no-alpm-hooks; skipping AUR tools (${aur_pkgs[*]})"
        if (( strict )); then
            die "could not prepare /run/xpm/no-alpm-hooks for xpm-aur"
        fi
        return 0
    fi

    # Temporary passwordless sudo for the normal user (xpm-aur runs as user
    # and calls sudo xpm). Remove it immediately after the transaction and on
    # any early exit; XPM_ALPM_HOOKS_DIRS points xpm at an empty hook dir so
    # pacman-style hooks do not run on the Kavrion kernel.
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
        warn "temporary sudoers drop-in failed validation; skipping AUR tools (${aur_pkgs[*]})"
        if (( strict )); then
            die "temporary sudoers drop-in failed validation"
        fi
        return 0
    fi

    local aur_rc=0 p
    local -a missing_aur=()
    set +e
    arch-chroot "$MNT" runuser -u "$USER" -- env \
        HOME="/home/$USER" USER="$USER" LOGNAME="$USER" \
        PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
        XPM_ALPM_HOOKS_DIRS=/run/xpm/no-alpm-hooks \
        /usr/bin/xpm-aur -S --aur --needed --noconfirm "${aur_pkgs[@]}" \
        2>&1 | tee -a "$LOG"
    aur_rc=${PIPESTATUS[0]}
    set -e
    rm -f "$dropin"
    AUR_SUDOERS_DROPIN=""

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
        /usr/bin/x setup || die "system provisioning failed"
    local -a user_env=(HOME="/home/$USER" "USER=$USER" "LOGNAME=$USER"
        X_PKG_BACKEND=xpm X_HW_AUTO=0)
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
    local boot_log=/tmp/kavrion-bootctl.log
    if ! arch-chroot "$MNT" bootctl --esp-path=/boot install >"$boot_log" 2>&1; then
        warn "bootctl install failed; using explicit boot files ($(tr '\n' ' ' < "$boot_log"))"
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
    arch-chroot "$MNT" /usr/bin/x kernel sync --cmdline "$CMDLINE" || \
        die "x kernel sync failed"
    local kbi
    kbi="$(find "$MNT/boot/EFI/Linux" -maxdepth 1 -type f -name 'kavrion-*.efi' -print -quit 2>/dev/null || true)"
    [[ -n "$kbi" ]] || die "no Kavrion Boot Image was produced in $MNT/boot/EFI/Linux"
    ok "bootloader: systemd-boot + $(basename "$kbi")"
}

log "== Kavrion installer: disk=$DISK mode=$MODE profile=$PROFILE desktop=$DESKTOP nm=$ENABLE_NM"
prepare_disk
log "== disk ready: ESP=$EFI root=$ROOTP"
install_packages
log "== configuring the system"
configure_system
log "== AUR tools via xpm-aur"
install_aur_tools
log "== provisioning Kavrion scripts"
provision_system
log "== installing systemd-boot and Kavrion Boot Image"
install_boot
log "== finalizing update state"
finalize_update_state
log "== validating the installed system"
validate_target "$MNT" || die "post-install validation failed ($VALIDATION_FAILURES failed check(s)); log: $LOG"
ok "post-install validation passed"

if ! unbind_pseudo; then
    die "failed to unmount pseudo filesystems under $MNT"
fi
sync
umount -R "$MNT" || die "failed to unmount target filesystems"
trap - EXIT
log "installation complete. Reboot and remove the installation medium."
echo "KAVRION_INSTALL_DONE"
if [[ "${X_AUTO:-0}" == "1" ]] && \
   { [[ "${X_POWEROFF:-0}" == "1" ]] || grep -Eq '(^|[[:space:]])(kavrion\.poweroff=1|xfull\.poweroff=1)([[:space:]]|$)' /proc/cmdline; }; then
    sync
    poweroff -f
fi

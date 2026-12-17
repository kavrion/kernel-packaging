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
#   KAVRION_ENABLE_NETWORKMANAGER=1 enable NetworkManager on first boot
#     (opt-in until the Kavrion netlink route implementation is validated)

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/ui.sh"
source "$DIR/network.sh"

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

log() { printf '\033[1;34m::\033[0m %s\n' "$*" | tee -a "$LOG" >&2; }
ok() { printf 'ok: %s\n' "$*" | tee -a "$LOG" >&2; }
warn() { printf 'warning: %s\n' "$*" | tee -a "$LOG" >&2; }
die() { printf 'error: %s\n' "$*" | tee -a "$LOG" >&2; exit 1; }

jget() {
    sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" "$JSON"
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
    echo "  package:    xpm (Arch mirrors + Kavrion repo $KAVRION_REPO_DIR)"
    echo "  kernel:     $KERNEL (systemd-boot + KBI)"
    echo "  extra args: ${KERNEL_PARAMS:-none}"
    exit 0
fi

[[ "$(id -u)" -eq 0 ]] || die "requires root"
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
    local p
    for p in run sys proc dev; do
        if mountpoint -q "$MNT/$p"; then
            umount -R "$MNT/$p" 2>/dev/null || umount -Rl "$MNT/$p" 2>/dev/null || true
        fi
    done
    PSEUDO_MOUNTED=0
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
        sgdisk -n "0:${start}:${end}" -t 0:8300 "$DISK"
        partprobe "$DISK" || true
        udevadm settle 2>/dev/null || sleep 2
        ROOTP="$(lsblk -ln -o PATH,PARTN "$DISK" | sort -k2 -n | tail -1 | awk '{print $1}')"
        echo "   reusing ESP $EFI; root partition $ROOTP (~${free_gib} GiB free)"
    else
        sgdisk --zap-all "$DISK"
        sgdisk -n 1:0:+"${ESP_SIZE}G" -t 1:ef00 -n 2:0:0 -t 2:8300 "$DISK"
        partprobe "$DISK" || true
        udevadm settle 2>/dev/null || sleep 2
        EFI="$(partdev "$DISK")1"
        ROOTP="$(partdev "$DISK")2"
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

    local optional_tools=()
    if XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color info xpm >/dev/null 2>&1; then
        optional_tools+=(xpm)
        if XPM_KAVRION=0 "$XPM_BIN" --config "$XPM_CONF" --no-confirm --no-color info xpkg >/dev/null 2>&1; then
            optional_tools+=(xpkg)
        fi
    else
        warn "xpm/xpkg packages are not in the Kavrion repo; target will lack the package tools"
    fi
    if (( ${#optional_tools[@]} > 0 )); then
        xpm_install auto "${optional_tools[@]}"
    fi
    xpm_install skip kavrion-kernel kavrion-scripts

    local kdir version_dir
    kdir="$MNT/usr/lib/kavrion/kernel"
    if [[ -d "$kdir" ]]; then
        version_dir="$(find "$kdir" -mindepth 1 -maxdepth 1 -type d -name '*-kavrion' -printf '%f\n' | head -1 || true)"
        if [[ -n "$version_dir" ]]; then
            ln -sfn "$version_dir" "$kdir/current"
        fi
    fi

    local -a pkgs=()
    local f
    for f in "$DIR/packages/core.x86_64"; do
        [[ -f "$f" ]] || continue
        while IFS= read -r line; do
            line="${line%%#*}"
            for token in $line; do
                [[ -n "$token" ]] && pkgs+=("$token")
            done
        done < "$f"
    done
    if [[ "$PROFILE" == "full" && -f "$DIR/packages/full.x86_64" ]]; then
        while IFS= read -r line; do
            line="${line%%#*}"
            for token in $line; do
                [[ -n "$token" ]] && pkgs+=("$token")
            done
        done < "$DIR/packages/full.x86_64"
    fi
    if [[ "$DESKTOP" != "none" && -f "$DIR/packages/desktop-$DESKTOP.x86_64" ]]; then
        while IFS= read -r line; do
            line="${line%%#*}"
            for token in $line; do
                [[ -n "$token" ]] && pkgs+=("$token")
            done
        done < "$DIR/packages/desktop-$DESKTOP.x86_64"
    fi
    if [[ "$VIRT" == "yes" && -f "$DIR/packages/virtualization.x86_64" ]]; then
        while IFS= read -r line; do
            line="${line%%#*}"
            for token in $line; do
                [[ -n "$token" ]] && pkgs+=("$token")
            done
        done < "$DIR/packages/virtualization.x86_64"
    fi
    mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | awk 'NF && !seen[$0]++')
    if (( ${#pkgs[@]} > 0 )); then
        echo "== xpm install profile packages (${#pkgs[@]})" | tee -a "$LOG"
        xpm_install auto "${pkgs[@]}"
    fi

    rm -f "$MNT/var/lib/xpm/transaction.lock" 2>/dev/null || true
    arch-chroot "$MNT" ldconfig
    arch-chroot "$MNT" systemd-sysusers
    arch-chroot "$MNT" systemd-tmpfiles --create || true
    arch-chroot "$MNT" systemd-machine-id-setup || true
    arch-chroot "$MNT" systemd-hwdb update || true
    # Generate the hardware database during installation (with the live
    # kernel) and mask the first-boot rebuild: the Kavrion kernel does not
    # complete systemd-hwdb update within systemd's 90 s timeout yet, and
    # /etc is newer than /usr after installation so the unit would rerun.
    if [[ ! -f "$MNT/etc/udev/hwdb.bin" && -f "$MNT/usr/lib/udev/hwdb.bin" ]]; then
        install -Dm644 "$MNT/usr/lib/udev/hwdb.bin" "$MNT/etc/udev/hwdb.bin"
    fi
    arch-chroot "$MNT" systemctl mask systemd-hwdb-update.service >/dev/null 2>&1 || true
    arch-chroot "$MNT" journalctl --update-catalog >/dev/null 2>&1 || true
    if arch-chroot "$MNT" test -x /usr/bin/update-ca-trust; then
        arch-chroot "$MNT" update-ca-trust || true
    fi

    # Persist a small local Kavrion repository for offline kernel upgrades.
    local target_repo_url=""
    if [[ "${KAVRION_COPY_REPO:-1}" == "1" ]]; then
        local repo_size_mb
        repo_size_mb="$(du -sm "$KAVRION_REPO_DIR" | awk '{print $1}')"
        if (( repo_size_mb <= 128 )); then
            mkdir -p "$MNT/var/lib/kavrion/repo"
            cp -a "$KAVRION_REPO_DIR/." "$MNT/var/lib/kavrion/repo/"
            target_repo_url="file:///var/lib/kavrion/repo"
        else
            warn "local Kavrion repo is ${repo_size_mb} MiB; not copied into the target"
        fi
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
    printf '%s\n' "$CMDLINE" > "$MNT/etc/kernel/cmdline" 2>/dev/null || {
        mkdir -p "$MNT/etc/kernel"
        printf '%s\n' "$CMDLINE" > "$MNT/etc/kernel/cmdline"
    }

    # kavrion-init mounts the ext4 root directly and systemd-boot reads the ESP
    # at boot; the Kavrion kernel has no vfat driver, so /boot must not be in
    # fstab. Root does not need a remount entry either.
    cat > "$MNT/etc/fstab" <<'EOF'
# Root is mounted by kavrion-init; the ESP is read by the firmware/systemd-boot.
tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0
EOF
    arch-chroot "$MNT" ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
    if arch-chroot "$MNT" test -f /etc/locale.gen; then
        arch-chroot "$MNT" bash -c \
            "sed -i 's/^#[[:space:]]*${LOCALE}[[:space:]]/${LOCALE} /' /etc/locale.gen && locale-gen >/dev/null" || \
            warn "locale-gen failed for $LOCALE"
    fi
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
    if ! arch-chroot "$MNT" id -u "$USER" >/dev/null 2>&1; then
        arch-chroot "$MNT" useradd -m -G wheel -s "$shell" "$USER"
    fi
    printf '%s:%s\n' "$USER" "$PASS" | arch-chroot "$MNT" chpasswd
    if [[ -f "$MNT/etc/sudoers" ]]; then
        sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' "$MNT/etc/sudoers"
    fi
    local grp
    for grp in video render input audio; do
        arch-chroot "$MNT" getent group "$grp" >/dev/null 2>&1 && \
            arch-chroot "$MNT" usermod -aG "$grp" "$USER" || true
    done
    if [[ "$VIRT" == "yes" ]]; then
        arch-chroot "$MNT" groupadd -f kvm
        arch-chroot "$MNT" groupadd -f libvirt
        arch-chroot "$MNT" usermod -aG kvm,libvirt "$USER"
    fi

    rm -f "$MNT/usr/lib/systemd/system-environment-generators/10-arch"
    arch-chroot "$MNT" systemctl mask archlinux-keyring-wkd-sync.timer >/dev/null 2>&1 || true
    if [[ -f "$MNT/usr/lib/systemd/systemd" ]]; then
        sed -i 's/262\.2-1-arch/262.2-1-kavr/g' "$MNT/usr/lib/systemd/systemd" || true
        sed -i 's/Detected architecture /Detected machine type /g' "$MNT/usr/lib/systemd/systemd" || true
    fi
    mkdir -p "$MNT/etc/NetworkManager/conf.d"
    cat > "$MNT/etc/NetworkManager/conf.d/10-kavrion-dns.conf" <<'EOF'
[main]
dns=default
rc-manager=file
EOF
    if [[ "${KAVRION_ENABLE_NETWORKMANAGER:-0}" == "1" ]]; then
        arch-chroot "$MNT" systemctl enable NetworkManager.service >/dev/null 2>&1 || true
    else
        arch-chroot "$MNT" systemctl mask NetworkManager.service \
            systemd-resolved.service systemd-networkd.service >/dev/null 2>&1 || true
    fi
    arch-chroot "$MNT" systemctl enable getty@tty1.service >/dev/null 2>&1 || true
    arch-chroot "$MNT" systemctl disable serial-getty@ttyS0.service >/dev/null 2>&1 || true
    arch-chroot "$MNT" systemctl --global enable pipewire pipewire-pulse wireplumber >/dev/null 2>&1 || true
    if [[ "$DESKTOP" == "kde" ]]; then
        arch-chroot "$MNT" systemctl disable plasmalogin.service >/dev/null 2>&1 || true
        arch-chroot "$MNT" systemctl enable sddm.service >/dev/null 2>&1 || true
    fi
    if [[ "$VIRT" == "yes" ]]; then
        arch-chroot "$MNT" systemctl enable libvirtd.socket virtlogd.socket >/dev/null 2>&1 || true
    fi
    network_persist_to_target "$MNT"
}

provision_system() {
    if arch-chroot "$MNT" test -x /usr/bin/x; then
        arch-chroot "$MNT" env X_PKG_BACKEND=xpm X_HW_AUTO=0 \
            X_ENABLE_NETWORKMANAGER="${KAVRION_ENABLE_NETWORKMANAGER:-0}" \
            /usr/bin/x setup || warn "system provisioning reported errors"
        arch-chroot "$MNT" runuser -u "$USER" -- env HOME="/home/$USER" \
            USER="$USER" LOGNAME="$USER" \
            X_PKG_BACKEND=xpm X_HW_AUTO=0 /usr/bin/x setup --user || \
            warn "user provisioning reported errors"
    else
        warn "kavrion-scripts is not installed; provisioning skipped"
    fi
}

install_boot() {
    arch-chroot "$MNT" bootctl --esp-path=/boot install >/dev/null 2>&1 || \
        warn "bootctl install reported errors; continuing with explicit files"
    local bootx64="$MNT/boot/EFI/BOOT/BOOTX64.EFI"
    if [[ ! -f "$bootx64" ]]; then
        mkdir -p "$(dirname "$bootx64")"
        local sb="$MNT/boot/EFI/systemd/systemd-bootx64.efi"
        [[ -f "$sb" ]] || sb="$MNT/usr/lib/systemd/boot/efi/systemd-bootx64.efi"
        [[ -f "$sb" ]] || die "systemd-boot binary not found"
        cp -f "$sb" "$bootx64"
    fi
    if arch-chroot "$MNT" test -x /usr/bin/x; then
        arch-chroot "$MNT" /usr/bin/x kernel sync --cmdline "$CMDLINE" || \
            die "x kernel sync failed"
    else
        die "x kernel sync unavailable (kavrion-scripts missing)"
    fi
    local kbi
    kbi="$(find "$MNT/boot/EFI/Linux" -maxdepth 1 -type f -name 'kavrion-*.efi' -print -quit 2>/dev/null || true)"
    [[ -n "$kbi" ]] || die "no Kavrion Boot Image was produced in $MNT/boot/EFI/Linux"
    ok "bootloader: systemd-boot + $(basename "$kbi")"
}

log "== Kavrion installer: disk=$DISK mode=$MODE profile=$PROFILE desktop=$DESKTOP"
prepare_disk
log "== disk ready: ESP=$EFI root=$ROOTP"
install_packages
log "== configuring the system"
configure_system
log "== provisioning Kavrion scripts"
provision_system
log "== installing systemd-boot and Kavrion Boot Image"
install_boot

unbind_pseudo
sync
umount -R "$MNT" 2>/dev/null || umount -Rl "$MNT" 2>/dev/null || true
trap - EXIT
log "installation complete. Reboot and remove the installation medium."
echo "KAVRION_INSTALL_DONE"
if [[ "${X_AUTO:-0}" == "1" ]] && \
   { [[ "${X_POWEROFF:-0}" == "1" ]] || grep -Eq '(^|[[:space:]])(kavrion\.poweroff=1|xfull\.poweroff=1)([[:space:]]|$)' /proc/cmdline; }; then
    sync
    poweroff -f
fi

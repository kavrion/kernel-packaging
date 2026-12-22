#!/usr/bin/env bash
# x:summary=Builds the Kavrion Boot Image (KBI) and systemd-boot entry
# x:args=[--cmdline TEXT] [--dry-run] [--stage]
# x:root=true
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$X_ROOT/install/helpers/xkernel.sh"

die() {
    printf 'x kernel sync: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'USAGE'
usage: x kernel sync [--cmdline TEXT] [--dry-run] [--stage]

Builds <ESP>/EFI/Linux/kavrion-<version>.efi as a Kavrion Boot Image (KBI):
the package kernel.efi plus a .kavrion.initrd section with initramfs.cpio,
appended by objcopy. The KBI is verified (PE, EFI subsystem and embedded
initramfs bytes) before it replaces the current image or the boot default.
Stages the initramfs fallback at <ESP>/EFI/BOOT/initramfs.cpio, writes
<ESP>/loader/entries/kavrion.conf and keeps a previous-KBI fallback entry.

  --cmdline TEXT    write this kernel command line to the boot entry
  --dry-run         print the plan and do not write anything
  --stage           build and verify into the offline stage directory
                    (<stage>/EFI/Linux/... + PENDING) instead of the ESP;
                    apply later from the live/installer with x kernel sync

Cmdline resolution: --cmdline, X_KERNEL_CMDLINE, /etc/kernel/cmdline, then
/proc/cmdline (with root= derived from / when missing). Kavrion does not use
ukify or systemd-stub; X_KERNEL_UKIFY / X_KERNEL_EFI_STUB are rejected.
USAGE
}

CMDLINE_OVERRIDE=""
DRY_RUN=0
STAGE=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --cmdline=*) CMDLINE_OVERRIDE="${1#*=}"; shift ;;
        --cmdline)
            [[ $# -ge 2 ]] || die "--cmdline needs a value"
            CMDLINE_OVERRIDE="$2"
            shift 2
            ;;
        --dry-run) DRY_RUN=1; shift ;;
        --stage) STAGE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option '$1' (see 'x kernel sync --help')" ;;
    esac
done

if [[ "$(id -u)" -ne 0 && "${X_KERNEL_SYNC_ALLOW_NONROOT:-0}" != "1" ]]; then
    die "root is required (or set X_KERNEL_SYNC_ALLOW_NONROOT=1 for a simulated tree)"
fi

if [[ -n "${X_KERNEL_UKIFY:-}" ]]; then
    die "X_KERNEL_UKIFY is not supported: Kavrion uses a KBI (.kavrion.initrd), not a systemd-stub UKI"
fi
if [[ -n "${X_KERNEL_EFI_STUB:-}" ]]; then
    die "X_KERNEL_EFI_STUB is not supported: Kavrion uses its own kernel.efi"
fi
if [[ -n "${X_KERNEL_UKI_BUILDER:-}" ]]; then
    die "X_KERNEL_UKI_BUILDER is not used: Kavrion always builds a KBI with objcopy"
fi

current="$(xkernel_kavrion_current_dir)" \
    || die "kavrion-kernel is not installed (no $(xkernel_kavrion_dir)/current or version tree)"
version="$(xkernel_kavrion_version "$current")"
pkgbase="$(xkernel_kavrion_pkgbase "$current")"
kernel="$current/kernel.efi"
initramfs="$current/initramfs.cpio"

[[ -s "$kernel" ]] || die "missing or empty $kernel (reinstall kavrion-kernel)"
[[ -s "$initramfs" ]] || die "missing or empty $initramfs (reinstall kavrion-kernel)"

objcopy="$(xkernel_objcopy)" || die \
    "objcopy not found; install binutils or set X_KERNEL_OBJCOPY"
command -v objdump >/dev/null 2>&1 || die \
    "objdump not found (binutils); it is required to lay out the KBI"
command -v cmp >/dev/null 2>&1 || die \
    "cmp not found; install diffutils (required to verify the KBI)"

if [[ "$STAGE" -eq 1 ]]; then
    esp="$(xkernel_stage_dir)"
    export X_KERNEL_KBI_DIR="$esp/EFI/Linux"
else
    esp="$(xkernel_esp_dir)"
    if [[ -z "${X_KERNEL_ESP_DIR:-}" && "${X_KERNEL_ESP_IS_DIR:-0}" != "1" ]]; then
        fstype="$(findmnt -no FSTYPE --target "$esp" 2>/dev/null || true)"
        if [[ "$fstype" != "vfat" ]]; then
            die "$esp is not a mounted FAT/ESP filesystem (found: ${fstype:-none}); the Kavrion kernel cannot mount vfat, so boot updates must run from the installer/live environment with the ESP mounted at $esp (or set X_KERNEL_ESP_DIR, or use --stage for offline staging)"
        fi
    fi
fi
kbi_dir="$(xkernel_kbi_dir)"
output="$kbi_dir/kavrion-${version}.efi"

# Keep the package `current` pointer coherent (create it when the package
# only installed the versioned directory; never clobber an explicit current).
if [[ -z "${X_KERNEL_KAVRION_CURRENT:-}" ]]; then
    xkernel_refresh_current >/dev/null 2>&1 || true
fi

sync_cmdline() {
    local raw file uuid
    if [[ -n "$CMDLINE_OVERRIDE" ]]; then
        printf '%s\n' "$CMDLINE_OVERRIDE"
        return 0
    fi
    if [[ -n "${X_KERNEL_CMDLINE:-}" ]]; then
        printf '%s\n' "$X_KERNEL_CMDLINE"
        return 0
    fi
    file="${X_KERNEL_CMDLINE_FILE:-/etc/kernel/cmdline}"
    if [[ -f "$file" && -r "$file" ]]; then
        head -1 "$file" | tr -d '\r\n'
        printf '\n'
        return 0
    fi
    raw="$(tr -d '\n' < /proc/cmdline 2>/dev/null || true)"
    raw="$(printf '%s' "$raw" | sed -E 's/[[:space:]]*(BOOT_IMAGE|initrd|rootflags)=[^[:space:]]*//g; s/[[:space:]]+/ /g; s/^ //; s/ $//')"
    if [[ "$raw" != *root=* ]]; then
        uuid="$(findmnt -n -o UUID / 2>/dev/null | head -1 || true)"
        if [[ -n "$uuid" ]]; then
            raw="root=UUID=$uuid rw"
        else
            return 1
        fi
    fi
    [[ " $raw " == *" rw "* ]] || raw="${raw:+$raw }rw"
    printf '%s\n' "$raw"
}

if ! cmdline="$(sync_cmdline)"; then
    die "cannot derive a kernel cmdline; pass --cmdline, set X_KERNEL_CMDLINE or write /etc/kernel/cmdline"
fi
[[ -n "${cmdline// /}" ]] || die "empty kernel cmdline"

input_hash() {
    {
        sha256sum "$kernel" "$initramfs"
        printf 'version=%s\n' "$version"
        printf 'objcopy=%s\n' "$objcopy"
    } | sha256sum | cut -d' ' -f1
}
stamp="$output.src"
hash="$(input_hash)"

printf 'x kernel sync: %s %s (KBI)\n' "$pkgbase" "$version"
printf '  source:  %s\n' "$current"
printf '  objcopy: %s\n' "$objcopy"
printf '  output:  %s\n' "$output"
if [[ "$STAGE" -eq 1 ]]; then
    printf '  stage:   %s (offline staged boot update)\n' "$esp"
else
    printf '  stage:   %s/EFI/BOOT/initramfs.cpio\n' "$esp"
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ -f "$output" && -f "$stamp" && "$(cat "$stamp" 2>/dev/null)" == "$hash" ]]; then
        printf '  KBI is up to date (dry-run)\n'
    else
        printf '  would build the KBI (dry-run)\n'
    fi
    exit 0
fi

preflight_writable() {
    local dir probe
    for dir in "$kbi_dir" "$esp/EFI/BOOT" "$esp/loader/entries" "$esp/loader"; do
        mkdir -p "$dir" || die "cannot create $dir (ESP/KBI not writable)"
        probe="$dir/.kavrion-write-test.$$"
        if ! ( : > "$probe" ) 2>/dev/null; then
            die "$dir is not writable; refusing to update the boot configuration"
        fi
        rm -f "$probe" || die "cannot remove write probe in $dir"
    done
}
preflight_writable

normalize_pe() {
    local file="$1" pe_off magic checksum_off
    pe_off="$(od -An -t u4 -j 60 -N4 "$file" 2>/dev/null | tr -d '[:space:]')"
    [[ "$pe_off" =~ ^[0-9]+$ ]] || return 1
    magic="$(od -An -t u2 -j $((pe_off + 24)) -N2 "$file" 2>/dev/null | tr -d '[:space:]')"
    case "$magic" in
        523) checksum_off=$((pe_off + 24 + 64)) ;;
        267) checksum_off=$((pe_off + 24 + 68)) ;;
        *) return 1 ;;
    esac
    printf '\0\0\0\0' | dd of="$file" bs=1 seek=$((pe_off + 8)) conv=notrunc status=none || return 1
    printf '\0\0\0\0' | dd of="$file" bs=1 seek="$checksum_off" conv=notrunc status=none || return 1
    return 0
}

build_kbi() {
    local out="$1" align_hex last size_hex vma_hex align offset
    align_hex="$(LC_ALL=C objdump -p "$kernel" | awk '$1 == "SectionAlignment" {print $2}')"
    last="$(LC_ALL=C objdump -h "$kernel" | awk 'NF==7 {size=$3; vma=$4} END {print size, vma}')"
    [[ -z "$align_hex" || -z "$last" ]] && return 1
    read -r size_hex vma_hex <<< "$last"
    align=$((0x$align_hex))
    offset=$((0x$size_hex + 0x$vma_hex))
    offset=$(( (offset + align - 1) / align * align ))

    "$objcopy" \
        --add-section ".kavrion.initrd=$initramfs" \
        --set-section-flags ".kavrion.initrd=alloc,load,readonly,data" \
        --change-section-vma ".kavrion.initrd=$(printf '0x%x' "$offset")" \
        "$kernel" "$out" || return 1

    local headers
    headers="$(LC_ALL=C objdump -h "$out")"
    grep -q '[.]kavrion' <<< "$headers" || return 1
    headers="$(LC_ALL=C objdump -p "$out")"
    grep -q 'Subsystem[[:space:]]*0000000a' <<< "$headers" || return 1
    normalize_pe "$out"
}

verify_kbi() {
    local file="$1" dump headers
    [[ -s "$file" ]] || return 1
    [[ "$(head -c 2 "$file" 2>/dev/null || true)" == "MZ" ]] || return 1
    headers="$(LC_ALL=C objdump -h "$file" 2>/dev/null)" || return 1
    grep -q '[.]kavrion' <<< "$headers" || return 1
    headers="$(LC_ALL=C objdump -p "$file" 2>/dev/null)" || return 1
    grep -q 'Subsystem[[:space:]]*0000000a' <<< "$headers" || return 1
    dump="$(mktemp)"
    if ! "$objcopy" --dump-section ".kavrion=$dump" "$file" >/dev/null 2>&1; then
        rm -f "$dump"
        return 1
    fi
    if ! cmp -s "$initramfs" "$dump"; then
        rm -f "$dump"
        return 1
    fi
    rm -f "$dump"
    return 0
}

stage_initramfs() {
    local dest="$esp/EFI/BOOT/initramfs.cpio" tmp
    if [[ -f "$dest" ]] && cmp -s "$initramfs" "$dest"; then
        printf 'x kernel sync: staged initramfs is up to date: %s\n' "$dest"
        return 0
    fi
    tmp="$dest.tmp.$$"
    cp -f "$initramfs" "$tmp" || return 1
    chmod 0644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$dest" || return 1
    printf 'x kernel sync: staged initramfs: %s\n' "$dest"
}

previous_kbi() {
    local candidate best="" best_time=0 mtime
    for candidate in "$kbi_dir"/kavrion-*.efi; do
        [[ -f "$candidate" ]] || continue
        [[ "$candidate" == "$output" ]] && continue
        xkernel_kbi_valid "$candidate" || continue
        mtime="$(stat -c %Y "$candidate" 2>/dev/null || echo 0)"
        if (( mtime >= best_time )); then
            best_time=$mtime
            best="$candidate"
        fi
    done
    [[ -n "$best" ]] || return 1
    printf '%s\n' "$best"
}

atomic_write() { # dest content-file
    local dest="$1" src="$2" tmp
    tmp="$dest.tmp.$$"
    cp -f "$src" "$tmp" || return 1
    mv -f "$tmp" "$dest" || { rm -f "$tmp"; return 1; }
}

mkdir -p "$kbi_dir" || die "cannot create $kbi_dir"
if [[ -f "$output" && -f "$stamp" && "$(cat "$stamp" 2>/dev/null)" == "$hash" ]]; then
    printf 'x kernel sync: KBI is up to date\n'
else
    tmp="$output.tmp.$$"
    rm -f "$tmp"
    if ! build_kbi "$tmp"; then
        rm -f "$tmp"
        die "KBI build failed; the previous KBI was left intact"
    fi
    if ! verify_kbi "$tmp"; then
        rm -f "$tmp"
        die "KBI verification failed (PE/subsystem/.kavrion content); the previous KBI was left intact"
    fi
    chmod 0644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$output" || { rm -f "$tmp"; die "cannot install the verified KBI at $output"; }
    printf '%s\n' "$hash" > "$stamp.tmp"
    mv -f "$stamp.tmp" "$stamp"
    printf 'x kernel sync: KBI built and verified: %s\n' "$output"
fi

stage_initramfs || die "cannot stage $initramfs at $esp/EFI/BOOT/initramfs.cpio"

write_boot_entry() {
    local entries="$esp/loader/entries"
    local entry="$entries/kavrion.conf"
    local previous previous_entry fallback="$entries/kavrion-previous.conf"
    local want_contents tmp loader_conf
    want_contents="$(printf 'title   X (Kavrion %s)\nefi     /EFI/Linux/%s\noptions %s' \
        "$version" "${output##*/}" "$cmdline")"
    if [[ -f "$entry" && ! -f "$entries/kavrion.conf.bak" ]]; then
        cp -f "$entry" "$entries/kavrion.conf.bak" || return 1
    fi
    tmp="$(mktemp "$entries/.kavrion-entry.XXXXXX")"
    printf '%s\n' "$want_contents" > "$tmp"
    if [[ -f "$entry" ]] && [[ "$(cat "$entry")" == "$want_contents" ]]; then
        rm -f "$tmp"
        printf 'x kernel sync: boot entry is up to date: %s\n' "$entry"
    else
        if [[ -f "$entry" ]]; then
            cp -f "$entry" "$entries/kavrion.conf.bak" || { rm -f "$tmp"; return 1; }
        fi
        mv -f "$tmp" "$entry" || { rm -f "$tmp"; return 1; }
        printf 'x kernel sync: boot entry written: %s\n' "$entry"
    fi
    grep -q '^efi[[:space:]]' "$entry" || return 1

    if previous="$(previous_kbi)"; then
        previous_entry="$(basename "$previous")"
        tmp="$(mktemp "$entries/.kavrion-fallback.XXXXXX")"
        printf 'title   X (Kavrion previous %s)\nefi     /EFI/Linux/%s\noptions %s\n' \
            "${previous_entry#kavrion-}" "${previous_entry}" "$cmdline" > "$tmp"
        mv -f "$tmp" "$fallback" || { rm -f "$tmp"; return 1; }
        printf 'x kernel sync: fallback boot entry: %s\n' "$fallback"
    elif [[ -f "$fallback" ]]; then
        local fb_efi
        fb_efi="$(xkernel_entry_efi "$fallback")"
        if [[ "$fb_efi" == "/EFI/Linux/${output##*/}" ]]; then
            rm -f "$fallback"
        fi
    fi

    loader_conf="$esp/loader/loader.conf"
    if [[ ! -f "$loader_conf" ]]; then
        printf 'default kavrion.conf\ntimeout 0\nconsole-mode max\n' > "$loader_conf"
        printf 'x kernel sync: loader.conf written: %s\n' "$loader_conf"
    elif ! grep -Eq '^default[[:space:]]+kavrion\.conf$' "$loader_conf" || \
         ! grep -Eq '^timeout[[:space:]]+0$' "$loader_conf"; then
        cp -f "$loader_conf" "$esp/loader/loader.conf.bak" || true
        {
            printf 'default kavrion.conf\n'
            printf 'timeout 0\n'
            grep -vE '^(default|timeout)([[:space:]]|$)' "$loader_conf" || true
        } > "$loader_conf.tmp"
        mv -f "$loader_conf.tmp" "$loader_conf"
        printf 'x kernel sync: loader.conf normalized (default kavrion.conf, timeout 0): %s\n' "$loader_conf"
    fi
    grep -Eq '^default[[:space:]]+kavrion\.conf$' "$loader_conf" || return 1
    return 0
}

write_boot_entry || die "could not write the systemd-boot configuration on $esp"

if [[ "$STAGE" -eq 1 ]]; then
    pending="$(xkernel_stage_pending_file)"
    mkdir -p "$(dirname "$pending")"
    {
        printf 'version=%s\n' "$version"
        printf 'kbi=%s\n' "${output##*/}"
        printf 'cmdline=%s\n' "$cmdline"
        printf 'staged_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } > "$pending.tmp"
    mv -f "$pending.tmp" "$pending"
    printf 'x kernel sync: staged offline boot update at %s (PENDING); apply from the live/installer with the target ESP mounted and run x kernel sync\n' "$esp"
else
    rm -f "$(xkernel_stage_pending_file)" 2>/dev/null || true
    printf 'x kernel sync: done; compatibility kernels were not modified\n'
fi

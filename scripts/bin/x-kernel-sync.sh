#!/usr/bin/env bash
# x:summary=Builds the Kavrion Boot Image (KBI) and systemd-boot entry
# x:args=[--cmdline TEXT] [--dry-run]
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
usage: x kernel sync [--cmdline TEXT] [--dry-run]

Builds <ESP>/EFI/Linux/kavrion-<version>.efi as a Kavrion Boot Image (KBI):
the package kernel.efi plus a .kavrion.initrd section with initramfs.cpio,
appended by objcopy. Stages the initramfs fallback at
<ESP>/EFI/BOOT/initramfs.cpio and writes <ESP>/loader/entries/kavrion.conf
for systemd-boot.

  --cmdline TEXT    write this kernel command line to the boot entry
  --dry-run         print the plan and do not write anything

Cmdline resolution: --cmdline, X_KERNEL_CMDLINE, /etc/kernel/cmdline, then
/proc/cmdline (with root= derived from / when missing). Kavrion does not use
ukify or systemd-stub; X_KERNEL_UKIFY / X_KERNEL_EFI_STUB are rejected.
USAGE
}

CMDLINE_OVERRIDE=""
DRY_RUN=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --cmdline=*) CMDLINE_OVERRIDE="${1#*=}"; shift ;;
        --cmdline)
            [[ $# -ge 2 ]] || die "--cmdline needs a value"
            CMDLINE_OVERRIDE="$2"
            shift 2
            ;;
        --dry-run) DRY_RUN=1; shift ;;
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

esp="$(xkernel_esp_dir)"
if [[ -z "${X_KERNEL_ESP_DIR:-}" && "${X_KERNEL_ESP_IS_DIR:-0}" != "1" ]]; then
    fstype="$(findmnt -no FSTYPE --target "$esp" 2>/dev/null || true)"
    if [[ "$fstype" != "vfat" ]]; then
        die "$esp is not a mounted FAT/ESP filesystem (found: ${fstype:-none}); the Kavrion kernel cannot mount vfat, so boot updates must run from the installer/live environment with the ESP mounted at $esp (or set X_KERNEL_ESP_DIR)"
    fi
fi
kbi_dir="$(xkernel_kbi_dir)"
output="$kbi_dir/kavrion-${version}.efi"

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
printf '  stage:   %s/EFI/BOOT/initramfs.cpio\n' "$esp"

if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ -f "$output" && -f "$stamp" && "$(cat "$stamp" 2>/dev/null)" == "$hash" ]]; then
        printf '  KBI is up to date (dry-run)\n'
    else
        printf '  would build the KBI (dry-run)\n'
    fi
    exit 0
fi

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

stage_initramfs() {
    local dest="$esp/EFI/BOOT/initramfs.cpio" tmp
    mkdir -p "$(dirname "$dest")" || return 1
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

mkdir -p "$kbi_dir"
if [[ -f "$output" && -f "$stamp" && "$(cat "$stamp" 2>/dev/null)" == "$hash" ]]; then
    printf 'x kernel sync: KBI is up to date\n'
else
    tmp="$output.tmp.$$"
    rm -f "$tmp"
    if ! build_kbi "$tmp"; then
        rm -f "$tmp"
        die "KBI build failed; the previous KBI was left intact"
    fi
    [[ -s "$tmp" ]] || { rm -f "$tmp"; die "KBI build produced an empty image"; }
    chmod 0644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$output"
    printf '%s\n' "$hash" > "$stamp.tmp"
    mv -f "$stamp.tmp" "$stamp"
    printf 'x kernel sync: KBI built: %s\n' "$output"
fi

stage_initramfs || die "cannot stage $initramfs at $esp/EFI/BOOT/initramfs.cpio"

write_boot_entry() {
    local entries="$esp/loader/entries" entry contents loader_conf
    mkdir -p "$entries"
    entry="$entries/kavrion.conf"
    contents="$(printf 'title   Kavrion Linux (%s)\nefi     /EFI/Linux/%s\noptions %s\n' \
        "$version" "${output##*/}" "$cmdline")"
    if [[ -f "$entry" ]] && [[ "$(cat "$entry")" == "$contents" ]]; then
        printf 'x kernel sync: boot entry is up to date: %s\n' "$entry"
    else
        printf '%s\n' "$contents" > "$entry.tmp"
        mv -f "$entry.tmp" "$entry"
        printf 'x kernel sync: boot entry written: %s\n' "$entry"
    fi
    loader_conf="$esp/loader/loader.conf"
    if [[ ! -f "$loader_conf" ]]; then
        printf 'default kavrion.conf\ntimeout 0\nconsole-mode max\n' > "$loader_conf"
        printf 'x kernel sync: loader.conf written: %s\n' "$loader_conf"
    elif ! grep -Eq '^default[[:space:]]+kavrion\.conf$' "$loader_conf" || \
         ! grep -Eq '^timeout[[:space:]]+0$' "$loader_conf"; then
        {
            printf 'default kavrion.conf\n'
            printf 'timeout 0\n'
            grep -vE '^(default|timeout)([[:space:]]|$)' "$loader_conf" || true
        } > "$loader_conf.tmp"
        mv -f "$loader_conf.tmp" "$loader_conf"
        printf 'x kernel sync: loader.conf normalized (default kavrion.conf, timeout 0): %s\n' "$loader_conf"
    fi
}

write_boot_entry
printf 'x kernel sync: done; Arch kernels were not modified\n'

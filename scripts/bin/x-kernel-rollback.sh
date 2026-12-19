#!/usr/bin/env bash
# x:summary=Rolls back the default Kavrion boot image to a previous version
# x:args=[--to VERSION] [--list]
# x:root=true
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$X_ROOT/install/helpers/xkernel.sh"

die() {
    printf 'x kernel rollback: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'USAGE'
usage: x kernel rollback [--to VERSION] [--list]

Switches the boot default (loader/entries/kavrion.conf), the kernel `current`
pointer and the staged boot entry back to a previously installed Kavrion
kernel version. The target KBI is verified before the default changes; the
previous entry is kept as kavrion.conf.bak and as the fallback entry.

  --to VERSION   roll back to this installed version (default: previous one)
  --list         list installed versions and KBI availability
USAGE
}

TARGET_VERSION=""
LIST=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --to=*) TARGET_VERSION="${1#*=}"; shift ;;
        --to)
            [[ $# -ge 2 ]] || die "--to needs a version"
            TARGET_VERSION="$2"
            shift 2
            ;;
        --list) LIST=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option '$1' (see 'x kernel rollback --help')" ;;
    esac
done

if [[ "$(id -u)" -ne 0 && "${X_KERNEL_SYNC_ALLOW_NONROOT:-0}" != "1" ]]; then
    die "root is required (or set X_KERNEL_SYNC_ALLOW_NONROOT=1 for a simulated tree)"
fi

if [[ "$LIST" -eq 1 ]]; then
    current="$(xkernel_kavrion_current_dir 2>/dev/null || true)"
    while IFS= read -r dir; do
        [[ -n "$dir" ]] || continue
        ver="$(xkernel_kavrion_version "$dir")"
        kbi="$(xkernel_kbi_path "$ver")"
        state="missing"
        xkernel_kbi_valid "$kbi" && state="valid"
        printf '%s\t%s%s\n' "$ver" "$state" \
            "$([[ -n "$current" && "$(basename "$current")" == "$(basename "$dir")" ]] && printf ' (current)')"
    done < <(xkernel_versions)
    exit 0
fi

current="$(xkernel_kavrion_current_dir)" || die "kavrion-kernel is not installed"
current_version="$(xkernel_kavrion_version "$current")"

choose_previous_dir() {
    local dir ver lower="" any="" seen_current=0
    while IFS= read -r dir; do
        [[ -n "$dir" ]] || continue
        ver="$(xkernel_kavrion_version "$dir")"
        if [[ "$ver" == "$current_version" ]]; then
            seen_current=1
            continue
        fi
        any="$dir"
        if (( ! seen_current )); then
            lower="$dir"
        fi
    done < <(xkernel_versions)
    if [[ -n "$lower" ]]; then
        printf '%s\n' "$lower"
    elif [[ -n "$any" ]]; then
        printf '%s\n' "$any"
    else
        return 1
    fi
}

if [[ -n "$TARGET_VERSION" ]]; then
    target_dir=""
    while IFS= read -r dir; do
        [[ -n "$dir" ]] || continue
        if [[ "$(xkernel_kavrion_version "$dir")" == "$TARGET_VERSION" ]]; then
            target_dir="$dir"
            break
        fi
    done < <(xkernel_versions)
    [[ -n "$target_dir" ]] || die "version '$TARGET_VERSION' is not installed"
else
    target_dir="$(choose_previous_dir)" || die "no previous Kavrion kernel version is installed"
fi
target_version="$(xkernel_kavrion_version "$target_dir")"
[[ "$target_version" != "$current_version" ]] || die "version '$target_version' is already current"

esp="$(xkernel_esp_dir)"
if [[ -z "${X_KERNEL_ESP_DIR:-}" && "${X_KERNEL_ESP_IS_DIR:-0}" != "1" ]]; then
    fstype="$(findmnt -no FSTYPE --target "$esp" 2>/dev/null || true)"
    [[ "$fstype" == "vfat" ]] || die "$esp is not a mounted FAT/ESP (found: ${fstype:-none})"
fi
kbi="$(xkernel_kbi_path "$target_version")"
if ! xkernel_kbi_valid "$kbi"; then
    log_msg="target KBI for $target_version is missing or invalid; building it from $target_dir"
    printf 'x kernel rollback: %s\n' "$log_msg"
    if ! X_KERNEL_KAVRION_CURRENT="$target_dir" bash "$X_ROOT/bin/x-kernel-sync.sh"; then
        die "could not build/verify the KBI for $target_version; current default unchanged"
    fi
    xkernel_kbi_valid "$kbi" || die "target KBI still invalid after sync; current default unchanged"
fi

# Verify before switching anything.
xkernel_kbi_valid "$kbi" || die "target KBI verification failed: $kbi"

entries="$esp/loader/entries"
entry="$entries/kavrion.conf"
current_kbi="$(xkernel_kbi_path "$current_version")"
mkdir -p "$entries"
cmdline=""
if [[ -f "$entry" ]]; then
    cmdline="$(xkernel_entry_options "$entry")"
    cp -f "$entry" "$entry.bak" || die "cannot back up $entry"
fi
if [[ -z "$cmdline" ]]; then
    if [[ -f /etc/kernel/cmdline ]]; then
        cmdline="$(head -1 /etc/kernel/cmdline)"
    else
        root_uuid="$(findmnt -n -o UUID / 2>/dev/null | head -1 || true)"
        [[ -n "$root_uuid" ]] || die "cannot determine kernel cmdline (write /etc/kernel/cmdline)"
        cmdline="root=UUID=$root_uuid rw"
    fi
fi

# Switch the kernel package `current` pointer atomically.
root="$(xkernel_kavrion_dir)"
cur_link="${X_KERNEL_KAVRION_CURRENT:-$root/current}"
tmp_link="$root/.current.rollback.$$"
ln -sfn "$(basename "$target_dir")" "$tmp_link" || die "cannot create current symlink"
if [[ "$cur_link" == "$root/current" ]]; then
    mv -Tf "$tmp_link" "$root/current" || { rm -f "$tmp_link"; die "cannot update $root/current"; }
else
    rm -f "$tmp_link"
fi

tmp_entry="$(mktemp "$entries/.kavrion-rollback.XXXXXX")"
printf 'title   Kavrion Linux (%s)\nefi     /EFI/Linux/%s\noptions %s\n' \
    "$target_version" "${kbi##*/}" "$cmdline" > "$tmp_entry"
mv -f "$tmp_entry" "$entry" || { rm -f "$tmp_entry"; die "cannot write $entry"; }

if xkernel_kbi_valid "$current_kbi"; then
    tmp_fb="$(mktemp "$entries/.kavrion-fallback.XXXXXX")"
    printf 'title   Kavrion Linux (previous %s)\nefi     /EFI/Linux/%s\noptions %s\n' \
        "$current_version" "${current_kbi##*/}" "$cmdline" > "$tmp_fb"
    mv -f "$tmp_fb" "$entries/kavrion-previous.conf" || rm -f "$tmp_fb"
fi

loader_conf="$esp/loader/loader.conf"
if [[ -f "$loader_conf" ]]; then
    cp -f "$loader_conf" "$esp/loader/loader.conf.bak" || true
fi
{
    printf 'default kavrion.conf\n'
    printf 'timeout 0\n'
    [[ -f "$loader_conf" ]] && grep -vE '^(default|timeout)([[:space:]]|$)' "$loader_conf" || true
} > "$loader_conf.tmp"
mv -f "$loader_conf.tmp" "$loader_conf" || die "cannot write $loader_conf"
printf 'x kernel rollback: default switched to %s (%s); previous %s kept as kavrion-previous.conf\n' \
    "$target_version" "$kbi" "$current_version"

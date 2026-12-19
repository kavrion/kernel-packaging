#!/usr/bin/env bash
# Kernel helpers for the Kavrion x CLI (KBI build, inspection, listing,
# staging and rollback). Overridable for tests:
#   X_KERNEL_KAVRION_DIR, X_KERNEL_KAVRION_CURRENT, X_KERNEL_ESP_DIR,
#   X_KERNEL_KBI_DIR, X_KERNEL_OBJCOPY, X_KERNEL_STAGE_DIR

xkernel_kavrion_dir() { printf '%s\n' "${X_KERNEL_KAVRION_DIR:-/usr/lib/kavrion/kernel}"; }

# Echoes the version directory selected by `current`, a plain-file pointer, or
# the single installed `<version>-kavrion` tree when the symlink is missing.
xkernel_kavrion_current_dir() {
    local root cur version candidate count
    root="$(xkernel_kavrion_dir)"
    cur="${X_KERNEL_KAVRION_CURRENT:-$root/current}"
    if [[ -d "$cur" ]]; then
        printf '%s\n' "$cur"
        return 0
    fi
    if [[ -L "$cur" ]]; then
        cur="$(readlink -f "$cur" 2>/dev/null || true)"
        if [[ -n "$cur" && -d "$cur" ]]; then
            printf '%s\n' "$cur"
            return 0
        fi
    fi
    if [[ -f "$cur" ]]; then
        version="$(head -1 "$cur" 2>/dev/null || true)"
        if [[ -n "$version" && -d "$root/$version" ]]; then
            printf '%s\n' "$root/$version"
            return 0
        fi
    fi
    count=0
    candidate=""
    local dir
    for dir in "$root"/*-kavrion; do
        [[ -d "$dir" ]] || continue
        if [[ -f "$dir/kernel.efi" && -f "$dir/initramfs.cpio" ]]; then
            candidate="$dir"
            count=$((count + 1))
        fi
    done
    if (( count == 1 )); then
        printf '%s\n' "$candidate"
        return 0
    fi
    return 1
}

xkernel_versions() {
    local root dir
    root="$(xkernel_kavrion_dir)"
    [[ -d "$root" ]] || return 0
    for dir in "$root"/*-kavrion; do
        [[ -d "$dir" && -f "$dir/kernel.efi" && -f "$dir/initramfs.cpio" ]] || continue
        printf '%s\n' "$dir"
    done | sort -V
}

xkernel_newest_dir() {
    local newest=""
    while IFS= read -r line; do
        [[ -n "$line" ]] && newest="$line"
    done < <(xkernel_versions)
    [[ -n "$newest" ]] || return 1
    printf '%s\n' "$newest"
}

# Ensure `<root>/current` resolves to a valid version directory.
# With force=1 it is re-pointed at the newest installed version directory.
xkernel_refresh_current() {
    local force="${1:-0}" root cur target tmp base status
    root="$(xkernel_kavrion_dir)"
    cur="${X_KERNEL_KAVRION_CURRENT:-$root/current}"
    if [[ "$force" != "1" ]]; then
        if [[ -d "$cur" ]]; then
            return 0
        fi
        if [[ -L "$cur" ]]; then
            status="$(readlink -f "$cur" 2>/dev/null || true)"
            [[ -n "$status" && -d "$status" ]] && return 0
        fi
        if [[ -f "$cur" ]]; then
            base="$(head -1 "$cur" 2>/dev/null || true)"
            [[ -n "$base" && -d "$root/$base" ]] && return 0
        fi
    fi
    target="$(xkernel_newest_dir)" || return 1
    base="$(basename "$target")"
    [[ -w "$root" ]] || return 1
    tmp="$root/.current.tmp.$$"
    ln -sfn "$base" "$tmp" || return 1
    mv -Tf "$tmp" "$cur" || { rm -f "$tmp"; return 1; }
    printf '%s\n' "$target"
}

xkernel_kavrion_version() {
    local dir="$1" version
    version="$(cat "$dir/version" 2>/dev/null || true)"
    if [[ -z "$version" ]]; then
        version="$(basename "$dir")"
        version="${version%-kavrion}"
    fi
    printf '%s\n' "$version"
}

xkernel_kavrion_pkgbase() {
    local dir="$1"
    cat "$dir/pkgbase" 2>/dev/null || printf 'kavrion-kernel\n'
}

xkernel_kavrion_installed() {
    local dir
    dir="$(xkernel_kavrion_current_dir)" || return 1
    [[ -f "$dir/kernel.efi" && -f "$dir/initramfs.cpio" ]]
}

xkernel_esp_dir() { printf '%s\n' "${X_KERNEL_ESP_DIR:-/boot}"; }

xkernel_kbi_dir() {
    printf '%s\n' "${X_KERNEL_KBI_DIR:-$(xkernel_esp_dir)/EFI/Linux}"
}

xkernel_kbi_path() { # version
    printf '%s/kavrion-%s.efi\n' "$(xkernel_kbi_dir)" "$1"
}

xkernel_stage_dir() {
    printf '%s\n' "${X_KERNEL_STAGE_DIR:-/var/lib/kavrion/boot-stage}"
}

xkernel_stage_pending_file() {
    printf '%s/PENDING\n' "$(xkernel_stage_dir)"
}

xkernel_kbi_valid() { # file
    local file="$1" headers
    [[ -s "$file" ]] || return 1
    [[ "$(head -c 2 "$file" 2>/dev/null || true)" == "MZ" ]] || return 1
    command -v objdump >/dev/null 2>&1 || return 0
    headers="$(LC_ALL=C objdump -h "$file" 2>/dev/null)" || return 1
    grep -q '[.]kavrion' <<< "$headers" || return 1
    headers="$(LC_ALL=C objdump -p "$file" 2>/dev/null)" || return 1
    grep -q 'Subsystem[[:space:]]*0000000a' <<< "$headers"
}

xkernel_entry_efi() { # entry file
    awk '$1 == "efi" { print $2; exit }' "$1" 2>/dev/null || true
}

xkernel_entry_options() { # entry file
    sed -n 's/^options[[:space:]]*//p' "$1" 2>/dev/null | head -1
}

xkernel_loader_default() { # esp dir
    sed -n 's/^default[[:space:]]*//p' "$1/loader/loader.conf" 2>/dev/null | head -1
}

xkernel_objcopy() {
    local candidate
    if [[ -n "${X_KERNEL_OBJCOPY:-}" ]]; then
        candidate="$X_KERNEL_OBJCOPY"
        [[ -x "$candidate" ]] || return 1
        printf '%s\n' "$candidate"
        return 0
    fi
    candidate="$(command -v objcopy 2>/dev/null || true)"
    [[ -n "$candidate" ]] || return 1
    printf '%s\n' "$candidate"
}

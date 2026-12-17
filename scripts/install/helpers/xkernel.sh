#!/usr/bin/env bash
# Kernel helpers for the Kavrion x CLI (KBI build, inspection, listing).
# Overridable for tests:
#   X_KERNEL_KAVRION_DIR, X_KERNEL_KAVRION_CURRENT, X_KERNEL_ESP_DIR,
#   X_KERNEL_KBI_DIR, X_KERNEL_OBJCOPY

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

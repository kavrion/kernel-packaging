#!/usr/bin/env bash
# Build the Kavrion packages with xpkg and assemble the local Kavrion repo.
#
# Usage: tools/build-packages.sh [OUT_DIR]
# Default OUT_DIR: <workspace>/cache/kavrion-repo
#
# Inputs:
#   KAVRION_WORKSPACE   workspace root (default: two levels above this repo)
#   XPKG_BIN / XPM_BIN  prebuilt binaries (built from repos/ if missing)
#   KAVRION_SKIP_BUILD  set to 1 to reuse existing kernel/initramfs/tools
#
# Output layout:
#   OUT_DIR/packages/*.xp
#   OUT_DIR/repo/kavrion.db
#   OUT_DIR/repo/kavrion.files
#   OUT_DIR/repo/*.xp
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
workspace="${KAVRION_WORKSPACE:-$(cd -- "$here/../.." && pwd)}"
out="${1:-$workspace/cache/kavrion-repo}"
if [[ "$out" != /* ]]; then out="$(pwd)/$out"; fi

if [[ ! -f "$workspace/Cargo.toml" || ! -d "$workspace/repos/kernel" ]]; then
    echo "build-packages: no Kavrion workspace at $workspace (set KAVRION_WORKSPACE)" >&2
    exit 1
fi
if [[ -f "$workspace/scripts/env.sh" ]]; then
    # shellcheck disable=SC1091
    source "$workspace/scripts/env.sh"
fi

build_dir="$out/build"
packages_dir="$out/packages"
repo_dir="$out/repo"
mkdir -p "$build_dir" "$packages_dir" "$repo_dir"

xpkg_config="$build_dir/xpkg.conf"
cat > "$xpkg_config" <<EOF
[options]
builddir = "$build_dir/xpkg-build"
outdir = "$packages_dir"
sign = false
sign_key = ""
strip_binaries = false
compress = "zstd"
compress_level = 3
source_cache = "$build_dir/source-cache"

[environment]
makeflags = "-j$(nproc 2>/dev/null || echo 2)"
cflags = ""
cxxflags = ""
ldflags = ""

[lint]
enabled = true
strict = false
EOF

find_xpkg() {
    if [[ -n "${XPKG_BIN:-}" && -x "${XPKG_BIN}" ]]; then
        printf '%s\n' "$XPKG_BIN"; return 0
    fi
    local candidate
    for candidate in \
        "$workspace/repos/xpkg/target/release/xpkg" \
        "$workspace/repos/xpkg/target/debug/xpkg"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"; return 0
        fi
    done
    if [[ -x "$workspace/scripts/repo-cargo.sh" && -d "$workspace/repos/xpkg" ]]; then
        "$workspace/scripts/repo-cargo.sh" xpkg build --release --offline >/dev/null
        candidate="$workspace/repos/xpkg/target/release/xpkg"
        [[ -x "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
    fi
    return 1
}

find_xpm() {
    if [[ -n "${XPM_BIN:-}" && -x "${XPM_BIN}" ]]; then
        printf '%s\n' "$XPM_BIN"; return 0
    fi
    local candidate
    for candidate in \
        "$workspace/repos/xpm/target/release/xpm" \
        "$workspace/repos/xpm/target/debug/xpm"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"; return 0
        fi
    done
    if [[ -x "$workspace/scripts/repo-cargo.sh" && -d "$workspace/repos/xpm" ]]; then
        "$workspace/scripts/repo-cargo.sh" xpm build --release --offline >/dev/null
        candidate="$workspace/repos/xpm/target/release/xpm"
        [[ -x "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
    fi
    return 1
}

xpkg_bin="$(find_xpkg)" || { echo "build-packages: xpkg binary not found" >&2; exit 1; }
xpm_bin="$(find_xpm)" || { echo "build-packages: xpm binary not found" >&2; exit 1; }

# 1. Kernel UEFI artifact and official initramfs.
if [[ "${KAVRION_SKIP_BUILD:-0}" != "1" ]]; then
    ( cd "$workspace" && cargo xtask uefi --release --offline )
fi
kernel_efi="${KAVRION_KERNEL_EFI:-$workspace/target/x86_64-unknown-uefi/release/kernel-uefi.efi}"
[[ -f "$kernel_efi" ]] || { echo "build-packages: missing $kernel_efi" >&2; exit 1; }

initrd_build="$build_dir/initramfs"
if [[ "${KAVRION_SKIP_BUILD:-0}" != "1" || ! -f "$initrd_build/initramfs.cpio" ]]; then
    bash "$here/initramfs/build.sh" "$initrd_build"
fi
pkgver="$(sed -n 's/^pkgver=//p' "$here/PKGBUILD" | head -1)"
pkgrel="$(sed -n 's/^pkgrel=//p' "$here/PKGBUILD" | head -1)"
[[ -n "$pkgver" && -n "$pkgrel" ]] || { echo "build-packages: invalid PKGBUILD version" >&2; exit 1; }

artifacts="$build_dir/artifacts"
rm -rf "$artifacts"
mkdir -p "$artifacts"
cp "$kernel_efi" "$artifacts/kernel.efi"
cp "$initrd_build/initramfs.cpio" "$artifacts/initramfs.cpio"
printf '%s\n' "$pkgver" > "$artifacts/version"
printf '1\n' > "$artifacts/abi"
printf 'x86_64\n' > "$artifacts/arch"
printf 'KMA 1\n' > "$artifacts/module-abi"
printf 'kavrion-kernel\n' > "$artifacts/pkgbase"

rm -f "$packages_dir"/*.xp
echo "== xpkg: kavrion-kernel $pkgver-$pkgrel"
"$xpkg_bin" -c "$xpkg_config" kavrion kernel \
    --artifacts "$artifacts" --outdir "$packages_dir" --release "$pkgrel"

echo "== xpkg: kavrion-kernel-policy"
"$xpkg_bin" -c "$xpkg_config" build -f "$here/policy/XBUILD" --no-check

echo "== xpkg: kavrion-scripts"
"$xpkg_bin" -c "$xpkg_config" build -f "$here/scripts/XBUILD" --no-check

build_tool_package() {
    local name="$1" bin="$2" version="$3" depends="$4"
    local recipe="$build_dir/recipe-$name"
    rm -rf "$recipe"
    mkdir -p "$recipe"
    cp "$bin" "$recipe/$name.bin"
    cat > "$recipe/XBUILD" <<EOF
[package]
name = "$name"
version = "$version"
release = 1
description = "Kavrion build of $name"
url = "https://github.com/equislinux/$name"
license = ["GPL-3.0-or-later"]
arch = ["x86_64"]

[dependencies]
depends = [$depends]

[source]
urls = []

[build]
package = """
set -e
install -Dm755 "\$startdir/$name.bin" "\$pkgdir/usr/bin/$name"
"""
EOF
    echo "== xpkg: $name $version"
    "$xpkg_bin" -c "$xpkg_config" build -f "$recipe/XBUILD" --no-check
}

build_tool_package xpm "$xpm_bin" 0.1.1 '"glibc", "xz", "arch-install-scripts", "gnupg"'
build_tool_package xpkg "$xpkg_bin" 0.1.0 '"glibc", "xz", "bzip2"'

# 2. Local Kavrion repository (xpm sync requires kavrion.db + kavrion.files).
rm -f "$repo_dir"/*.xp "$repo_dir"/kavrion.db* "$repo_dir"/kavrion.files* "$repo_dir"/history.json
cp "$packages_dir"/*.xp "$repo_dir/"
(
    cd "$repo_dir"
    for package in ./*.xp; do
        "$xpkg_bin" -c "$xpkg_config" repo-add "$repo_dir/kavrion.db" "$package" >/dev/null
    done
)
printf 'kavrion repo: %s (%s packages)\n' "$repo_dir" "$(find "$repo_dir" -maxdepth 1 -name '*.xp' | wc -l)"
printf 'kernel: %s\n' "$packages_dir/kavrion-kernel-${pkgver}-${pkgrel}-x86_64.xp"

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
#   KAVRION_REPO_SIGN_KEY  OpenPGP secret key file to sign the repo (production)
#   KAVRION_REPO_PUBLIC_KEY  public certificate copied as repo/kavrion.pub
#   KAVRION_REQUIRE_SIGNED_REPO=1  fail when no signing key is configured
#   CARGO_TARGET_DIR    cargo target directory (default <workspace>/target)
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

repo_sign_key="${KAVRION_REPO_SIGN_KEY:-${XPKG_SIGN_KEY:-}}"
sign_enabled=false
if [[ -n "$repo_sign_key" ]]; then
    [[ -f "$repo_sign_key" ]] || { echo "build-packages: signing key not found: $repo_sign_key" >&2; exit 1; }
    repo_sign_key="$(cd "$(dirname "$repo_sign_key")" && pwd)/$(basename "$repo_sign_key")"
    sign_enabled=true
elif [[ "${KAVRION_REQUIRE_SIGNED_REPO:-0}" == "1" ]]; then
    echo "build-packages: KAVRION_REQUIRE_SIGNED_REPO=1 but KAVRION_REPO_SIGN_KEY is not set" >&2
    exit 1
else
    echo "build-packages: warning: KAVRION_REPO_SIGN_KEY is not set; producing an UNSIGNED repo (the installer requires signatures)" >&2
fi

xpkg_config="$build_dir/xpkg.conf"
cat > "$xpkg_config" <<EOF
[options]
builddir = "$build_dir/xpkg-build"
outdir = "$packages_dir"
sign = $sign_enabled
sign_key = "$repo_sign_key"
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

if [[ -n "${CARGO_TARGET_DIR:-}" ]]; then
    if [[ "$CARGO_TARGET_DIR" == /* ]]; then
        target_dir="$CARGO_TARGET_DIR"
    else
        mkdir -p "$workspace/$CARGO_TARGET_DIR"
        target_dir="$(cd "$workspace/$CARGO_TARGET_DIR" && pwd)"
    fi
else
    target_dir="$workspace/target"
fi
# Make the target dir visible to cargo/repo-cargo child processes.
export CARGO_TARGET_DIR="$target_dir"

find_xpkg() {
    if [[ -n "${XPKG_BIN:-}" && -x "${XPKG_BIN}" ]]; then
        printf '%s\n' "$XPKG_BIN"; return 0
    fi
    local candidate
    for candidate in \
        "$target_dir/release/xpkg" \
        "$workspace/repos/xpkg/target/release/xpkg" \
        "$workspace/repos/xpkg/target/debug/xpkg"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"; return 0
        fi
    done
    if [[ -x "$workspace/scripts/repo-cargo.sh" && -d "$workspace/repos/xpkg" ]]; then
        "$workspace/scripts/repo-cargo.sh" xpkg build --release --offline >/dev/null
        for candidate in "$target_dir/release/xpkg" "$workspace/repos/xpkg/target/release/xpkg"; do
            [[ -x "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
        done
    fi
    return 1
}

find_xpm() {
    if [[ -n "${XPM_BIN:-}" && -x "${XPM_BIN}" ]]; then
        printf '%s\n' "$XPM_BIN"; return 0
    fi
    local candidate
    for candidate in \
        "$target_dir/release/xpm" \
        "$workspace/repos/xpm/target/release/xpm" \
        "$workspace/repos/xpm/target/debug/xpm"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"; return 0
        fi
    done
    if [[ -x "$workspace/scripts/repo-cargo.sh" && -d "$workspace/repos/xpm" ]]; then
        "$workspace/scripts/repo-cargo.sh" xpm build --release --offline >/dev/null
        for candidate in "$target_dir/release/xpm" "$workspace/repos/xpm/target/release/xpm"; do
            [[ -x "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
        done
    fi
    return 1
}

find_xpm_aur() {
    if [[ -n "${XPM_AUR_BIN:-}" ]]; then
        if [[ -x "${XPM_AUR_BIN}" ]]; then
            printf '%s\n' "$XPM_AUR_BIN"; return 0
        fi
        echo "build-packages: XPM_AUR_BIN is not executable: $XPM_AUR_BIN" >&2
        return 1
    fi
    local candidate
    for candidate in \
        "$target_dir/release/xpm-aur" \
        "$workspace/repos/xpm-aur/target/release/xpm-aur" \
        "$workspace/cache/xpm/xpm-aur/bin/xpm-aur"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"; return 0
        fi
    done
    if [[ -x "$workspace/scripts/repo-cargo.sh" && -d "$workspace/repos/xpm-aur" ]]; then
        "$workspace/scripts/repo-cargo.sh" xpm-aur build --release --offline >/dev/null
        for candidate in "$target_dir/release/xpm-aur" "$workspace/repos/xpm-aur/target/release/xpm-aur"; do
            [[ -x "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
        done
    fi
    candidate="$(command -v xpm-aur 2>/dev/null || true)"
    if [[ -n "$candidate" && -x "$candidate" ]]; then
        printf '%s\n' "$candidate"; return 0
    fi
    return 1
}

xpkg_bin="$(find_xpkg)" || { echo "build-packages: xpkg binary not found" >&2; exit 1; }
xpm_bin="$(find_xpm)" || { echo "build-packages: xpm binary not found" >&2; exit 1; }
xpm_aur_bin="$(find_xpm_aur)" || {
    echo "build-packages: xpm-aur binary not found (set XPM_AUR_BIN or place it in repos/xpm-aur)" >&2
    exit 1
}

# 1. Kernel UEFI artifact and official initramfs.
if [[ "${KAVRION_SKIP_BUILD:-0}" != "1" ]]; then
    ( cd "$workspace" && cargo xtask uefi --release --offline )
fi
kernel_efi="${KAVRION_KERNEL_EFI:-$target_dir/x86_64-unknown-uefi/release/kernel-uefi.efi}"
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
    local release="${5:-1}"
    local description="${6:-Kavrion build of $name}"
    local url="${7:-https://github.com/equislinux/$name}"
    local optdepends="${8:-}"
    local recipe="$build_dir/recipe-$name"
    rm -rf "$recipe"
    mkdir -p "$recipe"
    cp "$bin" "$recipe/$name.bin"
    cat > "$recipe/XBUILD" <<EOF
[package]
name = "$name"
version = "$version"
release = $release
description = "$description"
url = "$url"
license = ["GPL-3.0-or-later"]
arch = ["x86_64"]

[dependencies]
depends = [$depends]
optdepends = [$optdepends]

[source]
urls = []

[build]
package = """
set -e
install -Dm755 "\$startdir/$name.bin" "\$pkgdir/usr/bin/$name"
"""
EOF
    echo "== xpkg: $name $version-$release"
    "$xpkg_bin" -c "$xpkg_config" build -f "$recipe/XBUILD" --no-check
}

xpm_aur_version="${XPM_AUR_VERSION:-0.1.4}"
xpm_aur_release="${XPM_AUR_RELEASE:-7}"
xpm_aur_reported="$("$xpm_aur_bin" --version 2>/dev/null | awk '{print $2; exit}' || true)"
if [[ -n "$xpm_aur_reported" && "$xpm_aur_reported" != "$xpm_aur_version" ]]; then
    echo "build-packages: xpm-aur binary reports $xpm_aur_reported, expected $xpm_aur_version (set XPM_AUR_VERSION)" >&2
    exit 1
fi

build_tool_package xpm "$xpm_bin" 0.1.1 '"glibc", "xz", "arch-install-scripts", "gnupg"'
build_tool_package xpkg "$xpkg_bin" 0.1.0 '"glibc", "xz", "bzip2"'
# xpm-aur needs arch-install-scripts (arch-chroot) for chroot builds; base-devel
# and pacman stay optional because base-devel is a group and host builds are
# opt-in, while chroot builds install build dependencies inside the root.
build_tool_package xpm-aur "$xpm_aur_bin" "$xpm_aur_version" \
    '"xpm>=0.1.0-30", "git", "xz", "gcc-libs", "arch-install-scripts"' \
    "$xpm_aur_release" \
    "Rust AUR helper for X Linux using xpm for package transactions" \
    "https://github.com/equislinux/xpm-aur" \
    '"base-devel: build AUR packages", "pacman: makepkg for AUR source builds"'

# Desktop extras that only exist in the AUR. They cannot be fetched during an
# offline install, so they are imported into the local Kavrion repository from
# prebuilt Arch packages (xpm-aur cache) as native .xp archives. The payload of
# desktop-hyprland.x86_64 references them by name.
AUR_EXTRAS=(
    quickshell-git
    swayosd-git
    bibata-cursor-theme
    mpvpaper
    networkmanager-dmenu-git
)

find_aur_prebuilt() {
    local name="$1" dir candidate
    local -a dirs=()
    [[ -n "${KAVRION_AUR_PREBUILT_DIR:-}" ]] && dirs+=("$KAVRION_AUR_PREBUILT_DIR")
    dirs+=(
        "$workspace/cache/aur-packages"
        "${XDG_CACHE_HOME:-$HOME/.cache}/xpm-aur/packages"
        "/var/cache/pacman/pkg"
    )
    for dir in "${dirs[@]}"; do
        [[ -d "$dir" ]] || continue
        candidate="$(find "$dir" -maxdepth 2 -type f \
            -name "${name}-*.pkg.tar.*" ! -name '*-debug-*' 2>/dev/null | sort | head -1 || true)"
        if [[ -n "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

# Convert a prebuilt Arch package (.pkg.tar.*) into a native .xp package so
# xpm can install it from the local Kavrion repository without building AUR
# sources on the target. The .PKGINFO metadata (deps, provides, conflicts) is
# preserved in the generated XBUILD recipe.
import_arch_package() {
    local name="$1" archive recipe
    archive="$(find_aur_prebuilt "$name")" || return 1
    command -v python3 >/dev/null 2>&1 || {
        echo "build-packages: python3 is required to import $name ($archive)" >&2
        return 1
    }
    command -v bsdtar >/dev/null 2>&1 || {
        echo "build-packages: bsdtar is required to import $name ($archive)" >&2
        return 1
    }
    recipe="$build_dir/recipe-aur-$name"
    rm -rf "$recipe"
    mkdir -p "$recipe"
    cp "$archive" "$recipe/pkg.tar.zst"
    bsdtar -xOf "$archive" .PKGINFO > "$recipe/PKGINFO" 2>/dev/null || {
        echo "build-packages: $archive has no .PKGINFO" >&2
        return 1
    }
    python3 - "$name" "$recipe/PKGINFO" > "$recipe/XBUILD" <<'PY'
import json
import sys
from pathlib import Path

name, pkginfo = sys.argv[1], sys.argv[2]
fields = {}
for raw in Path(pkginfo).read_text(encoding="utf-8").splitlines():
    line = raw.strip()
    if not line or line.startswith("#") or " = " not in line:
        continue
    key, value = line.split(" = ", 1)
    fields.setdefault(key, []).append(value)

def first(key, default=""):
    values = fields.get(key)
    return values[0] if values else default

def quoted(values):
    return "[" + ", ".join(json.dumps(value, ensure_ascii=False) for value in values) + "]"

pkgname = first("pkgname")
if pkgname != name:
    sys.stderr.write(f"unexpected pkgname '{pkgname}' in {pkginfo} (wanted {name})\n")
    sys.exit(1)
pkgver = first("pkgver")
version, sep, release = pkgver.rpartition("-")
if not sep or not release.isdigit():
    version, release = pkgver, "1"

lines = [
    "[package]",
    f"name = {json.dumps(name)}",
    f"version = {json.dumps(version)}",
    f"release = {int(release)}",
    f"description = {json.dumps(first('pkgdesc', name))}",
]
if first("url"):
    lines.append(f"url = {json.dumps(first('url'))}")
lines.append(f"license = {quoted(fields.get('license', []))}")
lines.append(f"arch = {quoted(fields.get('arch', ['x86_64']))}")
for key, pkg_key in (("provides", "provides"), ("conflict", "conflicts"), ("replaces", "replaces")):
    if fields.get(key):
        lines.append(f"{pkg_key} = {quoted(fields[key])}")
lines += [
    "",
    "[dependencies]",
    f"depends = {quoted(fields.get('depend', []))}",
    f"optdepends = {quoted(fields.get('optdepend', []))}",
    "",
    "[source]",
    "urls = []",
    "",
    "[build]",
    'package = """',
    "set -e",
    'mkdir -p "$pkgdir"',
    'bsdtar -xf "$startdir/pkg.tar.zst" -C "$pkgdir"',
    'rm -f "$pkgdir/.PKGINFO" "$pkgdir/.BUILDINFO" "$pkgdir/.MTREE" "$pkgdir/.INSTALL"',
    '"""',
]
print("\n".join(lines))
PY
    echo "== xpkg: $name (imported from $(basename "$archive"))"
    if ! "$xpkg_bin" -c "$xpkg_config" build -f "$recipe/XBUILD" --no-check >/dev/null; then
        rm -f "$packages_dir/${name}-"*.xp
        echo "build-packages: failed to import $name from $archive" >&2
        return 1
    fi
}

imported_extras=0
imported_extra_names=()
missing_extras=()
for extra in "${AUR_EXTRAS[@]}"; do
    if import_arch_package "$extra"; then
        imported_extras=$((imported_extras + 1))
        imported_extra_names+=("$extra")
    else
        missing_extras+=("$extra")
    fi
done
if (( ${#missing_extras[@]} > 0 )); then
    echo "build-packages: missing prebuilt AUR packages: ${missing_extras[*]}" >&2
    echo "build-packages: set KAVRION_AUR_PREBUILT_DIR to a directory with <name>-*.pkg.tar.* (or build them with xpm-aur)" >&2
    if [[ "${KAVRION_REQUIRE_AUR_EXTRAS:-0}" == "1" ]]; then
        echo "build-packages: KAVRION_REQUIRE_AUR_EXTRAS=1 and some AUR extras are missing" >&2
        exit 1
    fi
fi

# 2. Local Kavrion repository (xpm sync requires kavrion.db + kavrion.files).
rm -f "$repo_dir"/*.xp "$repo_dir"/*.xp.sig "$repo_dir"/kavrion.db* \
    "$repo_dir"/kavrion.files* "$repo_dir"/history.json* "$repo_dir"/kavrion.pub
cp "$packages_dir"/*.xp "$repo_dir/"
if [[ "$sign_enabled" == "true" ]]; then
    cp "$packages_dir"/*.xp.sig "$repo_dir/"
fi
(
    cd "$repo_dir"
    for package in ./*.xp; do
        if [[ "$sign_enabled" == "true" ]]; then
            "$xpkg_bin" -c "$xpkg_config" repo-add --sign "$repo_dir/kavrion.db" "$package" >/dev/null
        else
            "$xpkg_bin" -c "$xpkg_config" repo-add "$repo_dir/kavrion.db" "$package" >/dev/null
        fi
    done
)
package_count="$(find "$repo_dir" -maxdepth 1 -name '*.xp' | wc -l)"
expected_count=$((6 + imported_extras))
if [[ "$package_count" -ne "$expected_count" ]]; then
    echo "build-packages: expected $expected_count packages in $repo_dir, found $package_count" >&2
    exit 1
fi
if [[ "$sign_enabled" == "true" ]]; then
    # Publish the Kavrion repository public key next to the signed databases.
    if [[ -n "${KAVRION_REPO_PUBLIC_KEY:-}" ]]; then
        [[ -s "$KAVRION_REPO_PUBLIC_KEY" ]] || { echo "build-packages: KAVRION_REPO_PUBLIC_KEY is missing: $KAVRION_REPO_PUBLIC_KEY" >&2; exit 1; }
        cp -f "$KAVRION_REPO_PUBLIC_KEY" "$repo_dir/kavrion.pub"
    elif command -v gpg >/dev/null 2>&1; then
        gpg_home="$(mktemp -d)"
        chmod 700 "$gpg_home"
        if gpg --batch --no-tty --homedir "$gpg_home" --import "$repo_sign_key" >/dev/null 2>&1 && \
           gpg --batch --no-tty --homedir "$gpg_home" --export --armor > "$repo_dir/kavrion.pub" 2>/dev/null && \
           [[ -s "$repo_dir/kavrion.pub" ]]; then
            :
        else
            rm -f "$repo_dir/kavrion.pub"
            echo "build-packages: could not derive the public key from $repo_sign_key; set KAVRION_REPO_PUBLIC_KEY" >&2
        fi
        rm -rf "$gpg_home"
    fi
    [[ -s "$repo_dir/kavrion.pub" ]] || { echo "build-packages: signed repo has no public key (kavrion.pub)" >&2; exit 1; }
    [[ -s "$repo_dir/kavrion.db.sig" ]] || { echo "build-packages: kavrion.db.sig was not produced" >&2; exit 1; }
    [[ -s "$repo_dir/kavrion.files.sig" ]] || { echo "build-packages: kavrion.files.sig was not produced" >&2; exit 1; }
    for package in "$repo_dir"/*.xp; do
        [[ -s "$package.sig" ]] || { echo "build-packages: missing signature for ${package##*/}" >&2; exit 1; }
    done
fi
printf 'kavrion repo: %s (%s packages, %s AUR extras, %s)\n' \
    "$repo_dir" "$package_count" "$imported_extras" \
    "$([[ "$sign_enabled" == "true" ]] && printf 'signed' || printf 'UNSIGNED')"
printf 'kernel: %s\n' "$packages_dir/kavrion-kernel-${pkgver}-${pkgrel}-x86_64.xp"
printf 'xpm-aur: %s\n' "$packages_dir/xpm-aur-${xpm_aur_version}-${xpm_aur_release}-x86_64.xp"
if (( imported_extras > 0 )); then
    printf 'aur extras: %s\n' "${imported_extra_names[*]}"
fi

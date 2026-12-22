# Maintainer: Kavrion - X - Xscriptor <x@xscriptor.com>
# kavrion-kernel: Kavrion kernel package. It provides `linux` to satisfy
# Arch package dependencies, but it does not install any Linux kernel, Linux
# modules or mkinitcpio/depmod/UKI layout. The Kavrion Boot Image (KBI, PE with
# a .kavrion initrd section; ADR-0026) and boot entries are managed by the
# Kavrion `x kernel` tooling, not by Arch kernel hooks.

pkgname=kavrion-kernel
pkgver=0.1.0
pkgrel=1
pkgdesc='Kavrion kernel with Linux userland ABI and Kavrion module ABI (KMA)'
arch=(x86_64)
url='https://github.com/kavrion/kernel'
license=('GPL-3.0-or-later' 'LicenseRef-Kavrion-Commercial')
depends=()
optdepends=(
  'linux-firmware: firmware blobs for real hardware'
  'kavrion-kernel-policy: install policy and profiles for xpm'
)
provides=('linux' 'kavrion-kernel-abi=1')
conflicts=(
  'linux'
  'linux-lts'
  'linux-zen'
  'linux-hardened'
  'linux-rt'
  'linux-rt-lts'
)
replaces=(
  'linux'
  'linux-lts'
  'linux-zen'
  'linux-hardened'
  'linux-rt'
  'linux-rt-lts'
)
makedepends=(
  'rust'
  'cargo'
  'binutils'
  'gcc'
  'cpio'
  'zstd'
  'git'
)
options=(!strip !debug)
install=kavrion-kernel.install
source=(
  'LICENSE'
  'LICENSE-GPL-3.0'
  'COMMERCIAL.md'
  'NOTICE'
  'kavrion-kernel-sync'
)
sha256sums=(
  'SKIP'
  'SKIP'
  'SKIP'
  'SKIP'
  'SKIP'
)

# Development build path: use a prebuilt kernel.efi/initramfs.cpio from
# $startdir or build the UEFI artifact from the local workspace and the
# official initramfs from initramfs/init.c. `cargo xtask dist` produces the
# reproducible release tarball; wiring it into source=() is still pending, so
# release builds also use the extracted workspace.
build() {
  if [[ -f "$startdir/kernel.efi" && -f "$startdir/initramfs.cpio" ]]; then
    cp "$startdir/kernel.efi" "$startdir/initramfs.cpio" "$srcdir/"
    return 0
  fi

  local workspace="${KAVRION_WORKSPACE:-$startdir/../..}"
  if [[ ! -f "$workspace/Cargo.toml" || ! -d "$workspace/repos/kernel" ]]; then
    printf 'kavrion-kernel: no kernel.efi/initramfs.cpio and no Kavrion workspace at %s\n' \
      "$workspace" >&2
    printf 'kavrion-kernel: set KAVRION_WORKSPACE or place both files in %s\n' \
      "$startdir" >&2
    return 1
  fi

  if [[ -f "$workspace/scripts/env.sh" ]]; then
    # shellcheck disable=SC1090
    source "$workspace/scripts/env.sh"
  fi
  ( cd "$workspace" && cargo xtask uefi --release --offline )
  cp "$workspace/target/x86_64-unknown-uefi/release/kernel-uefi.efi" \
    "$srcdir/kernel.efi"

  bash "$startdir/initramfs/build.sh" "$srcdir/initramfs-build"
  cp "$srcdir/initramfs-build/initramfs.cpio" "$srcdir/initramfs.cpio"
}

package() {
  local kver="${pkgver}-kavrion"
  local dest="$pkgdir/usr/lib/kavrion/kernel/$kver"

  install -d "$dest"
  install -Dm644 "$srcdir/kernel.efi" "$dest/kernel.efi"
  install -Dm644 "$srcdir/initramfs.cpio" "$dest/initramfs.cpio"
  install -Dm755 "$srcdir/kavrion-kernel-sync" \
    "$pkgdir/usr/lib/kavrion/kernel/kavrion-kernel-sync"

  printf '%s\n' "kavrion-kernel" > "$dest/pkgbase"
  printf '%s\n' "$pkgver" > "$dest/version"
  printf '%s\n' "1" > "$dest/abi"
  printf '%s\n' "x86_64" > "$dest/arch"
  printf '%s\n' "KMA 1" > "$dest/module-abi"

  ln -s "$kver" "$pkgdir/usr/lib/kavrion/kernel/current"

  install -Dm644 "$srcdir/LICENSE" \
    "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
  install -Dm644 "$srcdir/LICENSE-GPL-3.0" \
    "$pkgdir/usr/share/licenses/$pkgname/LICENSE-GPL-3.0"
  install -Dm644 "$srcdir/COMMERCIAL.md" \
    "$pkgdir/usr/share/licenses/$pkgname/COMMERCIAL.md"
  install -Dm644 "$srcdir/NOTICE" \
    "$pkgdir/usr/share/licenses/$pkgname/NOTICE"
}

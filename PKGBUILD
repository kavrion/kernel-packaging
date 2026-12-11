# Maintainer: kernel contributors
# Skeleton PKGBUILD for the kernel. It is valid Bash but intentionally does
# not build a kernel until the F0/F3 artifacts exist.

pkgbase=kernel
pkgver=0.1.0
pkgrel=1
pkgdesc='kernel: Rust kernel with Linux userspace ABI and Arch compatibility'
arch=(x86_64)
url='https://github.com/equislinux/kernel'
license=('GPL-3.0-or-later' 'LicenseRef-Kavrion-Commercial')
depends=(
  coreutils
  initramfs
  kmod
)
optdepends=(
  'linux-firmware: firmware for some devices'
)
makedepends=(
  rust
  cargo
  binutils
  cpio
  zstd
)
options=(!strip)
source=()
sha256sums=()

prepare() {
  :
}

build() {
  echo "kernel: build is not wired yet (see the internal project roadmap, F0/F3)"
}

_package() {
  local modulesdir="$pkgdir/usr/lib/modules/${pkgver}-kernel"

  install -d "$modulesdir"
  # TODO(F0): install the real kernel PE/kernel image here.
  # install -Dm644 kernel.efi "$modulesdir/vmlinuz"
  echo "kernel" > "$pkgdir/usr/lib/modules/${pkgver}-kernel/pkgbase"

  # TODO(F1): install modules with zstd compression and INSTALL_MOD_STRIP=1.
  # depmod is run by the pacman hook, not here.
}

package_kernel() {
  _package
}

_package-headers() {
  local builddir="$pkgdir/usr/lib/modules/${pkgver}-kernel/build"
  install -d "$builddir"
  # TODO(F0): install build tree, Module.symvers, scripts and headers.
  install -d "$pkgdir/usr/src"
  ln -s "/usr/lib/modules/${pkgver}-kernel/build" "$pkgdir/usr/src/kernel"
}

package_kernel-headers() {
  _package-headers
}

pkgname=(kernel kernel-headers)

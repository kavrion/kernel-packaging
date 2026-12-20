#!/usr/bin/env bash
# Build the Kavrion official initramfs (freestanding /init + newc cpio).
#
# Usage: initramfs/build.sh [OUT_DIR]
# Outputs: OUT_DIR/init (ELF), OUT_DIR/initramfs.cpio
# Default OUT_DIR: initramfs/build
#
# Environment: CC (default cc), CFLAGS_EXTRA
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
out="${1:-$here/build}"
CC="${CC:-cc}"
umask 0022
export LC_ALL=C.UTF-8 TZ=UTC

mkdir -p "$out"

"$CC" \
    -std=gnu11 \
    -Os \
    -ffreestanding \
    -nostdlib \
    -static \
    -no-pie \
    -fno-pie \
    -fno-stack-protector \
    -fno-builtin \
    -fno-asynchronous-unwind-tables \
    -fno-unwind-tables \
    -mno-red-zone \
    -mno-sse -mno-sse2 -mno-mmx -mno-80387 \
    -mno-avx -mno-avx2 \
    -Wall -Wextra \
    -fno-ident \
    -ffile-prefix-map="$here"=/build \
    -Wl,--build-id=none \
    -Wl,-T,"$here/init.ld" \
    ${CFLAGS_EXTRA:-} \
    -o "$out/init" \
    "$here/init.c"

strip --strip-all "$out/init" 2>/dev/null || true
chmod 0755 "$out/init"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp "$out/init" "$tmp/init"
touch -d @0 "$tmp/init"
(
    cd "$tmp"
    printf 'init\n' | cpio -o -H newc -R 0:0 --reproducible --quiet > "$out/initramfs.cpio"
)

printf 'initramfs: init=%s bytes cpio=%s bytes out=%s\n' \
    "$(stat -c '%s' "$out/init")" "$(stat -c '%s' "$out/initramfs.cpio")" "$out"

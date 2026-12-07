#!/usr/bin/env bash
# Sign a UKI/kernel for Secure Boot (skeleton).
#
# Usage: sb-sign.sh <image.efi>
# Env:
#   KERNEL_SB_KEY   private key (default /etc/kernel/secure-boot/db.key)
#   KERNEL_SB_CERT  certificate (default /etc/kernel/secure-boot/db.crt)
set -euo pipefail

image="${1:?usage: sb-sign.sh <image.efi>}"
key="${KERNEL_SB_KEY:-/etc/kernel/secure-boot/db.key}"
cert="${KERNEL_SB_CERT:-/etc/kernel/secure-boot/db.crt}"

[[ -f "$image" ]] || { echo "sb-sign: image not found: $image" >&2; exit 1; }
[[ -f "$key" ]] || { echo "sb-sign: key not found: $key" >&2; exit 1; }
[[ -f "$cert" ]] || { echo "sb-sign: cert not found: $cert" >&2; exit 1; }

if sbverify --cert "$cert" "$image" >/dev/null 2>&1; then
  echo "sb-sign: already signed: $image"
  exit 0
fi

sbsign --key "$key" --cert "$cert" --output "$image" "$image"
echo "sb-sign: signed: $image"

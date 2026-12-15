#!/usr/bin/env bash
# Local checks for kernel-packaging. No root, no network, no QEMU.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

echo "== syntax =="
bash -n PKGBUILD
bash -n kavrion-kernel.install
bash -n kavrion-kernel-sync
bash -n policy/PKGBUILD
bash -n sb-sign.sh
bash -n tests/sb-sign-test.sh

echo "== policy schema =="
python3 tests/check-policy.py

echo "== sb-sign tests =="
bash tests/sb-sign-test.sh

echo "== package metadata =="
if command -v makepkg >/dev/null 2>&1; then
  ( cd . && makepkg --printsrcinfo >/dev/null )
  ( cd policy && makepkg --printsrcinfo >/dev/null )
else
  echo "makepkg not found; skipped --printsrcinfo" >&2
fi

echo "== kernel layout guards =="
if grep -q '/usr/lib/modules' PKGBUILD; then
  echo "PKGBUILD must not install under /usr/lib/modules" >&2
  exit 1
fi
if grep -Ev '^[[:space:]]*#' PKGBUILD kavrion-kernel.install kavrion-kernel-sync \
  | grep -Eq '\b(mkinitcpio|depmod)\b'; then
  echo "kernel package must not call mkinitcpio/depmod" >&2
  exit 1
fi

echo "kernel-packaging: ok"

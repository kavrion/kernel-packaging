#!/usr/bin/env bash
# Local checks for kernel-packaging. No root, no network, no QEMU.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

echo "== syntax =="
bash -n PKGBUILD
bash -n kavrion-kernel.install
bash -n kavrion-kernel-sync
bash -n policy/PKGBUILD
bash -n initramfs/build.sh
bash -n sb-sign.sh
bash -n tests/sb-sign-test.sh
bash -n tests/kernel-sync-test.sh
bash -n tests/installer-test.sh
bash -n installer/validate.sh
bash -n installer/xpm_conf.sh
bash -n installer/desktop.sh
bash -n installer/guard.sh
bash -n tools/build-packages.sh
bash -n iso/build-iso.sh
bash -n iso/profiledef.sh
bash -n scripts/bin/x
for f in scripts/bin/x-*.sh scripts/install/*.sh scripts/install/helpers/*.sh \
         scripts/tools/hyprland-install.sh \
         scripts/config/equisdots/hyprland/scripts/init.sh \
         scripts/config/equisdots/hyprland/scripts/glass-sync.sh \
         scripts/config/equisdots/hyprland/scripts/quickshell-start.sh \
         scripts/config/equisdots/dots/scripts/install-xwww.sh \
         scripts/config/equisdots/hyprland/scripts/volume_listener.sh \
         installer/*.sh installer/xinstall iso/airootfs/root/.automated_script.sh; do
  bash -n "$f"
done

echo "== initramfs =="
if command -v cc >/dev/null 2>&1 && command -v cpio >/dev/null 2>&1; then
  initrd_tmp="$(mktemp -d)"
  trap 'rm -rf "$initrd_tmp"' EXIT
  bash initramfs/build.sh "$initrd_tmp" >/dev/null
  test -x "$initrd_tmp/init"
  test -s "$initrd_tmp/initramfs.cpio"
  cpio_list="$(cpio -it < "$initrd_tmp/initramfs.cpio")"
  grep -qx init <<< "$cpio_list"
  readelf_out="$(readelf -l "$initrd_tmp/init")"
  if grep -q INTERP <<< "$readelf_out"; then
    echo "initramfs init must be a static ELF" >&2
    exit 1
  fi
  init_strings="$(strings "$initrd_tmp/init")"
  if grep -q 'SYSTEMD_LOG_TARGET=console' <<< "$init_strings"; then
    echo "initramfs init must not force SYSTEMD_LOG_TARGET=console" >&2
    exit 1
  fi
  if ! grep -qx -- '--show-status=yes' <<< "$init_strings"; then
    echo "initramfs init must keep console boot status (--show-status=yes)" >&2
    exit 1
  fi
  for data in 'mode=0755' 'mode=1777'; do
    if ! grep -qx "$data" <<< "$init_strings"; then
      echo "initramfs init is missing tmpfs mount data $data" >&2
      exit 1
    fi
  done
  bash initramfs/build.sh "$initrd_tmp/b" >/dev/null
  cmp "$initrd_tmp/init" "$initrd_tmp/b/init"
  cmp "$initrd_tmp/initramfs.cpio" "$initrd_tmp/b/initramfs.cpio"
  cpio_uid="$(dd if="$initrd_tmp/initramfs.cpio" bs=1 skip=22 count=8 status=none)"
  cpio_gid="$(dd if="$initrd_tmp/initramfs.cpio" bs=1 skip=30 count=8 status=none)"
  cpio_mtime="$(dd if="$initrd_tmp/initramfs.cpio" bs=1 skip=46 count=8 status=none)"
  if [[ "$cpio_uid" != "00000000" || "$cpio_gid" != "00000000" || "$cpio_mtime" != "00000000" ]]; then
    echo "initramfs cpio metadata must be uid/gid/mtime 0 (got $cpio_uid/$cpio_gid/$cpio_mtime)" >&2
    exit 1
  fi
  init_paths="$(strings "$initrd_tmp/init")"
  if grep -Fq -- "$PWD/initramfs" <<<"$init_paths"; then
    echo "initramfs init embeds the build source path" >&2
    exit 1
  fi
  rm -rf "$initrd_tmp"
  trap - EXIT
else
  echo "cc/cpio not found; skipped initramfs build" >&2
fi

echo "== hyprland config defaults =="
if command -v lua5.5 >/dev/null 2>&1; then
  lua5.5 tests/hypr-software-defaults-test.lua
  ( cd scripts/config/equisdots/hyprland && lua5.5 tests/settings_version_gate_test.lua )
else
  echo "lua5.5 not found; skipped hyprland Lua config tests" >&2
fi

echo "== policy schema =="
python3 tests/check-policy.py

echo "== sb-sign tests =="
bash tests/sb-sign-test.sh

echo "== kernel sync =="
bash tests/kernel-sync-test.sh

echo "== installer plan =="
bash tests/installer-test.sh

echo "== package metadata =="
if command -v makepkg >/dev/null 2>&1; then
  ( cd . && makepkg --printsrcinfo >/dev/null )
  ( cd policy && makepkg --printsrcinfo >/dev/null )
else
  echo "makepkg not found; skipped --printsrcinfo" >&2
fi

echo "== shellcheck =="
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -S warning -x \
    installer/install.sh installer/validate.sh installer/xpm_conf.sh \
    installer/desktop.sh installer/network.sh installer/configurator.sh \
    installer/autoinstall.sh installer/xinstall installer/guard.sh installer/ui.sh \
    scripts/bin/x scripts/bin/x-*.sh scripts/install/*.sh \
    scripts/install/helpers/*.sh tools/build-packages.sh tests/*.sh \
    scripts/tools/hyprland-install.sh \
    scripts/config/equisdots/dots/scripts/install-xwww.sh \
    scripts/config/equisdots/hyprland/scripts/volume_listener.sh \
    kavrion-kernel-sync initramfs/build.sh sb-sign.sh iso/build-iso.sh
else
  echo "shellcheck not found; skipped shellcheck" >&2
fi

echo "== kernel layout guards =="
if grep -q '/usr/lib/modules' PKGBUILD; then
  echo "PKGBUILD must not install under /usr/lib/modules" >&2
  exit 1
fi
kernel_sources="$(grep -Ev '^[[:space:]]*#' PKGBUILD kavrion-kernel.install kavrion-kernel-sync)"
if grep -Eq '\b(mkinitcpio|depmod)\b' <<< "$kernel_sources"; then
  echo "kernel package must not call mkinitcpio/depmod" >&2
  exit 1
fi

echo "kernel-packaging: ok"

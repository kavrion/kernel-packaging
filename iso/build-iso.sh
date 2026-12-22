#!/usr/bin/env bash
# LEGACY: mkarchiso profile builder kept for historical reference.
# The official ISO generator for Kavrion / X Linux is mkxiso
# (<workspace>/mkxiso/mkxiso, see mkxiso/README.md). This script is not the
# release ISO path; new ISO work must target mkxiso. It is retained only so
# existing lab profiles keep working during the transition.
#
# Build the Kavrion live installer ISO with mkarchiso.
#
# Usage: iso/build-iso.sh [OUT_DIR]
# Default OUT_DIR: <workspace>/out/kavrion-iso
#
# Requirements on the build host: mkarchiso (archiso), root/CAP_SYS_ADMIN for
# mkarchiso, xorriso, squashfs-tools, dosfstools, mtools. The local Kavrion
# packages are built first with tools/build-packages.sh (xpkg + prebuilt xpm).
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
pkg_repo="$(cd -- "$here/.." && pwd)"
workspace="${KAVRION_WORKSPACE:-$(cd -- "$pkg_repo/../.." && pwd)}"
out="${1:-$workspace/out/kavrion-iso}"
if [[ "$out" != /* ]]; then out="$(pwd)/$out"; fi
mkdir -p "$out"

repo_out="${KAVRION_REPO_OUT:-$out/kavrion-repo}"
bash "$pkg_repo/tools/build-packages.sh" "$repo_out"

work="$out/work"
profile="$work/profile"
rm -rf "$work"
mkdir -p "$profile"
cp -a "$here/profiledef.sh" "$here/packages.x86_64" "$here/pacman.conf" "$here/grub" "$profile/"
cp -a "$here/airootfs" "$profile/airootfs"

# Live overlay: Kavrion tools, provisioning scripts and installer.
mkdir -p "$profile/airootfs/usr/bin" "$profile/airootfs/usr/share/kavrion" \
    "$profile/airootfs/root/kavrion/repo" "$profile/airootfs/etc/systemd/system/multi-user.target.wants"
xpm_bin="${XPM_BIN:-$workspace/repos/xpm/target/release/xpm}"
xpkg_bin="${XPKG_BIN:-$workspace/repos/xpkg/target/release/xpkg}"
[[ -x "$xpm_bin" && -x "$xpkg_bin" ]] || {
    echo "build-iso: missing xpm/xpkg binaries ($xpm_bin, $xpkg_bin)" >&2
    exit 1
}
install -m 0755 "$xpm_bin" "$profile/airootfs/usr/bin/xpm"
install -m 0755 "$xpkg_bin" "$profile/airootfs/usr/bin/xpkg"
cp -a "$pkg_repo/scripts" "$profile/airootfs/usr/share/kavrion/scripts"
cp -a "$pkg_repo/installer" "$profile/airootfs/usr/share/kavrion/installer"
ln -sfn /usr/share/kavrion/scripts/bin/x "$profile/airootfs/usr/bin/x"
ln -sfn /usr/share/kavrion/installer/xinstall "$profile/airootfs/usr/bin/xinstall"
cp -a "$repo_out/repo/." "$profile/airootfs/root/kavrion/repo/"
install -Dm644 "$pkg_repo/installer/kavrion-autoinstall.service" \
    "$profile/airootfs/etc/systemd/system/kavrion-autoinstall.service"
ln -sfn /etc/systemd/system/kavrion-autoinstall.service \
    "$profile/airootfs/etc/systemd/system/multi-user.target.wants/kavrion-autoinstall.service"
ln -sfn /usr/lib/systemd/system/NetworkManager.service \
    "$profile/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"

# Live xpm configuration (not used for the target; installer writes its own).
# Signatures are required and no test mirror or insecure sig_level is used.
cat > "$profile/airootfs/etc/xpm.conf" <<'EOF'
[options]
root_dir = "/"
db_path = "/var/lib/xpm"
cache_dir = "/var/cache/xpm/pkg"
log_file = "/var/log/xpm.log"
gpg_dir = "/etc/xpm/gnupg"
arch_keyring_dir = "/etc/pacman.d/gnupg"
sig_level = "required"
database_sig_level = "required"
arch_repositories = true
arch_mirrors = [
  "https://geo.mirror.pkgbuild.com/$repo/os/$arch",
  "https://fastly.mirror.pkgbuild.com/$repo/os/$arch",
  "https://mirror.rackspace.com/archlinux/$repo/os/$arch",
]
color = false
parallel_downloads = 5
shell_integration = false
alpm_hooks = false
[[repo]]
name = "kavrion"
server = ["file:///root/kavrion/repo"]
sig_level = "required"
database_sig_level = "required"
[[repo]]
name = "core"
server = ["https://geo.mirror.pkgbuild.com/$repo/os/$arch"]
sig_level = "required"
database_sig_level = "optional"
[[repo]]
name = "extra"
server = ["https://geo.mirror.pkgbuild.com/$repo/os/$arch"]
sig_level = "required"
database_sig_level = "optional"
[[repo]]
name = "multilib"
server = ["https://geo.mirror.pkgbuild.com/$repo/os/$arch"]
sig_level = "required"
database_sig_level = "optional"
EOF

echo "build-iso: WARNING: legacy mkarchiso profile; the official ISO generator is mkxiso" >&2
if ! command -v mkarchiso >/dev/null 2>&1; then
    echo "build-iso: mkarchiso not found; profile staged at $profile" >&2
    echo "build-iso: use mkxiso instead, or install archiso and rerun as root" >&2
    exit 1
fi

for tool in kavrion.db kavrion.files; do
    [[ -f "$profile/airootfs/root/kavrion/repo/$tool" ]] || {
        echo "build-iso: missing $tool in the staged Kavrion repository" >&2
        exit 1
    }
done
if [[ "$(find "$profile/airootfs/root/kavrion/repo" -maxdepth 1 -name '*.xp' | wc -l)" -lt 6 ]]; then
    echo "build-iso: staged Kavrion repository has fewer than 6 .xp packages" >&2
    exit 1
fi

mkarchiso -C "$profile/pacman.conf" -v -w "$out/mkarchiso" -o "$out" "$profile"
mapfile -t isos < <(find "$out" -maxdepth 1 -type f -name '*.iso' -size +0c)
if (( ${#isos[@]} == 0 )); then
    echo "build-iso: mkarchiso produced no ISO in $out" >&2
    exit 1
fi
for iso in "${isos[@]}"; do
    printf 'ISO: %s (%s bytes)\n' "$iso" "$(stat -c %s "$iso")"
done

#!/usr/bin/env bash
# Headless validation of the installer JSON/plan path, generated xpm config,
# desktop package lists (official vs AUR), SDDM/session/keyboard helpers,
# provisioning scripts, kernel sync/rollback flow and legacy ISO guards.
set -euo pipefail

PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAIL=0
check() {
    local desc="$1"
    shift
    if "$@"; then
        printf 'ok - %s\n' "$desc"
    else
        printf 'FAIL - %s\n' "$desc"
        FAIL=1
    fi
}

JSON="$TMP/x-install.json"
cat > "$JSON" <<'EOF'
{"disk":"/dev/vda","mode":"wipe","esp_size":"2","hostname":"kavrion","username":"x","password":"kavrion","language":"en","locale":"en_US.UTF-8","keyboard":"us","timezone":"UTC","profile":"full","desktop":"none","virtualization":"no","backend":"xpm","bootloader":"systemd-boot","kernel":"kavrion-kernel","encryption":"no"}
EOF

OUT="$(X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "dry-run reports the xpm backend" grep -q 'package:    xpm' <<< "$OUT"
check "dry-run reports the ext4 root" grep -q 'root:       ext4' <<< "$OUT"
check "dry-run reports the Kavrion kernel" grep -q 'kernel:     kavrion-kernel' <<< "$OUT"
check "dry-run reports required signatures" grep -q 'signatures: required' <<< "$OUT"
check "dry-run enables NetworkManager by default" grep -q 'network:    NetworkManager enabled' <<< "$OUT"
check "dry-run requires xpm-aur alongside xpm and xpkg" \
    grep -q 'tools:      xpm xpkg xpm-aur' <<< "$OUT"
check "dry-run reports the default AUR tools" \
    grep -q 'aur tools:  xfetch-core-bin xtop-bin (mode: auto)' <<< "$OUT"
OUT_AUR="$(X_AUR_XFETCH=custom-fetch-bin X_AUR_XTOP=custom-top-bin X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "AUR tools can be overridden with X_AUR_XFETCH/X_AUR_XTOP" \
    grep -q 'custom-fetch-bin custom-top-bin' <<< "$OUT_AUR"
OUT_AUR_OFF="$(X_AUR_TOOLS=0 X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "X_AUR_TOOLS=0 is accepted in the plan" grep -q 'mode: 0' <<< "$OUT_AUR_OFF"
check "invalid X_AUR_TOOLS value is rejected" bash -c \
    "! X_AUR_TOOLS=maybe X_INSTALL_JSON='$JSON' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"
OUT_NM_OFF="$(KAVRION_ENABLE_NETWORKMANAGER=0 X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "NetworkManager can be opted out with the environment" \
    grep -q 'network:    NetworkManager masked' <<< "$OUT_NM_OFF"

sed 's/"virtualization":"no"/"virtualization":"no","networkmanager":"no"/' "$JSON" > "$TMP/nm-off.json"
OUT_NM_JSON="$(X_INSTALL_JSON="$TMP/nm-off.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "JSON networkmanager=no masks NetworkManager" \
    grep -q 'network:    NetworkManager masked' <<< "$OUT_NM_JSON"
sed 's/"virtualization":"no"/"virtualization":"no","networkmanager":"maybe"/' "$JSON" > "$TMP/nm-bad.json"
check "invalid networkmanager value is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/nm-bad.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"

if command -v jq >/dev/null 2>&1; then
    jq . "$JSON" > "$TMP/pretty.json"
    OUT_PRETTY="$(X_INSTALL_JSON="$TMP/pretty.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
    check "pretty multi-line JSON config is parsed" grep -q 'hostname:   kavrion' <<< "$OUT_PRETTY"
fi

check "dry-run reports required root space" grep -q 'space:      15 GiB root + 2 GiB ESP' <<< "$OUT"
sed 's/"encryption":"no"/"encryption":"no","extra_packages":"cowsay neovim"/' "$JSON" > "$TMP/extra.json"
OUT_EXTRA="$(X_INSTALL_JSON="$TMP/extra.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "dry-run lists user-requested extra packages" grep -q 'extra pkgs: cowsay neovim' <<< "$OUT_EXTRA"
sed 's/"encryption":"no"/"encryption":"no","extra_packages":"bad;rm"/' "$JSON" > "$TMP/extra-bad.json"
check "invalid extra_packages value is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/extra-bad.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"
check "configurator offers extra packages prompt" \
    grep -q 'Extra packages to install now' "$PKG/installer/configurator.sh"
check "configurator rejects a disk too small for the selected profile" \
    grep -Fq 'disk $DISK is too small' "$PKG/installer/configurator.sh"

sed 's/"backend":"xpm"/"backend":"pacman"/' "$JSON" > "$TMP/bad-backend.json"
check "pacman backend is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/bad-backend.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"

sed 's/"encryption":"no"/"encryption":"yes"/' "$JSON" > "$TMP/bad-enc.json"
check "LUKS is rejected" bash -c \
    "! X_INSTALL_JSON='$TMP/bad-enc.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"

sed 's/"desktop":"none"/"desktop":"gnome"/' "$JSON" > "$TMP/gnome.json"
OUT_GNOME="$(X_INSTALL_JSON="$TMP/gnome.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "gnome desktop profile is accepted" grep -q 'desktop: gnome' <<< "$OUT_GNOME"

for f in "$PKG"/installer/packages/*.x86_64; do
    while IFS= read -r line; do
        line="${line%%#*}"
        for token in $line; do
            if [[ "$token" == "linux" || "$token" == linux-* && "$token" != "linux-firmware" ]]; then
                echo "FAIL - forbidden kernel package '$token' in $(basename "$f")"
                FAIL=1
            fi
        done
    done < "$f"
done
check "package lists do not request a Linux kernel" test "$FAIL" -eq 0

for f in core full desktop-sway desktop-hyprland desktop-niri desktop-kde desktop-gnome virtualization; do
    check "package list exists and is non-empty: $f" \
        test -s "$PKG/installer/packages/$f.x86_64"
done
check "desktop-hyprland AUR list exists" test -s "$PKG/installer/packages/desktop-hyprland.aur"
check "core list includes NetworkManager" grep -qx 'networkmanager' "$PKG/installer/packages/core.x86_64"
check "core list includes iproute2" grep -qx 'iproute2' "$PKG/installer/packages/core.x86_64"
check "core list includes linux-firmware and FUSE" bash -c \
    "grep -qx linux-firmware '$PKG/installer/packages/core.x86_64' && grep -qx fuse3 '$PKG/installer/packages/core.x86_64'"

for extra in quickshell-git swayosd-git bibata-cursor-theme mpvpaper networkmanager-dmenu-git; do
    check "hyprland AUR list includes $extra" \
        grep -qx "$extra" "$PKG/installer/packages/desktop-hyprland.aur"
    check "official hyprland list excludes AUR extra $extra" \
        bash -c "! grep -qx '$extra' '$PKG/installer/packages/desktop-hyprland.x86_64'"
done
check "hyprland desktop list includes XWayland" \
    grep -qx 'xorg-xwayland' "$PKG/installer/packages/desktop-hyprland.x86_64"
check "hyprland desktop list includes portals" \
    grep -qx 'xdg-desktop-portal-hyprland' "$PKG/installer/packages/desktop-hyprland.x86_64"
check "hyprland desktop list includes kitty shader compiler" \
    grep -qx 'shader-slang' "$PKG/installer/packages/desktop-hyprland.x86_64"
for pkg in gsettings-desktop-schemas rtkit upower polkit hyprpolkitagent seahorse kwallet5 \
           noto-fonts-cjk adw-gtk-theme papirus-icon-theme alsa-utils sddm \
           power-profiles-daemon firefox xdg-desktop-portal xdg-desktop-portal-gtk \
           xdg-desktop-portal-hyprland at-spi2-core xdg-user-dirs fuse2 fuse3 fuse-common \
           fontconfig mesa libdrm; do
    check "desktop-hyprland list includes $pkg" \
        grep -qx "$pkg" "$PKG/installer/packages/desktop-hyprland.x86_64"
done
check "desktop-kde list includes sddm and portals" bash -c \
    "grep -qx sddm '$PKG/installer/packages/desktop-kde.x86_64' && grep -qx xdg-desktop-portal-kde '$PKG/installer/packages/desktop-kde.x86_64'"
check "core and full lists do not pull sddm" bash -c \
    "! grep -qx sddm '$PKG/installer/packages/core.x86_64' && ! grep -qx sddm '$PKG/installer/packages/full.x86_64'"
check "sway/niri/gnome lists are complete" bash -c \
    "grep -qx sddm '$PKG/installer/packages/desktop-sway.x86_64' && grep -qx sddm '$PKG/installer/packages/desktop-niri.x86_64' && grep -qx gdm '$PKG/installer/packages/desktop-gnome.x86_64' && grep -qx xdg-desktop-portal-gnome '$PKG/installer/packages/desktop-gnome.x86_64'"
check "no AUR package appears in an official .x86_64 list" bash -c \
    "for f in '$PKG'/installer/packages/*.x86_64; do if grep -Eq '^(quickshell-git|swayosd-git|bibata-cursor-theme|mpvpaper|networkmanager-dmenu-git)\$' \"\$f\"; then exit 1; fi; done"
check "AUR lists contain only AUR extras" bash -c \
    "for f in '$PKG'/installer/packages/*.aur; do while read -r line; do line=\${line%%#*}; for t in \$line; do case \"\$t\" in quickshell-git|swayosd-git|bibata-cursor-theme|mpvpaper|networkmanager-dmenu-git) ;; *) exit 1 ;; esac; done; done < \"\$f\"; done"

check "build-packages imports the AUR desktop extras" bash -c \
    "grep -Fq 'AUR_EXTRAS=(' '$PKG/tools/build-packages.sh' && grep -Fq 'import_arch_package' '$PKG/tools/build-packages.sh' && grep -Fq 'KAVRION_AUR_PREBUILT_DIR' '$PKG/tools/build-packages.sh'"
check "build-packages lists all AUR desktop extras" bash -c \
    "for p in quickshell-git swayosd-git bibata-cursor-theme mpvpaper networkmanager-dmenu-git; do grep -Fq \"\$p\" '$PKG/tools/build-packages.sh' || exit 1; done"
check "build-packages supports signed repositories and public key export" bash -c \
    "grep -Fq 'KAVRION_REPO_SIGN_KEY' '$PKG/tools/build-packages.sh' && grep -Fq 'repo-add --sign' '$PKG/tools/build-packages.sh' && grep -Fq 'kavrion.pub' '$PKG/tools/build-packages.sh' && grep -Fq 'KAVRION_REQUIRE_SIGNED_REPO' '$PKG/tools/build-packages.sh'"
check "build-packages respects CARGO_TARGET_DIR" bash -c \
    "grep -Fq 'CARGO_TARGET_DIR' '$PKG/tools/build-packages.sh' && grep -Fq 'export CARGO_TARGET_DIR=\"\$target_dir\"' '$PKG/tools/build-packages.sh'"

check "installer runs post-install validation" grep -q 'validate_target "\$MNT"' "$PKG/installer/install.sh"
check "validation failure aborts the installation" \
    grep -q 'post-install validation failed' "$PKG/installer/install.sh"
check "system provisioning failures are fatal" \
    bash -c "! grep -q 'system provisioning reported errors' '$PKG/installer/install.sh'"
check "user provisioning failures are fatal" \
    bash -c "! grep -q 'user provisioning reported errors' '$PKG/installer/install.sh'"
check "configurator requests NetworkManager choice" \
    grep -q 'Enable NetworkManager on first boot' "$PKG/installer/configurator.sh"
check "configurator offers GNOME" grep -Fq 'GNOME' "$PKG/installer/configurator.sh"
check "ISO has a bash login hook for xinstall" \
    test -s "$PKG/iso/airootfs/root/.bash_profile"
check "ISO autologin drop-in exists for tty1" \
    test -s "$PKG/iso/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf"
check "installer guard exists and is sourced by xinstall" \
    bash -c "test -s '$PKG/installer/guard.sh' && grep -q 'guard.sh' '$PKG/installer/xinstall'"
check "installer refuses installed systems by default" \
    grep -q 'kavrion_require_live_environment' "$PKG/installer/install.sh"
check "installer requires xpm-aur from the local repo" \
    grep -Fq 'local tools=(xpm xpkg xpm-aur)' "$PKG/installer/install.sh"
check "installer installs AUR packages via xpm-aur as the user" \
    grep -Fq '/usr/bin/xpm-aur -S --aur --needed --noconfirm' "$PKG/installer/install.sh"
check "installer passes the no-alpm-hooks dir through sudo" \
    grep -Fq 'XPM_ALPM_HOOKS_DIRS=/run/xpm/no-alpm-hooks' "$PKG/installer/install.sh"
check "installer declares the AUR sudoers env_keep rule" \
    grep -Fq 'Defaults env_keep += "XPM_ALPM_HOOKS_DIRS"' "$PKG/installer/install.sh"
check "installer removes the temporary AUR sudoers drop-in" \
    grep -Fq 'rm -f "$AUR_SUDOERS_DROPIN"' "$PKG/installer/install.sh"
check "installer parses sibling .aur desktop lists" \
    grep -Fq '${f%.x86_64}.aur' "$PKG/installer/install.sh"
check "installer installs desktop AUR packages via xpm-aur" \
    grep -Fq 'install_desktop_aur_packages' "$PKG/installer/install.sh"
check "installer has a signed local prebuilt fallback for offline AUR extras" \
    grep -Fq 'aur_local_prebuilt_available' "$PKG/installer/install.sh"
check "installer cleans stale xpm transaction lock before xpm-aur" \
    grep -Fq 'rm -f "$MNT/var/lib/xpm/transaction.lock"' "$PKG/installer/install.sh"
check "AUR tool failure is reported without aborting by default" \
    grep -Fq 'continuing without them' "$PKG/installer/install.sh"
check "validation requires xpm-aur in the package list" \
    grep -Fq 'kavrion-scripts xpm xpkg xpm-aur)' "$PKG/installer/validate.sh"
check "validation requires the xpm-aur executable" \
    grep -Fq '/usr/bin/xpm-aur' "$PKG/installer/validate.sh"
check "validation runs xpm-aur --version" \
    grep -Fq '/usr/bin/xpm-aur --version' "$PKG/installer/validate.sh"
check "validation supports .aur package lists" \
    grep -Fq 'aur_list=' "$PKG/installer/validate.sh"

# --- production xpm configuration (generated TOML) -------------------------
# shellcheck source=../installer/xpm_conf.sh
source "$PKG/installer/xpm_conf.sh"
CONF_INSTALL="$TMP/xpm-install.conf"
CONF_TARGET="$TMP/xpm-target.conf"
CONF_OFFLINE="$TMP/xpm-offline.conf"
kavrion_write_xpm_conf "$CONF_INSTALL" "/mnt" "file:///run/kavrion/repo" ""
kavrion_write_xpm_conf "$CONF_TARGET" "/" "file:///var/lib/kavrion/repo" ""
kavrion_write_xpm_conf "$CONF_OFFLINE" "/mnt" "file:///run/kavrion/repo" "file:///srv/offline-arch"

if python3 - "$CONF_INSTALL" "$CONF_TARGET" "$CONF_OFFLINE" <<'PY'
import sys, tomllib
install, target, offline = (tomllib.loads(open(p, encoding="utf-8").read()) for p in sys.argv[1:4])
allowed_hosts = ("geo.mirror.pkgbuild.com", "fastly.mirror.pkgbuild.com",
                 "mirror.rackspace.com", "mirrors.kernel.org")
for name, cfg in (("install", install), ("target", target), ("offline", offline)):
    opts = cfg["options"]
    assert opts["sig_level"] == "required", (name, opts.get("sig_level"))
    assert opts["database_sig_level"] == "required", (name, opts.get("database_sig_level"))
    assert opts["alpm_hooks"] is False, name
    assert opts["arch_repositories"] is True, name
    assert opts["arch_mirrors"], name
    assert opts["scriptlet_allowlist"], name
    assert opts["gpg_dir"].endswith("/etc/xpm/gnupg"), (name, opts["gpg_dir"])
    assert opts["arch_keyring_dir"].endswith("/etc/pacman.d/gnupg"), (name, opts["arch_keyring_dir"])
    for mirror in opts["arch_mirrors"]:
        assert any(h in mirror for h in allowed_hosts), mirror
        assert "10.0.2.2" not in mirror and "1819" not in mirror, mirror
    repos = {r["name"]: r for r in cfg["repo"]}
    assert repos["kavrion"]["sig_level"] == "required", name
    assert repos["kavrion"]["database_sig_level"] == "required", name
    expected = ["file:///var/lib/kavrion/repo"] if name == "target" else ["file:///run/kavrion/repo"]
    assert repos["kavrion"]["server"] == expected, (name, repos["kavrion"])
    if name != "offline":
        for repo in ("core", "extra", "multilib"):
            assert repo in repos, (name, repo)
            assert repos[repo]["sig_level"] == "required", (name, repo)
            assert repos[repo]["database_sig_level"] == "optional", (name, repo)
            assert all("10.0.2.2" not in s for s in repos[repo]["server"]), (name, repo)
assert "arch" not in install["repo"]
assert offline["repo"][1]["name"] == "arch"
assert offline["repo"][1]["server"] == ["file:///srv/offline-arch"]
assert offline["repo"][1]["sig_level"] == "required"
assert offline["repo"][1]["database_sig_level"] == "optional"
assert install["options"]["parallel_downloads"] == 32
assert install["options"]["root_dir"] == "/mnt"
assert target["options"]["root_dir"] == "/"
assert target["options"]["db_path"] == "/var/lib/xpm"
assert install["options"]["db_path"] == "/mnt/var/lib/xpm"
for doc in (open(sys.argv[1], encoding="utf-8").read(), open(sys.argv[2], encoding="utf-8").read(),
            open(sys.argv[3], encoding="utf-8").read()):
    assert '"never"' not in doc, doc
PY
then
    check "generated xpm.conf is signed, production-safe and uses Arch mirrors" true
else
    check "generated xpm.conf is signed, production-safe and uses Arch mirrors" false
fi
check "installer has no insecure signature fallback or literal systemd version" bash -c \
    "! grep -Eq 'X_KAVRION_INSECURE|sig_level = \"never\"|database_sig_level = \"never\"|262\\.2-1' '$PKG/installer/install.sh' '$PKG/installer/validate.sh'"
check "installer refuses unsigned Kavrion repositories" grep -Fq 'preflight_kavrion_repo' "$PKG/installer/install.sh"
check "installer configures xpm + Arch keyrings" bash -c \
    "grep -Fq 'prepare_keyrings' '$PKG/installer/install.sh' && grep -Fq 'refresh_target_keyring' '$PKG/installer/install.sh' && grep -Fq 'pubring.kbx' '$PKG/installer/install.sh'"
check "systemd branding is version-agnostic" bash -c \
    "grep -Fq 'brand_systemd_binary' '$PKG/installer/install.sh' && grep -Fq -- '-[0-9]+-arch' '$PKG/installer/install.sh' && ! grep -Fq '262.2-1-arch' '$PKG/installer/install.sh'"
check "systemd branding accepts one- or multi-component versions" bash -c \
    "printf '263-1-arch\n262.3-1-arch\n' | grep -Eo '[0-9]+(\.[0-9]+)*-[0-9]+-arch' | tr '\n' ' ' | grep -Fq '263-1-arch 262.3-1-arch ' && ! printf '263-1-kavr\n' | grep -Eq '[0-9]+(\.[0-9]+)*-[0-9]+-arch'"
check "validation checks -kavr version without hardcoding 262.2" bash -c \
    "grep -Fq 'systemd version branded -kavr' '$PKG/installer/validate.sh' && ! grep -Fq '262.2-1-kavr' '$PKG/installer/validate.sh'"

check "installer finalizes update-done state relative to /usr" bash -c \
    "grep -Fq 'finalize_update_state' '$PKG/installer/install.sh' && grep -Fq 'systemd-update-done' '$PKG/installer/install.sh' && grep -Fq 'arch-chroot \"\$MNT\" touch /usr' '$PKG/installer/install.sh'"
check "installer runs update-done after provisioning and boot install" bash -c \
    "awk '/^provision_system\$/{p=NR} /^install_boot\$/{b=NR} /^finalize_update_state\$/{f=NR} /^validate_target /{v=NR} END{exit !(p<b && b<f && f<v)}' '$PKG/installer/install.sh'"
check "validation checks update-done stamps" bash -c \
    "grep -Fq '/etc/.updated marks update-done complete' '$PKG/installer/validate.sh' && grep -Fq '/var/.updated marks update-done complete' '$PKG/installer/validate.sh'"
check "validation checks the temporary AUR sudoers drop-in is removed" \
    grep -Fq 'temporary AUR sudoers drop-in removed' "$PKG/installer/validate.sh"
check "validation checks Hyprland shell and XWayland" bash -c \
    "grep -Fq 'quickshell installed' '$PKG/installer/validate.sh' && grep -Fq 'Xwayland binary installed' '$PKG/installer/validate.sh' && grep -Fq 'hyprland enables XWayland' '$PKG/installer/validate.sh'"
check "validation checks Hyprland desktop extras" bash -c \
    "grep -Fq 'swayosd server installed' '$PKG/installer/validate.sh' && grep -Fq 'Bibata cursor theme installed' '$PKG/installer/validate.sh' && grep -Fq 'mpvpaper installed' '$PKG/installer/validate.sh' && grep -Fq 'networkmanager-dmenu installed' '$PKG/installer/validate.sh'"
check "validation checks Hyprland portals and session units" bash -c \
    "grep -Fq 'hyprland portal config installed' '$PKG/installer/validate.sh' && grep -Fq 'hyprland-session target installed' '$PKG/installer/validate.sh' && grep -Fq 'dbus user units installed' '$PKG/installer/validate.sh'"
check "validation checks swayosd system unit masked for Hyprland" \
    grep -Fq 'swayosd input backend masked' "$PKG/installer/validate.sh"
check "installer masks swayosd libinput backend for Hyprland" bash -c \
    "grep -Fq 'systemctl mask swayosd-libinput-backend.service' '$PKG/installer/install.sh' && ! grep -Fq 'systemctl enable swayosd-libinput-backend.service' '$PKG/installer/install.sh'"
check "hyprland-install masks swayosd libinput backend" bash -c \
    "grep -Fq 'systemctl mask swayosd-libinput-backend.service' '$PKG/scripts/tools/hyprland-install.sh' && ! grep -Fq 'systemctl enable swayosd-libinput-backend.service' '$PKG/scripts/tools/hyprland-install.sh'"
check "hyprland config explicitly enables XWayland" bash -c \
    "grep -A2 -F 'xwayland = {' '$PKG/scripts/config/equisdots/hyprland/config/hypr/settings.lua' | grep -Fq 'enabled = true'"
check "vendored quickshell plugin SDK is present" bash -c \
    "test -s '$PKG/scripts/config/equisdots/shell/core/sdk/qmldir' && test -s '$PKG/scripts/config/equisdots/shell/core/sdk/PluginHost.qml' && test -s '$PKG/scripts/config/equisdots/shell/core/sdk/SettingsStore.qml'"
check "vendored plugin SDK keeps its Apache-2.0 license" bash -c \
    "grep -q 'Apache License' '$PKG/scripts/config/equisdots/shell/core/sdk/LICENSE' && grep -q 'Apache-2.0' '$PKG/scripts/config/equisdots/shell/core/sdk/NOTICE'"
check "quickshell plugin registry snapshot is valid empty JSON" bash -c \
    "python3 -c \"import json; d=json.load(open('$PKG/scripts/config/equisdots/shell/plugins-registry.json')); assert d['version']==1 and d['plugins']==[]\""
check "default wallpaper is bundled" \
    test -s "$PKG/scripts/config/equisdots/hyprland/config/hypr/wallpapers/kavrion-default.png"
check "hyprland-install seeds plugins registry and wallpaper cache" bash -c \
    "grep -Fq 'ensure_plugins_registry' '$PKG/scripts/tools/hyprland-install.sh' && grep -Fq 'ensure_default_wallpaper' '$PKG/scripts/tools/hyprland-install.sh' && grep -Fq 'current_wallpaper.png' '$PKG/scripts/tools/hyprland-install.sh'"
check "hyprland-install writes the davinci wrapper to the real script" bash -c \
    "grep -Fq 'exec \"\$BASE/davinci/davinci.sh\"' '$PKG/scripts/tools/hyprland-install.sh' && ! grep -Fq 'davincix/davincix.sh' '$PKG/scripts/tools/hyprland-install.sh'"
check "hyprland-install deploys vendored plugins into ui/plugins and hypr/plugins" \
    grep -Fq 'deploy_offline_plugin' "$PKG/scripts/tools/hyprland-install.sh"
check "hyprland-install pins default online refs and xwww version" bash -c \
    "grep -Fq 'X_HYPR_REF=\"\${X_HYPR_REF:-v1.0.0}\"' '$PKG/scripts/tools/hyprland-install.sh' && grep -Fq 'XWWW_VERSION=\"\${XWWW_VERSION:-v0.13.2}\"' '$PKG/scripts/tools/hyprland-install.sh'"
check "xwww installer refuses unverified downloads and pins source tag" bash -c \
    "grep -Fq 'refusing unverified download' '$PKG/scripts/config/equisdots/dots/scripts/install-xwww.sh' && grep -Fq -- '--branch \"\$VERSION\"' '$PKG/scripts/config/equisdots/dots/scripts/install-xwww.sh'"
check "quickshell autostart has software backend fallback" \
    grep -Eq 'QT_QUICK_BACKEND.*software' "$PKG/scripts/config/equisdots/hyprland/config/hypr/autostart.lua"
check "quickshell startup helper is present and executable" bash -c \
    "test -x '$PKG/scripts/config/equisdots/hyprland/scripts/quickshell-start.sh' && grep -q 'QT_QUICK_BACKEND.*software' '$PKG/scripts/config/equisdots/hyprland/scripts/quickshell-start.sh' && grep -Fq 'quickshell-start.sh' '$PKG/scripts/config/equisdots/hyprland/config/hypr/autostart.lua'"
check "software backend disables blur safely" bash -c \
    "test -s '$PKG/scripts/config/equisdots/hyprland/config/hypr/lib/backend.lua' && grep -q 'is_software' '$PKG/scripts/config/equisdots/hyprland/config/hypr/settings.lua' && grep -q 'is_software' '$PKG/scripts/config/equisdots/hyprland/config/hypr/layers.lua' && grep -q 'disable_logs' '$PKG/scripts/config/equisdots/hyprland/config/hypr/settings.lua'"
check "validation checks plugin SDK, registry and wallpaper" bash -c \
    "grep -Fq 'quickshell plugin SDK deployed' '$PKG/installer/validate.sh' && grep -Fq 'quickshell plugin registry present' '$PKG/installer/validate.sh' && grep -Fq 'default wallpaper deployed for the user' '$PKG/installer/validate.sh' && grep -Fq 'quickshell software backend fallback configured' '$PKG/installer/validate.sh'"
check "x kernel sync writes timeout 0" \
    grep -Fq 'timeout 0' "$PKG/scripts/bin/x-kernel-sync.sh"
check "build-packages packages xpm-aur" \
    grep -Fq 'build_tool_package xpm-aur' "$PKG/tools/build-packages.sh"
check "xpm-aur declares runtime dependencies" bash -c \
    "grep -Fq 'xpm>=0.1.0-30' '$PKG/tools/build-packages.sh' && grep -Fq 'arch-install-scripts' '$PKG/tools/build-packages.sh' && grep -Fq 'base-devel: build AUR packages' '$PKG/tools/build-packages.sh'"

# --- SDDM Wayland / sessions / keyboard helpers ----------------------------
# shellcheck source=../installer/desktop.sh
source "$PKG/installer/desktop.sh"
DESKTOP_ROOT="$TMP/desktop-root"
mkdir -p "$DESKTOP_ROOT/usr/bin"
desktop_checks_ok=1
for spec in "hyprland hyprland.desktop /usr/bin/start-hyprland" \
            "sway sway.desktop /usr/bin/sway" \
            "niri niri.desktop /usr/bin/niri" \
            "kde plasma.desktop /usr/bin/startplasma-wayland" \
            "gnome gnome.desktop /usr/bin/gnome-session"; do
    read -r dname sfile sexec <<< "$spec"
    kavrion_write_desktop_system "$DESKTOP_ROOT" "$dname" "br-abnt2"
    grep -Fq "Exec=$sexec" "$DESKTOP_ROOT/usr/share/wayland-sessions/$sfile" || desktop_checks_ok=0
    grep -Fq 'Option "XkbLayout" "br"' "$DESKTOP_ROOT/etc/X11/xorg.conf.d/00-keyboard.conf" || desktop_checks_ok=0
    grep -Fq 'Option "XkbVariant" "abnt2"' "$DESKTOP_ROOT/etc/X11/xorg.conf.d/00-keyboard.conf" || desktop_checks_ok=0
    if [[ "$dname" != "gnome" ]]; then
        grep -Fq 'DisplayServer=wayland' "$DESKTOP_ROOT/etc/sddm.conf.d/10-kavrion-wayland.conf" || desktop_checks_ok=0
        grep -Fq 'CompositorCommand=' "$DESKTOP_ROOT/etc/sddm.conf.d/10-kavrion-wayland.conf" || desktop_checks_ok=0
    fi
done
check "desktop helper writes SDDM Wayland config, session entries and XKB from KEYMAP" test "$desktop_checks_ok" -eq 1
KDE_ROOT="$TMP/kde-root"
mkdir -p "$KDE_ROOT/usr/bin"
kavrion_write_desktop_system "$KDE_ROOT" kde us
check "KDE SDDM uses kwin_wayland compositor" \
    bash -c "grep -Fq 'CompositorCommand=kwin_wayland' '$KDE_ROOT/etc/sddm.conf.d/10-kavrion-wayland.conf'"
check "keymap uk maps to XKB layout gb" bash -c \
    "source '$PKG/installer/desktop.sh'; kavrion_xkb_for_keymap uk; test \"\$KAVRION_XKB_LAYOUT\" = gb && test \"\$KAVRION_XKB_VARIANT\" = ''"
check "installer passes KEYMAP/locale/desktop to provisioning" bash -c \
    "grep -Fq 'KAVRION_DESKTOP=\"\$DESKTOP\"' '$PKG/installer/install.sh' && grep -Fq 'KAVRION_KEYMAP=\"\$KEYMAP\"' '$PKG/installer/install.sh'"
check "validation supports all desktops" bash -c \
    "for d in sway hyprland niri kde gnome; do grep -Fq \"        \$d)\" '$PKG/installer/validate.sh' || exit 1; done"

# --- user provisioning: keyboard/locale desktop configs --------------------
USER_TMP="$TMP/user-home"
mkdir -p "$USER_TMP" "$TMP/empty-skel" "$TMP/empty-config"
if HOME="$USER_TMP" X_SKEL_DIR="$TMP/empty-skel" X_CONFIG_SEED="$TMP/empty-config" \
   KAVRION_DESKTOP=hyprland KAVRION_KEYMAP=es KAVRION_LOCALE=es_ES.UTF-8 \
   bash "$PKG/scripts/install/user-seed.sh" >/dev/null 2>&1; then
    check "user provisioning seeds environment.d locale/keyboard" bash -c \
        "grep -q '^LANG=es_ES.UTF-8\$' '$USER_TMP/.config/environment.d/10-kavrion-locale.conf' && grep -q '^XKB_DEFAULT_LAYOUT=es\$' '$USER_TMP/.config/environment.d/10-kavrion-locale.conf'"
    check "user provisioning writes Hyprland keyboard override" bash -c \
        "grep -q 'kb_layout = \"es\"' '$USER_TMP/.config/hypr/config/user-keyboard.lua'"
else
    check "user provisioning seeds environment.d locale/keyboard" false
    check "user provisioning writes Hyprland keyboard override" false
fi
HOME="$USER_TMP" X_SKEL_DIR="$TMP/empty-skel" X_CONFIG_SEED="$TMP/empty-config" \
    KAVRION_DESKTOP=sway KAVRION_KEYMAP=uk \
    bash "$PKG/scripts/install/user-seed.sh" >/dev/null 2>&1 || true
check "user provisioning writes Sway keyboard config" bash -c \
    "grep -q 'xkb_layout \"gb\"' '$USER_TMP/.config/sway/config'"
HOME="$USER_TMP" X_SKEL_DIR="$TMP/empty-skel" X_CONFIG_SEED="$TMP/empty-config" \
    KAVRION_DESKTOP=niri KAVRION_KEYMAP=br-abnt2 \
    bash "$PKG/scripts/install/user-seed.sh" >/dev/null 2>&1 || true
check "user provisioning writes Niri keyboard config" bash -c \
    "grep -q 'layout \"br\"' '$USER_TMP/.config/niri/config.kdl' && grep -q 'variant \"abnt2\"' '$USER_TMP/.config/niri/config.kdl'"
check "hyprland settings no longer hardcodes es layout" bash -c \
    "! grep -Eq 'kb_layout[[:space:]]*=[[:space:]]*\"es\"' '$PKG/scripts/config/equisdots/hyprland/config/hypr/settings.lua' && grep -Fq 'XKB_DEFAULT_LAYOUT' '$PKG/scripts/config/equisdots/hyprland/config/hypr/settings.lua'"
check "hyprland config loads user-keyboard override" \
    grep -Fq 'config.user-keyboard' "$PKG/scripts/config/equisdots/hyprland/config/hypr/hyprland.lua"
check "volume listener does not call masked swayosd" bash -c \
    "! grep -Fq 'swayosd-client' '$PKG/scripts/config/equisdots/hyprland/scripts/volume_listener.sh' && ! grep -Fq 'volume_listener.sh' '$PKG/scripts/config/equisdots/hyprland/config/hypr/autostart.lua'"
check "hyprland autostart prefers hyprpolkitagent" \
    grep -Fq 'hyprpolkitagent' "$PKG/scripts/config/equisdots/hyprland/config/hypr/autostart.lua"

# --- provisioning scripts ---------------------------------------------------
check "post-install writes X identity without x-release-apply" \
    grep -Fq 'X release identity written' "$PKG/scripts/install/post-install.sh"
check "login provisioning writes DNS drop-in and enables getty" bash -c \
    "grep -Fq '10-kavrion-dns.conf' '$PKG/scripts/install/login.sh' && grep -Fq 'getty@tty1.service' '$PKG/scripts/install/login.sh'"
check "hardware provisioning preserves hwdb and masks the rebuild" bash -c \
    "grep -Fq 'systemd-hwdb-update.service' '$PKG/scripts/install/hardware.sh' && grep -Fq '/etc/udev/hwdb.bin' '$PKG/scripts/install/hardware.sh'"

# --- kernel update/sync/rollback and autoinstall ----------------------------
check "kernel sync verifies KBI before replacing the boot default" bash -c \
    "grep -Fq 'verify_kbi' '$PKG/scripts/bin/x-kernel-sync.sh' && grep -Fq 'KBI verification failed' '$PKG/scripts/bin/x-kernel-sync.sh'"
check "kernel sync backs up entry/loader and writes previous fallback" bash -c \
    "grep -Fq 'kavrion.conf.bak' '$PKG/scripts/bin/x-kernel-sync.sh' && grep -Fq 'kavrion-previous.conf' '$PKG/scripts/bin/x-kernel-sync.sh' && grep -Fq 'loader.conf.bak' '$PKG/scripts/bin/x-kernel-sync.sh'"
check "kernel sync supports offline staging" bash -c \
    "grep -Fq -- '--stage' '$PKG/scripts/bin/x-kernel-sync.sh' && grep -Fq 'PENDING' '$PKG/scripts/bin/x-kernel-sync.sh'"
check "x update preflights ESP/stage before upgrading packages" bash -c \
    "awk '/BOOT_MODE=\"\"/{p=NR} /x_pkg_upgrade/{u=NR} END{exit !(p && u && p<u)}' '$PKG/scripts/bin/x-update.sh'"
check "x update stages the boot image when the ESP is unavailable" bash -c \
    "grep -Fq -- '--stage' '$PKG/scripts/bin/x-update.sh' && grep -Fq 'xkernel_refresh_current 1' '$PKG/scripts/bin/x-update.sh'"
check "x kernel rollback verifies target before switching default" bash -c \
    "grep -Fq 'xkernel_kbi_valid' '$PKG/scripts/bin/x-kernel-rollback.sh' && grep -Fq 'kavrion-previous.conf' '$PKG/scripts/bin/x-kernel-rollback.sh'"
check "x kernel list reports versions, boot entry and staged updates" bash -c \
    "grep -Fq 'boot-entry:' '$PKG/scripts/bin/x-kernel-list.sh' && grep -Fq 'staged:' '$PKG/scripts/bin/x-kernel-list.sh'"
check "x info reports kernel, KBI state and boot entry" bash -c \
    "grep -Fq 'kbi-state:' '$PKG/scripts/bin/x-info.sh' && grep -Fq 'boot-entry:' '$PKG/scripts/bin/x-info.sh'"
check "kavrion-kernel-sync falls back to offline staging and fails loudly" bash -c \
    "grep -Fq -- '--stage' '$PKG/kavrion-kernel-sync' && grep -Fq 'exit 1' '$PKG/kavrion-kernel-sync'"
check "kernel .INSTALL propagates sync failure" \
    grep -Fq 'return 1' "$PKG/kavrion-kernel.install"
check "autoinstall service uses triggering OR conditions" bash -c \
    "grep -Fq 'ConditionKernelCommandLine=|kavrion.auto=1' '$PKG/installer/kavrion-autoinstall.service' && grep -Fq 'ConditionKernelCommandLine=|xauto=1' '$PKG/installer/kavrion-autoinstall.service'"
check "network setup uses official mirrors and DHCP/DNS configuration" bash -c \
    "grep -Fq 'geo.mirror.pkgbuild.com' '$PKG/installer/network.sh' && grep -Fq 'ethernet' '$PKG/installer/network.sh'"

# --- legacy ISO marking and build-packages signing -------------------------
check "mkarchiso ISO profile is marked legacy and points at mkxiso" bash -c \
    "grep -Fq 'LEGACY' '$PKG/iso/build-iso.sh' && grep -Fq 'mkxiso' '$PKG/iso/build-iso.sh' && grep -Fq 'LEGACY' '$PKG/iso/profiledef.sh'"
check "legacy ISO live xpm config has no insecure signature level" bash -c \
    "! grep -Eq 'sig_level = \"never\"|database_sig_level = \"never\"|10\\.0\\.2\\.2:1819' '$PKG/iso/build-iso.sh'"


check "installer dry-run rejects option-looking extra packages" bash -c \
    "sed 's/\"encryption\":\"no\"/\"encryption\":\"no\",\"extra_packages\":\"-evil\"/' '$JSON' >'$TMP/extra-dash.json' && ! X_INSTALL_JSON='$TMP/extra-dash.json' X_DRY=1 bash '$PKG/installer/install.sh' >/dev/null 2>&1"
DRY_LABELS="$(X_INSTALL_JSON="$JSON" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
if grep -Eq 'Arch mirrors|Arch packages' <<<"$DRY_LABELS"; then
    check "installer dry-run labels avoid Arch branding" false
else
    check "installer dry-run labels avoid Arch branding" true
fi
check "installer writes X identity files" bash -c \
    "grep -Fq 'NAME=\"X\"' '$PKG/installer/install.sh' && grep -Fq 'ID=x' '$PKG/installer/install.sh' && grep -Fq 'X (Kavrion)' '$PKG/installer/install.sh' && ! grep -Fq 'NAME=\"X Linux\"' '$PKG/installer/install.sh'"
check "installer sets firmware boot description to X" \
    grep -Fq -- '--efi-boot-option-description="X"' "$PKG/installer/install.sh"
check "installer brands systemd udevd and shared libraries" bash -c \
    "grep -Fq 'systemd-udevd' '$PKG/installer/install.sh' && grep -Fq 'libsystemd-shared-' '$PKG/installer/install.sh' && grep -Fq 'libsystemd-core-' '$PKG/installer/install.sh'"
check "installer rechecks network before partitioning" \
    grep -Fq 'network dropped; reconnecting before touching' "$PKG/installer/install.sh"
check "installer captures all output in the interactive log" \
    grep -Fq 'exec > >(tee -a "$LOG") 2>&1' "$PKG/installer/install.sh"
check "installer creates journal-less ext4 root for Kavrion" bash -c \
    "grep -Fq 'mkfs.ext4 -F -L kavrion-root -E revision=1' '$PKG/installer/install.sh' && grep -Fq '^has_journal' '$PKG/installer/install.sh' && grep -Fq 'dumpe2fs -h' '$PKG/installer/install.sh'"
check "installer terminates target processes before unmounting" bash -c \
    "grep -Fq 'process_uses_target' '$PKG/installer/install.sh' && grep -Fq 'kill -KILL' '$PKG/installer/install.sh' && grep -Fq 'unmount_target' '$PKG/installer/install.sh'"
check "installer does not recursively bind live /sys or /dev into target" bash -c \
    "! grep -Eq 'mount --rbind (/sys|/dev|/proc) \"\$MNT' '$PKG/installer/install.sh' && grep -Fq 'mount -t sysfs sysfs' '$PKG/installer/install.sh' && grep -Fq 'mount -t proc proc' '$PKG/installer/install.sh' && grep -Fq 'mount --make-rprivate' '$PKG/installer/install.sh'"
check "installer makes / private before mounting the target" bash -c \
    "grep -Fq 'mount --make-rprivate /' '$PKG/installer/install.sh'"
check "installer validates X branding in os-release and issue" bash -c \
    "grep -Fq '^ID=x' '$PKG/installer/validate.sh' && grep -Fq 'carries X identity' '$PKG/installer/validate.sh' && grep -Fq 'X (Kavrion)' '$PKG/installer/validate.sh'"
check "installer validates boot entry title has no Linux branding" \
    grep -Fq 'KBI boot entry title has no Linux branding' "$PKG/installer/validate.sh"
check "kernel sync/rollback entry titles use X (Kavrion)" bash -c \
    "grep -Fq 'title   X (Kavrion %s)' '$PKG/scripts/bin/x-kernel-sync.sh' && grep -Fq 'title   X (Kavrion previous %s)' '$PKG/scripts/bin/x-kernel-sync.sh' && grep -Fq 'title   X (Kavrion %s)' '$PKG/scripts/bin/x-kernel-rollback.sh' && ! grep -Eq 'Kavrion Linux|X Linux' '$PKG/scripts/bin/x-kernel-sync.sh' '$PKG/scripts/bin/x-kernel-rollback.sh'"
check "virtualization list includes full QEMU/OVMF/TPM tooling" bash -c \
    "for p in qemu-desktop qemu-system-aarch64 edk2-ovmf edk2-aarch64 virt-manager swtpm dmidecode; do grep -qx \"\$p\" '$PKG/installer/packages/virtualization.x86_64' || exit 1; done"
check "ui requires a terminal for gum and cancels safely" bash -c \
    "grep -Fq '[[ -t 0 && -t 1 ]]' '$PKG/installer/ui.sh' && grep -Fq 'selection cancelled' '$PKG/installer/ui.sh'"
check "configurator default hostname follows X brand" \
    grep -Fq 'Hostname (default: x)' "$PKG/installer/configurator.sh"
check "configurator checks dualboot free space" \
    grep -Fq 'free region on $DISK' "$PKG/installer/configurator.sh"
check "autoinstall sources ui and sets X_AUTO before network" bash -c \
    "grep -Fq 'source \"\$DIR/ui.sh\"' '$PKG/installer/autoinstall.sh' && awk '/export X_AUTO=1/{a=NR} /network_setup/{n=NR} END{exit !(a && n && a<n)}' '$PKG/installer/autoinstall.sh'"
check "autoinstall sanitizes archiso cmdline debug output" bash -c \
    "grep -Fq 'sanitize_cmdline' '$PKG/installer/autoinstall.sh' && ! grep -Fq 'dbg \"cmdline: \$(cat /proc/cmdline)' '$PKG/installer/autoinstall.sh'"
check "autoinstall reads wifi credentials from JSON" \
    grep -Fq 'wifi_ssid' "$PKG/installer/autoinstall.sh"

# --- interactive configurator execution (plain UI with mocked tools) ------
MOCK_BIN="$TMP/mock-bin"
mkdir -p "$MOCK_BIN"
cat > "$MOCK_BIN/lsblk" <<'MOCK'
#!/bin/sh
case "$*" in
  *"-dno NAME,SIZE,TYPE"*) printf 'vda 45G disk\n' ;;
  *"-no PKNAME"*) ;;
  *"-bno SIZE"*) printf '48318382080\n' ;;
  *) exit 1 ;;
esac
MOCK
cat > "$MOCK_BIN/findmnt" <<'MOCK'
#!/bin/sh
exit 1
MOCK
cat > "$MOCK_BIN/blockdev" <<'MOCK'
#!/bin/sh
case "$1" in
  --getsize64) printf '48318382080\n' ;;
  --getss) printf '512\n' ;;
  *) exit 1 ;;
esac
MOCK
cat > "$MOCK_BIN/sgdisk" <<'MOCK'
#!/bin/sh
case "$1" in
  -F) printf '2048\n' ;;
  -E) printf '94371840\n' ;;
  *) exit 0 ;;
esac
MOCK
chmod +x "$MOCK_BIN"/*
CONF_OUT="$TMP/configurator.json"
if printf '1\n1\n2\n1\n2\n2\n2\nmyhost\nalice\nsecret\nsecret\n2\n2\ncowsay neovim\ny\nn\ny\n' | \
    PATH="$MOCK_BIN:$PATH" X_INSTALL_PLAIN=1 X_CONFIG_OUT="$CONF_OUT" \
    bash "$PKG/installer/configurator.sh" >"$TMP/configurator.out" 2>&1; then
    check "configurator interactive plain flow completes" test -s "$CONF_OUT"
    if python3 - "$CONF_OUT" <<'PY_RUN'
import json, sys
cfg = json.load(open(sys.argv[1]))
assert cfg["disk"] == "/dev/vda", cfg
assert cfg["mode"] == "wipe", cfg
assert cfg["esp_size"] == "4", cfg
assert cfg["language"] == "es" and cfg["locale"] == "es_ES.UTF-8", cfg
assert cfg["keyboard"] == "es", cfg
assert cfg["timezone"] == "Europe/Madrid", cfg
assert cfg["hostname"] == "myhost", cfg
assert cfg["username"] == "alice" and cfg["password"] == "secret", cfg
assert cfg["profile"] == "core", cfg
assert cfg["desktop"] == "sway", cfg
assert cfg["extra_packages"] == "cowsay neovim", cfg
assert cfg["virtualization"] == "yes", cfg
assert cfg["networkmanager"] == "no", cfg
assert cfg["backend"] == "xpm", cfg
assert cfg["kernel"] == "kavrion-kernel", cfg
assert cfg["bootloader"] == "systemd-boot", cfg
assert cfg["encryption"] == "no", cfg
PY_RUN
    then
        check "configurator writes every selected option to JSON" true
    else
        check "configurator writes every selected option to JSON" false
    fi
else
    check "configurator interactive plain flow completes" false
    check "configurator writes every selected option to JSON" false
fi
check "configurator output avoids X Linux branding" bash -c \
    "! grep -Fq 'X Linux' '$TMP/configurator.out' && grep -Fq 'X uses an ext4 root' '$TMP/configurator.out'"
if X_INSTALL_PLAIN=1 PATH="$MOCK_BIN:$PATH" X_CONFIG_OUT="$TMP/cancelled.json" \
    bash "$PKG/installer/configurator.sh" </dev/null >/dev/null 2>&1; then
    check "configurator EOF/cancel aborts safely" false
else
    check "configurator EOF/cancel aborts safely" bash -c "! test -e '$TMP/cancelled.json'"
fi
if printf '1\n1\n1\n2\n2\n2\n2\nx\nx\nsecret\nsecret\n1\n1\n-bad\n' | \
    X_INSTALL_PLAIN=1 PATH="$MOCK_BIN:$PATH" X_CONFIG_OUT="$TMP/bad-extra.json" \
    bash "$PKG/installer/configurator.sh" >/dev/null 2>&1; then
    check "configurator rejects option-looking extra packages" false
else
    check "configurator rejects option-looking extra packages" bash -c "! test -e '$TMP/bad-extra.json'"
fi
if printf '1\n1\n1\n1\n1\n1\n1\nx\nx\nsecret\nsecret\n2\n1\n\nn\ny\nn\n' | \
    X_INSTALL_PLAIN=1 PATH="$MOCK_BIN:$PATH" X_CONFIG_OUT="$TMP/wipe-cancel.json" \
    bash "$PKG/installer/configurator.sh" >/dev/null 2>&1; then
    check "configurator respects wipe confirmation cancel" false
else
    check "configurator respects wipe confirmation cancel" bash -c "! test -e '$TMP/wipe-cancel.json'"
fi


for desktop in none sway hyprland niri kde gnome; do
    sed "s/\"desktop\":\"none\"/\"desktop\":\"$desktop\"/; s/\"virtualization\":\"no\"/\"virtualization\":\"yes\"/" "$JSON" > "$TMP/desk-$desktop.json"
    OUT_DESK="$(X_INSTALL_JSON="$TMP/desk-$desktop.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
    if grep -Fq "desktop: $desktop" <<<"$OUT_DESK" && grep -Fq 'virt: yes' <<<"$OUT_DESK"; then
        check "dry-run accepts desktop $desktop with virtualization" true
    else
        check "dry-run accepts desktop $desktop with virtualization" false
    fi
done
sed 's/"mode":"wipe"/"mode":"dualboot"/; s/"esp_size":"2"/"esp_size":"10"/; s/"desktop":"none"/"desktop":"niri"/' "$JSON" > "$TMP/dual.json"
OUT_DUAL="$(X_INSTALL_JSON="$TMP/dual.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "dry-run reports dualboot plan" grep -Fq 'disk:       /dev/vda (dualboot)' <<<"$OUT_DUAL"
check "dry-run reports manual ESP size" grep -Fq 'esp:        10 GiB' <<<"$OUT_DUAL"
sed 's/"desktop":"none"/"desktop":"hyprland"/; s/"profile":"full"/"profile":"core"/' "$JSON" > "$TMP/hypr-core.json"
OUT_HYPR_CORE="$(X_INSTALL_JSON="$TMP/hypr-core.json" X_DRY=1 bash "$PKG/installer/install.sh" 2>&1)"
check "dry-run reports 25 GiB root for core + Wayland desktop" \
    grep -Fq 'space:      25 GiB root + 2 GiB ESP' <<<"$OUT_HYPR_CORE"

# Interactive dualboot flow with mocked free space.
if printf '1\n2\n1\n1\n1\nx\nx\nsecret\nsecret\n2\n1\n\nn\ny\ny\n' | \
    X_INSTALL_PLAIN=1 PATH="$MOCK_BIN:$PATH" X_CONFIG_OUT="$TMP/dual-config.json" \
    bash "$PKG/installer/configurator.sh" >"$TMP/dual-config.out" 2>&1; then
    if python3 - "$TMP/dual-config.json" <<'PY_RUN'
import json, sys
cfg = json.load(open(sys.argv[1]))
assert cfg["mode"] == "dualboot", cfg
assert cfg["esp_size"] == "2", cfg
assert cfg["profile"] == "core" and cfg["desktop"] == "none", cfg
assert cfg["networkmanager"] == "yes", cfg
PY_RUN
    then
        check "configurator dualboot flow skips ESP prompt and writes plan" true
    else
        check "configurator dualboot flow skips ESP prompt and writes plan" false
    fi
else
    check "configurator dualboot flow skips ESP prompt and writes plan" false
    tail -5 "$TMP/dual-config.out" >&2 || true
fi
# Disk too small for the selected profile fails before touching disk.
SMALL_BIN="$TMP/small-bin"
mkdir -p "$SMALL_BIN"
cp "$MOCK_BIN"/* "$SMALL_BIN/"
cat > "$SMALL_BIN/blockdev" <<'MOCK'
#!/bin/sh
case "$1" in
  --getsize64) printf '21474836480\n' ;;
  --getss) printf '512\n' ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$SMALL_BIN/blockdev"
if printf '1\n1\n1\n1\n1\n1\nx\nx\nsecret\nsecret\n1\n3\n\nn\ny\ny\n' | \
    X_INSTALL_PLAIN=1 PATH="$SMALL_BIN:$PATH" X_CONFIG_OUT="$TMP/small.json" \
    bash "$PKG/installer/configurator.sh" >"$TMP/small.out" 2>&1; then
    check "configurator rejects disk too small for full + Hyprland" false
else
    if grep -Fq 'is too small' "$TMP/small.out" && [[ ! -e "$TMP/small.json" ]]; then
        check "configurator rejects disk too small for full + Hyprland" true
    else
        check "configurator rejects disk too small for full + Hyprland" false
    fi
fi

# Clean target unmount guards: private propagation, keyring agent cleanup and
# detection of target-bound Unix sockets via cmdline/maps.
check "installer makes / private before mounting the target" \
    grep -Fq 'mount --make-rprivate /' "$PKG/installer/install.sh"
check "installer kills pacman keyring gpg-agent after prepare_keyrings" \
    grep -Fq 'gpgconf --homedir "$pac_gpg" --kill all' "$PKG/installer/install.sh"
check "installer kills target keyring gpg-agents before unmount" \
    grep -Fq 'gpgconf --homedir "$home" --kill all' "$PKG/installer/install.sh"
check "target process scan checks mmap paths" \
    grep -Fq '"$proc/maps"' "$PKG/installer/install.sh"
check "target process scan checks cmdline arguments" \
    grep -Fq 'mapfile -d' "$PKG/installer/install.sh"

if [[ "$FAIL" -ne 0 ]]; then
    echo "installer-test: failures detected"
    exit 1
fi
echo "installer-test: OK"

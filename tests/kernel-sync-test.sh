#!/usr/bin/env bash
# Headless tests for the Kavrion KBI builder (x kernel sync), staged updates
# and rollback. Uses a fake ESP, the real release kernel when available, and
# never touches the real /boot or /usr/lib/kavrion.
set -euo pipefail

PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${KAVRION_WORKSPACE:-$(cd "$PKG/../.." && pwd)}"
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

TARGET_DIR="${CARGO_TARGET_DIR:-$WORKSPACE/target}"
PE_SRC="${X_KERNEL_TEST_PE:-$TARGET_DIR/x86_64-unknown-uefi/release/kernel-uefi.efi}"
if [[ ! -f "$PE_SRC" && -f "$WORKSPACE/target/x86_64-unknown-uefi/release/kernel-uefi.efi" ]]; then
    PE_SRC="$WORKSPACE/target/x86_64-unknown-uefi/release/kernel-uefi.efi"
fi
if [[ ! -f "$PE_SRC" || ! -x "$(command -v objcopy || true)" ]]; then
    echo "kernel-sync-test: skip (missing PE kernel or objcopy; build with cargo xtask uefi --release)"
    exit 0
fi

INITRD="$TMP/initramfs.cpio"
printf 'kavrion-initramfs-test\n' > "$INITRD"

KAV="$TMP/root/usr/lib/kavrion/kernel"
KDIR="$KAV/0.1.0-kavrion"
ESP="$TMP/esp"
STAGE="$TMP/stage"
mkdir -p "$KDIR" "$ESP" "$STAGE"
cp -f "$PE_SRC" "$KDIR/kernel.efi"
cp -f "$INITRD" "$KDIR/initramfs.cpio"
printf '0.1.0\n' > "$KDIR/version"
printf 'kavrion-kernel\n' > "$KDIR/pkgbase"

export X_KERNEL_KAVRION_DIR="$KAV"
export X_KERNEL_ESP_DIR="$ESP"
export X_KERNEL_STAGE_DIR="$STAGE"
export X_KERNEL_SYNC_ALLOW_NONROOT=1
export X_KERNEL_CMDLINE="root=UUID=test rw"

KBI="$ESP/EFI/Linux/kavrion-0.1.0.efi"
bash "$PKG/scripts/bin/x-kernel-sync.sh" > "$TMP/sync.out" 2>&1
check "KBI built without current symlink" test -s "$KBI"
check "current symlink is created when missing" bash -c \
    "test -L '$KAV/current' && test \"\$(readlink '$KAV/current')\" = '0.1.0-kavrion'"
check "KBI is a PE32+ EFI application" bash -c "file '$KBI' | grep -q 'PE32+ executable for EFI'"
check "KBI has the .kavrion section" bash -c "objdump -h '$KBI' | grep -q '[.]kavrion '"
check "KBI is still an EFI application" bash -c "objdump -p '$KBI' | grep -q 'Subsystem[[:space:]]*0000000a'"
cp -f "$KBI" "$TMP/kbi-inspect.efi"
objcopy --dump-section .kavrion="$TMP/kbi.initrd" "$TMP/kbi-inspect.efi"
check ".kavrion matches initramfs.cpio" cmp -s "$INITRD" "$TMP/kbi.initrd"
check "initramfs staged for the UEFI fallback" cmp -s "$INITRD" "$ESP/EFI/BOOT/initramfs.cpio"
check "boot entry uses the KBI" grep -q '^efi     /EFI/Linux/kavrion-0.1.0.efi$' "$ESP/loader/entries/kavrion.conf"
check "boot entry keeps the cmdline" grep -q '^options root=UUID=test rw$' "$ESP/loader/entries/kavrion.conf"
check "loader.conf defaults to kavrion.conf" grep -q '^default kavrion.conf$' "$ESP/loader/loader.conf"
check "loader.conf has timeout 0" grep -q '^timeout 0$' "$ESP/loader/loader.conf"

# Older Kavrion images wrote timeout 3; a sync must normalize both keys and
# back up the previous loader.conf/entry.
printf 'default arch.conf\ntimeout 3\nconsole-mode max\nauto-entries no\n' > "$ESP/loader/loader.conf"
cp -f "$KBI" "$ESP/EFI/Linux/kavrion-0.0.9.efi"
bash "$PKG/scripts/bin/x-kernel-sync.sh" > "$TMP/sync-loader.out" 2>&1
check "sync normalizes an old loader.conf to kavrion.conf + timeout 0" bash -c \
    "grep -q '^default kavrion.conf$' '$ESP/loader/loader.conf' && grep -q '^timeout 0$' '$ESP/loader/loader.conf'"
check "sync preserves other loader.conf settings" \
    grep -q '^auto-entries no$' "$ESP/loader/loader.conf"
check "sync backs up the previous loader.conf and boot entry" bash -c \
    "test -f '$ESP/loader/loader.conf.bak' && test -f '$ESP/loader/entries/kavrion.conf.bak'"
check "sync keeps the previous KBI and writes a fallback entry" bash -c \
    "test -s '$ESP/EFI/Linux/kavrion-0.0.9.efi' && grep -q '^efi     /EFI/Linux/kavrion-0.0.9.efi$' '$ESP/loader/entries/kavrion-previous.conf'"

HASH="$(sha256sum "$KBI" | cut -d' ' -f1)"
bash "$PKG/scripts/bin/x-kernel-sync.sh" > "$TMP/sync2.out" 2>&1
check "second sync keeps the KBI unchanged" test "$(sha256sum "$KBI" | cut -d' ' -f1)" = "$HASH"
bash "$PKG/scripts/bin/x-kernel-sync.sh" --dry-run > "$TMP/dry.out" 2>&1
check "dry-run reports the KBI is up to date" grep -q 'KBI is up to date' "$TMP/dry.out"

check "x kernel list finds the KBI" \
    bash -c "'$PKG/scripts/bin/x-kernel-list.sh' | grep -q '0.1.0 (KBI:'"
check "x kernel list reports the boot entry and fallback" bash -c \
    "'$PKG/scripts/bin/x-kernel-list.sh' | grep -q 'boot-entry:' && '$PKG/scripts/bin/x-kernel-list.sh' | grep -q 'fallback:'"
check "x info agrees with x kernel list on KBI state" bash -c \
    "'$PKG/scripts/bin/x-info.sh' | grep -q 'kbi-state: valid' && '$PKG/scripts/bin/x-info.sh' | grep -q 'boot-entry:'"

# --- offline staging --------------------------------------------------------
bash "$PKG/scripts/bin/x-kernel-sync.sh" --stage > "$TMP/stage.out" 2>&1
check "staged sync writes the KBI into the stage tree" test -s "$STAGE/EFI/Linux/kavrion-0.1.0.efi"
check "staged sync verifies the embedded initramfs" bash -c \
    "objcopy --dump-section .kavrion='$TMP/stage.initrd' '$STAGE/EFI/Linux/kavrion-0.1.0.efi' && cmp -s '$INITRD' '$TMP/stage.initrd'"
check "staged sync writes fallback initramfs and boot entry" bash -c \
    "cmp -s '$INITRD' '$STAGE/EFI/BOOT/initramfs.cpio' && test -s '$STAGE/loader/entries/kavrion.conf'"
check "staged sync leaves a PENDING marker" test -s "$STAGE/PENDING"
check "x kernel list reports the staged pending update" bash -c \
    "'$PKG/scripts/bin/x-kernel-list.sh' | grep -q 'staged: kavrion-0.1.0.efi (pending'"
bash "$PKG/scripts/bin/x-kernel-sync.sh" > "$TMP/sync3.out" 2>&1
check "applying a live sync clears the staged PENDING marker" test ! -e "$STAGE/PENDING"

# --- failure before switching the boot default ------------------------------
OLD_HASH="$(sha256sum "$KBI" | cut -d' ' -f1)"
OLD_ENTRY="$(cat "$ESP/loader/entries/kavrion.conf")"
BAD_DIR="$KAV/0.2.0-kavrion"
mkdir -p "$BAD_DIR"
printf 'not a PE image\n' > "$BAD_DIR/kernel.efi"
cp -f "$INITRD" "$BAD_DIR/initramfs.cpio"
printf '0.2.0\n' > "$BAD_DIR/version"
printf 'kavrion-kernel\n' > "$BAD_DIR/pkgbase"
ln -sfn 0.2.0-kavrion "$KAV/current"
if bash "$PKG/scripts/bin/x-kernel-sync.sh" > "$TMP/bad.out" 2>&1; then
    check "invalid kernel fails the KBI sync" false
else
    check "invalid kernel fails the KBI sync" true
fi
check "failed sync leaves the previous KBI intact" test "$(sha256sum "$KBI" | cut -d' ' -f1)" = "$OLD_HASH"
check "failed sync leaves the boot entry and default intact" bash -c \
    "test \"\$(cat '$ESP/loader/entries/kavrion.conf')\" = \"\$1\" && grep -q '^default kavrion.conf$' '$ESP/loader/loader.conf'" _ "$OLD_ENTRY"
check "failed sync does not install a KBI for the broken version" test ! -e "$ESP/EFI/Linux/kavrion-0.2.0.efi"

# --- second valid version and rollback --------------------------------------
rm -rf "$BAD_DIR"
GOOD2="$KAV/0.2.0-kavrion"
mkdir -p "$GOOD2"
cp -f "$PE_SRC" "$GOOD2/kernel.efi"
printf 'kavrion-initramfs-0.2.0\n' > "$GOOD2/initramfs.cpio"
printf '0.2.0\n' > "$GOOD2/version"
printf 'kavrion-kernel\n' > "$GOOD2/pkgbase"
ln -sfn 0.2.0-kavrion "$KAV/current"
bash "$PKG/scripts/bin/x-kernel-sync.sh" > "$TMP/sync-0.2.out" 2>&1
check "second kernel version builds its own KBI" test -s "$ESP/EFI/Linux/kavrion-0.2.0.efi"
check "boot entry switches to the new KBI" grep -q '^efi     /EFI/Linux/kavrion-0.2.0.efi$' "$ESP/loader/entries/kavrion.conf"
check "previous KBI becomes the fallback entry" grep -q '^efi     /EFI/Linux/kavrion-0.1.0.efi$' "$ESP/loader/entries/kavrion-previous.conf"
check "x kernel list shows both versions with current marker" bash -c \
    "'$PKG/scripts/bin/x-kernel-list.sh' | grep -q '0.1.0-kavrion' && '$PKG/scripts/bin/x-kernel-list.sh' | grep -q '0.2.0-kavrion (current)'"

bash "$PKG/scripts/bin/x-kernel-rollback.sh" --to 0.1.0 > "$TMP/rollback.out" 2>&1
check "rollback switches current back to 0.1.0" bash -c \
    "test \"\$(readlink '$KAV/current')\" = '0.1.0-kavrion'"
check "rollback switches the boot entry to the verified 0.1.0 KBI" bash -c \
    "grep -q '^efi     /EFI/Linux/kavrion-0.1.0.efi$' '$ESP/loader/entries/kavrion.conf' && grep -q '^options root=UUID=test rw$' '$ESP/loader/entries/kavrion.conf'"
check "rollback keeps 0.2.0 as fallback and backs up the previous entry" bash -c \
    "grep -q '^efi     /EFI/Linux/kavrion-0.2.0.efi$' '$ESP/loader/entries/kavrion-previous.conf' && grep -q '^efi     /EFI/Linux/kavrion-0.2.0.efi$' '$ESP/loader/entries/kavrion.conf.bak'"
check "rollback normalizes loader.conf timeout and default" bash -c \
    "grep -q '^default kavrion.conf$' '$ESP/loader/loader.conf' && grep -q '^timeout 0$' '$ESP/loader/loader.conf'"
if bash "$PKG/scripts/bin/x-kernel-rollback.sh" --to 9.9.9 > "$TMP/rollback-bad.out" 2>&1; then
    check "rollback to a missing version fails" false
else
    check "rollback to a missing version fails" true
fi
check "failed rollback leaves the default pointing at 0.1.0" \
    grep -q '^efi     /EFI/Linux/kavrion-0.1.0.efi$' "$ESP/loader/entries/kavrion.conf"

if [[ "$FAIL" -eq 0 ]]; then
    echo "kernel-sync-test: OK"
else
    echo "kernel-sync-test: failures detected"
    exit 1
fi

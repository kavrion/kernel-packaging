#!/usr/bin/env bash
# Self-contained checks for sb-sign.sh. No root, no network, no QEMU.
#
# The signing tests need openssl, sbsign and sbverify. They are located in
# PATH or under SB_TOOLS_DIR (DIR, DIR/bin or DIR/usr/bin). When they are not
# available the signing tests are skipped with a message; syntax checks still
# run and pass. Set SB_TEST_REQUIRE=1 to turn the skip into a failure.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
script="./sb-sign.sh"

fail() {
  echo "sb-sign-test: FAIL: $*" >&2
  exit 1
}

find_tool() {
  local name="$1" candidate
  if [[ -n "${SB_TOOLS_DIR:-}" ]]; then
    for candidate in \
      "$SB_TOOLS_DIR/$name" \
      "$SB_TOOLS_DIR/bin/$name" \
      "$SB_TOOLS_DIR/usr/bin/$name"; do
      if [[ -x "$candidate" ]]; then
        printf '%s' "$candidate"
        return 0
      fi
    done
  fi
  command -v "$name" 2>/dev/null || return 1
}

echo "== sb-sign syntax =="
bash -n "$script"

echo "== sb-sign argument handling =="
"$script" --help >/dev/null
if "$script" >/dev/null 2>&1; then
  fail "running without a command must fail"
fi
if "$script" sign >/dev/null 2>&1; then
  fail "sign without an image must fail"
fi
if "$script" unknown-command >/dev/null 2>&1; then
  fail "unknown command must fail"
fi

sbsign="$(find_tool sbsign || true)"
sbverify="$(find_tool sbverify || true)"
openssl="$(find_tool openssl || true)"
if [[ -z "$sbsign" || -z "$sbverify" || -z "$openssl" ]]; then
  if [[ "${SB_TEST_REQUIRE:-0}" == "1" ]]; then
    fail "missing signing tools (sbsign=$sbsign sbverify=$sbverify openssl=$openssl)"
  fi
  echo "sb-sign-test: SKIP signing tests (install sbsigntools/openssl or set SB_TOOLS_DIR)"
  exit 0
fi
if ! command -v python3 >/dev/null 2>&1; then
  fail "python3 is required to build the minimal PE fixture"
fi

export SBSIGN="$sbsign"
export SBVERIFY="$sbverify"
export OPENSSL="$openssl"

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

# Minimal PE32+ EFI application: enough for sbsign to parse and append the
# Authenticode certificate table, and for sbverify to check the signature.
python3 - "$tmp/unsigned.efi" <<'PY'
import struct
import sys
from pathlib import Path

dos = bytearray(0x80)
dos[0:2] = b"MZ"
struct.pack_into("<I", dos, 0x3C, 0x80)
pe = bytearray(b"PE\0\0")
pe += struct.pack("<HHIIIHH", 0x8664, 1, 0, 0, 0, 0xF0, 0x0022)
opt = bytearray()
opt += struct.pack("<HBBIIIII", 0x20B, 14, 0, 0x200, 0, 0, 0x1000, 0x1000)
opt += struct.pack(
    "<QIIHHHHHHIIIIHHQQQQII",
    0x10000000, 0x1000, 0x200, 6, 0, 0, 0, 6, 0,
    0, 0x2000, 0x200, 0, 10, 0, 0x100000, 0x1000, 0x100000, 0x1000, 0, 16,
)
opt += bytes(16 * 8)
pe += opt
pe += struct.pack(
    "<8sIIIIIIHHI",
    b".text\0\0\0", 1, 0x1000, 0x200, 0x200, 0, 0, 0, 0, 0x60000020,
)
data = dos + pe
data += bytes(0x200 - len(data))
data += b"\xC3" + bytes(0x1FF)
Path(sys.argv[1]).write_bytes(data)
PY

echo "== sb-sign keygen =="
"$script" keygen --dir "$tmp/keys" >/dev/null
for name in pk kek db; do
  [[ -s "$tmp/keys/$name.key" ]] || fail "missing $name.key"
  [[ -s "$tmp/keys/$name.crt" ]] || fail "missing $name.crt"
  mode="$(stat -c '%a' "$tmp/keys/$name.key")"
  [[ "$mode" == "600" ]] || fail "$name.key mode is $mode, expected 600"
done
if "$script" keygen --dir "$tmp/keys" >/dev/null 2>&1; then
  fail "keygen must refuse to overwrite existing keys without --force"
fi
"$script" keygen --dir "$tmp/keys" --force >/dev/null

echo "== sb-sign explicit output =="
cp "$tmp/unsigned.efi" "$tmp/original.efi"
if "$script" sign --key "$tmp/keys/db.key" --cert "$tmp/keys/db.crt" \
    "$tmp/unsigned.efi" >/dev/null 2>&1; then
  fail "sign without --output/--in-place must fail"
fi
cmp -s "$tmp/unsigned.efi" "$tmp/original.efi" \
  || fail "input was modified without an explicit output mode"

"$script" sign --key "$tmp/keys/db.key" --cert "$tmp/keys/db.crt" \
  --output "$tmp/signed.efi" "$tmp/unsigned.efi" >/dev/null
cmp -s "$tmp/unsigned.efi" "$tmp/original.efi" \
  || fail "input was modified when signing to --output"
[[ -s "$tmp/signed.efi" ]] || fail "signed output missing"
"$script" verify --cert "$tmp/keys/db.crt" "$tmp/signed.efi" >/dev/null
if "$script" verify --cert "$tmp/keys/db.crt" "$tmp/unsigned.efi" >/dev/null 2>&1; then
  fail "verify must reject the unsigned image"
fi
if "$script" sign --key "$tmp/keys/db.key" --cert "$tmp/keys/db.crt" \
    --output "$tmp/unsigned.efi" "$tmp/unsigned.efi" >/dev/null 2>&1; then
  fail "sign must reject --output equal to the input"
fi

echo "== sb-sign in-place =="
cp "$tmp/unsigned.efi" "$tmp/inplace.efi"
"$script" sign --key "$tmp/keys/db.key" --cert "$tmp/keys/db.crt" \
  --in-place "$tmp/inplace.efi" >/dev/null
"$script" verify --cert "$tmp/keys/db.crt" "$tmp/inplace.efi" >/dev/null
if cmp -s "$tmp/inplace.efi" "$tmp/unsigned.efi"; then
  fail "--in-place did not modify the image"
fi
out="$("$script" sign --key "$tmp/keys/db.key" --cert "$tmp/keys/db.crt" \
  --in-place "$tmp/inplace.efi")"
[[ "$out" == *"already signed"* ]] || fail "second in-place sign did not report already signed"

echo "sb-sign-test: ok"

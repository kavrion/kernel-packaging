#!/usr/bin/env bash
# Sign or verify UEFI images (kernel PE or KBI) for Secure Boot.
#
# Subcommands:
#   keygen  create a throwaway/lab PK, KEK and db key pair set (openssl)
#   sign    sign one or more PE/COFF images with sbsign and verify the result
#   verify  verify one or more PE/COFF images with sbverify
#
# The script never modifies an input image unless `--in-place` is passed
# explicitly; otherwise an output path is required.
#
# Environment:
#   KERNEL_SB_KEY   default signing key  (/etc/kernel/secure-boot/db.key)
#   KERNEL_SB_CERT  default signing cert (/etc/kernel/secure-boot/db.crt)
#   SBSIGN          sbsign binary override
#   SBVERIFY        sbverify binary override
#   OPENSSL         openssl binary override
#   SB_TOOLS_DIR    optional local tool root; searches DIR, DIR/usr/bin, DIR/bin
set -euo pipefail

prog="${0##*/}"
default_key="${KERNEL_SB_KEY:-/etc/kernel/secure-boot/db.key}"
default_cert="${KERNEL_SB_CERT:-/etc/kernel/secure-boot/db.crt}"

if [[ -n "${SB_TOOLS_DIR:-}" ]]; then
  PATH="$SB_TOOLS_DIR/usr/bin:$SB_TOOLS_DIR/bin:$SB_TOOLS_DIR:$PATH"
fi
export PATH

die() {
  printf '%s: error: %s\n' "$prog" "$*" >&2
  exit 1
}

warn() {
  printf '%s: warning: %s\n' "$prog" "$*" >&2
}

usage() {
  cat <<EOF
Usage:
  $prog sign --key KEY --cert CERT (--output FILE | --in-place) IMAGE...
  $prog verify [--cert CERT] IMAGE...
  $prog keygen --dir DIR [--name PREFIX] [--days N] [--force]
  $prog --help

sign:
  Signs each IMAGE with sbsign and verifies it with sbverify.
  --output FILE   write the signed image to FILE (single image only)
  --in-place      replace IMAGE atomically (explicit opt-in)
  KEY/CERT default to KERNEL_SB_KEY / KERNEL_SB_CERT.

verify:
  Verifies IMAGE signatures against CERT (default KERNEL_SB_CERT).
  Exits non-zero if any image fails verification.

keygen:
  Creates PREFIX-pk/kek/db .key and .crt files in DIR using openssl.
  DIR must be outside version control; private keys are generated with mode
  0600. Existing files are never overwritten without --force.
  These are development/lab keys: never use them for production or commit them.

Examples:
  $prog keygen --dir cache/sb/keys
  $prog sign --key cache/sb/keys/db.key --cert cache/sb/keys/db.crt \\
      --output cache/sb/BOOTX64.signed.efi esp/EFI/BOOT/BOOTX64.EFI
  $prog verify --cert cache/sb/keys/db.crt cache/sb/BOOTX64.signed.efi
EOF
}

require_tool() {
  local name="$1" override="${2:-}" path
  if [[ -n "$override" ]]; then
    [[ -x "$override" ]] || die "$name override is not executable: $override"
    path="$override"
  else
    path="$(command -v "$name" 2>/dev/null || true)"
    [[ -n "$path" ]] || die "$name not found in PATH (install sbsigntools or set SB_TOOLS_DIR)"
  fi
  printf '%s' "$path"
}

require_file() {
  local path="$1" what="$2"
  [[ -n "$path" ]] || die "missing $what path"
  [[ -e "$path" ]] || die "$what not found: $path"
  [[ -f "$path" ]] || die "$what is not a regular file: $path"
}

check_key_mode() {
  local key="$1" mode
  mode="$(stat -c '%a' "$key" 2>/dev/null || true)"
  if [[ -n "$mode" && "$mode" =~ ^[0-9]+$ ]] && (( (8#$mode & 8#077) != 0 )); then
    warn "private key is group/world accessible (mode $mode): $key"
  fi
}

same_file() {
  local a="$1" b="$2"
  [[ -e "$a" && -e "$b" ]] && [[ "$a" -ef "$b" ]]
}

cmd_keygen() {
  local dir="" name="kavrion-lab" days=3650 force=0
  while (($#)); do
    case "$1" in
      --dir) (($# >= 2)) || die "--dir requires a value"; dir="$2"; shift 2 ;;
      --dir=*) dir="${1#*=}"; shift ;;
      --name) (($# >= 2)) || die "--name requires a value"; name="$2"; shift 2 ;;
      --name=*) name="${1#*=}"; shift ;;
      --days) (($# >= 2)) || die "--days requires a value"; days="$2"; shift 2 ;;
      --days=*) days="${1#*=}"; shift ;;
      --force) force=1; shift ;;
      -h|--help) usage; exit 0 ;;
      --) shift; break ;;
      -*) die "unknown keygen option: $1" ;;
      *) die "unexpected keygen argument: $1" ;;
    esac
  done
  (($# == 0)) || die "unexpected keygen argument: $1"
  [[ -n "$dir" ]] || die "keygen requires --dir DIR"
  [[ "$days" =~ ^[1-9][0-9]*$ ]] || die "invalid --days value: $days"
  [[ -n "$name" && "$name" != */* ]] || die "invalid --name value: $name"

  local openssl
  openssl="$(require_tool openssl "${OPENSSL:-}")"

  local names=(pk kek db) existing=() file
  for file in "${names[@]}"; do
    [[ -e "$dir/$file.key" ]] && existing+=("$dir/$file.key")
    [[ -e "$dir/$file.crt" ]] && existing+=("$dir/$file.crt")
  done
  if ((${#existing[@]} > 0)) && ((force == 0)); then
    die "refusing to overwrite existing key material (use --force): ${existing[*]}"
  fi

  (umask 077)
  mkdir -p -- "$dir"
  chmod 700 -- "$dir" 2>/dev/null || true

  local cn subject
  for file in "${names[@]}"; do
    case "$file" in
      pk) subject="PK" ;;
      kek) subject="KEK" ;;
      db) subject="db" ;;
    esac
    cn="$name $subject"
    "$openssl" req -new -x509 -newkey rsa:2048 -nodes -sha256 \
      -days "$days" -subj "/CN=$cn" \
      -addext "basicConstraints=critical,CA:TRUE" \
      -addext "keyUsage=critical,keyCertSign,cRLSign,digitalSignature" \
      -keyout "$dir/$file.key" -out "$dir/$file.crt" >/dev/null 2>&1 \
      || die "openssl failed to generate $dir/$file.key/crt"
    chmod 600 -- "$dir/$file.key"
    chmod 644 -- "$dir/$file.crt"
    printf '%s: created %s.key and %s.crt\n' "$prog" "$dir/$file" "$dir/$file"
  done
  warn "development/lab keys only; keep private keys out of version control and never use them for production"
}

cmd_sign() {
  local key="$default_key" cert="$default_cert" output="" in_place=0
  local -a images=()
  while (($#)); do
    case "$1" in
      --key) (($# >= 2)) || die "--key requires a value"; key="$2"; shift 2 ;;
      --key=*) key="${1#*=}"; shift ;;
      --cert) (($# >= 2)) || die "--cert requires a value"; cert="$2"; shift 2 ;;
      --cert=*) cert="${1#*=}"; shift ;;
      --output|-o) (($# >= 2)) || die "--output requires a value"; output="$2"; shift 2 ;;
      --output=*) output="${1#*=}"; shift ;;
      --in-place) in_place=1; shift ;;
      -h|--help) usage; exit 0 ;;
      --) shift; while (($#)); do images+=("$1"); shift; done ;;
      -*) die "unknown sign option: $1" ;;
      *) images+=("$1"); shift ;;
    esac
  done

  ((${#images[@]} > 0)) || die "sign requires at least one IMAGE"
  if ((in_place)) && [[ -n "$output" ]]; then
    die "--output and --in-place are mutually exclusive"
  fi
  if ((in_place == 0)) && [[ -z "$output" ]]; then
    die "refusing to modify the input without explicit --in-place; pass --output FILE or --in-place"
  fi
  if [[ -n "$output" ]] && ((${#images[@]} != 1)); then
    die "--output accepts exactly one IMAGE"
  fi

  require_file "$key" "key"
  require_file "$cert" "cert"
  check_key_mode "$key"

  local sbsign sbverify
  sbsign="$(require_tool sbsign "${SBSIGN:-}")"
  sbverify="$(require_tool sbverify "${SBVERIFY:-}")"

  local image dest dest_dir tmp="" rc=0
  for image in "${images[@]}"; do
    require_file "$image" "image"
    if ((in_place)); then
      dest="$image"
      if [[ -L "$image" ]]; then
        die "refusing to replace symlink in place: $image"
      fi
    else
      dest="$output"
      [[ -d "$(dirname -- "$dest")" ]] || die "output directory not found: $(dirname -- "$dest")"
      if same_file "$image" "$dest"; then
        die "output is the input image; pass --in-place explicitly: $image"
      fi
    fi
    dest_dir="$(dirname -- "$dest")"

    if "$sbverify" --cert "$cert" "$image" >/dev/null 2>&1; then
      if ((in_place)); then
        printf '%s: already signed: %s\n' "$prog" "$image"
        continue
      fi
      if same_file "$image" "$dest"; then
        printf '%s: already signed: %s\n' "$prog" "$image"
        continue
      fi
      cp -- "$image" "$dest" || die "failed to copy already signed image to $dest"
      "$sbverify" --cert "$cert" "$dest" >/dev/null 2>&1 \
        || die "verification failed after copy: $dest"
      printf '%s: already signed; copied: %s -> %s\n' "$prog" "$image" "$dest"
      continue
    fi

    tmp="$(mktemp "$dest_dir/.sb-sign.XXXXXX")" || die "cannot create temporary file in $dest_dir"
    if ! "$sbsign" --key "$key" --cert "$cert" --output "$tmp" "$image"; then
      rm -f -- "$tmp"
      tmp=""
      die "sbsign failed for $image"
    fi
    if ! "$sbverify" --cert "$cert" "$tmp" >/dev/null 2>&1; then
      rm -f -- "$tmp"
      tmp=""
      die "verification failed after signing $image"
    fi
    chmod --reference="$image" -- "$tmp" 2>/dev/null || chmod 644 -- "$tmp"
    mv -f -- "$tmp" "$dest" || { rm -f -- "$tmp"; tmp=""; die "failed to install signed image at $dest"; }
    tmp=""
    printf '%s: signed: %s\n' "$prog" "$dest"
  done
  return "$rc"
}

cmd_verify() {
  local cert="$default_cert"
  local -a images=()
  while (($#)); do
    case "$1" in
      --cert) (($# >= 2)) || die "--cert requires a value"; cert="$2"; shift 2 ;;
      --cert=*) cert="${1#*=}"; shift ;;
      -h|--help) usage; exit 0 ;;
      --) shift; while (($#)); do images+=("$1"); shift; done ;;
      -*) die "unknown verify option: $1" ;;
      *) images+=("$1"); shift ;;
    esac
  done
  ((${#images[@]} > 0)) || die "verify requires at least one IMAGE"
  require_file "$cert" "cert"
  local sbverify
  sbverify="$(require_tool sbverify "${SBVERIFY:-}")"

  local image failed=0
  for image in "${images[@]}"; do
    require_file "$image" "image"
    if "$sbverify" --cert "$cert" "$image"; then
      printf '%s: verified: %s\n' "$prog" "$image"
    else
      printf '%s: verification failed: %s\n' "$prog" "$image" >&2
      failed=1
    fi
  done
  return "$failed"
}

main() {
  if (($# == 0)); then
    usage >&2
    exit 2
  fi
  local command="$1"
  shift
  case "$command" in
    keygen) cmd_keygen "$@" ;;
    sign) cmd_sign "$@" ;;
    verify) cmd_verify "$@" ;;
    -h|--help|help) usage ;;
    *) die "unknown command: $command (use --help)" ;;
  esac
}

main "$@"

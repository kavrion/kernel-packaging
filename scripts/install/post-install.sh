#!/usr/bin/env bash
set -euo pipefail

# Post-install phase (root): final system identity and branding.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

if [[ -x /usr/bin/x-release-apply ]]; then
    /usr/bin/x-release-apply || error "post-install: x-release-apply failed"
    log "post-install: release identity applied"
    exit 0
fi

# Fallback branding when x-release-apply is not available (Kavrion package
# installs without the installer already write these files, so this is a
# no-op there and repairs missing/foreign identities on existing systems).
write_identity() {
    local file="$1"
    local mode="${2:-0644}"
    cat > "$file" <<'EOF'
NAME="Kavrion"
PRETTY_NAME="Kavrion"
ID=kavrion
VERSION="rolling"
ANSI_COLOR="38;2;0;200;255"
HOME_URL="https://kavrion.org/"
EOF
    chmod "$mode" "$file"
}
write_identity /etc/os-release
write_identity /usr/lib/os-release
if [[ ! -s /etc/issue ]] || ! grep -q '^Kavrion ' /etc/issue 2>/dev/null; then
    printf 'Kavrion \\r (\\l)\n' > /etc/issue
    chmod 0644 /etc/issue
fi
log "post-install: Kavrion release identity written (fallback)"

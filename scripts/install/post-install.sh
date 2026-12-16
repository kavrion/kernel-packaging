#!/usr/bin/env bash
set -euo pipefail

# Post-install phase (root): final system identity and branding.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"

x_require_root

if [[ -x /usr/bin/x-release-apply ]]; then
    /usr/bin/x-release-apply || warn "post-install: x-release-apply failed"
    log "post-install: release identity applied"
else
    log "post-install: x-release-apply not installed; identity left to the image"
fi

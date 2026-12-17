#!/usr/bin/env bash
set -euo pipefail

# Config phase (root): seeds /etc/skel and applies the /etc overlay.
source "$(dirname "${BASH_SOURCE[0]}")/helpers/common.sh"
source "$(dirname "${BASH_SOURCE[0]}")/helpers/sync.sh"

x_require_root

if [[ -d "$X_ROOT/skel" ]] && [[ "$(find "$X_ROOT/skel" -mindepth 1 | wc -l)" -gt 0 ]]; then
    x_copy_tree "$X_ROOT/skel" /etc/skel
    log "skel: /etc/skel seeded"
else
    log "skel: no files to seed"
fi

if [[ -d "$X_ROOT/etc" ]] && [[ "$(find "$X_ROOT/etc" -mindepth 1 ! -name README.md | wc -l)" -gt 0 ]]; then
    for entry in "$X_ROOT"/etc/*; do
        [[ -e "$entry" ]] || continue
        name="$(basename "$entry")"
        [[ "$name" == "README.md" ]] && continue
        if [[ -d "$entry" ]]; then
            x_copy_tree "$entry" "/etc/$name"
        else
            install -D -m 644 "$entry" "/etc/$name"
        fi
    done
    log "etc: overlay applied"
else
    log "etc: no drop-ins yet"
fi

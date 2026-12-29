#!/usr/bin/env bash

# Sync of configuration trees (no rsync, bash + cp).

# Copies the contents of <src> into <dest>, overwriting.
x_copy_tree() {
    local src="$1" dest="$2"
    [[ -d "$src" ]] || return 0
    mkdir -p "$dest"
    cp -a "$src/." "$dest/"
}

# Seeds <home> from <skel>: copies only what is missing, never overwriting user files.
x_seed_home() {
    local skel="$1" home="$2" p list
    [[ -d "$skel" ]] || return 0
    mkdir -p "$home"
    list="$(cd "$skel" && find . -mindepth 1 | sort)"
    printf '%s\n' "$list" | while IFS= read -r p; do
        [[ -z "$p" ]] && continue
        if [[ -e "$home/$p" || -L "$home/$p" ]]; then
            continue
        fi
        if [[ -L "$skel/$p" ]]; then
            mkdir -p "$(dirname "$home/$p")"
            ln -s "$(readlink "$skel/$p")" "$home/$p"
        elif [[ -d "$skel/$p" ]]; then
            mkdir -p "$home/$p"
        else
            install -D -m 644 "$skel/$p" "$home/$p"
        fi
    done
}

# Syncs a dotfiles tree into <dest>; differing files are backed up first.
x_sync_config() {
    local src="$1" dest="$2" ts rel from to list
    [[ -d "$src" ]] || return 0
    ts="${X_TS:-$(date +%Y%m%d%H%M%S)}"
    mkdir -p "$dest"
    list="$(cd "$src" && find . -mindepth 1 | sort)"
    printf '%s\n' "$list" | while IFS= read -r rel; do
        [[ -z "$rel" ]] && continue
        from="$src/$rel"
        to="$dest/$rel"
        if [[ -d "$from" ]]; then
            mkdir -p "$to"
            continue
        fi
        if [[ -e "$to" ]] && ! cmp -s "$from" "$to"; then
            mv "$to" "$to.bak.$ts"
        fi
        if [[ ! -e "$to" ]]; then
            mkdir -p "$(dirname "$to")"
            cp -p "$from" "$to"
        fi
    done
}

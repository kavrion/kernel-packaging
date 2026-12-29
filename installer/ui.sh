#!/usr/bin/env bash

# UI for the Kavrion installer: uses gum when running on a terminal and falls
# back to plain text prompts otherwise.

have_gum() {
    [[ "${X_INSTALL_PLAIN:-0}" == "1" ]] && return 1
    [[ -t 0 && -t 1 ]] || return 1
    command -v gum >/dev/null 2>&1
}

ask_value() {
    local var="$1" prompt="$2" value
    if have_gum; then
        value="$(gum input --placeholder "$prompt")" || value=""
    else
        printf '%s: ' "$prompt"
        IFS= read -r value || return 1
    fi
    printf -v "$var" '%s' "$value"
}

ask_password() {
    local var="$1" prompt="$2" value
    if have_gum; then
        value="$(gum input --password --placeholder "$prompt")" || value=""
    else
        printf '%s: ' "$prompt"
        IFS= read -r -s value || return 1
        printf '\n'
    fi
    printf -v "$var" '%s' "$value"
}

select_one() {
    local var="$1" prompt="$2"
    shift 2
    local items=("$@") value=""
    if (( ${#items[@]} == 0 )); then
        printf 'configurator: no choices for: %s\n' "$prompt" >&2
        return 1
    fi
    if have_gum; then
        if value="$(printf '%s\n' "${items[@]}" | gum choose --header "$prompt")"; then
            if [[ -n "$value" ]]; then
                printf -v "$var" '%s' "$value"
                return 0
            fi
        else
            printf 'configurator: selection cancelled: %s\n' "$prompt" >&2
            return 1
        fi
    fi
    while [[ -z "$value" ]]; do
        local i sel
        printf '%s\n' "$prompt"
        for i in "${!items[@]}"; do
            printf '  %d) %s\n' "$((i + 1))" "${items[$i]}"
        done
        printf 'choose (1-%d): ' "${#items[@]}"
        IFS= read -r sel || return 1
        sel="${sel:-1}"
        if [[ "$sel" =~ ^[0-9]+$ ]] && (( sel >= 1 && sel <= ${#items[@]} )); then
            value="${items[$((sel - 1))]}"
        else
            printf 'invalid choice: %s\n' "$sel" >&2
        fi
    done
    printf -v "$var" '%s' "$value"
}

confirm_yes() {
    local prompt="$1" default="${2:-n}"
    if have_gum; then
        # Use the same arrow-driven chooser as select_one: gum confirm hides
        # the focused choice on some consoles, which made users accidentally
        # accept destructive/optional defaults.
        local -a items
        local value=""
        if [[ "$default" == "y" ]]; then
            items=("Yes (recommended)" "No")
        else
            items=("No (recommended)" "Yes")
        fi
        if ! value="$(printf '%s\n' "${items[@]}" | gum choose --header "$prompt")"; then
            printf 'configurator: selection cancelled: %s\n' "$prompt" >&2
            return 1
        fi
        [[ "$value" == Yes* ]]
    else
        local resp label
        if [[ "$default" == "y" ]]; then
            label="Y/n"
        else
            label="y/N"
        fi
        printf '%s [%s]: ' "$prompt" "$label"
        IFS= read -r resp || return 1
        resp="${resp:-$default}"
        [[ "$resp" =~ ^[sSyY] ]]
    fi
}

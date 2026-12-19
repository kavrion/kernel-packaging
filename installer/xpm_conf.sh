#!/usr/bin/env bash
# Production xpm configuration writer for the Kavrion installer.
#
# Kept in its own file so installer-test.sh can validate the generated TOML
# without touching a disk. Signatures are required by default for both the
# signed Kavrion repository and official Arch packages; Arch databases stay
# optional because official Arch mirrors do not publish .db.sig files.

# Official Arch mirror templates (overridable with X_KAVRION_ARCH_MIRROR for a
# preferred first mirror; no test or private mirror is baked in).
kavrion_arch_mirrors() {
    local first="${X_KAVRION_ARCH_MIRROR:-https://geo.mirror.pkgbuild.com/\$repo/os/\$arch}"
    local mirror
    local -a mirrors=(
        "$first"
        "https://fastly.mirror.pkgbuild.com/\$repo/os/\$arch"
        "https://mirror.rackspace.com/archlinux/\$repo/os/\$arch"
        "https://mirrors.kernel.org/archlinux/\$repo/os/\$arch"
    )
    local -A seen=()
    for mirror in "${mirrors[@]}"; do
        [[ -n "${seen[$mirror]:-}" ]] && continue
        seen["$mirror"]=1
        printf '%s\n' "$mirror"
    done
}

# Emit a TOML array of Arch mirrors.
kavrion_arch_mirrors_toml() {
    local mirror
    printf '[\n'
    while IFS= read -r mirror; do
        printf '  "%s",\n' "$mirror"
    done < <(kavrion_arch_mirrors)
    printf ']'
}

# kavrion_write_xpm_conf FILE ROOT REPO_URL ARCH_REPO_URL
#
#   FILE           output path
#   ROOT           xpm root_dir ("/mnt" while installing, "/" on the target)
#   REPO_URL       signed Kavrion repository URL (empty to omit the repo)
#   ARCH_REPO_URL  when set, a single custom Arch repository (offline/tests);
#                  otherwise official Arch core/extra/multilib mirrors are used
kavrion_write_xpm_conf() {
    local file="$1" root="$2" repo_url="$3" arch_repo_url="${4:-}"
    local prefix="${root%/}"
    [[ "$prefix" == "/" ]] && prefix=""
    local db_path="$prefix/var/lib/xpm"
    local cache_dir="$prefix/var/cache/xpm/pkg"
    local log_file="$prefix/var/log/xpm.log"
    local gpg_dir="$prefix/etc/xpm/gnupg"
    local arch_keyring_dir="$prefix/etc/pacman.d/gnupg"
    local mirror

    {
        printf '[options]\n'
        printf 'root_dir = "%s"\n' "$root"
        printf 'db_path = "%s"\n' "$db_path"
        printf 'cache_dir = "%s"\n' "$cache_dir"
        printf 'log_file = "%s"\n' "$log_file"
        printf 'gpg_dir = "%s"\n' "$gpg_dir"
        printf 'arch_keyring_dir = "%s"\n' "$arch_keyring_dir"
        printf 'sig_level = "required"\n'
        printf 'database_sig_level = "required"\n'
        printf 'arch_repositories = true\n'
        printf 'arch_mirrors = %s\n' "$(kavrion_arch_mirrors_toml)"
        printf 'alpm_hooks = false\n'
        printf 'scriptlet_mode = "auto"\n'
        printf 'scriptlet_allowlist = [\n'
        local allowed
        for allowed in \
            "filesystem" "bash" "glibc" "libxcrypt" "systemd*" "pacman" \
            "archlinux-keyring" "polkit*" "dbus*" "dconf" "ca-certificates-utils" \
            "fontconfig" "gnupg" "p11-kit" "gnome-keyring" "gcr*" \
            "pipewire*" "wireplumber" "alsa-*" "gstreamer" "xorg-server*" "sddm" \
            "zsh" "git" "tar" "shadow" "sudo" "util-linux" "xdg-user-dirs" \
            "desktop-file-utils" "xdg-utils" "kavrion-*"; do
            printf '  "%s",\n' "$allowed"
        done
        printf ']\n'
        printf 'shell_integration = false\n'
        printf 'architecture = "x86_64"\n'
        printf 'color = false\n'
        printf 'check_space = true\n'
        printf 'parallel_downloads = 10\n'

        if [[ -n "$repo_url" ]]; then
            printf '\n[[repo]]\n'
            printf 'name = "kavrion"\n'
            printf 'server = [\n    "%s",\n]\n' "$repo_url"
            printf 'sig_level = "required"\n'
            printf 'database_sig_level = "required"\n'
        fi

        if [[ -n "$arch_repo_url" ]]; then
            printf '\n[[repo]]\n'
            printf 'name = "arch"\n'
            printf 'server = [\n    "%s",\n]\n' "$arch_repo_url"
            printf 'sig_level = "required"\n'
            printf 'database_sig_level = "optional"\n'
        else
            while IFS= read -r mirror; do
                printf '\n[[repo]]\n'
                printf 'name = "%s"\n' "$mirror"
                printf 'server = [\n'
                local url
                while IFS= read -r url; do
                    printf '    "%s",\n' "$url"
                done < <(kavrion_arch_mirrors)
                printf ']\n'
                printf 'sig_level = "required"\n'
                printf 'database_sig_level = "optional"\n'
            done < <(printf 'core\nextra\nmultilib\n')
        fi
    } > "$file"
}

# List package names from a package list file (comments stripped).
kavrion_read_package_list() {
    local file="$1" line token
    [[ -f "$file" ]] || return 1
    while IFS= read -r line; do
        line="${line%%#*}"
        for token in $line; do
            [[ -n "$token" ]] && printf '%s\n' "$token"
        done
    done < "$file"
}

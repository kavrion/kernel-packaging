#!/usr/bin/env bash
# x:summary=Provision the Kavrion system (root) or the user (--user)
# x:args=[--user]
# x:root=false
set -euo pipefail

X_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

USER_MODE=0
for arg in "$@"; do
    case "$arg" in
        --user) USER_MODE=1 ;;
        -h|--help)
            echo "usage: x setup [--user]"
            echo "  --user    provision the current user"
            echo "  without    provision the system as root"
            exit 0
            ;;
        *)
            echo "x setup: unknown argument '$arg' (see 'x setup --help')" >&2
            exit 1
            ;;
    esac
done

if [[ "$USER_MODE" == "1" ]]; then
    exec bash "$X_ROOT/install/user.sh"
fi

if [[ "$(id -u)" -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1; then
        exec sudo bash "$X_ROOT/install/system.sh"
    fi
    echo "x setup: requires root" >&2
    exit 1
fi
exec bash "$X_ROOT/install/system.sh"

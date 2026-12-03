#!/bin/sh
# Install bootswap system-wide from a built release binary.
# Works both from the release tarball (binary next to this script) and from
# a source checkout after `cargo build --release`.
# Usage: sudo ./install.sh [path/to/bootswap]
set -eu
HERE="$(dirname "$0")"
if [ -f "$HERE/bootswap" ]; then DEFAULT_BIN="$HERE/bootswap"; else DEFAULT_BIN="target/release/bootswap"; fi
BIN="${1:-$DEFAULT_BIN}"

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this with sudo." >&2
    exit 1
fi
if ! command -v efibootmgr >/dev/null 2>&1; then
    echo "efibootmgr is required. Install it with your package manager first." >&2
    exit 1
fi

install -Dm755 "$BIN" /usr/bin/bootswap
install -Dm644 "$HERE/io.github.bootswap.policy" /usr/share/polkit-1/actions/io.github.bootswap.policy
install -Dm644 "$HERE/bootswap-windows.desktop" /usr/share/applications/bootswap-windows.desktop
echo "Installed. Look for \"Restart into Windows\" in your app menu, or run: bootswap status"

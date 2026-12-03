#!/bin/sh
# Build the single-file Linux setup: setup.sh with bootswap and
# install-root.sh appended as a tar.gz after a marker line.
# Usage: packaging/linux/build-setup.sh path/to/bootswap output.sh
set -eu
BIN="$1"
OUT="$2"
HERE="$(dirname "$0")"
PAYLOAD="$(mktemp -d)"
trap 'rm -rf "$PAYLOAD"' EXIT
install -m755 "$BIN" "$PAYLOAD/bootswap"
install -m755 "$HERE/install-root.sh" "$PAYLOAD/install-root.sh"
{
    cat "$HERE/setup.sh"
    echo "__BOOTSWAP_PAYLOAD__"
    tar -czf - -C "$PAYLOAD" .
} >"$OUT"
chmod +x "$OUT"

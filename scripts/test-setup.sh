#!/bin/bash
# Exercise the Linux setup without touching the real system: walks the
# wizard in terminal mode against fake firmware variables, and installs and
# uninstalls into a temporary DESTDIR. Run after `cargo build --release`.
set -euo pipefail
cd "$(dirname "$0")/.."

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
BIN=target/release/bootswap
[ -x "$BIN" ] || { echo "build first: cargo build --release" >&2; exit 1; }
fails=0
check() { # check NAME COMMAND...
    if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi
}
contains() { grep -qF -- "$2" <<<"$1"; }

python3 -I scripts/fake-efivars.py "$T/efi" >/dev/null
python3 -I scripts/fake-efivars.py "$T/efi2" >/dev/null
cp "$T"/efi2/Boot0000-* "$T/efi2/Boot0004-8be4df61-93ca-11d2-aa0d-00e098032b8c"
mkdir -p "$T/empty"

wizard() { # wizard EFIVARS ANSWERS [ARGS...]
    local efi="$1" answers="$2"; shift 2
    printf "$answers" | BOOTSWAP_UI=terminal BOOTSWAP_EFIVARS="$efi" HOME="$T/home" \
        bash packaging/linux/setup.sh --dry-run "$@" 2>&1 || true
}

out="$(wizard "$T/efi" 'y\ny\ny\ny\ny\nn\n')"
check "finds the Windows entry" contains "$out" "Restart into Windows starts: Windows Boot Manager (0000)"
check "installs without password prompt" contains "$out" "--entry 0000 --password no --menu yes"
check "writes policy, launcher, manifest" contains "$out" "would write /var/lib/bootswap/installed-files"
check "offers desktop icon" contains "$out" "would create desktop icon"

out="$(wizard "$T/efi" 'y\nn\nn\nn\ny\nn\n')"
check "respects unticked options" contains "$out" "--password yes --menu no"

out="$(wizard "$T/efi2" 'y\n7\n2\ny\ny\nn\ny\nn\n')"
check "asks which Windows when there are two" contains "$out" "2) Windows Boot Manager (entry 0004)"
check "re-asks after an invalid choice" contains "$out" "Please enter a number from 1 to 2."
check "uses the chosen entry" contains "$out" "--entry 0004"

out="$(wizard "$T/empty" 'y\n')"
check "explains when no Windows is found" contains "$out" "No Windows installation was found"

out="$(wizard "$T/efi" 'n\n')"
check "cancel at welcome changes nothing" bash -c '! grep -q "would run as root" <<<"$0"' "$out"

# Real file installs into a scratch root.
DESTDIR="$T/root" bash packaging/linux/install-root.sh --bin "$BIN" --entry 000a --password no --menu yes >/dev/null
check "installs binary" test -x "$T/root/usr/bin/bootswap"
check "policy allows active user" grep -q "<allow_active>yes</allow_active>" "$T/root/usr/share/polkit-1/actions/io.github.bootswap.policy"
check "launcher uses chosen entry" grep -q "^Exec=/usr/bin/bootswap switch --entry 000A$" "$T/root/usr/share/applications/bootswap-windows.desktop"
if command -v xmllint >/dev/null; then
    check "policy is valid XML" xmllint --noout "$T/root/usr/share/polkit-1/actions/io.github.bootswap.policy"
fi
if command -v desktop-file-validate >/dev/null; then
    check "launcher is a valid desktop file" desktop-file-validate "$T/root/usr/share/applications/bootswap-windows.desktop"
fi
DESTDIR="$T/root" bash packaging/linux/install-root.sh --uninstall >/dev/null
check "uninstall removes every file" test -z "$(find "$T/root" -type f)"

BOOTSWAP_FORCE_IMMUTABLE=1 DESTDIR="$T/ro" bash packaging/linux/install-root.sh --bin "$BIN" --entry 0000 --password yes --menu no >/dev/null
check "read-only /usr: installs to /usr/local" test -x "$T/ro/usr/local/bin/bootswap"
check "read-only /usr: polkit rule in /etc" grep -q 'AUTH_ADMIN_KEEP' "$T/ro/etc/polkit-1/rules.d/49-bootswap.rules"

check "rejects a bad entry id" bash -c '! DESTDIR="$0" bash packaging/linux/install-root.sh --bin "$1" --entry "0; rm" --password no --menu no 2>/dev/null' "$T/bad" "$BIN"

# The single-file setup the release ships.
sh packaging/linux/build-setup.sh "$BIN" "$T/bootswap-setup.sh"
out="$(cd / && printf 'y\ny\ny\ny\ny\nn\n' | BOOTSWAP_UI=terminal BOOTSWAP_EFIVARS="$T/efi" HOME="$T/home" bash "$T/bootswap-setup.sh" --dry-run 2>&1 || true)"
check "single-file setup unpacks and runs" contains "$out" "dry run finished, nothing was changed"

echo
if [ "$fails" -gt 0 ]; then echo "$fails check(s) failed"; exit 1; fi
echo "all setup checks passed"

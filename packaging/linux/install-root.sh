#!/bin/bash
# System-wide half of bootswap setup. setup.sh runs this as root after
# asking its questions; it can also be run directly:
#
#   install-root.sh --bin ./bootswap --entry 0000 --password no --menu yes
#   install-root.sh --uninstall
#
# On distros with a read-only /usr (Bazzite, Fedora Atomic) bootswap goes in
# /usr/local and its permission rule in /etc/polkit-1/rules.d.
#
# --dry-run prints what would happen. DESTDIR=/some/dir installs into that
# directory instead of / (for testing; no root needed then).
set -euo pipefail

BIN="" ENTRY="" PASSWORD=yes MENU=yes MODE=install DRY_RUN=0
while [ $# -gt 0 ]; do
    case "$1" in
        --bin) BIN="$2"; shift 2 ;;
        --entry) ENTRY="$2"; shift 2 ;;
        --password) PASSWORD="$2"; shift 2 ;;
        --menu) MENU="$2"; shift 2 ;;
        --uninstall) MODE=uninstall; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        *) echo "install-root.sh: unknown option $1" >&2; exit 2 ;;
    esac
done

D="${DESTDIR:-}"
MANIFEST="/var/lib/bootswap/installed-files"
ACTION_ID="io.github.bootswap.set-next"

say() { echo "bootswap: $*"; }
die() { echo "bootswap: $*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

if [ "$(id -u)" != 0 ] && [ -z "$D" ] && [ "$DRY_RUN" = 0 ]; then
    die "this step must run as root"
fi

# ------------------------------------------------------------- uninstall --

if [ "$MODE" = uninstall ]; then
    if [ ! -f "$D$MANIFEST" ]; then
        die "no bootswap install from setup was found (nothing in $MANIFEST)"
    fi
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        if [ "$DRY_RUN" = 1 ]; then say "would remove $f"; else rm -f "$D$f"; fi
    done <"$D$MANIFEST"
    if [ "$DRY_RUN" = 0 ]; then
        rm -f "$D$MANIFEST"
        rmdir "$D/var/lib/bootswap" 2>/dev/null || true
    fi
    say "removed"
    exit 0
fi

# ---------------------------------------------------------- validation ----

[ -f "$BIN" ] || die "--bin must point at the bootswap binary"
[[ "$ENTRY" =~ ^[0-9A-Fa-f]{4}$ ]] || die "--entry must be a 4-digit boot entry id like 0000"
[[ "$PASSWORD" =~ ^(yes|no)$ ]] || die "--password must be yes or no"
[[ "$MENU" =~ ^(yes|no)$ ]] || die "--menu must be yes or no"

# --------------------------------------------------------- dependencies ---

install_packages() {
    # $@: pairs of "command package-for-apt package-for-dnf package-for-pacman package-for-zypper"
    local missing_apt=() missing_dnf=() missing_pacman=() missing_zypper=() names=()
    while [ $# -gt 0 ]; do
        if ! has "$1"; then
            names+=("$1"); missing_apt+=("$2"); missing_dnf+=("$3"); missing_pacman+=("$4"); missing_zypper+=("$5")
        fi
        shift 5
    done
    [ "${#names[@]}" -gt 0 ] || return 0
    if [ "$DRY_RUN" = 1 ] || [ -n "$D" ]; then
        say "would install missing tools: ${names[*]}"
        return 0
    fi
    say "installing ${names[*]}"
    if [ -e /run/ostree-booted ]; then
        die "${names[*]} is missing, and this system's packages can't be installed directly. Run: rpm-ostree install ${missing_dnf[*]}, restart, then run setup again."
    elif has apt-get; then
        apt-get install -y "${missing_apt[@]}"
    elif has dnf; then
        dnf install -y "${missing_dnf[@]}"
    elif has pacman; then
        pacman -S --needed --noconfirm "${missing_pacman[@]}"
    elif has zypper; then
        zypper --non-interactive install "${missing_zypper[@]}"
    else
        die "please install ${names[*]} with your package manager, then run setup again"
    fi
}

install_packages \
    efibootmgr efibootmgr efibootmgr efibootmgr efibootmgr \
    pkexec pkexec polkit polkit polkit

# ------------------------------------------------------------- location ---

# access(W_OK) fails on a read-only filesystem even for root. A dry run may
# not be root, so it guesses from whether this is an ostree-based system.
if [ "$DRY_RUN" = 1 ] && [ -z "$D" ]; then
    if [ -e /run/ostree-booted ]; then PREFIX=/usr/local; IMMUTABLE=1; else PREFIX=/usr; IMMUTABLE=0; fi
elif [ -n "$D" ] || [ -w /usr/bin ]; then
    PREFIX=/usr
    IMMUTABLE=0
elif mkdir -p /usr/local/bin 2>/dev/null && [ -w /usr/local/bin ]; then
    PREFIX=/usr/local
    IMMUTABLE=1
else
    die "neither /usr/bin nor /usr/local/bin can be written on this system, so bootswap can't be installed"
fi
[ "${BOOTSWAP_FORCE_IMMUTABLE:-0}" = 1 ] && { PREFIX=/usr/local; IMMUTABLE=1; }

TARGET="$PREFIX/bin/bootswap"
FILES=()

put() { # put MODE DEST < content
    local mode="$1" dest="$2"
    FILES+=("$dest")
    if [ "$DRY_RUN" = 1 ]; then
        say "would write $dest"
        cat >/dev/null
        return
    fi
    mkdir -p "$(dirname "$D$dest")"
    cat >"$D$dest.tmp"
    chmod "$mode" "$D$dest.tmp"
    mv -f "$D$dest.tmp" "$D$dest"
}

put 755 "$TARGET" <"$BIN"

# ------------------------------------------------------------ permission ---

if [ "$PASSWORD" = no ]; then ACTIVE=yes; RULE_RESULT=YES; else ACTIVE=auth_admin_keep; RULE_RESULT=AUTH_ADMIN_KEEP; fi

if [ "$IMMUTABLE" = 0 ]; then
    put 644 "/usr/share/polkit-1/actions/io.github.bootswap.policy" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
  "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<!-- Installed by bootswap setup. -->
<policyconfig>
  <vendor>bootswap</vendor>
  <action id="$ACTION_ID">
    <description>Choose which operating system starts on the next restart</description>
    <message>Authentication is required to choose the operating system for the next restart</message>
    <icon_name>system-reboot</icon_name>
    <defaults>
      <allow_any>auth_admin</allow_any>
      <allow_inactive>auth_admin</allow_inactive>
      <allow_active>$ACTIVE</allow_active>
    </defaults>
    <annotate key="org.freedesktop.policykit.exec.path">$TARGET</annotate>
    <annotate key="org.freedesktop.policykit.exec.argv1">set-next</annotate>
  </action>
</policyconfig>
EOF
else
    # /usr/share is read-only here, so grant pkexec for this one program
    # with a rule in /etc instead of an action file.
    put 644 "/etc/polkit-1/rules.d/49-bootswap.rules" <<EOF
// Installed by bootswap setup: let the person at the computer run
// "$TARGET set-next" to choose the next operating system.
polkit.addRule(function (action, subject) {
    if (action.id == "org.freedesktop.policykit.exec" &&
        action.lookup("program") == "$TARGET" &&
        subject.local && subject.active) {
        return polkit.Result.$RULE_RESULT;
    }
});
EOF
fi

# --------------------------------------------------------------- launcher --

if [ "$MENU" = yes ]; then
    put 644 "$PREFIX/share/applications/bootswap-windows.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Restart into Windows
GenericName=Switch operating system
Comment=Restart this PC straight into Windows, skipping the boot menu
Exec=$TARGET switch --entry $(echo "$ENTRY" | tr a-f A-F)
Icon=system-reboot
Terminal=false
Categories=System;
Keywords=windows;reboot;dual boot;anti-cheat;
EOF
fi

# Record what we installed so --uninstall removes exactly that.
printf '%s\n' "${FILES[@]}" | put 644 "$MANIFEST"

if [ "$DRY_RUN" = 1 ]; then say "dry run finished, nothing was changed"; else say "installed to $TARGET"; fi

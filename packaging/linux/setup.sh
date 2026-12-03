#!/bin/bash
# bootswap setup for Linux.
#
# Walks you through installing bootswap with dialogs (KDE or GNOME style),
# or with prompts in the terminal when there's no desktop. Asks for your
# password once, for the system-wide part of the install.
#
#   bash bootswap-setup.sh               install
#   bash bootswap-setup.sh --uninstall   remove
#   bash bootswap-setup.sh --dry-run     walk through without changing anything
#
# Environment for testing: BOOTSWAP_UI=kdialog|zenity|terminal forces a
# dialog style, BOOTSWAP_EFIVARS points bootswap at fake firmware variables.
set -euo pipefail

APP="bootswap"
TITLE="bootswap setup"
DRY_RUN=0
MODE=install
for arg in "$@"; do
    case "$arg" in
        --uninstall) MODE=uninstall ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

# ---------------------------------------------------------------- files ---

# The released bootswap-setup.sh carries its files as a tar.gz after a marker
# line. Run from a source checkout or extracted tarball, they sit next to it.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SELF="$(readlink -f "$0")"
HERE="$(dirname "$SELF")"
PAYLOAD_LINE="$(awk '/^__BOOTSWAP_PAYLOAD__$/ { print NR + 1; exit }' "$SELF")"
if [ -n "$PAYLOAD_LINE" ]; then
    tail -n +"$PAYLOAD_LINE" "$SELF" | tar -xzf - -C "$WORK"
else
    for f in bootswap install-root.sh; do
        if [ -f "$HERE/$f" ]; then cp "$HERE/$f" "$WORK/"; fi
    done
    # Source checkout: use the release build.
    if [ ! -f "$WORK/bootswap" ] && [ -f "$HERE/../../target/release/bootswap" ]; then
        cp "$HERE/../../target/release/bootswap" "$WORK/"
    fi
fi
BIN="$WORK/bootswap"
ROOT_SCRIPT="$WORK/install-root.sh"

# ----------------------------------------------------------------- UI -----

has() { command -v "$1" >/dev/null 2>&1; }

pick_ui() {
    if [ -n "${BOOTSWAP_UI:-}" ]; then echo "$BOOTSWAP_UI"; return; fi
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        case "${XDG_CURRENT_DESKTOP:-}" in
            *KDE*) if has kdialog; then echo kdialog; return; fi ;;
        esac
        if has zenity; then echo zenity; return; fi
        if has kdialog; then echo kdialog; return; fi
    fi
    if [ -t 0 ]; then echo terminal; return; fi
    echo none
}
UI="$(pick_ui)"
if [ "$UI" = none ]; then
    echo "No dialog tool (kdialog or zenity) and no terminal to ask questions in." >&2
    echo "Run this from a terminal: bash $(basename "$0")" >&2
    exit 1
fi

# Text for dialogs uses plain newlines; each backend formats it.
info() {
    case "$UI" in
        kdialog) kdialog --title "$TITLE" --msgbox "$1" ;;
        zenity) zenity --info --title "$TITLE" --width 460 --no-markup --text "$1" ;;
        *) printf '\n%s\n' "$1" ;;
    esac
}

fail() {
    case "$UI" in
        kdialog) kdialog --title "$TITLE" --error "$1" ;;
        zenity) zenity --error --title "$TITLE" --width 460 --no-markup --text "$1" ;;
        *) printf '\nError: %s\n' "$1" >&2 ;;
    esac
    exit 1
}

# yesno TEXT [YES_LABEL NO_LABEL]
yesno() {
    local yes="${2:-Yes}" no="${3:-No}"
    case "$UI" in
        kdialog) kdialog --title "$TITLE" --yes-label "$yes" --no-label "$no" --yesno "$1" ;;
        zenity) zenity --question --title "$TITLE" --width 460 --no-markup --ok-label "$yes" --cancel-label "$no" --text "$1" ;;
        *)
            local reply
            printf '\n%s\n' "$1"
            read -r -p "$yes? [Y/n] " reply || return 1
            case "$reply" in [nN]*) return 1 ;; *) return 0 ;; esac
            ;;
    esac
}

# choose TEXT TAG LABEL [TAG LABEL ...]; prints the chosen tag, first is default.
choose() {
    local text="$1"; shift
    local args=() first=1
    case "$UI" in
        kdialog)
            while [ $# -gt 0 ]; do
                args+=("$1" "$2" "$([ $first = 1 ] && echo on || echo off)"); first=0; shift 2
            done
            kdialog --title "$TITLE" --radiolist "$text" "${args[@]}"
            ;;
        zenity)
            while [ $# -gt 0 ]; do
                args+=("$([ $first = 1 ] && echo TRUE || echo FALSE)" "$1" "$2"); first=0; shift 2
            done
            zenity --list --radiolist --title "$TITLE" --width 460 --height 320 --text "$text" \
                --column "" --column "ID" --column "Name" --hide-column 2 --print-column 2 "${args[@]}"
            ;;
        *)
            # Prompts go to stderr: stdout is the answer.
            local tags=() i=1 reply
            printf '\n%s\n' "$text" >&2
            while [ $# -gt 0 ]; do
                printf '  %d) %s\n' "$i" "$2" >&2; tags+=("$1"); i=$((i + 1)); shift 2
            done
            while true; do
                read -r -p "Choose [1]: " reply || return 1
                reply="${reply:-1}"
                if [[ "$reply" =~ ^[0-9]+$ ]] && [ "$reply" -ge 1 ] && [ "$reply" -le "${#tags[@]}" ]; then
                    break
                fi
                echo "  Please enter a number from 1 to ${#tags[@]}." >&2
            done
            echo "${tags[$((reply - 1))]}"
            ;;
    esac
}

# checklist TEXT TAG LABEL on|off [...]; prints chosen tags, one per line.
checklist() {
    local text="$1"; shift
    local args=()
    case "$UI" in
        kdialog)
            kdialog --title "$TITLE" --separate-output --checklist "$text" "$@"
            ;;
        zenity)
            while [ $# -gt 0 ]; do
                args+=("$([ "$3" = on ] && echo TRUE || echo FALSE)" "$1" "$2"); shift 3
            done
            zenity --list --checklist --title "$TITLE" --width 520 --height 300 --text "$text" \
                --column "" --column "ID" --column "Option" --hide-column 2 --print-column 2 \
                --separator $'\n' "${args[@]}"
            ;;
        *)
            local reply
            printf '\n%s\n' "$text" >&2
            while [ $# -gt 0 ]; do
                if [ "$3" = on ]; then
                    read -r -p "  $2? [Y/n] " reply || return 1
                    case "$reply" in [nN]*) ;; *) echo "$1" ;; esac
                else
                    read -r -p "  $2? [y/N] " reply || return 1
                    case "$reply" in [yY]*) echo "$1" ;; esac
                fi
                shift 3
            done
            ;;
    esac
}

# Run the system-wide step as root: pkexec gives a graphical password prompt,
# sudo asks in the terminal.
as_root() {
    if [ "$DRY_RUN" = 1 ]; then
        echo "[dry run] would run as root: bash $ROOT_SCRIPT $*"
        DESTDIR="${BOOTSWAP_DESTDIR:-}" bash "$ROOT_SCRIPT" --dry-run "$@"
        return
    fi
    if [ "$(id -u)" = 0 ]; then
        bash "$ROOT_SCRIPT" "$@"
    elif [ "$UI" != terminal ] && has pkexec; then
        pkexec /bin/bash "$ROOT_SCRIPT" "$@"
    elif has sudo; then
        echo "Your password is needed to install bootswap system-wide."
        sudo /bin/bash "$ROOT_SCRIPT" "$@"
    elif has pkexec; then
        pkexec /bin/bash "$ROOT_SCRIPT" "$@"
    else
        fail "Neither pkexec nor sudo is available to install system-wide."
    fi
}

desktop_dir() {
    local d=""
    if has xdg-user-dir; then d="$(xdg-user-dir DESKTOP 2>/dev/null || true)"; fi
    if [ -z "$d" ] || [ "$d" = "$HOME" ]; then d="$HOME/Desktop"; fi
    echo "$d"
}

# ------------------------------------------------------------- uninstall --

if [ "$MODE" = uninstall ]; then
    if [ ! -f /var/lib/bootswap/installed-files ] && [ "$DRY_RUN" = 0 ]; then
        info "bootswap isn't installed by this setup on this computer, so there's nothing to remove.

If you installed it from a .deb or .rpm package, remove it with your package manager instead."
        exit 0
    fi
    yesno "Remove bootswap from this computer?

Your boot order was never changed, so there's nothing else to undo." "Remove" "Cancel" || exit 0
    as_root --uninstall || fail "Removing bootswap failed. See the messages above, or try again."
    icon="$(desktop_dir)/bootswap-windows.desktop"
    if [ -f "$icon" ] && [ "$DRY_RUN" = 0 ]; then rm -f "$icon"; fi
    info "bootswap has been removed."
    exit 0
fi

# --------------------------------------------------------------- checks ---

[ -x "$BIN" ] || chmod +x "$BIN" 2>/dev/null || true
[ -f "$BIN" ] && [ -f "$ROOT_SCRIPT" ] || fail "This setup file is incomplete. Download it again from the bootswap releases page."

if [ -z "${BOOTSWAP_EFIVARS:-}" ] && [ ! -d /sys/firmware/efi ]; then
    fail "This computer started Linux in legacy BIOS mode, not UEFI.

bootswap needs UEFI to choose the next operating system. Both Linux and Windows have to be installed in UEFI mode."
fi

for f in /usr/bin/bootswap /usr/local/bin/bootswap; do
    if [ -e "$f" ] && { { has dpkg && dpkg -S "$f" >/dev/null 2>&1; } || { has rpm && rpm -qf "$f" >/dev/null 2>&1; }; }; then
        fail "bootswap is already installed from a .deb or .rpm package.

It already has a \"Restart into Windows\" launcher. To use this setup instead, remove that package first."
    fi
done

yesno "Welcome to bootswap.

bootswap adds a \"Restart into Windows\" button that restarts this PC straight into Windows, skipping the boot menu. Your normal boot order and Secure Boot stay as they are.

This setup will:
  • find your Windows installation
  • ask a few questions
  • install bootswap (your password is needed once)" "Continue" "Cancel" || exit 0

LIST="$("$BIN" list 2>&1)" || fail "bootswap couldn't read the firmware boot entries:

$LIST"

SECURE_BOOT="$(awk -F'\t' '$1 == "secure_boot" { print $2 }' <<<"$LIST")"
mapfile -t WIN_IDS < <(awk -F'\t' '$1 == "entry" && $3 == "windows" && $4 == 1 { print $2 }' <<<"$LIST")
mapfile -t WIN_LABELS < <(awk -F'\t' '$1 == "entry" && $3 == "windows" && $4 == 1 { print $6 }' <<<"$LIST")

case "${#WIN_IDS[@]}" in
    0)
        fail "No Windows installation was found in this PC's boot entries.

Check that Windows 11 is installed on this PC in UEFI mode. If you can start Windows from your PC's boot menu but this still appears, please report it on the bootswap GitHub page."
        ;;
    1)
        ENTRY="${WIN_IDS[0]}"
        ENTRY_LABEL="${WIN_LABELS[0]}"
        ;;
    *)
        args=()
        for i in "${!WIN_IDS[@]}"; do args+=("${WIN_IDS[$i]}" "${WIN_LABELS[$i]} (entry ${WIN_IDS[$i]})"); done
        ENTRY="$(choose "More than one Windows boot entry was found. Which one should \"Restart into Windows\" start?" "${args[@]}")" || exit 0
        [ -n "$ENTRY" ] || exit 0
        for i in "${!WIN_IDS[@]}"; do [ "${WIN_IDS[$i]}" = "$ENTRY" ] && ENTRY_LABEL="${WIN_LABELS[$i]}"; done
        ;;
esac

# --------------------------------------------------------------- options --

CHOICES="$(checklist "Found: $ENTRY_LABEL (boot entry $ENTRY).

Choose what to set up:" \
    nopassword "Switch without typing your password (recommended)" on \
    menu "Add \"Restart into Windows\" to the app menu" on \
    desktop "Put a \"Restart into Windows\" icon on the desktop" on)" || exit 0

want() { grep -qx "$1" <<<"$CHOICES"; }
PASSWORD=yes; want nopassword && PASSWORD=no
MENU=no; want menu && MENU=yes
DESKTOP=no; want desktop && DESKTOP=yes

MISSING=()
has efibootmgr || MISSING+=(efibootmgr)
has pkexec || MISSING+=(pkexec)

SUMMARY="Ready to install:
  • Restart into Windows starts: $ENTRY_LABEL ($ENTRY)
  • Password when switching: $([ "$PASSWORD" = no ] && echo "not needed" || echo "required")
  • App menu launcher: $MENU
  • Desktop icon: $DESKTOP"
if [ "${#MISSING[@]}" -gt 0 ]; then
    SUMMARY+="
  • Also installs: ${MISSING[*]}"
fi
if [ "$SECURE_BOOT" = off ]; then
    SUMMARY+="

Note: Secure Boot is off. Some games' anti-cheat (Valorant, Battlefield 6, FACEIT and others) need it turned on in your PC's firmware settings to run in Windows."
fi
SUMMARY+="

Before switching for the first time:
  • Turn off Fast Startup in Windows (Control Panel > Power Options > Choose what the power buttons do).
  • Have your BitLocker recovery key handy, in case Windows asks for it."

yesno "$SUMMARY" "Install" "Cancel" || exit 0

# --------------------------------------------------------------- install --

if ! as_root --bin "$BIN" --entry "$ENTRY" --password "$PASSWORD" --menu "$MENU"; then
    fail "The install didn't finish. If you cancelled the password prompt, run setup again."
fi

# Where install-root.sh put it: /usr, or /usr/local on read-only systems.
if [ -x /usr/bin/bootswap ]; then
    PREFIX_BIN=/usr/bin/bootswap
elif [ -x /usr/local/bin/bootswap ] || [ -e /run/ostree-booted ]; then
    PREFIX_BIN=/usr/local/bin/bootswap
else
    PREFIX_BIN=/usr/bin/bootswap
fi

if [ "$DESKTOP" = yes ]; then
    icon="$(desktop_dir)/bootswap-windows.desktop"
    if [ "$DRY_RUN" = 1 ]; then
        echo "[dry run] would create desktop icon $icon running $PREFIX_BIN switch --entry $ENTRY"
    else
        mkdir -p "$(dirname "$icon")"
        cat >"$icon" <<EOF
[Desktop Entry]
Type=Application
Name=Restart into Windows
Comment=Restart this PC straight into Windows, skipping the boot menu
Exec=$PREFIX_BIN switch --entry $ENTRY
Icon=system-reboot
Terminal=false
EOF
        chmod +x "$icon"
        # GNOME only launches desktop files marked as trusted.
        if has gio; then gio set "$icon" metadata::trusted true 2>/dev/null || true; fi
    fi
fi

if yesno "bootswap is installed.

Use \"Restart into Windows\" from your app menu or desktop whenever you want to play. To go back, use \"Restart into Linux\" in Windows (install bootswap there too).

Restart into Windows now?" "Restart now" "Later"; then
    if [ "$DRY_RUN" = 1 ]; then
        echo "[dry run] would run: bootswap switch --entry $ENTRY"
    else
        "$PREFIX_BIN" switch --entry "$ENTRY" || fail "Couldn't restart into Windows. Try the \"Restart into Windows\" launcher, or run: bootswap status"
    fi
fi
exit 0

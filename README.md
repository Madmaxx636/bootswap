# bootswap

Restart straight into your other operating system with one click.

bootswap is for people who dual boot Linux and Windows 11, usually because a
game's kernel-level anti-cheat only runs on Windows. Click **Restart into
Windows** on Linux, or **Restart into Linux** on Windows, and the PC reboots
directly into the other system. No boot menu, no mashing F12.

## How it works

Every UEFI PC has a one-time setting called `BootNext`. bootswap sets it to
the other OS's boot entry and restarts. After that one boot the firmware goes
back to your normal boot order, which bootswap never changes.

- **Secure Boot stays on.** Many anti-cheat systems require it on Windows 11.
  bootswap doesn't touch Secure Boot keys or your bootloader.
- **Works with any Linux bootloader** (GRUB, systemd-boot, rEFInd, Limine),
  because it goes through the firmware, not the bootloader.
- **No drivers or background services.** On Windows it's an ordinary program
  that writes one firmware variable and restarts.

## Install

Download from the [releases page](https://github.com/Madmaxx636/bootswap/releases).
Each release lists SHA-256 checksums for every file. Install bootswap on
**both** systems: Linux gets "Restart into Windows", Windows gets "Restart
into Linux".

### Linux: setup wizard (recommended)

Download `bootswap-*-linux-setup.sh` and run it:

```sh
bash ~/Downloads/bootswap-*-linux-setup.sh
```

It uses normal desktop dialogs on KDE and GNOME, and plain prompts in a
terminal otherwise. It:

1. Finds Windows in your PC's boot entries (and asks which one, if there are several)
2. Asks what you want: switching without a password, an app menu launcher, a desktop icon
3. Installs `efibootmgr` or `pkexec` if they're missing
4. Asks for your password once and installs
5. Offers to restart into Windows right away

It works on any x86_64 distro, including read-only ones like Bazzite and
Fedora Atomic, where it installs to `/usr/local` instead of `/usr` (not yet
tried on those systems; reports welcome).
To remove it, run the same file with `--uninstall`. To see what it would do
without changing anything, use `--dry-run`.

### Linux: packages

If you'd rather use your package manager:

| Distro | File | Install with |
| --- | --- | --- |
| Debian, Ubuntu, Mint, Pop!_OS | `bootswap_*_amd64.deb` | `sudo apt install ./bootswap_*_amd64.deb` |
| Fedora, Nobara, openSUSE | `bootswap-*.x86_64.rpm` | `sudo dnf install ./bootswap-*.rpm` (or `zypper install`) |

These install the same thing with default settings: no password needed to
switch, and a **Restart into Windows** launcher that picks Windows
automatically.

### Windows: setup wizard (recommended)

Download `bootswap-*-windows-setup.exe` and run it. It:

1. Finds Linux in your PC's boot entries and asks which one, if there are several
2. Offers a desktop icon, and to turn off Fast Startup if it's on (recommended
   for dual booting)
3. Adds **Restart into Linux** to the Start menu, set up so it doesn't show
   an admin prompt each time
4. Offers to restart into Linux right away

Remove it from **Settings > Apps** like any other program.

The setup isn't code-signed yet, so Windows SmartScreen will warn about it:
click **More info**, then **Run anyway**.

### Windows: zip

`bootswap-*-x86_64-windows.zip` has the same files for a manual install. In
PowerShell opened with **Run as administrator**, from the extracted folder:

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1 -DesktopShortcut -DisableFastStartup
```

`uninstall.ps1` removes it again.

### From source

```sh
cargo build --release
bash packaging/linux/setup.sh
```

`bash scripts/test-setup.sh` walks the Linux setup against fake firmware
data and a scratch directory, without touching your system.

## Releasing

Bump `version` in `Cargo.toml`, rename `## Unreleased` in `CHANGELOG.md` to
the new version, commit, then:

```sh
git tag v0.1.0
git push origin main v0.1.0
```

GitHub Actions builds both setup wizards, the .deb, .rpm, Linux tarball and
Windows zip, and publishes a release with the changelog entry and checksums.
Tags with a suffix, like `v0.2.0-beta.1`, are published as pre-releases.

## Command line

```
bootswap status                      Show boot entries and what 'switch' would do
bootswap switch                      Restart into the other OS
bootswap to windows|linux            Restart into a specific OS
    --entry <XXXX>   Use this boot entry instead of guessing
    --no-reboot      Only set the next boot
    --dry-run        Show what would happen
```

If bootswap picks the wrong entry (say you have two Linux installs), run
`bootswap status`, find the right ID, and use `--entry`.

## Before you dual boot

- **Turn off Windows Fast Startup.** It leaves the Windows drive
  half-hibernated, which is unsafe to touch from Linux.
- **Have your BitLocker recovery key handy.** Windows 11 often turns on device
  encryption by itself. Switching with BootNext doesn't normally trigger
  recovery, but firmware differs.
- Both systems must be installed in UEFI mode.

## Status

Early. The Linux side is tested. The Windows side is written but not yet
tested on real hardware. Planned: tray apps for both systems, a fallback to
`grub-reboot` for firmware that ignores BootNext, and "restart into Windows
and launch this game".

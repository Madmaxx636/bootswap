# Changelog

## 0.1.0-beta.2 - 2026-12-02

Adds setup wizards. Still a test release: please report how setup and
switching go on your PC, especially from Windows and on Bazzite or
Fedora Atomic.

- Setup wizards for both systems. Each finds the other OS in your PC's boot
  entries, asks which one to use if there are several, asks what to set up,
  and offers to switch right away.
  - Linux: `bootswap-*-linux-setup.sh`, a single file with desktop dialogs
    on KDE and GNOME and terminal prompts elsewhere. Installs missing
    `efibootmgr` or `pkexec`, asks for your password once, and can be
    removed with `--uninstall`.
  - Windows: `bootswap-*-windows-setup.exe`, which shows up in Settings >
    Apps for removal and offers to turn off Fast Startup.
- The Linux setup handles read-only distros such as Bazzite and Fedora
  Atomic by installing to `/usr/local` there. Not yet tried on those
  systems, so reports are welcome.
- You can choose whether switching from Linux needs your password.
- `bootswap list` prints boot entries in a stable tab-separated format for
  scripts.
- Release checksums now match the downloaded file names for the .deb and
  .rpm (in beta.1 GitHub renamed those files after the checksums were made).

## 0.1.0-beta.1 - 2026-12-02

First test release. The Linux side has been tested; switching from Windows
has not yet been tried on a real dual-boot PC, so please report how it goes.

- `bootswap switch` restarts into the other OS using the firmware's one-time
  BootNext setting. The normal boot order is left alone.
- `bootswap status` lists boot entries, shows which one is running, whether
  Secure Boot is on, and what `switch` would pick.
- `bootswap to windows|linux` with `--entry`, `--no-reboot` and `--dry-run`.
- Linux: polkit policy so the person at the computer can switch without a
  password, and a "Restart into Windows" app menu launcher.
- Windows: install script that adds a "Restart into Linux" shortcut without a
  UAC prompt, and warns about or turns off Fast Startup.
- Downloads for Linux (.deb, .rpm, and a static tarball for any distro) and
  Windows (.zip), built automatically for each release with SHA-256
  checksums.

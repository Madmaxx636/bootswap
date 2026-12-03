# Changelog

## Unreleased

First working version.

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

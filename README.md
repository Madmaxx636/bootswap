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

### Linux

Needs `efibootmgr` and polkit (both standard on desktop distros).

```sh
cargo build --release
sudo ./packaging/linux/install.sh
```

This installs `/usr/bin/bootswap`, a polkit rule that lets the person at the
computer choose the next boot without a password, and a **Restart into
Windows** launcher in your app menu.

### Windows

Copy `bootswap.exe` and the files in `packaging/windows/` to the same folder,
then in PowerShell opened with **Run as administrator**:

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1 -DisableFastStartup
```

This installs to `C:\Program Files\bootswap`, adds **Restart into Linux** to
the desktop and Start menu, and registers a scheduled task so the shortcut
doesn't show a UAC prompt every time. `uninstall.ps1` removes all of it.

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

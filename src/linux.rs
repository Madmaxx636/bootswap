//! Linux backend: read boot variables from efivarfs, set BootNext with
//! efibootmgr (as root, via pkexec when needed) and reboot with systemd.

use crate::efi::{self, BootState, OsKind};
use std::fs;
use std::path::Path;
use std::process::Command;

const EFIVARS_DEFAULT: &str = "/sys/firmware/efi/efivars";

/// Where to read EFI variables from. `BOOTSWAP_EFIVARS` points at a fake
/// directory for testing the setup wizard on machines without Windows; it is
/// ignored when running as root so it can never steer the privileged helper.
fn efivars() -> String {
    match std::env::var("BOOTSWAP_EFIVARS") {
        Ok(dir) if !is_root() => dir,
        _ => EFIVARS_DEFAULT.to_string(),
    }
}

pub const CURRENT_OS: OsKind = OsKind::Linux;

/// Read a global EFI variable. efivarfs prefixes the data with 4 attribute bytes.
fn read_var(name: &str) -> Option<Vec<u8>> {
    let data = fs::read(format!("{}/{name}-{}", efivars(), efi::GLOBAL_GUID)).ok()?;
    data.get(4..).map(<[u8]>::to_vec)
}

pub fn read_state() -> Result<BootState, String> {
    let dir_path = efivars();
    if !Path::new(&dir_path).is_dir() {
        return Err("This system was not booted in UEFI mode (no efivarfs), so it can't switch OSes.".into());
    }
    let mut entries = Vec::new();
    let dir = fs::read_dir(&dir_path).map_err(|e| format!("can't read {dir_path}: {e}"))?;
    for f in dir.flatten() {
        let name = f.file_name().to_string_lossy().into_owned();
        let Some(rest) = name.strip_prefix("Boot") else { continue };
        let Some((id, guid)) = rest.split_once('-') else { continue };
        if !guid.eq_ignore_ascii_case(efi::GLOBAL_GUID) {
            continue;
        }
        let Some(num) = efi::parse_entry_id(id) else { continue };
        if let Some(e) = read_var(&format!("Boot{id}")).and_then(|d| efi::parse_load_option(num, &d)) {
            entries.push(e);
        }
    }
    entries.sort_by_key(|e| e.num);

    Ok(BootState {
        entries,
        order: read_var("BootOrder").map(|d| efi::parse_u16_list(&d)).unwrap_or_default(),
        current: read_var("BootCurrent").and_then(|d| efi::parse_u16(&d)),
        next: read_var("BootNext").and_then(|d| efi::parse_u16(&d)),
        secure_boot: read_var("SecureBoot").and_then(|d| d.first().map(|b| *b == 1)),
    })
}

fn is_root() -> bool {
    // SAFETY: geteuid has no preconditions and cannot fail.
    unsafe extern "C" {
        fn geteuid() -> u32;
    }
    unsafe { geteuid() == 0 }
}

/// Set BootNext. When not root, re-run ourselves through pkexec so the
/// installed polkit policy decides whether a password is needed.
pub fn set_boot_next(num: u16) -> Result<(), String> {
    let id = format!("{num:04X}");
    if is_root() {
        return set_boot_next_as_root(num);
    }
    let exe = std::env::current_exe().map_err(|e| format!("can't find own executable: {e}"))?;
    let status = Command::new("pkexec")
        .arg(&exe)
        .args(["set-next", &id])
        .status()
        .map_err(|e| format!("couldn't run pkexec: {e}"))?;
    match status.code() {
        Some(0) => Ok(()),
        Some(126) | Some(127) => Err("Authorization was cancelled or denied.".into()),
        _ => Err(format!("setting the next boot entry failed ({status})")),
    }
}

/// The privileged half. Only ever runs as root, so it re-validates the
/// entry instead of trusting the caller: it must exist and be an OS, not a
/// firmware app such as USB or network boot.
pub fn set_boot_next_as_root(num: u16) -> Result<(), String> {
    if !is_root() {
        return Err("set-next must run as root".into());
    }
    let state = read_state()?;
    let entry = state.get(num).ok_or_else(|| format!("boot entry {num:04X} doesn't exist"))?;
    if !matches!(entry.kind, OsKind::Windows | OsKind::Linux | OsKind::Unknown) {
        return Err(format!("refusing to boot into firmware entry {} ({})", entry.id(), entry.label));
    }
    let out = Command::new("efibootmgr")
        .args(["--bootnext", &entry.id()])
        .output()
        .map_err(|e| format!("couldn't run efibootmgr (is it installed?): {e}"))?;
    if !out.status.success() {
        return Err(format!("efibootmgr failed: {}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(())
}

pub fn reboot() -> Result<(), String> {
    let status = Command::new("systemctl")
        .arg("reboot")
        .status()
        .map_err(|e| format!("couldn't run systemctl: {e}"))?;
    if status.success() { Ok(()) } else { Err(format!("systemctl reboot failed ({status})")) }
}

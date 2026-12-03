//! Windows backend: read and write UEFI variables through the firmware
//! environment API, which needs an elevated process holding
//! SeSystemEnvironmentPrivilege. Reading the raw variables avoids parsing
//! `bcdedit` output, which is translated on non-English Windows.

use crate::efi::{self, BootState, OsKind};
use std::process::Command;
use windows_sys::Win32::Foundation::{CloseHandle, ERROR_NOT_ALL_ASSIGNED, GetLastError, HANDLE, LUID};
use windows_sys::Win32::Security::{
    AdjustTokenPrivileges, LUID_AND_ATTRIBUTES, LookupPrivilegeValueW, SE_PRIVILEGE_ENABLED,
    SE_SYSTEM_ENVIRONMENT_NAME, TOKEN_ADJUST_PRIVILEGES, TOKEN_PRIVILEGES,
};
use windows_sys::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};
use windows_sys::Win32::System::WindowsProgramming::{
    GetFirmwareEnvironmentVariableW, SetFirmwareEnvironmentVariableW,
};

pub const CURRENT_OS: OsKind = OsKind::Windows;

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}

fn guid() -> Vec<u16> {
    wide(&format!("{{{}}}", efi::GLOBAL_GUID))
}

const NEEDS_ADMIN: &str =
    "bootswap needs to run as administrator on Windows to read or change firmware boot settings.";

fn enable_privilege() -> Result<(), String> {
    unsafe {
        let mut token: HANDLE = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES, &mut token) == 0 {
            return Err(NEEDS_ADMIN.into());
        }
        let mut luid = LUID { LowPart: 0, HighPart: 0 };
        if LookupPrivilegeValueW(std::ptr::null(), SE_SYSTEM_ENVIRONMENT_NAME, &mut luid) == 0 {
            CloseHandle(token);
            return Err(NEEDS_ADMIN.into());
        }
        let tp = TOKEN_PRIVILEGES {
            PrivilegeCount: 1,
            Privileges: [LUID_AND_ATTRIBUTES { Luid: luid, Attributes: SE_PRIVILEGE_ENABLED }],
        };
        let ok = AdjustTokenPrivileges(token, 0, &tp, 0, std::ptr::null_mut(), std::ptr::null_mut());
        let err = GetLastError();
        CloseHandle(token);
        if ok == 0 || err == ERROR_NOT_ALL_ASSIGNED {
            return Err(NEEDS_ADMIN.into());
        }
    }
    Ok(())
}

fn read_var(name: &str) -> Option<Vec<u8>> {
    let mut buf = vec![0u8; 4096];
    let n = unsafe {
        GetFirmwareEnvironmentVariableW(wide(name).as_ptr(), guid().as_ptr(), buf.as_mut_ptr().cast(), buf.len() as u32)
    };
    if n == 0 {
        return None;
    }
    buf.truncate(n as usize);
    Some(buf)
}

pub fn read_state() -> Result<BootState, String> {
    enable_privilege()?;
    let order = read_var("BootOrder")
        .map(|d| efi::parse_u16_list(&d))
        .ok_or("Couldn't read the firmware boot order. Is Windows installed in UEFI mode?")?;

    // Windows can't list variables, so look at everything in BootOrder plus
    // the low entry numbers where firmware usually puts its entries.
    let mut nums: Vec<u16> = order.iter().copied().chain(0..0x20).collect();
    nums.sort_unstable();
    nums.dedup();
    let entries = nums
        .into_iter()
        .filter_map(|n| read_var(&format!("Boot{n:04X}")).and_then(|d| efi::parse_load_option(n, &d)))
        .collect();

    Ok(BootState {
        entries,
        order,
        current: read_var("BootCurrent").and_then(|d| efi::parse_u16(&d)),
        next: read_var("BootNext").and_then(|d| efi::parse_u16(&d)),
        secure_boot: read_var("SecureBoot").and_then(|d| d.first().map(|b| *b == 1)),
    })
}

pub fn set_boot_next(num: u16) -> Result<(), String> {
    enable_privilege()?;
    let value = num.to_le_bytes();
    let ok = unsafe {
        SetFirmwareEnvironmentVariableW(wide("BootNext").as_ptr(), guid().as_ptr(), value.as_ptr().cast(), 2)
    };
    if ok == 0 {
        let err = unsafe { GetLastError() };
        return Err(format!("couldn't set BootNext (Windows error {err})"));
    }
    Ok(())
}

pub fn set_boot_next_as_root(num: u16) -> Result<(), String> {
    set_boot_next(num)
}

pub fn reboot() -> Result<(), String> {
    let status = Command::new("shutdown")
        .args(["/r", "/t", "0"])
        .status()
        .map_err(|e| format!("couldn't run shutdown: {e}"))?;
    if status.success() { Ok(()) } else { Err(format!("shutdown failed ({status})")) }
}

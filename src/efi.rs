//! Parsing of UEFI boot variables, shared by the Linux and Windows backends.
//!
//! Both operating systems hand us the raw bytes of `Boot####`, `BootOrder`
//! and friends, so we decode them ourselves instead of scraping the output of
//! `efibootmgr` or `bcdedit` (whose text is localized on Windows).

use std::fmt;

/// Vendor GUID of the global UEFI variables (`Boot####`, `BootNext`, ...).
pub const GLOBAL_GUID: &str = "8be4df61-93ca-11d2-aa0d-00e098032b8c";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OsKind {
    Windows,
    Linux,
    /// Firmware menus, USB/PXE boot, vendor tools: never a switch target.
    Firmware,
    Unknown,
}

impl fmt::Display for OsKind {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            OsKind::Windows => "windows",
            OsKind::Linux => "linux",
            OsKind::Firmware => "firmware",
            OsKind::Unknown => "unknown",
        })
    }
}

#[derive(Debug, Clone)]
pub struct BootEntry {
    pub num: u16,
    pub label: String,
    /// EFI file path such as `\EFI\Microsoft\Boot\bootmgfw.efi`, if the entry has one.
    pub path: Option<String>,
    pub active: bool,
    pub kind: OsKind,
}

impl BootEntry {
    pub fn id(&self) -> String {
        format!("{:04X}", self.num)
    }
}

/// Decode an `EFI_LOAD_OPTION` (the payload of a `Boot####` variable).
pub fn parse_load_option(num: u16, data: &[u8]) -> Option<BootEntry> {
    const LOAD_OPTION_ACTIVE: u32 = 0x1;
    if data.len() < 6 {
        return None;
    }
    let attrs = u32::from_le_bytes(data[0..4].try_into().ok()?);
    let fp_len = u16::from_le_bytes(data[4..6].try_into().ok()?) as usize;

    // Description: NUL-terminated UTF-16LE.
    let mut desc = Vec::new();
    let mut i = 6;
    while i + 1 < data.len() {
        let c = u16::from_le_bytes([data[i], data[i + 1]]);
        i += 2;
        if c == 0 {
            break;
        }
        desc.push(c);
    }
    let label = String::from_utf16_lossy(&desc);
    let dp = data.get(i..i + fp_len).unwrap_or(&[]);
    let (path, firmware_volume) = walk_device_path(dp);

    let kind = classify(&label, path.as_deref(), firmware_volume);
    Some(BootEntry { num, label, path, active: attrs & LOAD_OPTION_ACTIVE != 0, kind })
}

/// Return the file path node of a device path, and whether it points into a
/// firmware volume (built-in firmware apps like the setup menu or USB boot).
fn walk_device_path(mut dp: &[u8]) -> (Option<String>, bool) {
    let mut path = None;
    let mut firmware_volume = false;
    while dp.len() >= 4 {
        let (ty, sub) = (dp[0], dp[1]);
        let len = u16::from_le_bytes([dp[2], dp[3]]) as usize;
        if len < 4 || len > dp.len() {
            break;
        }
        let body = &dp[4..len];
        match (ty, sub) {
            (0x7f, 0xff) => break, // end of device path
            (0x04, 0x04) => {
                let units: Vec<u16> = body
                    .chunks_exact(2)
                    .map(|c| u16::from_le_bytes([c[0], c[1]]))
                    .take_while(|&c| c != 0)
                    .collect();
                path = Some(String::from_utf16_lossy(&units));
            }
            (0x04, 0x06) | (0x04, 0x07) => firmware_volume = true, // FvFile / FvVol
            _ => {}
        }
        dp = &dp[len..];
    }
    (path, firmware_volume)
}

pub fn classify(label: &str, path: Option<&str>, firmware_volume: bool) -> OsKind {
    let l = label.to_ascii_lowercase();
    let p = path.unwrap_or("").to_ascii_lowercase().replace('/', "\\");

    if p.contains("\\efi\\microsoft\\boot\\") || l.contains("windows boot manager") {
        return OsKind::Windows;
    }
    if firmware_volume || path.is_none() {
        return OsKind::Firmware;
    }
    const LINUX_LOADERS: &[&str] =
        &["shim", "grub", "systemd-boot", "systemd\\", "refind", "limine", "vmlinuz", "linux"];
    const LINUX_NAMES: &[&str] = &[
        "linux", "ubuntu", "kubuntu", "fedora", "debian", "arch", "opensuse", "suse", "manjaro",
        "endeavouros", "pop", "mint", "bazzite", "steamos", "nobara", "cachyos", "garuda", "zorin",
        "elementary", "gentoo", "nixos", "void", "chimera", "rhel", "centos", "rocky", "alma",
    ];
    if LINUX_LOADERS.iter().any(|s| p.contains(s)) || LINUX_NAMES.iter().any(|s| l.contains(s)) {
        return OsKind::Linux;
    }
    OsKind::Unknown
}

/// Decode a `BootOrder` variable: a list of little-endian u16 entry numbers.
pub fn parse_u16_list(data: &[u8]) -> Vec<u16> {
    data.chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]])).collect()
}

pub fn parse_u16(data: &[u8]) -> Option<u16> {
    Some(u16::from_le_bytes(data.get(0..2)?.try_into().ok()?))
}

/// A snapshot of the firmware's boot configuration.
#[derive(Debug, Default)]
pub struct BootState {
    pub entries: Vec<BootEntry>,
    pub order: Vec<u16>,
    pub current: Option<u16>,
    pub next: Option<u16>,
    pub secure_boot: Option<bool>,
}

impl BootState {
    pub fn get(&self, num: u16) -> Option<&BootEntry> {
        self.entries.iter().find(|e| e.num == num)
    }

    /// Pick the entry to switch to for `kind`: the first active one in boot order.
    pub fn find(&self, kind: OsKind) -> Option<&BootEntry> {
        let in_order = self.order.iter().filter_map(|n| self.get(*n));
        let rest = self.entries.iter().filter(|e| !self.order.contains(&e.num));
        in_order.chain(rest).find(|e| e.kind == kind && e.active)
    }
}

/// Parse a 4-digit hex boot entry id like `0001`.
pub fn parse_entry_id(s: &str) -> Option<u16> {
    let s = s.trim().trim_start_matches("Boot").trim_start_matches("boot");
    if s.len() != 4 || !s.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    u16::from_str_radix(s, 16).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn utf16z(s: &str) -> Vec<u8> {
        s.encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect()
    }

    fn load_option(label: &str, file: &str) -> Vec<u8> {
        let mut dp = vec![0x04, 0x04];
        let f = utf16z(file);
        dp.extend(((f.len() + 4) as u16).to_le_bytes());
        dp.extend(f);
        dp.extend([0x7f, 0xff, 0x04, 0x00]);
        let mut out = 1u32.to_le_bytes().to_vec();
        out.extend((dp.len() as u16).to_le_bytes());
        out.extend(utf16z(label));
        out.extend(dp);
        out
    }

    #[test]
    fn parses_windows_entry() {
        let e = parse_load_option(3, &load_option("Windows Boot Manager", "\\EFI\\Microsoft\\Boot\\bootmgfw.efi")).unwrap();
        assert_eq!(e.label, "Windows Boot Manager");
        assert_eq!(e.kind, OsKind::Windows);
        assert!(e.active);
        assert_eq!(e.id(), "0003");
    }

    #[test]
    fn parses_linux_entry() {
        let e = parse_load_option(1, &load_option("Fedora", "\\EFI\\fedora\\shimx64.efi")).unwrap();
        assert_eq!(e.kind, OsKind::Linux);
    }

    #[test]
    fn entry_ids() {
        assert_eq!(parse_entry_id("000A"), Some(10));
        assert_eq!(parse_entry_id("Boot0002"), Some(2));
        assert_eq!(parse_entry_id("12"), None);
        assert_eq!(parse_entry_id("00G1"), None);
    }
}

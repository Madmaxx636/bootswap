//! bootswap: restart straight into your other operating system.
//!
//! It sets the firmware's one-time `BootNext` variable and reboots, so the
//! next boot skips the boot menu and the permanent boot order is untouched.

mod efi;

#[cfg(target_os = "linux")]
#[path = "linux.rs"]
mod platform;
#[cfg(windows)]
#[path = "windows.rs"]
mod platform;

use efi::{BootEntry, BootState, OsKind};
use std::process::ExitCode;

const USAGE: &str = "\
bootswap: restart straight into your other operating system

USAGE:
    bootswap [status]                 Show boot entries and what 'switch' would do
    bootswap switch [OPTIONS]         Restart into the other OS
    bootswap to <windows|linux> [OPTIONS]
                                      Restart into a specific OS
    bootswap list                     Boot entries as tab-separated lines, for scripts

OPTIONS:
    --entry <XXXX>   Use this boot entry (as shown by 'status') instead of guessing
    --no-reboot      Only set the next boot; restart later yourself
    --dry-run        Show what would happen without changing anything
";

struct Opts {
    entry: Option<u16>,
    no_reboot: bool,
    dry_run: bool,
}

fn main() -> ExitCode {
    match run(std::env::args().skip(1).collect()) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("bootswap: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run(args: Vec<String>) -> Result<(), String> {
    let (cmd, rest) = match args.split_first() {
        Some((c, r)) => (c.as_str(), r),
        None => ("status", &[][..]),
    };
    match cmd {
        "status" => status(),
        "list" => list_plain(),
        "switch" => {
            let target = match platform::CURRENT_OS {
                OsKind::Linux => OsKind::Windows,
                _ => OsKind::Linux,
            };
            switch_to(target, parse_opts(rest)?)
        }
        "to" => {
            let (os, rest) = rest.split_first().ok_or("'to' needs 'windows' or 'linux'")?;
            let target = match os.to_ascii_lowercase().as_str() {
                "windows" | "win" => OsKind::Windows,
                "linux" => OsKind::Linux,
                other => return Err(format!("unknown OS '{other}', expected 'windows' or 'linux'")),
            };
            switch_to(target, parse_opts(rest)?)
        }
        // Privileged helper invoked through pkexec on Linux. Not for direct use.
        "set-next" => {
            let id = rest.first().ok_or("set-next needs a boot entry id")?;
            let num = efi::parse_entry_id(id).ok_or_else(|| format!("invalid boot entry id '{id}'"))?;
            platform::set_boot_next_as_root(num)
        }
        "-h" | "--help" | "help" => {
            print!("{USAGE}");
            Ok(())
        }
        "-V" | "--version" => {
            println!("bootswap {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        other => Err(format!("unknown command '{other}'\n\n{USAGE}")),
    }
}

fn parse_opts(args: &[String]) -> Result<Opts, String> {
    let mut o = Opts { entry: None, no_reboot: false, dry_run: false };
    let mut it = args.iter();
    while let Some(a) = it.next() {
        match a.as_str() {
            "--entry" => {
                let v = it.next().ok_or("--entry needs a value like 0003")?;
                o.entry = Some(efi::parse_entry_id(v).ok_or_else(|| format!("invalid boot entry id '{v}'"))?);
            }
            "--no-reboot" => o.no_reboot = true,
            "--dry-run" | "-n" => o.dry_run = true,
            other => return Err(format!("unknown option '{other}'")),
        }
    }
    Ok(o)
}

fn pick<'a>(state: &'a BootState, target: OsKind, entry: Option<u16>) -> Result<&'a BootEntry, String> {
    if let Some(n) = entry {
        let e = state.get(n).ok_or_else(|| format!("there is no boot entry {n:04X}; run 'bootswap status' to see them"))?;
        if e.kind == OsKind::Firmware {
            return Err(format!("{} ({}) is a firmware entry, not an operating system", e.id(), e.label));
        }
        return Ok(e);
    }
    state.find(target).ok_or_else(|| match target {
        OsKind::Windows => "No Windows Boot Manager entry found in the firmware. Is Windows installed on this PC \
             in UEFI mode? If it is listed under another name, pass --entry <XXXX>."
            .to_string(),
        _ => "No Linux boot entry found. If your Linux install is listed under another name, \
             pass --entry <XXXX>."
            .to_string(),
    })
}

fn switch_to(target: OsKind, o: Opts) -> Result<(), String> {
    let state = platform::read_state()?;
    let entry = pick(&state, target, o.entry)?;

    if o.dry_run {
        println!("Would set next boot to {} ({}){}.", entry.id(), entry.label,
            if o.no_reboot { "" } else { " and restart now" });
        return Ok(());
    }
    platform::set_boot_next(entry.num)?;
    println!("Next boot: {} ({}).", entry.label, entry.id());
    if o.no_reboot {
        println!("Restart whenever you're ready. Your normal boot order is unchanged.");
        return Ok(());
    }
    println!("Restarting...");
    platform::reboot()
}

/// Stable, tab-separated output for the setup wizards:
/// `secure_boot <on|off|unknown>` then one `entry <ID> <kind> <active 0|1> <current 0|1> <label>` per entry.
fn list_plain() -> Result<(), String> {
    let state = platform::read_state()?;
    let sb = match state.secure_boot {
        Some(true) => "on",
        Some(false) => "off",
        None => "unknown",
    };
    println!("secure_boot\t{sb}");
    let ordered = state.order.iter().filter_map(|n| state.get(*n));
    let others = state.entries.iter().filter(|e| !state.order.contains(&e.num));
    for e in ordered.chain(others) {
        let label: String = e.label.chars().map(|c| if c.is_control() { ' ' } else { c }).collect();
        println!(
            "entry\t{}\t{}\t{}\t{}\t{label}",
            e.id(),
            e.kind,
            u8::from(e.active),
            u8::from(Some(e.num) == state.current),
        );
    }
    Ok(())
}

fn status() -> Result<(), String> {
    let state = platform::read_state()?;
    println!("Running:     {}", platform::CURRENT_OS);
    println!("Secure Boot: {}", match state.secure_boot {
        Some(true) => "on",
        Some(false) => "off",
        None => "unknown",
    });
    if let Some(n) = state.next {
        let label = state.get(n).map_or("?", |e| e.label.as_str());
        println!("Next boot:   {n:04X} ({label}), one time only");
    }
    println!();
    println!("    ID    KIND      NAME");
    let ordered = state.order.iter().filter_map(|n| state.get(*n));
    let others = state.entries.iter().filter(|e| !state.order.contains(&e.num));
    for e in ordered.chain(others) {
        let mark = if Some(e.num) == state.current { "*" } else { " " };
        let inactive = if e.active { "" } else { " (disabled)" };
        let path = e.path.as_deref().map(|p| format!("  {p}")).unwrap_or_default();
        println!("  {mark} {}  {:<8}  {}{inactive}{path}", e.id(), e.kind.to_string(), e.label);
    }
    println!("  (* = booted from)");
    println!();

    let target = if platform::CURRENT_OS == OsKind::Linux { OsKind::Windows } else { OsKind::Linux };
    match state.find(target) {
        Some(e) => println!("'bootswap switch' will restart into: {} ({})", e.label, e.id()),
        None => println!("'bootswap switch' has nothing to switch to: no {target} entry found."),
    }
    Ok(())
}

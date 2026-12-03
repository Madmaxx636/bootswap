#!/usr/bin/env python3
"""Make a fake efivarfs directory with a dual-boot setup, for testing.

    python3 scripts/fake-efivars.py /tmp/efivars
    BOOTSWAP_EFIVARS=/tmp/efivars bootswap status

bootswap only honours BOOTSWAP_EFIVARS when not running as root.
"""
import struct
import sys
from pathlib import Path

GUID = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
ATTRS = struct.pack("<I", 0x7)  # non-volatile, boot service, runtime access


def utf16z(s):
    return s.encode("utf-16-le") + b"\0\0"


def file_path_node(path):
    body = utf16z(path)
    return bytes([0x04, 0x04]) + struct.pack("<H", len(body) + 4) + body


def fv_node():
    body = bytes(16)
    return bytes([0x04, 0x06]) + struct.pack("<H", len(body) + 4) + body


END = bytes([0x7F, 0xFF, 0x04, 0x00])


def load_option(label, dp, active=True):
    dp = dp + END
    return struct.pack("<IH", 1 if active else 0, len(dp)) + utf16z(label) + dp


ENTRIES = {
    0x0000: load_option("Windows Boot Manager", file_path_node("\\EFI\\Microsoft\\Boot\\bootmgfw.efi")),
    0x0001: load_option("Fedora", file_path_node("\\EFI\\fedora\\shimx64.efi")),
    0x0002: load_option("Bazzite", file_path_node("\\EFI\\fedora\\shimx64.efi")),
    0x0003: load_option("USB Drive", fv_node()),
}


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "fake-efivars")
    out.mkdir(parents=True, exist_ok=True)

    def write(name, data):
        (out / f"{name}-{GUID}").write_bytes(ATTRS + data)

    for num, data in ENTRIES.items():
        write(f"Boot{num:04X}", data)
    write("BootOrder", struct.pack("<4H", 0x0002, 0x0000, 0x0001, 0x0003))
    write("BootCurrent", struct.pack("<H", 0x0002))
    write("SecureBoot", b"\x01")
    print(out)


if __name__ == "__main__":
    main()

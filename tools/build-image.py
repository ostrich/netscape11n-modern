#!/usr/bin/env python3
"""Package the pinned ZMAGIC binary and libraries for native i386 execution."""

import struct
import subprocess
import sys
from pathlib import Path

PAGE = 4096
CODE_BASE = 0x80000000
LIBC_BASE = 0x5FFFF000
LIBC_DNS_SYMBOLS = {
    "libc4_h_errno": 0x600903AC,
    "libc4_environ": 0x60090B34,
    "libc4_inet_aton": 0x60001950,
    "libc4_inet_ntoa": 0x60000778,
}


def align(size):
    return (size + PAGE - 1) & -PAGE


def replace(image, offset, expected, replacement):
    if len(expected) != len(replacement) or image[offset:offset + len(expected)] != expected:
        raise ValueError(f"unexpected instructions at file offset {offset:#x}")
    image[offset:offset + len(expected)] = replacement


def syscall_hook(image, offset, address, load_ebx, target):
    # Keep the original argument load and the caller's error handling.
    syscall = bytes.fromhex("b8 56 00 00 00") + load_ebx + bytes.fromhex("cd 80")
    displacement = target - (address + len(load_ebx) + 5)
    call = b"\xe8" + struct.pack("<i", displacement)
    replace(image, offset, syscall, load_ebx + call + b"\x90\x90")


def elf32(entry, bootstrap, bss_size):
    ident = b"\x7fELF\x01\x01\x01" + bytes(9)
    image = bytearray(PAGE)
    # The kernel maps only the bootstrap. Keep the normal stack non-executable.
    struct.pack_into("<16sHHIIIIIHHHHHH", image, 0, ident, 2, 3, 1, entry,
                     52, 0, 0, 52, 32, 3, 0, 0, 0)
    struct.pack_into("<8I", image, 52, 1, PAGE, entry, entry,
                     len(bootstrap), len(bootstrap), 5, PAGE)
    bss_address = entry + PAGE
    struct.pack_into("<8I", image, 84, 1, 0, bss_address, bss_address,
                     0, bss_size, 6, PAGE)
    struct.pack_into("<8I", image, 116, 0x6474E551, 0, 0, 0, 0, 0, 6, 16)
    image.extend(bootstrap)
    return image


def main(stage):
    app = bytearray((stage / "original/netscape").read_bytes())
    libc = bytearray((stage / "libc.so.4").read_bytes())
    loader = bytearray((stage / "ld.so").read_bytes())

    # ZMAGIC text starts at file offset 1024 and virtual address zero.
    header = struct.unpack_from("<8I", app)
    if header != (0x64010B, 0x1B8000, 0x119000, 0x2430, 0, 0, 0, 0):
        raise ValueError("unexpected Netscape a.out header")
    _, text_size, data_size, bss_size, _, _, _, _ = header
    text_offset = 1024
    data_offset = text_offset + text_size
    boot_address = align(text_size + data_size + bss_size)

    # libc4 is QMAGIC. Its header occupies the first bytes of the text mapping.
    if struct.unpack_from("<8I", libc) != (0x6400CC, 0x90000, 0xB000, 0x2EE98, 0, 0x5FFFF020, 0, 0):
        raise ValueError("unexpected libc4 a.out header")
    libc_size = 0x9B000

    # One ELF load segment in ld.so, at offset zero.
    loader_address = 0x62EFF000
    loader_file_size, loader_memory_size = 0x18394, 0x18C3C
    if struct.unpack_from("<8I", loader, 52) != (
        1, 0, loader_address, loader_address, loader_file_size, loader_memory_size, 7, PAGE
    ):
        raise ValueError("unexpected ld.so load segment")

    # Linux loads only the bootstrap. It maps the original text, data, and
    # legacy libraries from the pages after its own PT_LOAD.
    app_offset = 2 * PAGE
    app_data_offset = app_offset + text_size
    libc_offset = app_data_offset + data_size
    loader_offset = libc_offset + libc_size
    shim = Path(__file__).resolve().parents[1] / "shim"
    obj, linked, boot = (stage / f"start.{suffix}" for suffix in ("o", "elf", "bin"))
    dns_obj = stage / "dns.o"
    subprocess.run([
        "as", "--32", "--defsym", f"CODE_BASE={CODE_BASE:#x}",
        "--defsym", f"APP_DATA_PAGE={app_data_offset // PAGE}",
        "--defsym", f"LIBC_PAGE={libc_offset // PAGE}",
        "--defsym", f"LDSO_PAGE={loader_offset // PAGE}", "-o", obj, shim / "start.S"
    ], check=True)
    subprocess.run([
        "gcc", "-m32", "-march=i386", "-mpreferred-stack-boundary=2",
        "-mincoming-stack-boundary=2", "-Os", "-ffreestanding", "-fno-pie",
        "-fno-stack-protector", "-fno-asynchronous-unwind-tables", "-Wall", "-Wextra",
        "-c", shim / "dns.c", "-o", dns_obj
    ], check=True)
    subprocess.run([
        "ld", "-m", "elf_i386", "-T", shim / "bootstrap.ld",
        f"--defsym=BOOT_ADDRESS={boot_address:#x}",
        *(f"--defsym={name}={address:#x}" for name, address in LIBC_DNS_SYMBOLS.items()),
        "-o", linked, obj, dns_obj
    ], check=True)
    subprocess.run(["objcopy", "-O", "binary", "-j", ".text", linked, boot], check=True)
    symbols = {}
    for line in subprocess.check_output(["nm", "-P", linked], text=True).splitlines():
        name, _, address, *_ = line.split()
        symbols[name] = int(address, 16)
    shim_address = symbols["uselib_compat"]

    # Redirect libc4's stable jump entries, including callers in its own code.
    for address, expected, target in (
        (0x600005B8, "e9 c3 60 01 00", "dns_gethostbyaddr"),
        (0x600005C0, "e9 bb 5d 01 00", "dns_gethostbyname"),
    ):
        jump = b"\xe9" + struct.pack("<i", symbols[target] - address - 5)
        replace(libc, address - LIBC_BASE, bytes.fromhex(expected), jump)

    syscall_hook(app, text_offset + 0x1B76F9, 0x1B76F9,
                 bytes.fromhex("8b 5c 24 08"), shim_address)
    # Xt copies this low-address resource table into a stack buffer.
    replace(app, text_offset + 0x29B9, bytes.fromhex("be 74 1a 00 00"),
            bytes.fromhex("be 74 1a 00 80"))
    # A layout calculation loads this double from the same low text area.
    replace(app, text_offset + 0x6C41, bytes.fromhex("dd 05 30 6a 00 00"),
            bytes.fromhex("dd 05 30 6a 00 80"))
    syscall_hook(loader, 0x34BC, loader_address + 0x34BC,
                 bytes.fromhex("8b 5d 08"), shim_address)
    # cache_init() returns NULL when falling back to the built-in search path.
    replace(loader, 0x1361, bytes.fromhex("e8 3a 08 00 00"), bytes.fromhex("31 c0 90 90 90"))

    bootstrap = boot.read_bytes()
    if symbols["_start"] != boot_address or not 0 < len(bootstrap) <= PAGE:
        raise ValueError("bootstrap must fit in a single page")
    bss_start = symbols["shim_bss_start"]
    bss_size = symbols["shim_bss_end"] - bss_start
    if bss_start != boot_address + PAGE or not 0 < bss_size <= PAGE:
        raise ValueError("bootstrap data must fit in the next page")
    image = elf32(boot_address, bootstrap, bss_size)
    if align(len(image)) != app_offset:
        raise ValueError("runtime payload offset does not match bootstrap")
    image.extend(bytes(app_offset - len(image)))
    image.extend(app[text_offset:data_offset + data_size])
    image.extend(libc[:libc_size])
    image.extend(loader[:loader_file_size])
    image.extend(bytes(align(loader_memory_size) - loader_file_size))

    output = stage / "netscape.elf"
    output.write_bytes(image)
    output.chmod(0o755)


if __name__ == "__main__":
    main(Path(sys.argv[1]))

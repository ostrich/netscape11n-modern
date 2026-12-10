# Netscape Navigator 1.1N on modern Linux

Run the original 1995 Linux/i386 release in a self-contained environment on an x86-64 Linux desktop with X11 or Xwayland. Setup writes only within the checkout and requires no root privileges or system-wide configuration changes. Navigator runs natively on your existing desktop.

## Setup and launch

```sh
./setup.sh
./run-netscape.sh
```

Setup downloads the original release into `build/downloads/`. To use a copy you already have, place `netscape-v11N.tar.gz` in the checkout or set `NETSCAPE11_ARCHIVE` to its path. Setup verifies downloads and the decompressed Netscape archive by SHA-256 before extraction. [Netscape archive](https://netscape.retropc.se/1/netscape-v11N-export.i486-unknown-linux.tar.gz)

## Requirements

- Setup requires Bash, GNU binutils, GCC with 32-bit code generation, Python 3, curl, gzip, tar, sha256sum, and flock.
- The kernel must support i386 execution and `modify_ldt`. It needs a mounted `/proc` and must allow user mappings at 64 KiB.
- The launcher uses `xset` to register bundled X11 core fonts for the session. Use `NETSCAPE11_FONTS=0` if the X server already has those fonts.
- Hostname lookups use `/usr/bin/getent`. The optional `--trace` flag requires `strace`.

Preferences and cache live in `state/home/`. Set `NETSCAPE11_HOME` to use a different profile.

## Compatibility

A small ELF bootstrap maps the original a.out executable and its legacy libraries. An x86 code segment preserves the original instruction addresses while leaving the first 64 KiB unmapped. Two references to data in that range use the mapped copy. The bootstrap handles the old startup stack and `uselib` calls.

The launcher supplies the bundled X11R5 locale and keysym data and selects the display’s default X11 visual so the browser’s RGB images render correctly on Xwayland. The DNS shim uses the host’s resolver for forward and reverse IPv4 lookups. Setup fetches the legacy libraries and bitmap fonts from the Debian archive. [libc4](https://archive.debian.org/debian/dists/bo/main/binary-i386/libs/libc4_4.6.27-15.deb), [ld.so](https://archive.debian.org/debian/pool/main/l/ld.so/ldso_1.9.11-15_i386.deb), [75dpi X core fonts](https://archive.debian.org/debian/dists/slink/main/binary-i386/x11/xfonts-75dpi_3.3.2.3a-11.deb)

## License

The [MIT License](LICENSE) covers this project's launcher, shims, and documentation. Downloaded software retains its original license.

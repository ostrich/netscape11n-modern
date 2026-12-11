# Netscape Navigator 1.1N on modern Linux

Run the original 1995 Linux/i386 release of Netscape Navigator 1.1N.

**No system-wide install.** Run setup and launch as your regular user. The scripts leave host packages and system configuration untouched. The runtime, downloads, and default app profile live in this checkout.

## Setup and launch

```sh
./setup.sh
./run-netscape.sh
```

Setup downloads Navigator and its dependencies into `build/downloads/`. Setup verifies the downloads and the decompressed Navigator archive by SHA-256. [Netscape archive](https://netscape.retropc.se/1/netscape-v11N-export.i486-unknown-linux.tar.gz)

To use a local copy, place `netscape-v11N.tar.gz` in the checkout or run `NETSCAPE11_ARCHIVE=/path/to/netscape-v11N.tar.gz ./setup.sh`.

## Requirements

- x86-64 Linux with i386 execution, `modify_ldt`, a mounted `/proc`, and permission to map memory at 64 KiB. Launch from an X11 or Xwayland session.
- Setup needs Bash, GNU binutils, GCC with 32-bit code generation, Python 3, `gzip`, `tar`, `sha256sum`, and `flock`. Install `curl` for automatic downloads.
- The launcher optionally uses `xset` to register bundled X11 core fonts for the session. Use `NETSCAPE11_FONTS=0` if the X server already has those fonts.
- Hostname lookups use `/usr/bin/getent`.

## Using Navigator

Preferences and cache live in `state/home/`. Set `NETSCAPE11_HOME` to use a different profile.

The launcher opens `about:` by default. Pass a URL to open it on startup. Use a simple HTTP page to try browsing.

For system call tracing, run `./run-netscape.sh --trace` with `strace` installed.

## How it works

A small ELF bootstrap maps the original a.out executable and its legacy libraries. An x86 code segment preserves the original instruction addresses while leaving the first 64 KiB unmapped. Two references to data in that range use the mapped copy. The bootstrap handles the old startup stack and `uselib` calls.

The launcher supplies the bundled X11R5 locale and keysym data and selects the display’s default X11 visual so the browser’s RGB images render correctly on Xwayland. The DNS shim uses the host’s resolver for forward and reverse IPv4 lookups. Setup fetches the legacy libraries and bitmap fonts from the Debian archive. [libc4](https://archive.debian.org/debian/dists/bo/main/binary-i386/libs/libc4_4.6.27-15.deb), [ld.so](https://archive.debian.org/debian/pool/main/l/ld.so/ldso_1.9.11-15_i386.deb), [75dpi X core fonts](https://archive.debian.org/debian/dists/slink/main/binary-i386/x11/xfonts-75dpi_3.3.2.3a-11.deb)

## License

The [MIT License](LICENSE) covers this project's launcher, shims, and documentation. Downloaded software retains its original license.

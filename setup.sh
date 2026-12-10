#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
umask 022

if [[ $(uname -s)/$(uname -m) != Linux/x86_64 ]]; then
    echo 'This launcher requires x86-64 Linux.' >&2
    exit 1
fi

for tool in ar as curl flock gcc gzip ld nm objcopy python3 sha256sum tar; do
    command -v "$tool" >/dev/null || { echo "Missing required command: $tool" >&2; exit 1; }
done

archive_name=netscape-v11N.tar.gz
archive_url=https://netscape.retropc.se/1/netscape-v11N-export.i486-unknown-linux.tar.gz
download_sha=3cffe5cbe19f3a6afcc9b5a0acf8fed445b92d6de716c8950c44577d2b21097b
tar_sha=2cf839455b16d5e70c5ca9291eb82aeb10f920de3f28a761d0462a45cf4134ad
mirror=https://archive.debian.org/debian
mkdir -p build/downloads
exec 9>build/setup.lock
flock 9
stage=$(mktemp -d "$PWD/build/setup.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

verify() {
    printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
}

fetch() {
    local name=$1 url=$2 checksum=$3
    local cached=build/downloads/$name
    if [[ -f $cached ]] && verify "$checksum" "$cached"; then
        return
    fi
    curl -fL --retry 2 -o "$stage/$name" "$url"
    verify "$checksum" "$stage/$name" || {
        echo "SHA-256 mismatch for download: $url" >&2
        return 1
    }
    mv -f -- "$stage/$name" "$cached"
}

if [[ -v NETSCAPE11_ARCHIVE ]]; then
    archive=$NETSCAPE11_ARCHIVE
elif [[ -f $archive_name ]]; then
    archive=$archive_name
else
    archive=build/downloads/$archive_name
    fetch "$archive_name" "$archive_url" "$download_sha"
fi
if ! gzip -dc -- "$archive" >"$stage/netscape.tar" ||
    ! verify "$tar_sha" "$stage/netscape.tar"; then
    echo "Expected the original Netscape 1.1N Linux archive at $archive." >&2
    exit 1
fi
fetch libc4.deb "$mirror/dists/bo/main/binary-i386/libs/libc4_4.6.27-15.deb" \
    d99d9361062726ac1cf8e5e5ddedbea3049543a512de12a70c100c53965d0a04
fetch ldso.deb "$mirror/pool/main/l/ld.so/ldso_1.9.11-15_i386.deb" \
    4fa51282dbd03e40dbdccae8500b924caa16393981fb5df817b6216d811dbcc6
fetch fonts75.deb "$mirror/dists/slink/main/binary-i386/x11/xfonts-75dpi_3.3.2.3a-11.deb" \
    52462c6baad7d3aa030591cda3ab8bc80cd179dc78f3814d5f94c445e9fa4ef1

mkdir "$stage/original"
tar -xf "$stage/netscape.tar" -C "$stage/original"
ar p build/downloads/libc4.deb data.tar.gz | tar -xzOf - lib/libc.so.4.6.27 >"$stage/libc.so.4"
ar p build/downloads/ldso.deb data.tar.gz | tar -xzOf - ./lib/ld.so.1.9.11 >"$stage/ld.so"
ar p build/downloads/fonts75.deb data.tar.gz | tar -xzf - -C "$stage" \
    --strip-components=5 usr/X11R6/lib/X11/fonts/75dpi

python3 tools/build-image.py "$stage"
install -d build/app/nls build/fonts/75dpi
install -m 0644 "$stage/original/nls/"* build/app/nls/
install -m 0644 "$stage/original/"{XKeysymDB,LICENSE} build/app/
install -m 0644 "$stage/75dpi/"* build/fonts/75dpi/
mv -f -- "$stage/netscape.elf" build/app/netscape.elf
echo 'Ready. Run ./run-netscape.sh from an X11 or Xwayland session.'

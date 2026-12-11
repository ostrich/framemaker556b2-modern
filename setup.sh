#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if (( $# != 0 )); then
    printf 'Usage: %s\nSet FRAMEMAKER_ARCHIVE or FRAMEMAKER_HELP_ARCHIVE to use local archives.\n' "$0" >&2
    exit 2
fi
downloads="$root/downloads"
adobe=https://archive.org/download/fmlinux2
main_sha=133d8726988757b8d6fde9a36a0415a0183a18aa3785fc043962545dd2da9ab4
help_sha=fc855bec1b6c21825985a35fca409f02aa9c6169a4d5162b6d03687aaca41949

check_sha256() {
    local actual
    actual=$(sha256sum < "$2") || return 1
    [[ ${actual%% *} == "$1" ]] || {
        printf 'SHA-256 verification failed for %s\n' "$2" >&2
        return 1
    }
}

stage=$(mktemp -d "$root/.runtime.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$downloads"

fetch_verified() {
    local url=$1 digest=$2 destination=$3
    if [[ -f "$destination" ]] && check_sha256 "$digest" "$destination" 2>/dev/null; then
        return
    fi
    printf 'Downloading %s\n' "${destination##*/}"
    curl -fL --retry 2 "$url" -o "$stage/download" || return 1
    check_sha256 "$digest" "$stage/download" || return 1
    mv -fT -- "$stage/download" "$destination"
}

if [[ -v FRAMEMAKER_ARCHIVE ]]; then
    archive=$FRAMEMAKER_ARCHIVE
    check_sha256 "$main_sha" "$archive"
elif [[ -f "$root/fmlinux2.tar.gz" ]]; then
    archive="$root/fmlinux2.tar.gz"
    check_sha256 "$main_sha" "$archive"
else
    archive="$downloads/fmlinux2.tar.gz"
    fetch_verified "$adobe/fmlinux2.tar.gz" "$main_sha" "$archive"
fi

install_help() {
    local destination="$1/FM556_linux/fminit/usenglish/Help"
    local help_archive
    if [[ -v FRAMEMAKER_HELP_ARCHIVE ]]; then
        help_archive=$FRAMEMAKER_HELP_ARCHIVE
        check_sha256 "$help_sha" "$help_archive" || return 1
    elif [[ -f "$root/help.tar.gz" ]]; then
        help_archive="$root/help.tar.gz"
        check_sha256 "$help_sha" "$help_archive" || return 1
    else
        help_archive="$downloads/help.tar.gz"
        fetch_verified "$adobe/help.tar.gz" "$help_sha" "$help_archive" || return 1
    fi
    if [[ ! -r "$destination/Maker/helptoc.fm" ]]; then
        mkdir "$stage/help" || return 1
        tar -xzf "$help_archive" --no-same-owner --no-same-permissions -C "$stage/help" ./Help || return 1
        mv -nT -- "$stage/help/Help" "$destination" || return 1
    fi
    if [[ ! -r "$destination/Maker/helptoc.fm" ]]; then
        printf 'Could not install online help in %s.\n' "$destination" >&2
        return 1
    fi
    printf 'FrameMaker online help is installed.\n'
}

help_warning() {
    printf 'Warning: could not install optional online help. Continuing with FrameMaker setup.\n' >&2
}

build_shim() {
    local destination=$1
    "${CC:-gcc}" -m32 -shared -fPIC -nostdlib -fno-stack-protector \
        -Wall -Wextra -Wl,--hash-style=sysv -Wl,-z,defs \
        -o "$stage/maker-patch.so" "$root/shim/maker-patch.c" \
        -L"$destination/lib" -l:libc.so.6
    mv -f -- "$stage/maker-patch.so" "$destination/"
}

print_overview_command() {
    cat <<'EOF'

To launch with a writable copy of the bundled overview, run:

  mkdir -p state/home &&
    { test -e state/home/Overview.fm ||
      cp runtime/FM556_linux/fminit/usenglish/Overview.fm state/home/Overview.fm; } &&
    ./run-framemaker.sh -file /home/frame/Overview.fm
EOF
}

if [[ -e "$root/runtime" ]]; then
    install_help "$root/runtime" || help_warning
    build_shim "$root/runtime"
    printf 'FrameMaker shim updated. Run ./run-framemaker.sh.\n'
    print_overview_command
    exit 0
fi

mkdir -p "$stage/runtime/"{lib,fonts}
tar -xzf "$archive" --no-same-owner --no-same-permissions -C "$stage/runtime"
install_help "$stage/runtime" || help_warning

debian=https://archive.debian.org/debian
fetch_package() {
    local path=$1 digest=$2 source="$downloads/${1##*/}"
    fetch_verified "$debian/$path" "$digest" "$source"
    mkdir -p "$stage/packages/$3"
    ar p "$source" data.tar.gz | tar -xz --no-same-owner --no-same-permissions -C "$stage/packages/$3"
}

fetch_package pool/main/g/glibc/libc6_2.3.6.ds1-13etch10+b1_i386.deb \
    84222fbeea2b23d20a23d1fe5f32cd59a099edfdfa2cb0c3c1777665a62a2e93 libc
fetch_package pool/main/x/xfree86/xlibs_4.1.0-16woody6_i386.deb \
    834e2e922a34fc7f4cbceb310a2b70579437ee3b2f83704c41252a48c0dcad56 xlibs
fetch_package dists/slink/main/binary-i386/x11/xfonts-base_3.3.2.3a-11.deb \
    12357377bc06244677df4c97841b6832e07598959d0847f4c10312bf0d2f3ed9 base
fetch_package dists/slink/main/binary-i386/x11/xfonts-75dpi_3.3.2.3a-11.deb \
    52462c6baad7d3aa030591cda3ab8bc80cd179dc78f3814d5f94c445e9fa4ef1 dpi75
fetch_package dists/slink/main/binary-i386/x11/xfonts-100dpi_3.3.2.3a-11.deb \
    f0109ca73d78cf9f98614bbf534c8b7d7b90791caaded295a766c762f88d5bc5 dpi100

cp -a "$stage/packages/libc/lib/." "$stage/runtime/lib/"
cp -a "$stage/packages/xlibs/usr/X11R6/lib/"libX11.so.6* "$stage/runtime/lib/"
cp -a "$stage/packages/xlibs/usr/X11R6/lib/X11/locale" "$stage/runtime/"
for entry in base:misc dpi75:75dpi dpi100:100dpi; do
    cp -a "$stage/packages/${entry%:*}/usr/X11R6/lib/X11/fonts/${entry#*:}" "$stage/runtime/fonts/"
done
build_shim "$stage/runtime"
mv -nT -- "$stage/runtime" "$root/runtime"
printf 'FrameMaker is ready. Run ./run-framemaker.sh.\n'
print_overview_command

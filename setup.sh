#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

caller_dir=$PWD
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_NAME='FrameMaker 5.5.6 Beta 2'
source "$root/scripts/common.sh"
source "$root/scripts/setup-common.sh"

if (( $# != 0 )); then
    printf 'Usage: %s\nSet FRAMEMAKER_ARCHIVE or FRAMEMAKER_HELP_ARCHIVE to use local archives.\n' "$0" >&2
    exit 2
fi
begin_setup
require_commands flock sha256sum "${CC:-gcc}"
mkdir -p "$root/state" "$root/downloads"
lock_runtime "$root/state/session.lock"
stage=$(mktemp -d "$root/.runtime.XXXXXXXX")
trap cleanup_setup EXIT
downloads=$root/downloads
adobe=https://archive.org/download/fmlinux2
maker_sha=91f14640fe558702fbb7ca745c1a232d080151b0ba4c74f9aea84c2f5e83cf7c
main_sha=133d8726988757b8d6fde9a36a0415a0183a18aa3785fc043962545dd2da9ab4
help_sha=fc855bec1b6c21825985a35fca409f02aa9c6169a4d5162b6d03687aaca41949

install_help() {
    local destination="$1/FM556_linux/fminit/usenglish/Help"
    if [[ ! -v FRAMEMAKER_HELP_ARCHIVE && -r "$destination/Maker/helptoc.fm" ]]; then
        status "Using installed FrameMaker help"
        return 0
    fi

    resolve_media FRAMEMAKER_HELP_ARCHIVE help.tar.gz "$adobe/help.tar.gz" \
        "$downloads/help.tar.gz" "$help_sha" || return
    local help_archive=$media_path

    if [[ -r "$destination/Maker/helptoc.fm" ]]; then
        return 0
    fi
    if ! command -v tar >/dev/null; then
        error "Install tar to extract FrameMaker help."
        return 1
    fi
    mkdir "$stage/help" || return
    tar -xzf "$help_archive" --no-same-owner --no-same-permissions -C "$stage/help" ./Help || return
    if [[ ! -r "$stage/help/Help/Maker/helptoc.fm" ]]; then
        error "FrameMaker help is incomplete in $help_archive."
        return 1
    fi
    if [[ -e "$destination" || -L "$destination" ]]; then
        error "Move the incomplete help directory $destination aside and rerun setup."
        return 1
    fi
    mv -T -- "$stage/help/Help" "$destination" || return
    status "Installed FrameMaker help"
}

help_warning() {
    warn "FrameMaker is usable without online help. Rerun setup to try installing help again."
}

runtime_usable() {
    local path=$1 maker="$1/FM556_linux/bin/linuxm.glibc2.i386/maker"
    local lib="$1/lib" library dependencies
    [[ -x "$maker" && -x "$lib/ld-linux.so.2" && -d "$path/locale" &&
        -r "$path/fonts/misc/fonts.dir" && -r "$path/fonts/75dpi/fonts.dir" &&
        -r "$path/fonts/100dpi/fonts.dir" ]] || return 1
    matches_sha256 "$maker" "$maker_sha" || return 1

    # The legacy loader can fall back to incompatible host libraries. Check
    # both glibc variants before testing resolution on the current CPU.
    for library in libc.so.6 libm.so.6 libdl.so.2; do
        [[ -s "$lib/$library" && -s "$lib/tls/$library" ]] || return 1
    done
    [[ -s "$lib/libX11.so.6" ]] || return 1
    dependencies=$("$lib/ld-linux.so.2" --library-path "$lib" --list "$maker") || return 1
    for library in libX11.so.6 libc.so.6 libm.so.6 libdl.so.2; do
        [[ "$dependencies" == *"$library => $lib/"* ]] || return 1
    done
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

if [[ ! -v FRAMEMAKER_ARCHIVE ]] && runtime_usable "$root/runtime"; then
    setup_step "Updating the installed compatibility shim"
    build_shim "$root/runtime"
    setup_step "Checking optional FrameMaker help"
    install_help "$root/runtime" || help_warning
    setup_ready run-framemaker.sh
    print_overview_command
    exit 0
fi

require_commands ar tar
setup_step "Resolving FrameMaker archive"
resolve_media FRAMEMAKER_ARCHIVE fmlinux2.tar.gz "$adobe/fmlinux2.tar.gz" \
    "$downloads/fmlinux2.tar.gz" "$main_sha"
archive=$media_path

setup_step "Extracting FrameMaker"
mkdir -p "$stage/runtime/"{lib,fonts}
tar -xzf "$archive" --no-same-owner --no-same-permissions -C "$stage/runtime"
setup_step "Checking optional FrameMaker help"
help_dir=FM556_linux/fminit/usenglish/Help
if [[ -r "$root/runtime/$help_dir/Maker/helptoc.fm" && ! -e "$stage/runtime/$help_dir" ]]; then
    cp -a "$root/runtime/$help_dir" "$stage/runtime/$help_dir"
fi
install_help "$stage/runtime" || help_warning

debian=https://archive.debian.org/debian
fetch_package() {
    local path=$1 digest=$2 source="$downloads/${1##*/}"
    fetch_verified "$debian/$path" "$source" "$digest"
    status "Extracting ${source##*/}"
    extract_deb_data "$source" "$stage/packages/$3"
}

setup_step "Resolving and extracting runtime dependencies"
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
setup_step "Building the compatibility shim"
runtime_usable "$stage/runtime" || die "The staged FrameMaker runtime is incomplete."
build_shim "$stage/runtime"
setup_step "Installing the runtime"
publish_paths "$stage" "$root" runtime
setup_ready run-framemaker.sh
print_overview_command

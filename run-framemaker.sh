#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
runtime="$root/runtime"
app=/opt/framemaker
arch=linuxm.glibc2.i386

usage() {
    printf 'Usage: %s [--help] [FrameMaker options]\n' "$0"
}

case ${1:-} in
    --help) usage; exit 0 ;;
    --*)
        printf 'Unknown launcher option: %s\n' "$1" >&2
        usage >&2
        exit 2
        ;;
esac

maker="$runtime/FM556_linux/bin/$arch/maker"
if [[ ! -x "$maker" || ! -r "$runtime/maker-patch.so" ]]; then
    printf 'Run ./setup.sh first.\n' >&2
    exit 1
fi
digest=$(sha256sum < "$maker")
if [[ ${digest%% *} != 91f14640fe558702fbb7ca745c1a232d080151b0ba4c74f9aea84c2f5e83cf7c ]]; then
    printf 'The Maker patch requires the original FrameMaker 5.5.6b257 executable.\n' >&2
    exit 1
fi
if [[ ! ${DISPLAY:-} =~ ^(unix)?:([0-9]+)(\.[0-9]+)?$ ]]; then
    printf 'FrameMaker requires a local X11 or Xwayland display.\n' >&2
    exit 1
fi
socket="/tmp/.X11-unix/X${BASH_REMATCH[2]}"
if [[ ! -S "$socket" ]]; then
    printf 'X11 socket is missing at %s\n' "$socket" >&2
    exit 1
fi
for tool in bwrap flock xset; do
    command -v "$tool" >/dev/null || { printf 'Missing command: %s\n' "$tool" >&2; exit 1; }
done
loader_path=$(realpath -m /lib/ld-linux.so.2)
if [[ ! -f "$loader_path" ]]; then
    printf 'Install the distribution package that provides /lib/ld-linux.so.2.\n' >&2
    exit 1
fi

mkdir -p "$root/state/home"
exec 9>"$root/state/session.lock"
flock -n 9 || { printf 'FrameMaker is already running in this checkout.\n' >&2; exit 1; }

username=$(id -un)
# The beta's bundled license utility accepts this local personal license.
license_file="$root/state/home/fminit/licenses"
if [[ ! -e "$license_file" ]]; then
    mkdir -p -- "${license_file%/*}"
    license_stage=$(mktemp -- "$license_file.XXXXXXXX")
    if ! printf '<Owner Local FrameMaker*>
<Timeout 999>
<License
	<Count 1>
	<Password CF7E21*>
	<Product FrameMaker-USUK>
	<Serial 00001*>
	<Type Personal>
	<User %s>
	<Vendor AdobeLinuxTP>
	<Version 5>
>\n' "$username" >"$license_stage" ||
       ! mv -nT -- "$license_stage" "$license_file"; then
        rm -f -- "$license_stage"
        exit 1
    fi
    rm -f -- "$license_stage"
fi

font_paths=$(xset q | awk '/^Font Path:/ {getline; sub(/^[[:space:]]+/, ""); print}')
added_fonts=()
remove_fonts() {
    local font
    for font in "${added_fonts[@]}"; do
        xset -fp "$font" >/dev/null 2>&1 || true
    done
}
trap remove_fonts EXIT
child=
stop() {
    if [[ -n "$child" ]]; then
        kill "$child" 2>/dev/null || true
        wait "$child" 2>/dev/null || true
    fi
    exit "$1"
}
trap 'stop 130' INT
trap 'stop 143' TERM
for font in "$runtime"/fonts/{misc,75dpi,100dpi}; do
    [[ ",$font_paths," == *",$font,"* ]] && continue
    if xset +fp "$font"; then
        added_fonts+=("$font")
    else
        printf 'Could not add X11 font path %s\n' "$font" >&2
    fi
done

system_paths=()
for path in /bin /lib /lib32 /lib64; do
    if [[ -L "$path" ]]; then
        system_paths+=(--symlink "$(readlink -- "$path")" "$path")
    elif [[ -d "$path" ]]; then
        system_paths+=(--ro-bind "$path" "$path")
    fi
done

auth_args=()
authority=${XAUTHORITY:-$HOME/.Xauthority}
if [[ -r "$authority" ]]; then
    auth_args=(--ro-bind "$authority" /xauthority --setenv XAUTHORITY /xauthority)
fi

# Mount the legacy interpreter at the ELF PT_INTERP path for the i386 helpers.
# The old libraries live separately from the host's 64-bit shell and tools.
ulimit -c 0
exec 8< <(printf "127.0.0.1 localhost %s\n" "$(uname -n)")
bwrap --new-session --die-with-parent --unshare-pid --unshare-net --clearenv \
    --ro-bind /usr /usr "${system_paths[@]}" \
    --ro-bind "$runtime/lib/ld-linux.so.2" "$loader_path" \
    --ro-bind-try /etc/ld.so.cache /etc/ld.so.cache \
    --ro-bind-try /etc/passwd /etc/passwd --ro-bind-try /etc/group /etc/group \
    --ro-bind-try /etc/localtime /etc/localtime \
    --ro-bind-data 8 /etc/hosts \
    --dev /dev --proc /proc --tmpfs /tmp --ro-bind "$socket" "$socket" \
    --ro-bind "$runtime" /legacy --ro-bind "$runtime/FM556_linux" "$app" \
    --bind "$root/state/home" /home/frame --chdir /home/frame \
    "${auth_args[@]}" --setenv LD_PRELOAD /legacy/maker-patch.so \
    --setenv HOME /home/frame --setenv USER "$username" \
    --setenv PATH "$app/bin:/usr/bin:/bin" --setenv LC_ALL C \
    --setenv DISPLAY "$DISPLAY" --setenv LD_LIBRARY_PATH /legacy/lib \
    --setenv FMHOME "$app" --setenv FMARCH "$arch" \
    --setenv INIDIR "$app/fminit/filters" --setenv XLOCALEDIR /legacy/locale \
    --setenv XKEYSYMDB "$app/fminit/XKeysymDB" \
    --setenv XBMLANGPATH "$app/fminit/bitmaps/%B" \
    -- "$app/bin/$arch/maker" -noapi -nlfixedonly "$@" &
child=$!
wait "$child"

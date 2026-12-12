#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_NAME='FrameMaker 5.5.6 Beta 2'
source "$root/scripts/common.sh"
source "$root/scripts/launch-common.sh"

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
require_runtime -d "$runtime"
require_commands bwrap flock sha256sum xset
loader_path=$(realpath -m /lib/ld-linux.so.2)
[[ -x "$loader_path" ]] || die "Install the distribution package that provides /lib/ld-linux.so.2."

mkdir -p "$root/state/home"
lock_runtime "$root/state/session.lock"
require_runtime -x "$maker"
require_runtime -r "$runtime/maker-patch.so"
matches_sha256 "$maker" 91f14640fe558702fbb7ca745c1a232d080151b0ba4c74f9aea84c2f5e83cf7c ||
    die "The Maker patch requires the original FrameMaker 5.5.6b257 executable. Run ./setup.sh."
socket=$(local_x_socket)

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
        die "Could not create $license_file."
    fi
    rm -f -- "$license_stage"
fi

trap unregister_fonts EXIT
register_fonts "$runtime"/fonts/{misc,75dpi,100dpi}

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
run_application direct bwrap --new-session --die-with-parent --unshare-pid --unshare-net --clearenv \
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
    -- "$app/bin/$arch/maker" -noapi -nlfixedonly "$@"

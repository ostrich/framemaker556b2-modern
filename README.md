# FrameMaker 5.5.6 Beta 2 on modern Linux

Run Adobe’s native Linux/i386 beta of FrameMaker 5.5.6.

**No system-wide install.** Run setup and launch as your regular user. The scripts leave host packages and system configuration untouched. The runtime, downloads, and default app profile live in this checkout.

## Setup and launch

Run from this checkout.

```sh
./setup.sh
./run-framemaker.sh
```

Setup downloads `fmlinux2.tar.gz` from the Internet Archive and the pinned runtime and bitmap fonts from Debian. It also tries to fetch and install `help.tar.gz`. If online help is unavailable, setup warns and continues, and you can rerun it later to install help. Downloads are verified by SHA-256 and cached under `downloads/`. [Archived Adobe beta downloads](https://archive.org/download/fmlinux2)

To use local copies, place `fmlinux2.tar.gz` and `help.tar.gz` in the checkout root or set `FRAMEMAKER_ARCHIVE` and `FRAMEMAKER_HELP_ARCHIVE` to their paths.

## Requirements

- x86-64 Linux with i386 execution and a local X11 or Xwayland session.
- Setup needs Bash, GNU binutils, `tar`, `flock`, `sha256sum`, and GCC or another compiler that can emit i386 code with `-m32`. Install `curl` for automatic downloads.
- The launcher needs `bwrap` (bubblewrap), `flock`, `xset`, and the host package that provides `/lib/ld-linux.so.2`. On Arch Linux, install `lib32-glibc`, `bubblewrap`, and `xorg-xset`.

## Using FrameMaker

The full editor supports **Save** and **Save As**.

To open the bundled `Overview.fm`, use the command printed at the end of `./setup.sh`. The document was saved with older Symbol font metrics. If FrameMaker asks to reformat it, choose **OK** to open it.

The launcher creates a local personal license at `state/home/fminit/licenses` on first launch. [Adobe's end-of-beta announcement](https://lwn.net/2000/1130/a/noframe.php3)

FrameMaker’s writable home is `state/home/`. To open a file directly, put a copy there and use its `/home/frame/` path.

```sh
./run-framemaker.sh -nosplash -file /home/frame/example.mif
```

**EXIT** asks whether to save unsaved documents and books before closing.

Click **HELP** on the button bar to open the installed online help. The launcher uses Adobe's `-noapi` option, and RPC registration can still produce a console warning. Printing and export remain unverified.

## How it works

The launcher runs the native i386 Maker executable with a staged Debian glibc and X11 runtime. A preload shim checks the original instruction bytes before patching the beta expiration check and broker calls in memory. Maker still reads a local personal license.

Bubblewrap maps the legacy ELF interpreter for the i386 helper programs, puts Adobe's installation under `/opt/framemaker`, and backs the writable `/home/frame` with `state/home/`. Maker uses the host's X11 or Xwayland session and the launcher temporarily registers the bundled bitmap fonts.

## License

The launcher and shim source are [MIT-licensed](LICENSE). The Adobe beta and Debian runtime are downloaded separately.

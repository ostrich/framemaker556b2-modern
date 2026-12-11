# FrameMaker 5.5.6 Beta 2 on Linux

Run Adobe's native i386 FrameMaker Linux beta on an x86-64 Linux host. The launcher starts Adobe's full editor with native **Save** and **Save As**.

## Run FrameMaker

Use an x86-64 kernel with i386 executable support and a local X11 or Xwayland session. Setup needs Bash, curl, tar, GNU binutils and a compiler that can emit i386 code with `-m32`. The launcher needs bubblewrap, flock, xset and the host package that provides `/lib/ld-linux.so.2`. On Arch Linux the relevant packages are `lib32-glibc`, `bubblewrap` and `xorg-xset`.

Run from this checkout.

```sh
./setup.sh
./run-framemaker.sh
```

Setup downloads `fmlinux2.tar.gz` from the Internet Archive and the pinned runtime and bitmap fonts from Debian. It also tries to fetch and install `help.tar.gz`. If online help is unavailable, setup warns and continues, and you can rerun it later to install help. Downloads are verified by SHA-256 and cached under `downloads/`. [Archived Adobe beta downloads](https://archive.org/download/fmlinux2)

To use local copies, place `fmlinux2.tar.gz` and `help.tar.gz` in the checkout root or set `FRAMEMAKER_ARCHIVE` and `FRAMEMAKER_HELP_ARCHIVE` to their paths. For each file, setup checks the environment override first, then the checkout root, then the download cache.

Run setup and the launcher as your regular user. Setup keeps FrameMaker and its compatibility libraries inside the checkout. The launcher runs FrameMaker in a bubblewrap sandbox with a private network, read-only mounts for the Adobe installation and host system files, and a writable home backed by `state/home/`. Library overrides apply inside the sandbox. The launcher adds the bundled bitmap fonts to your X11 session and removes the font paths it added on exit.

To open the bundled `Overview.fm`, use the command printed at the end of `./setup.sh`. The document was saved with older Symbol font metrics. If FrameMaker asks to reformat it, choose **OK** to open it.

The launcher creates a local personal license at `state/home/fminit/licenses` on first launch. It patches the beta expiration check and local broker calls in memory. [Adobe's end-of-beta announcement](https://lwn.net/2000/1130/a/noframe.php3)

To open a file directly, place a copy in `state/home/` and use its sandbox path.

```sh
./run-framemaker.sh -nosplash -file /home/frame/example.mif
```

**EXIT** asks whether to save unsaved documents and books before closing.

Click **HELP** on the button bar to open the installed online help. The launcher uses Adobe's `-noapi` option, and RPC registration can still produce a console warning. Printing and export remain unverified.

The launcher and shim source are [MIT-licensed](LICENSE). The Adobe beta and Debian runtime are downloaded separately.

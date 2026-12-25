# Pandory1200 cross toolchain

Builds native programs for THEA1200 running Pandory, from an x86-64 PC with Docker.

## Target

| | | Where this comes from |
|---|---|---|
| CPU | ARM Cortex-A53, ARMv8 | Compiler settings recorded in the Pandory image |
| Userland | 32-bit ARM hard-float (`armhf`) | Every Pandory binary |
| Kernel | Linux 3.10.65, 64-bit | Kernel module version strings |
| SoC | Allwinner (`sunxi`), exact chip not named | Kernel config |
| GPU | ARM Mali-T720, OpenGL ES 3.1, framebuffer driver | Pandory's on-device log |
| C / C++ libraries | glibc 2.31, libstdc++ 3.4.28 | Pandory image |
| SDL | Custom SDL2 2.0.9 with a `malifb` video driver | Pandory image |

The image is Debian 11 because it has the same glibc and libstdc++ versions.
Programs built on a newer distribution will usually refuse to start on the console.

## What isn't in this repository

Only scripts, configuration and examples are here. Everything else is fetched:

| Item | Source | How |
|---|---|---|
| Debian 11 base image | Docker Hub, pinned by digest | `./pandory build` |
| GCC 10, build tools, headers | snapshot.debian.org, pinned to 2026-08-24 | `./pandory build` |
| SDL2 2.0.9 headers | libsdl.org, checksum verified | `./pandory build` |
| Console libraries, including ARM's proprietary Mali driver | [Pandory1200 by Team Pandory](https://teampandory.itch.io/pandory1200) | Download the zip, then `./pandory setup` |

The Pandory zip is the one manual download: it is free, but itch.io puts it behind a
"name your own price" page. `setup` copies the libraries it needs into `device/`, which
git ignores. Don't publish `device/`, or a Docker image with it added.

## Recreate the environment

You need an x86-64 Linux PC, about 3 GB of disk space, an internet
connection, and Pandory1200 (step 3).

A Mac with Apple silicon works too, with Apple's `container` instead of Docker: run
`container system start` once, then start at step 2. The `pandory` script finds it.

1. Install Docker (Ubuntu shown), then log out and back in. Membership of the
   `docker` group is equivalent to root access.

   ```bash
   sudo apt install docker.io
   sudo usermod -aG docker $USER
   ```

2. Build the compiler image. Everything is pinned to one dated Debian snapshot, so
   rebuilding later gives the same versions.

   ```bash
   ./pandory build
   ```

3. Download the main `Pandory1200-….zip` from
   <https://teampandory.itch.io/pandory1200> (not the extras), and give `setup` its path:

   ```bash
   ./pandory setup ~/Downloads/Pandory1200-20261223-v1.zip
   ```

   The `Pandory` folder from an existing Pandory USB stick works too. Repeat this step
   after a Pandory update.

4. Build the demos. The results go in `dist/`.

   ```bash
   ./pandory demos
   ```

## Copy programs to the Pandory USB stick

`./pandory demos` lays `dist/` out exactly like the USB stick:

```
dist/hello                                    -> top of the stick
dist/Pandory/.Apps/sdl-demo/sdl-demo.app      -> Pandory/.Apps/sdl-demo/ on the stick
```

1. Shut down the console, move its Pandory stick to the PC, and open it once in the
   file manager so it mounts. Find its path:

   ```bash
   ls /run/media/$USER
   ```

2. Set that path (replace `STICK`) and check it is the right stick. This must list
   `pandory.sqxz`; if it doesn't, stop.

   ```bash
   USB="/run/media/$USER/STICK"
   ls "$USB/Pandory/.fs"
   ```

3. Copy. The `/.` matters: it merges into the existing folders and leaves Pandory's
   own files alone.

   ```bash
   cp -rv dist/. "$USB/"
   ```

4. Finish writing and unmount before unplugging:

   ```bash
   sync
   umount "$USB"
   ```

With a file manager instead: press Ctrl+H to show hidden folders (`.Apps` is one), copy
`dist`'s contents to the top of the stick, and choose **Merge**, never Replace.

For your own programs, copy a command-line binary anywhere on the stick, and a package to
a folder of the same name:

```bash
mkdir -p "$USB/Pandory/.Apps/NAME"
cp NAME.app "$USB/Pandory/.Apps/NAME/"
```

## Run them on the console

Put the stick back, start **Start Terminal (Linux)** from the console's menu, and run:

```
/run/media/usb/hello
open sdl-demo.app
```

`hello` prints the kernel, glibc version and core count. `sdl-demo` shows an orange
square on dark blue; move it with a controller or the arrow keys, and quit with
Start or Escape.

If the demo doesn't appear, save its messages and read the file on the PC:

```
open sdl-demo.app > /run/media/usb/sdl-demo.log 2>&1
```

## Build your own programs

The current directory appears in the container as `/work`. With this repository's
`pandory` script on your `PATH`:

```bash
pandory exec make
pandory run ./myprogram
pandory package myprogram ./myprogram
```

- `CC`, `CXX` and the CMake toolchain file are already set.
- For autotools: `./configure --host=arm-pandory-linux-gnueabihf`.
- `pandory check BINARY` reports missing libraries or symbols, separately for the
  full-screen environment (`base`) and Xfce (`desktop`), which ship different libraries.
- `pandory run` uses QEMU with the console's libraries. It doesn't emulate the GPU
  or the 3.10 kernel, so graphics and newer system calls need testing on the console.

## Tools that run on the console

`./pandory tools` builds these to run on the console itself, for example in an Xfce
terminal. It doesn't need Pandory's zip or `./pandory setup`, only the image from
`./pandory build`.

| Tool | Version | Linking |
|---|---|---|
| gcc, g++ (with binutils) | 10.5.0 (2.46.1) | fully static |
| ninja | 1.13.2 | fully static |
| cmake | 4.5.2 | fully static |
| zsh | 5.9.3 | fully static |
| python, pip | 3.14.11 | needs only the console's glibc |
| lua | 5.4.9 | needs only the console's glibc |
| nvim | 0.13.0 | needs only the console's glibc |

The last three aren't fully static because a static program can't load `.so` files. That
would rule out compiled Python and Lua modules and Neovim's syntax parsers.

```bash
./pandory tools
```

The result is `dist/pandory-tools/`, about 280 MB. An interrupted build carries on where it
stopped. Sources and build trees (about 9 GB) are kept in a Docker volume,
`pandory-tools-build`; delete it to get the space back, or to rebuild everything. If you
built the image before `tools` existed, run `./pandory build` again first.

Copy the folder to the stick as described above. That is about 9,000 small files, so it can
take a while. It can sit at any path, and works on FAT because it contains no symlinks.
Then, in a terminal on the console, check it once:

```
sh /run/media/usb/pandory-tools/selftest.sh
```

Either start the included zsh, which sets everything up:

```
/run/media/usb/pandory-tools/bin/zsh
```

or load the tools into the shell you already have (add this line to `~/.bashrc` or
`~/.profile` to make it permanent):

```
. /run/media/usb/pandory-tools/env.sh
```

`env.sh` puts `bin` on `PATH`, and tells zsh, Lua and Python where their files are. Only
adding `bin` to `PATH` is enough for gcc, ninja and nvim.

Good to know:

- gcc has the glibc 2.31 headers but no others. For SDL2, zlib and so on, copy the headers
  over or cross-compile on the PC. Programs it builds also run elsewhere on the console.
- gcc has no link-time optimisation (`-flto`), which needs plugins.
- There is no `make`, so `env.sh` makes ninja CMake's default generator.
- Python has no tkinter, GNU dbm or zstd modules. `pip install` works, and builds C
  extensions with the included gcc.
- On a FAT stick use `python -m venv --copies`, as FAT has no symlinks.
- The self-test passes on 32-bit ARM Debian 11 under QEMU, also with every system call newer
  than Linux 3.10 disabled. A real console is still the only full test.
- Versions and checksums are in `native/sources.txt`; the build is `native/build.sh`.

## Notes on running programs

The USB stick is mounted executable, at `/run/media/usb`.

Packages are read-only while running, so write saves to the folder in `$APPDATADIR`.

Xfce has no `open` command, and its menu entries are a fixed list inside Pandory's
own files, so new packages don't appear there.

## Libraries

- `-lSDL2`, `-lSDL2_image`, `-lSDL2_ttf`, `-lEGL` and `-lGLESv2` link to the console's
  own copies. SDL2 calls added after 2.0.9 aren't available.
- SDL2_image and SDL2_ttf exist only in the full-screen environment, not in Xfce.
- Use OpenGL ES, not desktop OpenGL.
- zlib, libpng, ALSA, freetype and ncurses are included. The console
  lacks Debian's `libtinfo`, so link ncurses statically (`-l:libncursesw.a -l:libtinfo.a`).
- For anything else, add `libfoo-dev:armhf` to `image/install.sh` and rebuild. If
  `pandory check` then says it is missing on the console, link it statically.
- A fully static binary (`-static`) runs in either environment, but can't use SDL or the GPU.

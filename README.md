# Debian for THEA1200

Builds a Debian 12 desktop for THEA1200 with [Pandory1200](https://teampandory.itch.io/pandory1200).
It runs from the Pandory USB stick and starts from the console's own menu. You get Xfce, `apt`,
`sudo` and a normal writable disk, so you can install compilers and other tools and work on the
console itself.

The console's firmware isn't changed. Take the stick out and it's a normal THEA1200 again.

## What you need

- THEA1200 with a working Pandory USB stick. The stick must be **exFAT**, because the disk image
  is too big for FAT32, and have a little over 4 GB free.
- Pandory's `Xfce Desktop.app` on the stick. Debian uses its display driver.
- A Mac with Apple silicon and Apple's `container`, or a Linux PC with Docker.
- About 10 GB of free disk space and an internet connection.

On a Mac, run `container system start` once. On Ubuntu, install Docker, then log out and back in
(membership of the `docker` group is equivalent to root access):

```bash
sudo apt install docker.io
sudo usermod -aG docker $USER
```

## Build it

Download the main `Pandory1200-….zip` from <https://teampandory.itch.io/pandory1200> (not the
extras; it's free, behind a "name your own price" page) and give the build its path:

```bash
./pandory debian ~/Downloads/Pandory1200-20261223-v1.zip
```

The `Pandory` folder on your stick works in place of the zip. The result is in `dist/Pandory/`:

| File | What it is |
|---|---|
| `Debian Desktop.hdf`, `Debian Desktop.cfg` | the menu entry |
| `.Apps/Debian/debian.img` | Debian's disk, 4 GB |
| `.Apps/Debian/start.sh`, `loopattach`, `e2fsck` | start Debian, and check its disk first |

Two settings go in front of the command:

- `DEBIAN_SIZE=8G` makes a bigger disk.
- `MENU_ONLY=1` rebuilds only the menu entry, not the disk.

## Install it

Copy the files to the same places on the stick, next to Pandory's own. On a Mac, with the stick's
name for `STICK`:

```bash
USB="/Volumes/STICK"
ls "$USB/Pandory/.fs/pandory.sqxz"     # if this fails, it's the wrong stick: stop
cp -Rv "dist/Pandory/Debian Desktop.hdf" "dist/Pandory/Debian Desktop.cfg" "$USB/Pandory/"
mkdir -p "$USB/Pandory/.Apps/Debian"
cp -Rv dist/Pandory/.Apps/Debian/. "$USB/Pandory/.Apps/Debian/"
diskutil eject "$USB"
```

On Linux the stick is usually at `/run/media/$USER/STICK` or `/media/$USER/STICK`; finish with
`sync` and `umount "$USB"`.

- **This replaces a Debian disk that is already there, with everything saved in it.** To update
  only the menu entry, copy just the `.hdf` and `.cfg`.
- Keep the names and places. The menu entry looks for itself as `Pandory/Debian Desktop.hdf`.
- `.Apps` is a hidden folder. In Finder press Cmd+Shift+., in a Linux file manager Ctrl+H.

## Use it

Start **Debian Desktop** from the `Pandory` folder in the console's menu.

- You are the user `pandory`. `sudo` needs no password.
- The stick is at `/run/media/usb`.
- Pandory runs the network, so set up Wi-Fi there.
- To stop, log out of Xfce or run `sudo poweroff`. Debian shuts down and the menu returns. Always
  do this before switching off or pulling the stick.

## Develop on it

Install what you need in a terminal on the console:

```bash
sudo apt update
sudo apt install build-essential git cmake ninja-build zsh python3-pip python3-venv lua5.4 neovim
```

That gives you gcc 12.2, CMake 3.25, ninja 1.11, zsh 5.9, Python 3.11, Lua 5.4 and Neovim 0.7. It
takes about 630 MB, and leaves about 2.5 GB free on the 4 GB disk.

For libraries, install their `-dev` package, such as `libsdl2-dev`. Programs are built for
32-bit ARM (`armhf`).

What you build runs in Debian. Two things still need the separate
[cross toolchain](docs/cross-toolchain.md):

- **Pandory apps** (`NAME.app`), and other programs that use Pandory's own libraries, which are
  older than Debian's. A simple command-line program also runs there if you link it with `-static`.
- **The GPU.** Debian's programs draw without it, and OpenGL would be very slow.

## If something goes wrong

- **It returns to the menu straight away:** put the stick in the computer and read `menu.log` and
  `debian.log` in `Pandory/.Apps/Debian/`. After a failure, `debian.log` includes kernel messages
  and Debian's own logs.
- **The screen stays black:** wait a minute before switching off, so that the log is saved.
- **"The disk image needs a manual check":** copy `debian.img` to the stick again, or repair it
  on a Linux PC with `e2fsck -f debian.img`. Don't cut or shrink the file. Its last block is a
  marker: without it, the console's exFAT driver ignores empty space at the end and sees a
  broken disk.
- **A package can't be configured:** newer firmware takes some rights away from root, including
  changing file owners. Debian ignores failed owner changes there so that most packages install,
  but a service that must own its files may not. The exim4 mail server is one; remove it with
  `sudo apt purge exim4-daemon-light`, or `apt` keeps reporting it.
- **Starting services:** there is no systemd, which needs a newer kernel. Use
  `sudo service NAME start`.

## How it works

- **Menu entry.** `debian/make-hdf.py` makes it from Pandory's `Pandory Desktop (Linux).hdf`. The
  loader in it opens the HDF by a built-in path and runs a script stored in it on the console's
  Linux. Both are changed to Debian's.
- **Start.** Pandory sets up the stick and network, and `debian/start.sh` starts Debian from
  `debian.img` with its own init (sysvinit) and process tree.
- **Kernel.** The console's own kernel, Linux 3.10.65, keeps running. Replacing it with `kexec`
  isn't possible: 64-bit ARM got that in Linux 4.8. A new kernel would also lose the vendor's
  drivers for the display, GPU and USB.
- **Screen.** It belongs to the X server in Pandory's `Xfce Desktop.app`, which knows the Mali
  display driver. Debian's programs connect to it.
- **Disk.** `debian/build.sh` makes it with `mmdebstrap`; the list of packages is in there.

## What has been tested

- It starts on a real THEA1200 (kernel 3.10.65), from a menu entry built on a Mac.
- Under QEMU, with system calls newer than Linux 3.10 disabled: starting, the desktop and shutting
  down, both with and without the rights that newer firmware removes.
- Installing and running the tools under [Develop on it](#develop-on-it), also under QEMU.
- Not checked yet: sound on the console, and building on a Linux PC with Docker.

## Don't publish

- `Debian Desktop.hdf` contains Pandory's loader, whose licence doesn't allow sharing changed
  copies.
- `device/`, made by the cross toolchain, contains ARM's proprietary Mali driver.

Git ignores `dist/` and `device/`. Only scripts, configuration and examples are in this repository.

## Without Debian

| | |
|---|---|
| [Cross toolchain](docs/cross-toolchain.md) | build Pandory apps and GPU programs on a PC or Mac |
| [Tools for Pandory's own desktop](docs/pandory-tools.md) | gcc, cmake, python, nvim and more as a folder on the stick, for use without starting Debian |

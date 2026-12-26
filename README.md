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

## Get Pandory's files

The build needs files from Pandory1200, which is Team Pandory's work and isn't in this repository.
Get them in one of two ways:

**Download the zip** (about 2 GB, free):

1. Open <https://teampandory.itch.io/pandory1200> and click **Download Now**. "Name your own
   price" can be 0.
2. In the file list, take **`Pandory1200-<date>-v1.zip`**, the first one. You don't need the
   ones marked `[Extra]`. It's an external download, so the browser goes to another site for it.
3. Don't unpack it. Move it to a folder called `device` in this repository:

   ```bash
   mkdir -p device
   mv ~/Downloads/Pandory1200-*.zip device/
   ```

**Or use your Pandory stick:** plug it in and use its `Pandory` folder wherever the zip is
mentioned below, such as `/Volumes/STICK/Pandory`. The build only reads it.

Use the version that is on your stick. This was built with `Pandory1200-20261223-v1.zip`; a
different version may stop the build with a message that something in it has changed.

### Don't commit or share them

Git ignores `device/` and `dist/`, and also any Pandory zip, `.hdf`, `.sqxz` or `.app` file
elsewhere in the repository. So a normal `git add` leaves them out; don't force it with `-f`. To
check, this must print nothing:

```bash
git ls-files device dist '*.zip' '*.hdf' '*.sqxz' '*.app'
```

- The zip and the stick's files are Team Pandory's. Link to their page instead of passing them on.
- `dist/Pandory/Debian Desktop.hdf` contains Pandory's loader, whose licence doesn't allow sharing
  changed copies.
- `device/` also gets ARM's proprietary Mali driver if you set up the cross toolchain.

## Build it

```bash
./pandory debian device/Pandory1200-20261223-v1.zip
```

The result is in `dist/Pandory/`:

| File | What it is |
|---|---|
| `Debian Desktop.hdf`, `Debian Desktop.cfg` | the menu entry |
| `.Apps/Debian/debian.img` | Debian's disk, 4 GB |
| `.Apps/Debian/start.sh`, `loopattach`, `e2fsck` | start Debian, and check its disk first |
| `.Apps/Debian/usb-tether.ko`, `usb-network` | USB tethering |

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
  only the menu entry, copy just the `.hdf` and `.cfg`. To add USB tethering to it, see
  [below](#add-it-to-an-existing-installation).
- Keep the names and places. The menu entry looks for itself as `Pandory/Debian Desktop.hdf`.
- `.Apps` is a hidden folder. In Finder press Cmd+Shift+., in a Linux file manager Ctrl+H.

## Use it

Start **Debian Desktop** from the `Pandory` folder in the console's menu.

- You are the user `pandory`. `sudo` needs no password.
- The stick is at `/run/media/usb`.
- For internet, [plug in an Android phone](#networking-using-an-android-smartphone). Pandory runs Wi-Fi
  and Ethernet, so set those up there.
- To stop, log out of Xfce or run `sudo poweroff`. Debian shuts down and the menu returns. Always
  do this before switching off or pulling the stick.

## Networking using an Android Smartphone

An Android phone can put the console online over a USB cable. The phone shares its own Wi-Fi or
mobile data, and Debian sees it as an ordinary wired network. Nothing needs configuring on the
console, and nothing needs installing on the phone.

You need:

- An Android phone with USB tethering. Some mobile plans block tethering or charge for it.
  iPhones work differently and are not supported.
- A USB **data** cable from the phone to one of the console's USB ports. Some cables only charge.
- The files `start.sh`, `usb-network` and `usb-tether.ko` on the stick. `./pandory debian` makes
  them with everything else. If your Debian is from before this was added, see
  [Add it to an existing installation](#add-it-to-an-existing-installation).

### Connect

1. Start **Debian Desktop** on the console.
2. Connect the phone with the cable and unlock it.
3. On the phone, turn on **USB tethering**. It's usually in Settings, under **Network & internet >
   Hotspot & tethering**; the names differ between makers, so search the settings for "tethering"
   if it isn't there. It can only be turned on while the cable is connected, and most phones turn
   it off again when you unplug them.
4. Wait about 5 seconds, then check in a terminal on the console:

   ```bash
   ip addr show usb0            # the address that the phone gave the console
   ping -c 3 deb.debian.org     # replies mean that you are online
   ```

Now `apt`, `git` and the rest work as usual. A good first step is `sudo apt update`, then
[Develop on it](#develop-on-it).

### Good to know

- **Data use.** `apt` can download hundreds of megabytes. If your mobile data is limited, connect
  the phone to Wi-Fi first; many phones share that connection over USB too.
- **Unplugging.** You can unplug the phone at any time. To go online again, plug it in and turn
  USB tethering back on.
- **With Wi-Fi or Ethernet.** The phone takes over from a connection that Pandory already made.
  After unplugging it, reconnect in Pandory, or start Debian again, to go back.
- **Only in Debian.** The driver is loaded when Debian starts. It isn't installed in the console's
  firmware, and is gone once the console has been switched off.

### If it doesn't connect

Leave the phone plugged in with USB tethering on, and go through these in order:

| Run this | If it's wrong |
|---|---|
| `lsmod \| grep usb_tether` | Nothing: the driver isn't loaded. Check that `usb-tether.ko` is on the stick next to `debian.img`, and look for `no USB tethering` in `debian.log`. |
| `grep . /sys/bus/usb/devices/*/product` | The phone isn't listed: try another cable or port. |
| `ip addr show usb0` | No such device: turn USB tethering off and on again. The network can also be called `eth0` or `eth1`; `ip addr` lists them all. |
| the same | The device is there without an `inet` address: the phone didn't give one. Unplug it, plug it in and turn tethering on again. |
| `ip route` | No line starting with `default via`: as above. |
| `ping -c 3 1.1.1.1` | No replies: the phone itself may be offline, or the mobile plan may block tethering. |
| `cat /etc/resolv.conf` | No `nameserver` line, or the `ping` above works but names don't: wait a few seconds, then plug the phone in again. |

This saves everything worth knowing in `phone.txt`, next to `debian.log` in `Pandory/.Apps/Debian/`
on the stick:

```bash
(lsmod; ip addr; ip route; cat /etc/resolv.conf; grep . /sys/bus/usb/devices/*/{modalias,product}
 sudo dmesg | tail -n 60) > /run/media/usb/Pandory/.Apps/Debian/phone.txt 2>&1
```

It can include the phone's name and network addresses, so look through it before posting it
anywhere.

### Add it to an existing installation

This keeps your Debian disk and everything on it. Build only the driver; it needs no Pandory files
and downloads about 170 MB of kernel source, plus build tools:

```bash
./pandory tether
```

Shut Debian down, put the stick in the computer and copy three files, with the stick's name for
`STICK`:

```bash
USB="/Volumes/STICK"
ls "$USB/Pandory/.Apps/Debian/debian.img"     # if this fails, it's the wrong stick: stop
cp -v dist/Pandory/.Apps/Debian/{start.sh,usb-network,usb-tether.ko} "$USB/Pandory/.Apps/Debian/"
diskutil eject "$USB"
```

**Don't copy `debian.img`** if there is one in `dist/`. It would replace your disk with an empty
one.

### What happens behind the scenes

1. **The driver.** With USB tethering on, a phone pretends to be a USB network adapter. Most use
   Microsoft's RNDIS protocol for that, and some newer ones use the USB standard, NCM. The
   console's kernel has a driver for neither, so `debian/start.sh` loads one, `usb-tether.ko`,
   just before Debian starts. It contains Linux's own drivers for both.
2. **The address.** `debian/usb-network` runs in the background and looks every 2 seconds for a
   new `usb` or `eth` device. It starts a DHCP client on it, which gets the console's address, the
   route to the internet and the name servers from the phone. When the phone is unplugged, it
   stops the client.
3. **The name servers.** Pandory passes them on to Debian's `/etc/resolv.conf`.

**Why the driver is built specially.** A Linux 3.10 module only loads if it matches the kernel's
version and the checksums of every kernel function that it uses. These depend on the kernel's
source and build options, which aren't published for this console. So:

- The source is the published kernel of its sibling, THEA500 Mini, with one field added to a
  structure (`source.patch`, which also adds the USB ID that newer phones use).
- The build options in `console.config` were worked out by changing them until the checksums were
  the ones in Pandory's own modules for this console.
- `console.symvers` lists the checksums for what the driver uses. The build stops if the driver
  needs anything that isn't in it.

All of this is in `debian/tether/`. The driver is for kernel 3.10.65 as it is on the console now.
If a firmware update changes the kernel, the console will refuse to load it: Debian still starts,
but without USB tethering, and `debian.log` says `no USB tethering`.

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
- **Network.** Pandory's connections work in Debian. For phones, Debian brings its own driver; see
  [What happens behind the scenes](#what-happens-behind-the-scenes).
- **Disk.** `debian/build.sh` makes it with `mmdebstrap`; the list of packages is in there.

## What has been tested

- It starts on a real THEA1200 (kernel 3.10.65), from a menu entry built on a Mac.
- USB tethering puts that console online with a real Android phone.
- Under QEMU, with system calls newer than Linux 3.10 disabled: starting, the desktop and shutting
  down, both with and without the rights that newer firmware removes.
- Installing and running the tools under [Develop on it](#develop-on-it), also under QEMU.
- The tethering driver, in a Linux 3.10.65 kernel under QEMU with an emulated phone: plugging in,
  copying data both ways, unplugging and plugging in again, for RNDIS and NCM. Getting an address
  and name servers was tested separately, with the whole start-up of Debian.
- Not checked yet: sound on the console, and building on a Linux PC with Docker.

## Without Debian

| | |
|---|---|
| [Cross toolchain](docs/cross-toolchain.md) | build Pandory apps and GPU programs on a PC or Mac |
| [Tools for Pandory's own desktop](docs/pandory-tools.md) | gcc, cmake, python, nvim and more as a folder on the stick, for use without starting Debian |

#!/bin/bash
# Builds everything for the stick into /out. Runs in a plain Debian container of the host's
# own architecture; started by "./pandory debian".
set -euo pipefail
suite=${DEBIAN_SUITE:-bookworm} size=${DEBIAN_SIZE:-4G}
here=/debian
work=$(mktemp -d /var/tmp/debian.XXXX)
rootfs=$work/rootfs
say() { echo "== $*"; }

say "Build tools"
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update
apt-get -qq install -y --no-install-recommends mmdebstrap arch-test debian-archive-keyring gpg e2fsprogs \
  python3-unicorn unzip qemu-user-static gcc-arm-linux-gnueabihf libc6-dev-armhf-cross >/dev/null

# ARM programs run through QEMU while packages are configured. The kernel has to know about
# that; on a Linux host it may already.
B=/proc/sys/fs/binfmt_misc
[ -e $B/register ] || mount -t binfmt_misc binfmt_misc $B
if ! grep -qs '^interpreter' $B/qemu-arm; then
  printf '%s' ':pandory-arm:M::\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-arm-static:F' >$B/register
  trap 'echo -1 >$B/pandory-arm' EXIT
fi

say "Menu entry"
src=$work/pandory
mkdir "$src"
name="Pandory/Pandory Desktop (Linux)"
if [ -f /pandory.zip ]; then unzip -q /pandory.zip "$name.*" -d "$src"; else mkdir "$src/Pandory"; cp "/stick/$name".* "$src/Pandory/"; fi
app=/out/Pandory/.Apps/Debian
mkdir -p "$app"
python3 -I $here/make-hdf.py "$src/$name.hdf" "/out/Pandory/Debian Desktop.hdf"
cp "$src/$name.cfg" "/out/Pandory/Debian Desktop.cfg"
own() { [ -z "${OWNER:-}" ] || chown -R "$OWNER" "$app" /out/Pandory/Debian\ Desktop.*; }
own
[ -z "${MENU_ONLY:-}" ] || exit 0

say "Debian $suite for armhf (takes a while)"
mirror=http://deb.debian.org/debian
list=$work/sources.list
cat >"$list" <<EOF
deb $mirror $suite main contrib non-free
deb $mirror $suite-updates main contrib non-free
deb http://security.debian.org/debian-security $suite-security main contrib non-free
EOF
sed -i 's/non-free$/non-free non-free-firmware/' "$list"
packages=(
  sysvinit-core sysv-rc initscripts insserv dbus dbus-x11 sudo procps bindfs
  xfce4 xfce4-terminal mousepad ristretto xfce4-screenshooter
  librsvg2-common elementary-xfce-icon-theme tango-icon-theme adwaita-icon-theme gnome-themes-extra fonts-dejavu-core x11-xserver-utils x11-utils
  alsa-utils netsurf-gtk bash-completion less nano wget ca-certificates file
  iproute2 iputils-ping net-tools openssh-client e2fsprogs man-db
)
mmdebstrap --architectures=armhf --variant=minbase --mode=root \
  --include="$(IFS=,; echo "${packages[*]}")" \
  --aptopt='Acquire::Retries "5"' --dpkgopt='path-exclude=/usr/share/locale/*' \
  --customize-hook='chroot "$1" sh -c "mkdir /static && cd /static && apt-get -qq download e2fsck-static && dpkg-deb -x *.deb ."' \
  "$suite" "$rootfs" "$list"

say "Settings"
f=$here/rootfs
install -m 644 $f/inittab "$rootfs/etc/inittab"
install -m 755 $f/pandory-sysinit $f/pandory-desktop $f/pandory-stop "$rootfs/usr/local/sbin/"
install -m 644 $f/asound.conf "$rootfs/etc/asound.conf"
install -Dm 644 $f/xfwm4.xml "$rootfs/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml"
mkdir -p "$rootfs/usr/local/lib"
arm-linux-gnueabihf-gcc -O2 -Wall -shared -fPIC -o "$rootfs/usr/local/lib/chown-ok.so" $f/chown-ok.c
install -m 644 $f/xsettings.xml "$rootfs/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml"
echo debian >"$rootfs/etc/hostname"
printf '127.0.0.1 localhost\n::1 localhost\n' >"$rootfs/etc/hosts"
: >"$rootfs/etc/fstab"
echo 'LANG=C.UTF-8' >"$rootfs/etc/default/locale"
ln -snf /run/pandory-network/resolv.conf "$rootfs/etc/resolv.conf"
# apt normally downloads as another user, which newer firmware doesn't allow.
echo 'APT::Sandbox::User "root";' >"$rootfs/etc/apt/apt.conf.d/90pandory"
# The user's IDs are the ones the stick and Pandory's own account have.
chroot "$rootfs" groupadd -g 1001 pandory
chroot "$rootfs" useradd -m -u 1000 -g 1001 -G audio,video,cdrom,dialout,plugdev,users,sudo -s /bin/bash pandory
echo 'pandory ALL=(ALL) NOPASSWD: ALL' >"$rootfs/etc/sudoers.d/pandory"
chmod 440 "$rootfs/etc/sudoers.d/pandory"
mkdir -p "$rootfs/home/pandory/.config/gtk-3.0"
echo 'file:///run/media/usb USB Stick' >"$rootfs/home/pandory/.config/gtk-3.0/bookmarks"
chroot "$rootfs" chown -R 1000:1001 /home/pandory
mkdir -p "$rootfs/tmp/.X11-unix"
rm -rf "${rootfs:?}"/var/lib/apt/lists/* "$rootfs"/var/cache/apt/*.bin "$rootfs"/var/log/*.log
for f in sbin/init usr/bin/startxfce4 usr/bin/bindfs etc/init.d/dbus; do
  [ -e "$rootfs/$f" ] || { echo "missing in the image: $f" >&2; exit 1; }
done

say "Disk image ($size)"
# Pandory's root has no e2fsck. A static one checks the disk before each start.
install -m 755 "$rootfs/static/sbin/e2fsck.static" "$app/e2fsck"
rm -rf "${rootfs:?}/static"
arm-linux-gnueabihf-gcc -O2 -Wall -static -o "$app/loopattach" $here/loopattach.c
arm-linux-gnueabihf-strip "$app/loopattach"
cp $here/start.sh $here/usb-network "$app/"
# No features newer than the console's kernel (3.10).
rm -f "$app/debian.img"
truncate -s "$size" "$work/debian.img"
mke2fs -q -t ext4 -O ^metadata_csum,^64bit,^orphan_file,^metadata_csum_seed -L debian -m 1 \
  -E lazy_itable_init=0,lazy_journal_init=0 -d "$rootfs" "$work/debian.img"
e2fsck -fn "$work/debian.img" >/dev/null
# The console's exFAT driver takes the part of a file that was really written for its size, and
# copying skips empty space. So the file must not end in it: add a block with something in it.
printf 'End of the Debian disk image.\n%4066s' '' >>"$work/debian.img"
cp --sparse=always "$work/debian.img" "$app/debian.img"
own
say "Done: $(du -sh "$rootfs" | cut -f1) used of $size"

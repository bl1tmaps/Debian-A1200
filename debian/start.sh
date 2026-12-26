#!/bin/sh
# Starts Debian. Runs as root inside Pandory's own root filesystem, called by the
# "Debian Desktop" menu entry (see make-hdf.py).
#
# The console's kernel keeps running: Debian gets its own root (the disk image next to this
# file) and its own process tree with sysvinit as PID 1. The screen, keyboard and mouse belong
# to the X server from Pandory's Xfce Desktop.app, which knows the console's Mali driver;
# Debian's programs connect to it like to any X server.
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin
unset LD_LIBRARY_PATH LD_PRELOAD
bb=/bin/busybox
here=/mnt/Pandory/.Apps/Debian
desktop="/mnt/Pandory/.Apps/Xfce Desktop/Xfce Desktop.app"
stage=/tmp/debian
root=$stage/root
xroot=$stage/xapp/rootfs
log=$stage/debian.log
server='' network='' unshare='' vt='' code=1

# One at a time, and never together with Pandory's own desktop.
exec 8>/tmp/pandory-desktop-display7.lockfile
$bb flock -n 8 || { echo 'A desktop is already running.' >&2; exit 75; }
$bb mkdir -p "$root" "$stage/xapp" "$stage/tmp/.X11-unix"
exec >"$log" 2>&1

running() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }
end() { # PID: ask, then insist
  running "$1" || return 0
  kill -TERM "$1" 2>/dev/null || true
  for i in 1 2 3 4 5; do running "$1" || return 0; $bb sleep 1; done
  kill -KILL "$1" 2>/dev/null || true
}
save_log() {
  # On newer firmware root can't write to the stick directly; Pandory's helper can.
  if [ "${PANDORY_HDF_CAPLESS:-0}" = 1 ]; then
    $bb cat "$log" | /usr/libexec/pandory-access usb /bin/sh -c 'cat > "$1"' sh "$here/debian.log"
  else
    $bb cp "$log" "$here/debian.log"
  fi
}
cleanup() {
  trap - EXIT HUP INT TERM
  set +e
  echo "debian: stopping (status $code)"
  if [ "$code" != 0 ]; then
    # Everything that could explain it, as this may be the only look inside.
    echo '--- file systems'; $bb grep -v nodev /proc/filesystems
    echo '--- loop devices'; $bb losetup -a
    echo '--- processes'; $bb ps
    for f in sysinit rc desktop; do
      [ -f "$root/var/log/$f.log" ] || continue
      echo "--- $f.log"; $bb tail -n 40 "$root/var/log/$f.log"
    done
    echo '--- kernel'; $bb dmesg | $bb tail -n 60
    echo '---'
  fi
  if running "$unshare"; then
    # Killing Debian's PID 1 makes the kernel end everything inside it.
    kill -KILL $($bb pgrep -P "$unshare") 2>/dev/null
    wait "$unshare" 2>/dev/null
  fi
  end "$network"
  end "$server"
  $bb sync
  # Newest first. This includes what Debian mounted itself.
  $bb awk -v p="$stage/" 'index($2, p) == 1 {print $2}' /proc/mounts | $bb tac | while IFS= read -r point; do
    $bb umount "$point" || { echo "debian: still busy: $point"; $bb umount -l "$point"; }
  done
  $bb sync
  [ -z "$vt" ] || $bb chvt "${vt#tty}"
  echo 'debian: stopped'
  save_log
  exit "$code"
}
trap cleanup EXIT
trap 'code=143; exit' HUP INT TERM

echo "debian: kernel $($bb uname -r), $($bb awk '/^CapEff/ {print $2}' /proc/self/status) capabilities"
$bb grep -E '^(MemTotal|MemFree):' /proc/meminfo
for f in "$here/debian.img" "$desktop"; do [ -f "$f" ] || { echo "debian: missing $f"; exit 1; }; done
vt=$($bb cat /sys/class/tty/tty0/active)

# --- the disk ---
$bb cp "$here/loopattach" "$here/e2fsck" "$stage/"
$bb chmod 755 "$stage/loopattach" "$stage/e2fsck"
loop=$("$stage/loopattach" "$here/debian.img")
echo "debian: disk on $loop"
echo "debian: image $($bb stat -c %s "$here/debian.img") bytes, device $($bb blockdev --getsize64 "$loop")"
status=0
"$stage/e2fsck" -p "$loop" || status=$?
# 0: clean, 1: repaired. Anything more needs a person.
[ "$status" -le 1 ] || { echo "debian: the disk image needs a manual check (e2fsck status $status)"; exit 1; }
$bb mount -t ext4 -o noatime "$loop" "$root"
"$stage/loopattach" -r "$loop"   # from now on it detaches itself when unmounted

# --- the X server ---
$bb mount -t squashfs -o loop,ro "$desktop" "$stage/xapp"
$bb mount -t tmpfs -o mode=1777,nosuid,nodev DebianX "$xroot/tmp"
$bb mkdir -p "$xroot/tmp/.X11-unix" "$xroot/tmp/pandory-xserver-logs" "$xroot/tmp/pandory-xkb"
$bb chmod 1777 "$xroot/tmp/.X11-unix"
$bb mount -o bind /dev "$xroot/dev"
$bb mount -o bind /proc "$xroot/proc"
$bb mount -o bind /sys "$xroot/sys"
set --
for device in $($bb chroot "$xroot" /usr/bin/pandory-input-keyboards); do
  set -- "$@" -keybd "evdev,,device=$device"
done
HOME=/tmp XDG_CACHE_HOME=/tmp PANDORY_MALI_FBDEV=1 $bb chroot "$xroot" /usr/bin/Xfbdev :7 \
  -fb /dev/fb0 -glamor -force-es -nogbm -noxv -nolisten tcp -ac "$@" 8>&- &
server=$!
ready=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  $bb sleep 1
  running "$server" || break
  if $bb timeout -k 1 3 $bb chroot "$xroot" /usr/bin/xsetroot -display unix/:7 -solid '#304050'; then ready=1; break; fi
done
[ "$ready" = 1 ] || { echo 'debian: the X server did not start'; exit 1; }

# --- what Debian sees ---
$bb mkdir -p /dev/shm
[ -e /dev/fd ] || $bb ln -s /proc/self/fd /dev/fd
$bb mount -o bind /dev "$root/dev"
$bb mount --make-private "$root/dev" || true
$bb mount -o bind /dev/pts "$root/dev/pts"
$bb mount -t tmpfs -o mode=1777,nosuid,nodev DebianShm "$root/dev/shm"
$bb mount -o bind /sys "$root/sys"
$bb mount -t tmpfs -o mode=0755,nosuid,nodev DebianRun "$root/run"
$bb mkdir -p "$root/run/pandory-usb" "$root/run/pandory-network"
$bb mount -o bind /mnt "$root/run/pandory-usb"
# Pandory runs the network. It replaces this file whenever the connection changes.
if [ -r /run/pandory-network/resolv.conf ]; then
  $bb mount -o bind /run/pandory-network "$root/run/pandory-network"
elif [ -r /etc/resolv.conf ]; then
  $bb cat /etc/resolv.conf >"$root/run/pandory-network/resolv.conf"
fi
$bb mount -o bind "$xroot/tmp/.X11-unix" "$root/tmp/.X11-unix"
# The FUSE driver lets Debian show the stick with the user's permissions.
if [ ! -e /dev/fuse ] && [ -f /lib/modules/fuse.ko ]; then
  $bb insmod /lib/modules/fuse.ko || echo 'debian: no FUSE'
fi
# Share the sound card with the firmware's mixer, as Pandory's desktop does.
[ "${PANDORY_HDF_CAPLESS:-0}" = 1 ] || /usr/libexec/pandory-audio-share share || echo 'debian: sound is not shared'

# --- phones and network adapters plugged in later ---
# The console's kernel has no driver for Android's USB tethering, so bring one (see tether/).
if [ -f "$here/usb-tether.ko" ] && [ ! -d /sys/module/usb_tether ]; then
  $bb insmod "$here/usb-tether.ko" || echo 'debian: no USB tethering'
fi
$bb sh "$here/usb-network" "$stage/network" 8>&- &
network=$!

# --- start Debian ---
echo 'debian: starting init'
$bb unshare -p -f $bb sh -c '
  '$bb' mount -t proc proc "$1/proc" &&
  exec '$bb' env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    TERM=linux CONSOLE=/dev/null '$bb' chroot "$1" /sbin/init' sh "$root" </dev/null 8>&- &
unshare=$!
$bb sleep 5
save_log || true   # in case the console is switched off without shutting down
# Debian leaves /run/pandory-stopped when it has shut down.
while running "$unshare" && running "$server" && [ ! -e "$root/run/pandory-stopped" ]; do $bb sleep 1; done
if [ -e "$root/run/pandory-stopped" ]; then code=0; else echo 'debian: ended unexpectedly'; fi
exit

#!/bin/bash
# Builds the tethering driver into /out. Runs in a Debian 12 container, started by
# "./pandory debian" or "./pandory tether".
#
# The console's kernel (Linux 3.10.65) only loads modules that agree with it about every
# interface they use. The kernel source is the one for its sibling, THEA500 Mini, with one field
# added and the options in console.config, which were worked out from the checksums in Pandory's
# own modules. console.symvers has those checksums for what the driver uses; the build stops if
# it would need anything else.
set -euo pipefail
source=https://github.com/oleavr/rgl-a500-mini-linux-3.10.git
commit=77b228276c0c160b3be23cac758817df1a2ca2ae
here=/debian/tether
app=/out/Pandory/.Apps/Debian
say() { echo "== $*"; }

say "Build tools"
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update
apt-get -qq install -y --no-install-recommends git ca-certificates patch make bc perl gcc libc6-dev \
  gcc-aarch64-linux-gnu >/dev/null

say "Kernel source (about 170 MB)"
k=$(mktemp -d /var/tmp/kernel.XXXX)
cd "$k"
git init -q
git fetch -q --depth 1 "$source" "$commit"
git -c advice.detachedHead=false checkout -q FETCH_HEAD
patch -sp1 <$here/source.patch
cp include/linux/compiler-gcc4.h "include/linux/compiler-gcc$(aarch64-linux-gnu-gcc -dumpversion | cut -d. -f1).h"

say "Driver"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
# The flags after the first line keep out what this kernel's module loader doesn't know, and an
# addressing mode that some Cortex-A53 processors get wrong.
flags=(HOSTCFLAGS='-O2 -fcommon -w' KCFLAGS="-w -fno-pie -DCC_HAVE_ASM_GOTO \
  -mno-outline-atomics -fno-asynchronous-unwind-tables -fno-unwind-tables \
  -mcmodel=large -mpc-relative-literal-loads")
cp $here/console.config arch/arm64/configs/console_defconfig
make -s "${flags[@]}" console_defconfig
make -s -j"$(nproc)" "${flags[@]}" modules_prepare
cp $here/console.symvers Module.symvers
mkdir -p tether/module
cp $here/*.[ch] $here/Makefile tether/module/
make -s "${flags[@]}" M=tether/module modules 2>&1 | tee log
ko=tether/module/usb-tether.ko
! grep -i warning log || { echo "the driver needs something the console may not have" >&2; exit 1; }
aarch64-linux-gnu-objcopy -O binary --only-section=.modinfo $ko info
grep -qxz 'vermagic=3.10.65 SMP preempt mod_unload modversions aarch64' info ||
  { echo "wrong kernel version in the driver" >&2; exit 1; }
if aarch64-linux-gnu-objdump -r $ko | grep -E 'R_AARCH64_(ADR|ADD|LDST|PREL|MOVW)'; then
  echo "unexpected addressing in the driver" >&2; exit 1
fi
mkdir -p "$app"
cp $ko "$app/"
[ -z "${OWNER:-}" ] || chown "$OWNER" "$app/usb-tether.ko"
say "Done: usb-tether.ko"

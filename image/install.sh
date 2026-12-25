#!/bin/bash
# Runs once, inside the image build.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
P=/opt/pandory
SRC=$P/image

# Must be the snapshot the pinned base image was built from (see Dockerfile).
B=http://snapshot.debian.org/archive
T=20260824T000000Z
cat > /etc/apt/sources.list <<EOF
deb [check-valid-until=no] $B/debian/$T bullseye main
deb [check-valid-until=no] $B/debian/$T bullseye-updates main
deb [check-valid-until=no] $B/debian-security/$T bullseye-security main
EOF
echo 'Acquire::Retries "5";' > /etc/apt/apt.conf.d/80-retries

dpkg --add-architecture armhf
apt-get update
apt-get install -y --no-install-recommends \
  crossbuild-essential-armhf g++ cmake ninja-build autoconf automake libtool \
  pkg-config git ca-certificates curl file unzip squashfs-tools qemu-user-static \
  zlib1g-dev:armhf libpng-dev:armhf libasound2-dev:armhf \
  libncurses-dev:armhf libfreetype-dev:armhf

mkdir -p $P/bin $P/include/SDL2 $P/lib/pkgconfig $P/device
work=$(mktemp -d)
cd "$work"

# SDL headers must match the console's own libSDL2 (2.0.9), not Debian's 2.0.14.
v=2.0.9
curl -fsSLO https://www.libsdl.org/release/SDL2-$v.tar.gz
echo "255186dc676ecd0c1dbf10ec8a2cc5d6869b5079d8a38194c2aecdff54b324b1  SDL2-$v.tar.gz" | sha256sum -c
tar -xzf SDL2-$v.tar.gz --no-same-owner
cp SDL2-$v/include/*.h $P/include/SDL2/
cp $SRC/include/SDL_config.h $P/include/SDL2/

# Header-only extraction: installing these would drag in Debian's SDL2/Mesa.
apt-get download libsdl2-image-dev:armhf libsdl2-ttf-dev:armhf libgles-dev:armhf libegl-dev:armhf libgl-dev:armhf
for d in *.deb; do dpkg -x "$d" x; done
cp x/usr/include/SDL2/*.h $P/include/SDL2/
cp -r x/usr/include/{EGL,GLES2,GLES3,KHR} $P/include/

cp $SRC/pandory.cmake $P/
cp $SRC/pkgconfig/*.pc $P/lib/pkgconfig/
install -m755 $SRC/bin/* $P/bin/

t=arm-pandory-linux-gnueabihf
mv $P/bin/cc-wrapper $P/bin/$t-gcc
ln -s $t-gcc $P/bin/$t-g++
ln -s $t-gcc $P/bin/$t-cpp
for x in ar as ld nm objcopy objdump ranlib readelf size strings strip; do
  ln -s /usr/bin/arm-linux-gnueabihf-$x $P/bin/$t-$x
done
ln -s /usr/bin/pkg-config $P/bin/$t-pkg-config

cd /
rm -rf "$work" /var/lib/apt/lists/*
apt-get clean

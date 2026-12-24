# Cross toolchain for THEA1200 / Pandory1200 (ARMv8 Cortex-A53, 32-bit armhf
# userland, glibc 2.31). Debian 11 ships the same glibc 2.31 and libstdc++
# 3.4.28 as the device, so binaries built here load there. Don't move this to
# a newer Debian: the results would ask for a glibc the console doesn't have.
# Pinned: Debian 11 is out of support and its security packages have been removed
# from the live mirrors, so this image and install.sh both use one snapshot.
FROM debian@sha256:70509c95d1857a3704c0a5d92ee2e0adac95f612a9386889d70760bfd7c1ebba
COPY image/ /opt/pandory/image/
RUN bash /opt/pandory/image/install.sh
ENV PATH=/opt/pandory/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PKG_CONFIG_LIBDIR=/opt/pandory/lib/pkgconfig:/usr/lib/arm-linux-gnueabihf/pkgconfig:/usr/share/pkgconfig \
    CMAKE_TOOLCHAIN_FILE=/opt/pandory/pandory.cmake \
    CC=arm-pandory-linux-gnueabihf-gcc \
    CXX=arm-pandory-linux-gnueabihf-g++ \
    AR=arm-pandory-linux-gnueabihf-ar \
    RANLIB=arm-pandory-linux-gnueabihf-ranlib \
    STRIP=arm-pandory-linux-gnueabihf-strip
WORKDIR /work
CMD ["bash"]

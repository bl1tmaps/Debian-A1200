#!/bin/bash
# Builds the native console tools. Runs inside the toolchain container, started by
# "./pandory tools". /cache is a volume holding sources, build trees and logs, so an
# interrupted build carries on where it stopped. The result goes to /out.
#
# gcc, binutils, ninja, cmake and zsh are fully static. python, lua and nvim need only
# the console's glibc 2.31, because static programs can't load .so plugins.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
C=/cache
PREFIX=/opt/pandory-tools      # only a default: the tools find their files at run time
S=$C/stage$PREFIX              # where "make install" puts things
D=$C/deps                      # static libraries the tools link in
W=$C/work
SR=$C/sysroot                  # glibc headers and libraries for the console's gcc
HOST=arm-linux-gnueabihf
BUILD=x86_64-linux-gnu
CROSS=arm-pandory-linux-gnueabihf
J=${JOBS:-$(nproc)}
mkdir -p $C/{src,log,done,bin} "$S" $D $W
# The image presets these for cross-compiling; each step here sets its own.
unset CC CXX AR RANLIB STRIP CMAKE_TOOLCHAIN_FILE PKG_CONFIG_LIBDIR

# --- helpers ---------------------------------------------------------------
# step NAME FUNCTION: run once. To force a rebuild, delete /cache/done/NAME.
step() {
  local name=$1 t=$SECONDS rc
  [ ! -e "$C/done/$name" ] || { echo "  $name: already built"; return 0; }
  echo "  $name: building"
  while :; do
    touch "$C/log/$name.start"
    # Not "if ( ... )": bash ignores set -e inside a condition.
    set +e
    ( set -euo pipefail; "$2" ) > "$C/log/$name.log" 2>&1
    rc=$?
    set -e
    # Try again only if the watchdog killed something meanwhile.
    [ $rc -ne 0 ] && [ "$C/log/unstuck" -nt "$C/log/$name.start" ] || break
    echo "  $name: trying again"
  done
  if [ $rc -ne 0 ]; then
    echo "  $name: FAILED. Last lines of its log:" >&2
    tail -n 40 "$C/log/$name.log" >&2
    return 1
  fi
  touch "$C/done/$name"
  echo "  $name: done in $((SECONDS - t))s"
}

# On a Mac, Rosetta occasionally leaves a process asleep with all signals blocked, so it
# never hears that its child has exited and waits for ever. Kill such a process: its child
# is still unreaped a minute later, and it blocks SIGCHLD. step() then repeats the step.
watchdog() {
  local pair last='' now blocked
  while sleep 60; do
    now=$(ps -eo pid=,ppid=,stat= | awk '$3 ~ /^Z/ && $2 > 1 {printf "%s:%s ", $1, $2}')
    for pair in $now; do
      [[ " $last" == *" $pair "* ]] || continue
      blocked=$(awk '/^SigBlk/{print $2}' "/proc/${pair#*:}/status" 2>/dev/null) || continue
      (( (0x${blocked:-0} >> 16) & 1 )) || continue
      echo "  stopping a stuck process: $(tr '\0' ' ' < "/proc/${pair#*:}/cmdline" | cut -c1-60)"
      touch $C/log/unstuck
      kill -9 "${pair#*:}" || true
    done
    last=$now
  done
}

fetch_all() {
  local sum file url
  while read -r sum file url; do
    [[ $sum != \#* && -n $sum ]] || continue
    if ! echo "$sum  $C/src/$file" | sha256sum -c --quiet >/dev/null 2>&1; then
      echo "  fetching $file"
      curl -fsSL --retry 5 -o "$C/src/$file" "$url"
      echo "$sum  $C/src/$file" | sha256sum -c --quiet
    fi
  done < "$HERE/sources.txt"
}

# fresh DIR: empty directory under the work folder.
fresh() { rm -rf "${W:?}/${1:?}"; mkdir -p "$W/$1"; }

# unpack FILE [DIR]: fresh source tree, and cd there.
unpack() {
  local d=${2:-${1%%.tar*}}
  fresh "$d"
  tar -xf "$C/src/$1" -C "$W/$d" --strip-components=1 --no-same-owner
  cd "$W/$d"
}

# --- compiler wrappers -----------------------------------------------------
write_wrappers() {
  local x
  $CROSS-gcc -c "$HERE/files/no-ifunc.S" -o $C/bin/no-ifunc.o
  for x in gcc g++; do
    # st-*: fully static programs. glibc 2.31's libpthread.a must be linked whole, or
    # std::thread finds only weak null symbols and aborts at run time.
    cat > $C/bin/st-$x <<EOF
#!/bin/bash
[ "\$*" != -v ] || exec $CROSS-$x -v
for a; do case \$a in -c|-E|-S|-M|-MM|-print-*|-dump*|--version) exec $CROSS-$x -D_FILE_OFFSET_BITS=64 "\$@";; esac; done
exec $CROSS-$x -D_FILE_OFFSET_BITS=64 "\$@" -static $C/bin/no-ifunc.o -Wl,--whole-archive -lpthread -Wl,--no-whole-archive
EOF
    # dy-*: everything static except glibc.
    cat > $C/bin/dy-$x <<EOF
#!/bin/bash
exec $CROSS-$x -D_FILE_OFFSET_BITS=64 -static-libgcc "\$@"
EOF
  done
  for x in st dy; do
    cat > $C/bin/$x.cmake <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR armv7l)
set(CMAKE_C_COMPILER $C/bin/$x-gcc)
set(CMAKE_CXX_COMPILER $C/bin/$x-g++)
set(CMAKE_AR /usr/bin/$HOST-ar CACHE FILEPATH "")
set(CMAKE_RANLIB /usr/bin/$HOST-ranlib CACHE FILEPATH "")
set(CMAKE_STRIP /usr/bin/$HOST-strip CACHE FILEPATH "")
set(CMAKE_CROSSCOMPILING_EMULATOR "qemu-arm-static;-cpu;max;-L;/usr/$HOST")
set(CMAKE_FIND_ROOT_PATH $D $W/nvim-deps/usr)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF
  done
  chmod +x $C/bin/*-g*
}

# --- static libraries ------------------------------------------------------
cross_env() {
  export CC=$C/bin/dy-gcc CXX=$C/bin/dy-g++ AR=$HOST-ar RANLIB=$HOST-ranlib
  export CFLAGS="-O2 -fPIC" CPPFLAGS=-I$D/include LDFLAGS=-L$D/lib
}
conf() { ./configure --build=$BUILD --host=$HOST --prefix=$D "$@"; }

lib_zlib() {
  unpack zlib-1.3.1.tar.xz; cross_env
  CHOST=$HOST ./configure --static --prefix=$D
  make -j$J; make install
}
lib_bzip2() {
  unpack bzip2-1.0.8.tar.gz
  make -j$J CC=$C/bin/dy-gcc AR=$HOST-ar RANLIB=$HOST-ranlib CFLAGS="-O2 -fPIC" libbz2.a
  install -Dm644 bzlib.h $D/include/bzlib.h
  install -Dm644 libbz2.a $D/lib/libbz2.a
}
lib_xz() {
  unpack xz-5.8.5.tar.xz; cross_env
  conf --disable-shared --disable-{xz,xzdec,lzmadec,lzmainfo,scripts,doc,nls}
  make -j$J; make install
}
lib_ffi() {
  unpack libffi-3.8.3.tar.gz; cross_env
  conf --disable-shared --disable-docs
  make -j$J; make install
}
lib_sqlite() {
  unpack sqlite-autoconf-3550000.tar.gz; cross_env
  $CC $CFLAGS -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_RTREE -DSQLITE_THREADSAFE=1 -c sqlite3.c -o sqlite3.o
  mkdir -p $D/include $D/lib
  $AR rcs $D/lib/libsqlite3.a sqlite3.o
  cp sqlite3.h sqlite3ext.h $D/include/
}
lib_ncurses() {
  # Terminal descriptions are compiled in, so no terminfo files are needed.
  unpack ncurses-6.6.tar.gz; cross_env
  conf --enable-widec --with-build-cc=gcc \
    --without-{shared,debug,ada,cxx,cxx-binding,manpages,progs,tests} \
    --with-default-terminfo-dir=/usr/share/terminfo --with-terminfo-dirs=/etc/terminfo:/lib/terminfo:/usr/share/terminfo \
    --with-fallbacks=xterm-256color,xterm,linux,screen,screen-256color,tmux,tmux-256color,vt100,vt220,rxvt,dumb
  make -j$J; make install.libs install.includes
  local l h
  for l in ncurses curses tinfo tinfow; do ln -sf libncursesw.a $D/lib/lib$l.a; done
  ln -sf libpanelw.a $D/lib/libpanel.a
  for h in $D/include/ncursesw/*.h; do ln -sf ncursesw/${h##*/} $D/include/; done
}
lib_readline() {
  unpack readline-8.3.tar.gz; cross_env
  bash_cv_wcwidth_broken=no conf --disable-shared --with-curses --disable-install-examples
  make -j$J; make install
}
lib_openssl() {
  unpack openssl-3.5.10.tar.gz
  ./Configure linux-armv4 -march=armv8-a no-shared no-dso no-module no-tests no-docs no-apps -fPIC -D_FILE_OFFSET_BITS=64 \
    --prefix=$D --libdir=lib --openssldir=/etc/ssl --cross-compile-prefix=$CROSS-
  make -j$J build_libs; make install_dev
  # Only the static library exists, so everyone who links it needs these too.
  sed -i 's/^Libs: .*/& -ldl -lpthread/' $D/lib/pkgconfig/libcrypto.pc
}

# --- gcc -------------------------------------------------------------------
make_sysroot() {
  # Debian's glibc 2.31 development files, in plain usr/include and usr/lib.
  rm -rf "${SR:?}"; mkdir -p $SR/usr/{include,lib}
  local f t
  for f in $(dpkg -L libc6-dev:armhf linux-libc-dev:armhf libcrypt-dev:armhf | grep ^/usr/include/); do
    [ -f "$f" ] || continue
    t=${f#/usr/include/}; t=${t#$HOST/}
    mkdir -p "$SR/usr/include/$(dirname "$t")"
    cp -L "$f" "$SR/usr/include/$t"
  done
  for f in $(dpkg -L libc6-dev:armhf libcrypt-dev:armhf | grep -E "^/usr/lib/$HOST/[^/]*\.(a|o|so)$"); do
    cp -L "$f" $SR/usr/lib/
  done
  # The run-time names that those refer to.
  for f in libc.so.6 libm.so.6 libpthread.so.0 libdl.so.2 librt.so.1 libutil.so.1 libresolv.so.2 libcrypt.so.1 ld-linux-armhf.so.3; do
    cp -L /lib/$HOST/$f $SR/usr/lib/ || cp -L /usr/lib/$HOST/$f $SR/usr/lib/
  done
  echo 'GROUP ( libc.so.6 libc_nonshared.a AS_NEEDED ( ld-linux-armhf.so.3 ) )' > $SR/usr/lib/libc.so
  # See files/no-ifunc.S: programs linked with -static on the console need this too.
  $HOST-ar d $SR/usr/lib/libc.a memchr.o memcpy.o
  $HOST-ar rs $SR/usr/lib/libc.a $C/bin/no-ifunc.o
  # FAT ignores case, and the kernel has a few netfilter headers whose names differ only
  # by case. Keep the lower-case one of each pair.
  find $SR -type f | awk '{k=tolower($0); n[k]++; if($0!=k) up[k]=$0} END{for(k in n) if(n[k]>1) print up[k]}' > $W/case-clashes
  while read -r f; do echo "dropping $f"; rm "${f:?}"; done < $W/case-clashes
}

GCC_OPTS="--with-cpu=cortex-a53 --with-fpu=neon-fp-armv8 --with-float=hard --with-mode=arm
  --enable-languages=c,c++ --disable-multilib --disable-bootstrap --disable-nls --with-system-zlib=no
  --disable-libsanitizer --disable-libvtv --disable-libssp --disable-libitm --enable-default-pie
  --enable-threads=posix --enable-__cxa_atexit --enable-gnu-unique-object --enable-clocale=gnu --enable-checking=release"
# No LTO or plugins: both need a static ld or gcc to load a .so.
GCC_OPTS="$GCC_OPTS --disable-lto --disable-plugin"

gcc_source() { unpack gcc-10.5.0.tar.xz gcc; ./contrib/download_prerequisites; }
gcc_cross() {
  # Same version as the native compiler; used only to build its libgcc and libstdc++.
  local x
  mkdir -p $C/cross/$HOST/bin
  for x in ar as ld ld.bfd nm objcopy objdump ranlib readelf strip; do ln -sf /usr/bin/$HOST-$x $C/cross/$HOST/bin/$x; done
  fresh gcc-cross; cd $W/gcc-cross
  ../gcc/configure --build=$BUILD --host=$BUILD --target=$HOST --prefix=$C/cross --with-sysroot=$SR $GCC_OPTS \
    --disable-libgomp --disable-libatomic
  make -j$J; make install-strip
}
gcc_native() {
  export PATH=$C/cross/bin:$C/bin:$PATH
  fresh gcc-native; cd $W/gcc-native
  CC=$C/bin/st-gcc CXX=$C/bin/st-g++ AR=$HOST-ar RANLIB=$HOST-ranlib CC_FOR_BUILD=gcc CXX_FOR_BUILD=g++ \
  CC_FOR_TARGET=$C/cross/bin/$HOST-gcc GCC_FOR_TARGET=$C/cross/bin/$HOST-gcc CXX_FOR_TARGET=$C/cross/bin/$HOST-g++ \
  ../gcc/configure --build=$BUILD --host=$HOST --target=$HOST --prefix=$PREFIX \
    --with-sysroot=$PREFIX/sysroot --with-build-sysroot=$SR $GCC_OPTS --with-pkgversion="Pandory1200 native"
  make -j$J; make install-strip DESTDIR=$C/stage
}
tool_binutils() {
  unpack binutils-2.46.1.tar.xz
  CC=$C/bin/st-gcc CXX=$C/bin/st-g++ ./configure --build=$BUILD --host=$HOST --target=$HOST --prefix=$PREFIX \
    --with-sysroot=$PREFIX/sysroot --disable-{nls,plugins,gdb,gdbserver,sim,gprof,gprofng,shared,werror} \
    --enable-deterministic-archives --with-system-zlib=no --without-zstd
  make -j$J MAKEINFO=true; make install-strip DESTDIR=$C/stage MAKEINFO=true
}

# --- the other tools -------------------------------------------------------
tool_ninja() {
  unpack ninja-1.13.2.tar.gz
  cmake -S . -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=$C/bin/st.cmake -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF
  ninja -C build -j$J
  install -Dm755 build/ninja $S/bin/ninja
}
tool_cmake() {
  unpack cmake-4.5.2.tar.gz
  cmake -S . -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=$C/bin/st.cmake -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=$PREFIX -DBUILD_TESTING=OFF -DBUILD_CursesDialog=OFF -DBUILD_QtDialog=OFF \
    -DCMAKE_USE_OPENSSL=ON -DOPENSSL_USE_STATIC_LIBS=ON -DOPENSSL_ROOT_DIR=$D \
    -DICONV_INCLUDE_DIR=/usr/$HOST/include
  ninja -C build -j$J
  DESTDIR=$C/stage ninja -C build install
}
tool_zsh() {
  unpack zsh-5.9.3.tar.xz
  export CC=$C/bin/st-gcc CFLAGS=-O2 CPPFLAGS=-I$D/include LDFLAGS=-L$D/lib
  # Answers for tests that can't run when cross-compiling. They describe Linux with glibc.
  export zsh_cv_sys_fifo_works=yes zsh_cv_sys_getrlimit_works=yes ac_cv_func_setpgrp_void=yes \
    zsh_cv_shared_environ=no zsh_cv_sys_nis=no zsh_cv_sys_killesrch=yes zsh_cv_sys_sigsuspend=yes \
    zsh_cv_sys_tcsetpgrp=yes zsh_cv_sys_link=yes zsh_cv_c_broken_wcwidth=no zsh_cv_sys_elf=yes
  ./configure --build=$BUILD --host=$HOST --prefix=$PREFIX --disable-dynamic --enable-multibyte --disable-gdbm \
    --disable-pcre --disable-cap --with-term-lib=ncursesw --with-tcsetpgrp --enable-function-subdirs=no --disable-runhelpdir
  make prep
  # Build in every module that needs no extra library; by default a static zsh drops many.
  sed -i -E '/^name=zsh\/(cap|db\/gdbm|pcre|example|newuser) /!s/link=(no|dynamic|either)/link=static/' config.modules
  make -j$J
  make install.bin install.fns DESTDIR=$C/stage
}
python_host() {
  # Cross-compiling Python needs the same version on this PC.
  unpack Python-3.14.11.tar.xz python-host
  ./configure --prefix=$C/python-host --without-ensurepip
  make -j$J; make install
}
tool_python() {
  unpack Python-3.14.11.tar.xz python
  export CC=$C/bin/dy-gcc CXX=$C/bin/dy-g++ AR=$HOST-ar RANLIB=$HOST-ranlib READELF=$HOST-readelf
  export PKG_CONFIG_LIBDIR=$D/lib/pkgconfig CPPFLAGS=-I$D/include LDFLAGS=-L$D/lib
  export LIBSQLITE3_CFLAGS=-I$D/include LIBSQLITE3_LIBS="-L$D/lib -lsqlite3 -lm -ldl -lpthread"
  export BZIP2_CFLAGS=-I$D/include BZIP2_LIBS="-L$D/lib -lbz2"
  export CURSES_CFLAGS=-I$D/include/ncursesw CURSES_LIBS="-L$D/lib -lncursesw"
  export PANEL_CFLAGS=-I$D/include/ncursesw PANEL_LIBS="-L$D/lib -lpanelw -lncursesw"
  export LIBREADLINE_CFLAGS=-I$D/include LIBREADLINE_LIBS="-L$D/lib -lreadline -lncursesw"
  ./configure --build=$BUILD --host=$HOST --prefix=$PREFIX --with-build-python=$C/python-host/bin/python3 \
    --without-ensurepip --disable-test-modules --with-readline=readline \
    ac_cv_file__dev_ptmx=yes ac_cv_file__dev_ptc=no ac_cv_buggy_getaddrinfo=no
  # Python builds without complaint when a library isn't usable; insist on these.
  if grep -E '^MODULE_(_SSL|_HASHLIB|_CTYPES|_SQLITE3|READLINE|_CURSES|_CURSES_PANEL|ZLIB|_BZ2|_LZMA)_STATE=missing' Makefile; then exit 1; fi
  make -j$J; make install DESTDIR=$C/stage
}
tool_lua() {
  unpack lua-5.4.9.tar.gz
  make -j$J linux-readline CC="$C/bin/dy-gcc -std=gnu99" AR="$HOST-ar rcu" RANLIB=$HOST-ranlib \
    MYCFLAGS="-fPIC -I$D/include" MYLDFLAGS=-L$D/lib MYLIBS=-lncursesw
  make install INSTALL_TOP=$S INSTALL_MAN=$W/lua-man
}
nvim_host() {
  # Neovim for this PC: the real build runs it to generate code and documentation.
  local H=$W/nvim-host
  fresh nvim-host
  unpack neovim-0.13.0.tar.gz nvim
  cmake -S cmake.deps -B $H/deps -G Ninja -DCMAKE_BUILD_TYPE=Release
  ninja -C $H/deps -j$J
  cmake -S . -B $H/build -G Ninja -DCMAKE_BUILD_TYPE=Release -DDEPS_PREFIX=$H/deps/usr -DCMAKE_PREFIX_PATH=$H/deps/usr
  ninja -C $H/build -j$J nvim_bin nlua0
}
tool_nvim() {
  local H=$W/nvim-host X=$W/nvim-deps q="qemu-arm-static -cpu max" lj
  fresh nvim-deps; fresh nvim-cross; fresh nvim-luajit
  cd $W/nvim
  # LuaJIT first. Its generators must have the target's pointer size, so they are ARM
  # programs run under QEMU.
  tar -xf $H/deps/build/downloads/luajit/*.tar.gz -C $W/nvim-luajit --strip-components=1
  lj=(HOST_CC="$CROSS-gcc -static" CROSS=$CROSS- STATIC_CC=$CROSS-gcc DYNAMIC_CC="$CROSS-gcc -fPIC" TARGET_SYS=Linux
    BUILDMODE=static MINILUA_X="$q host/minilua" BUILDVM_X="$q host/buildvm" PREFIX=$X/usr
    CFLAGS=-fPIC XCFLAGS="-DLUA_USE_APICHECK -funwind-tables")
  make -C $W/nvim-luajit -j$J "${lj[@]}"
  make -C $W/nvim-luajit install "${lj[@]}"
  # The other libraries, then Neovim itself.
  cmake -S cmake.deps -B $X -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TOOLCHAIN_FILE=$C/bin/dy.cmake -DUSE_BUNDLED_LUAJIT=OFF -DCMAKE_PREFIX_PATH=$X/usr
  ninja -C $X -j$J
  # COMPILE_LUA=OFF: bytecode made by a 64-bit LuaJIT doesn't load on 32-bit ARM.
  cmake -S . -B $W/nvim-cross -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_TOOLCHAIN_FILE=$C/bin/dy.cmake \
    -DCMAKE_INSTALL_PREFIX=$PREFIX -DDEPS_PREFIX=$X/usr -DCMAKE_PREFIX_PATH=$X/usr -DCOMPILE_LUA=OFF \
    -DLUA_PRG=$H/deps/usr/bin/luajit -DLUA_GEN_PRG=$H/deps/usr/bin/luajit \
    -DNLUA0_HOST_PRG=$H/build/lib/libnlua0.so -DNVIM_HOST_PRG=$H/build/bin/nvim -DENABLE_TRANSLATIONS=OFF \
    -DICONV_INCLUDE_DIR=/usr/$HOST/include -DCMAKE_C_STANDARD_LIBRARIES=-lutil  # forkpty
  ninja -C $W/nvim-cross -j$J
  DESTDIR=$C/stage ninja -C $W/nvim-cross install
}

# --- run it ----------------------------------------------------------------
# Lanes don't depend on each other. They run together, each with a share of the CPUs.
lane_gcc() { step gcc-source gcc_source; step gcc-cross gcc_cross; step gcc gcc_native; }
lane_openssl() { step openssl lib_openssl; step cmake tool_cmake; }
lane_nvim() { step nvim-host nvim_host; step nvim tool_nvim; }
lane_libs() { local l; for l in zlib bzip2 xz ffi sqlite; do step $l lib_$l; done; }
lane_terminal() { step ncurses lib_ncurses; step readline lib_readline; step lua tool_lua; step zsh tool_zsh; }
lane_python_host() { step python-host python_host; }
lane_binutils() { step ninja tool_ninja; step binutils tool_binutils; }
lanes() {
  local l p pids=() rc=0
  for l; do "$l" & pids+=($!); done
  for p in "${pids[@]}"; do wait "$p" || rc=1; done
  return $rc
}

echo "Fetching sources"
fetch_all
write_wrappers
echo "Building with $J CPUs"
watchdog &
trap "kill $! 2>/dev/null" EXIT
step sysroot make_sysroot
all=$J
J=$(((all + 2) / 3))
lanes lane_gcc lane_openssl lane_nvim lane_libs lane_terminal lane_binutils lane_python_host
J=$all
step python tool_python
echo "Assembling dist/pandory-tools"
bash "$HERE/assemble.sh"

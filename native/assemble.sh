#!/bin/bash
# Turns the staged installs into /out/pandory-tools: a folder that runs from any path and
# can be copied to a FAT stick (no symlinks, no names that differ only by case).
# Run by build.sh.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
C=/cache
STAGE=$C/stage/opt/pandory-tools
T=$C/assemble/pandory-tools
HOST=arm-linux-gnueabihf
rm -rf "${T:?}"; mkdir -p $T
cp -a $STAGE/. $T/
cp -a $C/sysroot $T/sysroot
cd $T

# Documentation and leftovers that would only cost space.
rm -rf ./doc ./share/{man,info,doc,bash-completion,emacs,vim,aclocal,applications,icons,gcc-10.5.0} ./share/cmake-*/Help \
  ./lib/libpython*.a ./lib/python3.14/config-*/libpython*.a ./lib/python3.14/{idlelib,turtledemo,tkinter} ./lib/python3.14/test \
  ./bin/{idle*,pydoc*,2to3*,zsh-*,*.old,gcc-1*,$HOST-*}
rm -rf ./bin/gcc-{ar,nm,ranlib} ./lib/lib{bfd,ctf,ctf-nobfd,opcodes,sframe}.a ./lib/bfd-plugins ./lib/*-gdb.py \
  ./libexec/gcc/*/*/{lto-wrapper,install-tools} ./lib/gcc/*/*/{install-tools,plugin}
find . -name '__pycache__' -prune -exec rm -rf {} +
find . -name '*.la' -delete

# The console has libgcc and libstdc++, but perhaps not these; without the .so files,
# programs link them statically.
rm -f ./lib/libgomp.so* ./lib/libatomic.so*
sed -i 's/^\*link_gomp: .*/*link_gomp: -lgomp -ldl/' ./lib/libgomp.spec

# Shell launchers in place of symlinks and duplicate programs.
launcher() {
  rm -f "bin/${1:?}"
  printf '#!/bin/sh\nexec "$(dirname "$0")/%s "$@"\n' "$2" > "bin/$1"
  chmod 755 "bin/$1"
}
launcher cc 'gcc"'
launcher c++ 'g++"'
launcher ld.bfd 'ld"'
launcher python3 'python3.14"'
launcher python 'python3.14"'
launcher pip 'python3.14" -m pip'
launcher pip3 'python3.14" -m pip'
rm -f bin/python3-config bin/python3.14-config
# gcc finds its own assembler and linker in $HOST/bin; bin/ has them for direct use.
for f in $HOST/bin/*; do launcher "${f##*/}" "../$HOST/bin/${f##*/}\""; done

# zsh is reached through a launcher that loads env.sh, so it can be a terminal's command.
mkdir -p libexec
mv bin/zsh libexec/zsh
install -m755 $HERE/files/zsh bin/zsh
install -m644 $HERE/files/env.sh env.sh
install -m755 $HERE/files/selftest.sh selftest.sh
mkdir -p etc
cp -L /etc/ssl/certs/ca-certificates.crt etc/ca-certificates.crt
cp -rL /usr/lib/locale/C.UTF-8 etc/C.UTF-8 2>/dev/null || cp -rL /usr/lib/locale/C.utf8 etc/C.UTF-8
mkdir locale; mv etc/C.UTF-8 locale/C.UTF-8

# pip comes from the copy inside Python's own source.
unzip -q $C/work/python/Lib/ensurepip/_bundled/pip-*.whl -d lib/python3.14/site-packages
# Python remembers the compiler that built it. pip should use the one in this folder.
sed -i -E "s#$C/bin/dy-gcc#gcc#g; s#$C/bin/dy-g\+\+#g++#g; s#$HOST-(ar|ranlib|readelf)#\1#g; s#-[IL]$C/deps/[a-z/]*##g" \
  lib/python3.14/_sysconfigdata_*.py lib/python3.14/config-*/Makefile

# Strip what the installs didn't.
find . -type f \( -path './bin/*' -o -path './libexec/*' -o -name '*.so' -o -name '*.so.*' \) | while read -r f; do
  if [ "$(head -c4 "$f" | tail -c3)" = ELF ]; then $HOST-strip --strip-unneeded "$f"; fi
done

$HOST-strip -g ./lib/*.a ./lib/gcc/*/*/*.a ./sysroot/usr/lib/*.a

# Replace remaining links by the files they point to.
cd ..
rm -rf ./flat; cp -rL pandory-tools flat; rm -rf ./pandory-tools; mv flat pandory-tools
cd pandory-tools
chmod -R u+rwX,a+rX .

# Checks: portable names, and no library needed beyond glibc (libstdc++ aside, for g++).
bad=$(find . | sed 's/.*/\L&/' | sort | uniq -d)
[ -z "$bad" ] || { echo "names differing only by case: $bad" >&2; exit 1; }
bad=$(find . -name '*[:*?"<>|\\]*' -o -name '*[. ]' ! -name .)
[ -z "$bad" ] || { echo "names FAT can't store: $bad" >&2; exit 1; }
bad=0
while read -r f; do
  [ "$(head -c4 "$f" | tail -c3)" = ELF ] || continue
  needed=$(readelf -d "$f" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | grep -vxE '(libc|libm|libdl|librt|libutil|libpthread|libcrypt|libresolv)\.so\.[0-9]|ld-linux-armhf\.so\.3' || true)
  [ -z "$needed" ] || { echo "$f needs" $needed >&2; bad=1; }
  newest=$(readelf -VW "$f" 2>/dev/null | grep -o 'GLIBC_2\.[0-9]*' | sort -V | tail -1 || true)
  [ "$(printf '%s\nGLIBC_2.31\n' "$newest" | sort -V | tail -1)" = GLIBC_2.31 ] || { echo "$f wants $newest" >&2; bad=1; }
done < <(find . -type f \( -path './bin/*' -o -path './libexec/*' -o -path "./$HOST/bin/*" -o -name '*.so' \) ! -path './sysroot/*' ! -path './lib/libstdc++*')
[ $bad = 0 ] || exit 1

rm -rf /out/pandory-tools
cp -r "$PWD" /out/pandory-tools
[ -z "${OWNER:-}" ] || chown -R "$OWNER" /out/pandory-tools
echo "Built dist/pandory-tools: $(find . -type f | wc -l) files, $(du -sh . | cut -f1)"

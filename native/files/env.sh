# Puts the native tools on PATH. Load it, don't run it:
#   . /run/media/usb/pandory-tools/env.sh
# bash and zsh find this folder by themselves. In a plain sh, if the folder isn't at the
# path above, set PANDORY_TOOLS to its location first.
if [ -n "${BASH_VERSION:-}" ]; then
    eval 'PANDORY_TOOLS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)'
elif [ -n "${ZSH_VERSION:-}" ]; then
    eval 'PANDORY_TOOLS=${${(%):-%x}:A:h}'
fi
export PANDORY_TOOLS="${PANDORY_TOOLS:-/run/media/usb/pandory-tools}"

case ":$PATH:" in
    *":$PANDORY_TOOLS/bin:"*) ;;
    *) export PATH="$PANDORY_TOOLS/bin:$PATH" ;;
esac
export FPATH="$PANDORY_TOOLS/share/zsh/5.9.3/functions"
export LUA_PATH_5_4="$PANDORY_TOOLS/share/lua/5.4/?.lua;$PANDORY_TOOLS/share/lua/5.4/?/init.lua;;"
export LUA_CPATH_5_4="$PANDORY_TOOLS/lib/lua/5.4/?.so;;"
# There is no make here, so CMake should use ninja.
export CMAKE_GENERATOR="${CMAKE_GENERATOR:-Ninja}"
# Certificates for HTTPS in python and cmake.
export SSL_CERT_FILE="${SSL_CERT_FILE:-$PANDORY_TOOLS/etc/ca-certificates.crt}"
# UTF-8 text, unless a language is already set.
case "${LC_ALL:-${LC_CTYPE:-${LANG:-C}}}" in
    C|POSIX) export LOCPATH="$PANDORY_TOOLS/locale" LANG=C.UTF-8; unset LC_ALL LC_CTYPE ;;
esac

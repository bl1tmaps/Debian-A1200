#!/bin/sh
# Checks every tool by using it. Run on the console: sh /run/media/usb/pandory-tools/selftest.sh
PANDORY_TOOLS=$(cd "$(dirname "$0")" && pwd)
. "$PANDORY_TOOLS/env.sh"
d=$(mktemp -d) || exit 1
trap 'rm -rf "$d"' EXIT
cd "$d" || exit 1
fails=0
# t NAME EXPECTED COMMAND...: the command must succeed and print EXPECTED somewhere.
t() {
    name=$1 want=$2; shift 2
    if out=$("$@" 2>&1) && case $out in *"$want"*) true ;; *) false ;; esac; then
        echo "ok    $name"
    else
        echo "FAIL  $name"; echo "$out" | tail -n 15 | sed 's/^/      /'; fails=$((fails + 1))
    fi
}
cat > a.c <<'X'
#include <math.h>
#include <stdio.h>
#include <pthread.h>
static void *f(void *p) { *(double *)p = sqrt(*(double *)p); return 0; }
int main(void) { double x = 1764; pthread_t t; pthread_create(&t, 0, f, &x); pthread_join(t, 0); printf("c %.0f\n", x); }
X
cat > b.cpp <<'X'
#include <iostream>
#include <stdexcept>
#include <string>
#include <thread>
int main() {
    std::string s;
    std::thread([&] { s = "thread"; }).join();
    try { throw std::runtime_error("caught"); } catch (std::exception &e) { std::cout << s << ' ' << e.what() << '\n'; }
}
X
cat > omp.c <<'X'
#include <stdio.h>
int main(void) { int n = 0;
#pragma omp parallel for reduction(+:n)
for (int i = 0; i < 100; i++) n++;
printf("omp %d\n", n); }
X
cat > m.c <<'X'
#include <Python.h>
static PyObject *f(PyObject *s, PyObject *a) { return PyLong_FromLong(42); }
static PyMethodDef ms[] = {{"f", f, METH_NOARGS, 0}, {0}};
static struct PyModuleDef d = {PyModuleDef_HEAD_INIT, "m", 0, -1, ms};
PyMODINIT_FUNC PyInit_m(void) { return PyModule_Create(&d); }
X
cat > l.c <<'X'
#include <lua.h>
static int f(lua_State *L) { lua_pushinteger(L, 42); return 1; }
int luaopen_l(lua_State *L) { lua_pushcfunction(L, f); return 1; }
X
cat > CMakeLists.txt <<'X'
cmake_minimum_required(VERSION 3.16)
project(demo C CXX)
find_package(Threads REQUIRED)
add_library(part STATIC part.c)
add_executable(demo b.cpp)
target_link_libraries(demo part Threads::Threads)
X
echo 'int part(void) { return 1; }' > part.c

t "gcc: C, maths, threads"        "c 42"          sh -c 'gcc -O2 a.c -o a -lm -pthread && ./a'
t "gcc: static program"           "c 42"          sh -c 'gcc -O2 -static a.c -o as -lm -pthread && ./as'
t "gcc: OpenMP"                   "omp 100"       sh -c 'gcc -O2 -fopenmp omp.c -o omp && ./omp'
t "g++: exceptions, threads"      "thread caught" sh -c 'g++ -O2 b.cpp -o b -pthread && ./b'
t "ninja"                         "1.13.2"        ninja --version
t "cmake: configure and build"    "thread caught" sh -c 'cmake -B out . && cmake --build out && ./out/demo'
t "zsh: modules, UTF-8"           "4 ok"          zsh -fc 'zmodload zsh/zle zsh/complete zsh/net/tcp zsh/datetime zsh/regex && s=héçà && echo ${#s} ok'
t "zsh: completion system"        "ready"         zsh -fc 'autoload -Uz compinit && compinit -D -u && (( ${+functions[_main_complete]} )) && echo ready'
t "python: standard modules"      "ready"         python3 -c 'import ssl, sqlite3, ctypes, lzma, bz2, zlib, curses, curses.panel, readline, hashlib, decimal, multiprocessing, asyncio, uuid
ssl.create_default_context(); sqlite3.connect(":memory:").execute("select 1"); hashlib.sha256(b"x"); ctypes.CDLL(None).getpid(); print("ready")'
t "python: threads, subprocess"   "42 hi"         python3 -c 'import subprocess, concurrent.futures as c
print(c.ThreadPoolExecutor(2).submit(lambda: 42).result(), subprocess.check_output(["echo", "hi"], text=True))'
t "python: compiled extension"    "42"            sh -c 'gcc -shared -fPIC -I"$PANDORY_TOOLS/include/python3.14" m.c -o m.so && python3 -c "import m; print(m.f())"'
t "pip"                           "pip "          pip --version
t "python: venv"                  "pip "          sh -c 'python -m venv --copies v && ./v/bin/python -m pip --version'
t "lua"                           "Lua 5.4 42"    lua -e 'io.write(_VERSION, " ", 6 * 7)'
t "lua: compiled module"          "42"            sh -c 'gcc -shared -fPIC -I"$PANDORY_TOOLS/include" l.c -o l.so && LUA_CPATH_5_4="./?.so" lua -e "print(require(\"l\")())"'
t "nvim: runtime, LuaJIT"         "jit true"      nvim --clean --headless -c 'lua io.write("jit ", tostring(jit.status()), "\n")' -c 'help' -c 'qa!'
t "nvim: tree-sitter highlighting" "chunk"        nvim --clean --headless -c 'lua io.write(vim.treesitter.get_string_parser("local a = 1", "lua"):parse()[1]:root():type())' -c 'qa!'
if [ $fails = 0 ]; then echo "All tools work."; else echo "$fails failed."; exit 1; fi

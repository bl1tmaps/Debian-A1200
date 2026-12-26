# Tools for Pandory's own desktop

You don't need these in the [Debian desktop](../README.md), where `apt` installs the same
tools in somewhat older versions. They are for working in Pandory's Xfce or terminal without starting Debian.

`./pandory tools` builds these to run on the console itself, for example in an Xfce
terminal. It doesn't need Pandory's zip or `./pandory setup`, only the image from
`./pandory build` (see [Cross toolchain](cross-toolchain.md)).

| Tool | Version | Linking |
|---|---|---|
| gcc, g++ (with binutils) | 10.5.0 (2.46.1) | fully static |
| ninja | 1.13.2 | fully static |
| cmake | 4.5.2 | fully static |
| zsh | 5.9.3 | fully static |
| python, pip | 3.14.11 | needs only the console's glibc |
| lua | 5.4.9 | needs only the console's glibc |
| nvim | 0.13.0 | needs only the console's glibc |

The last three aren't fully static because a static program can't load `.so` files. That
would rule out compiled Python and Lua modules and Neovim's syntax parsers.

```bash
./pandory tools
```

The result is `dist/pandory-tools/`, about 280 MB. An interrupted build carries on where it
stopped. Sources and build trees (about 9 GB) are kept in a Docker volume,
`pandory-tools-build`; delete it to get the space back, or to rebuild everything. If you
built the image before `tools` existed, run `./pandory build` again first.

Copy the folder to the top of the stick. That is about 9,000 small files, so it can
take a while. It can sit at any path, and works on FAT because it contains no symlinks.
Then, in a terminal on the console, check it once:

```
sh /run/media/usb/pandory-tools/selftest.sh
```

Either start the included zsh, which sets everything up:

```
/run/media/usb/pandory-tools/bin/zsh
```

or load the tools into the shell you already have (add this line to `~/.bashrc` or
`~/.profile` to make it permanent):

```
. /run/media/usb/pandory-tools/env.sh
```

`env.sh` puts `bin` on `PATH`, and tells zsh, Lua and Python where their files are. Only
adding `bin` to `PATH` is enough for gcc, ninja and nvim.

Good to know:

- gcc has the glibc 2.31 headers but no others. For SDL2, zlib and so on, copy the headers
  over or cross-compile on the PC. Programs it builds also run elsewhere on the console.
- gcc has no link-time optimisation (`-flto`), which needs plugins.
- There is no `make`, so `env.sh` makes ninja CMake's default generator.
- Python has no tkinter, GNU dbm or zstd modules. `pip install` works, and builds C
  extensions with the included gcc.
- On a FAT stick use `python -m venv --copies`, as FAT has no symlinks.
- The self-test passes on 32-bit ARM Debian 11 under QEMU, also with every system call newer
  than Linux 3.10 disabled. A real console is still the only full test.
- Versions and checksums are in `native/sources.txt`; the build is `native/build.sh`.

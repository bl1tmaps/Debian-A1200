#!/usr/bin/env python3
"""make-hdf.py "Pandory Desktop (Linux).hdf" "Debian Desktop.hdf"

Makes the "Debian Desktop" menu entry out of Pandory's own desktop entry.

How such an entry starts: the HDF is a small Amiga disk (old file system) whose
Startup-Sequence runs C:host-rum-busybox. That loader starts a tiny ARM program on the
console's Linux, which opens the HDF again *by a path built into the loader*, reads a shell
script stored 96 KB into it, and runs the script as root. The disk's "pandory.sh" file is only
a copy for reading. So a renamed HDF still runs the original entry's script, and two things
have to change here: the path in the loader, and the script at 96 KB.

The loader is packed (Shrinkler). Its own unpacking code runs in a 68k emulator here, and the
result is saved as a normal, unpacked Amiga program. The output contains Pandory's loader
(CC BY-NC-ND), so it's for your own stick: don't publish it.
"""
import pathlib
import struct
import sys

from unicorn import UC_ARCH_M68K, UC_HOOK_CODE, UC_MODE_BIG_ENDIAN, Uc
from unicorn.m68k_const import UC_CPU_M68K_M68020, UC_M68K_REG_A7, UC_M68K_REG_PC

OLD, NEW = "Pandory Desktop (Linux)", "Debian Desktop"
BS = 512
HEADER, DATA = 2, 8
SCRIPT, MODE = 0x18000, 255 * BS  # where the script and the launch mode are stored
CODE, DATA_HUNK, BSS, RELOC, END = 0x3E9, 0x3EA, 0x3EB, 0x3EC, 0x3F2


def die(message):
    sys.exit(f"make-hdf: {message}. This Pandory version may be different.")


class Disk:
    def __init__(self, data):
        self.b = bytearray(data)
        self.root = len(data) // BS // 2
        if self.b[:4] != b"DOS\0" or self.long(self.root, 0) != HEADER or self.long(self.root, 508) != 1:
            die("the template isn't an Amiga OFS disk")
        self.bitmap = self.long(self.root, 316)

    def long(self, block, off):
        return struct.unpack_from(">I", self.b, block * BS + off)[0]

    def put(self, block, off, value):
        struct.pack_into(">I", self.b, block * BS + off, value & 0xFFFFFFFF)

    def seal(self, block, off=20):
        self.put(block, off, 0)
        self.put(block, off, -sum(self.long(block, o) for o in range(0, BS, 4)))

    def find(self, name):
        for k in range(2, len(self.b) // BS):
            if self.long(k, 0) == HEADER and self.long(k, 508) == 0xFFFFFFFD:
                at = k * BS + 432
                if self.b[at + 1:at + 1 + self.b[at]] == name.encode():
                    return k
        die(f"no {name} on the template disk")

    def blocks(self, header):
        return [self.long(header, 308 - 4 * i) for i in range(self.long(header, 8))]

    def read(self, header):
        return b"".join(bytes(self.b[k * BS + 24:k * BS + 24 + self.long(k, 12)]) for k in self.blocks(header))

    def mark(self, block, free):  # in the bitmap a 1 means free; its first bit is block 2
        off, bit = 4 + (block - 2) // 32 * 4, 1 << (block - 2) % 32
        old = self.long(self.bitmap, off)
        self.put(self.bitmap, off, old | bit if free else old & ~bit)
        return bool(old & bit)

    def write(self, header, data):
        blocks = self.blocks(header)
        need = -(-len(data) // (BS - 24))
        for k in blocks[need:]:
            self.mark(k, True)
        del blocks[need:]
        # Stay below the script, which the disk's own bitmap doesn't know about.
        for k in range(2, SCRIPT // BS):
            if len(blocks) == need:
                break
            if self.mark(k, False):
                blocks.append(k)
        if len(blocks) != need or need > 72:
            die("a file doesn't fit on the disk")
        self.seal(self.bitmap, 0)
        for i in range(72):
            self.put(header, 308 - 4 * i, blocks[i] if i < need else 0)
        for i, k in enumerate(blocks):
            part = data[i * (BS - 24):(i + 1) * (BS - 24)]
            self.b[k * BS:(k + 1) * BS] = bytes(24) + part.ljust(BS - 24, b"\0")
            for off, value in ((0, DATA), (4, header), (8, i + 1), (12, len(part)),
                               (16, blocks[i + 1] if i + 1 < need else 0)):
                self.put(k, off, value)
            self.seal(k)
        self.put(header, 8, need)
        self.put(header, 16, blocks[0])
        self.put(header, 324, len(data))
        self.seal(header)
        assert self.read(header) == data


# --- the Amiga program ---

def parse(program):
    """Returns the hunk size words from the header, and each hunk's (type, contents, relocations)."""
    long = lambda o: struct.unpack_from(">I", program, o)[0]
    if long(0) != 0x3F3 or long(4) or long(12):
        die("the loader isn't a plain Amiga program")
    count, at = long(8), 20
    sizes = [long(at + 4 * i) for i in range(count)]
    at += 4 * count
    hunks = []
    while at < len(program):
        kind, at = long(at) & 0x3FFFFFFF, at + 4
        if kind in (CODE, DATA_HUNK):
            n = long(at) * 4
            hunks.append([kind, program[at + 4:at + 4 + n], []])
            at += 4 + n
        elif kind == BSS:
            hunks.append([kind, b"", []])
            at += 4
        elif kind == RELOC:
            while n := long(at):
                hunks[-1][2] += [(long(at + 8 + 4 * i), long(at + 4)) for i in range(n)]
                at += 8 + 4 * n
            at += 4
        elif kind != END:
            die(f"unexpected hunk {kind:#x} in the loader")
    return sizes, hunks


def load(program, bases):
    """Loads a program the way AmigaOS does. Returns the emulator and the hunk sizes in bytes."""
    sizes, hunks = parse(program)
    mu = Uc(UC_ARCH_M68K, UC_MODE_BIG_ENDIAN)
    mu.ctl_set_cpu_model(UC_CPU_M68K_M68020)
    mu.mem_map(0, 0x800000)
    lengths = [(s & 0x3FFFFFFF) * 4 for s in sizes]
    for i, (_, data, relocs) in enumerate(hunks):
        data = bytearray(data)
        for off, target in relocs:
            struct.pack_into(">I", data, off, struct.unpack_from(">I", data, off)[0] + bases[target])
        mu.mem_write(bases[i], bytes(data))
        after = (bases[i + 1] - 4) // 4 if i + 1 < len(hunks) else 0
        mu.mem_write(bases[i] - 8, struct.pack(">II", lengths[i] + 8, after))
    return mu, lengths


def unpack(program, bases):
    """Runs the unpacker until it starts the real program. Returns the memory of its hunks."""
    mu, lengths = load(program, bases)
    execbase, stack = 0x10000, 0x7F0000
    mu.mem_write(4, struct.pack(">I", execbase))
    for call in (-636, -210):  # CacheClearU, FreeMem
        mu.mem_write(execbase + call, b"\x4e\x75")
    started = []

    def step(uc, address, size, _):
        if address == bases[0] and started:
            uc.emu_stop()
        started.append(1) if not started else None

    mu.hook_add(UC_HOOK_CODE, step, begin=bases[0], end=bases[0] + 2)
    mu.reg_write(UC_M68K_REG_A7, stack)
    mu.emu_start(bases[0], 0, timeout=60_000_000)
    if mu.reg_read(UC_M68K_REG_PC) != bases[0]:
        die("the loader didn't unpack")
    return [bytes(mu.mem_read(bases[i], lengths[i])) for i in range(len(lengths) - 1)]  # last: the packed data


def repack(program):
    """Turns the packed program into an unpacked one that loads to the same memory contents."""
    sizes = parse(program)[0][:-1]
    # Unpack at two places. Every address in the program moves along with the hunk it points to.
    one, two = [0x100008, 0x120008, 0x140008, 0x160008], [0x200008, 0x230008, 0x260008, 0x290008]
    a, b = unpack(program, one[:len(sizes) + 1]), unpack(program, two[:len(sizes) + 1])
    moves = {two[i] - one[i]: i for i in range(len(sizes))}
    hunks = []
    for x, y in zip(a, b):
        out, relocs, at = bytearray(x), {}, 0
        while at < len(x):
            if x[at:at + 2] == y[at:at + 2]:
                at += 2
                continue
            v, w = (struct.unpack_from(">I", m, at)[0] for m in (x, y))
            if w - v not in moves:
                die(f"can't follow an address in the loader at {at:#x}")
            target = moves[w - v]
            struct.pack_into(">I", out, at, v - one[target])
            relocs.setdefault(target, []).append(at)
            at += 4
        hunks.append((out, relocs))
    program = struct.pack(">5I", 0x3F3, 0, len(sizes), 0, len(sizes) - 1) + struct.pack(f">{len(sizes)}I", *sizes)
    kinds = [CODE, DATA_HUNK, BSS]
    if len(sizes) != 3 or any(hunks[2][0]):
        die("the loader has an unexpected layout")
    for kind, (data, relocs) in zip(kinds, hunks):
        program += struct.pack(">II", kind, len(data) // 4) + (b"" if kind == BSS else bytes(data))
        if relocs:
            program += struct.pack(">I", RELOC)
            for target, offsets in relocs.items():
                program += struct.pack(f">{len(offsets) + 2}I", len(offsets), target, *offsets)
            program += struct.pack(">I", 0)
        program += struct.pack(">I", END)
    return program


def memory(program, bases):
    mu, lengths = load(program, bases)
    return [bytes(mu.mem_read(base, n)) for base, n in zip(bases, lengths)]


def rename(program):
    old, new = (f"/Pandory/{n}.hdf\0".encode() for n in (OLD, NEW))
    if program.count(old) != 4:
        die("the loader's own path isn't where it was expected")
    return program.replace(old, new.ljust(len(old), b"\0"))


# --- the script ---

def edit(script):
    def swap(old, new, count=1):
        nonlocal script
        if script.count(old) != count:
            die(f"the start script is different (looked for: {old})")
        script = script.replace(old, new)

    swap(OLD, NEW, 3)
    swap('exec "$bb" sh "$root/usr/libexec/pandory-hdf-session"\n', '''# From here on this is Debian's. Pandory only starts programs from a fixed list, so add ours to
# a copy of it in RAM.
inner=/tmp/pandory-debian-inner
"$bb" awk '/^ \\*\\) echo "unsupported launch target=/ {
    print " debian) /bin/sh /mnt/Pandory/.Apps/Debian/start.sh >> \\"$log\\" 2>&1 ;;"; n++ }
    { print } END { exit n != 1 }' "$root/bin/pandash-inner" > "$inner"
"$bb" chmod 755 "$inner"
"$bb" mount -o bind "$inner" "$root/bin/pandash-inner"
# Newer firmware only lets the stick's owner write to it; Pandory's helper can do that.
"$bb" cp "$root/usr/libexec/pandory-access" /tmp/pandory-debian-access
trap - EXIT
status=0
"$bb" sh "$root/usr/libexec/pandory-hdf-session" || status=$?
echo "Debian: session ended with $status"
"$bb" umount "$root/bin/pandash-inner" 2>/dev/null && "$bb" umount "$root" 2>/dev/null || true
menu_log=$slot/Pandory/.Apps/Debian/menu.log
"$bb" cp /tmp/Pandory-loader.log "$menu_log" 2>/dev/null ||
    PANDORY_USB_UID=$("$bb" stat -c %u "$slot") PANDORY_USB_GID=$("$bb" stat -c %g "$slot") \\
        /tmp/pandory-debian-access usb "$bb" cp /tmp/Pandory-loader.log "$menu_log" || true
"$bb" sync
exit "$status"
''')
    return script


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__.splitlines()[0])
    disk = Disk(pathlib.Path(sys.argv[1]).read_bytes())

    packed = disk.read(disk.find("host-rum-busybox"))
    loader = repack(packed)
    # The proof: at a third place, both versions must leave exactly the same bytes in memory.
    where = [0x310008, 0x340008, 0x380008, 0x3C0008]
    if memory(loader, where[:3]) != unpack(packed, where):
        die("the unpacked loader isn't identical")
    disk.write(disk.find("host-rum-busybox"), rename(loader))

    magic, busybox, size = struct.unpack_from("<4sII", disk.b, SCRIPT)
    if magic != b"PNDY":
        die("no script at 96 KB")
    script = edit(disk.b[SCRIPT + 12:SCRIPT + 12 + size].decode()).encode()
    if SCRIPT + 12 + len(script) > MODE:
        die("the script doesn't fit")
    disk.b[SCRIPT:MODE] = (struct.pack("<4sII", magic, busybox, len(script)) + script).ljust(MODE - SCRIPT, b"\0")
    disk.write(disk.find("pandory.sh"), script)

    mode = b"PANDORY-HDF-MODE-1\ndebian\npandory.sqxz\n"
    if not disk.b[MODE:].startswith(b"PANDORY-HDF-MODE-1\ndesktop\n"):
        die("no launch mode in the last block")
    disk.b[MODE:] = mode.ljust(BS, b"\0")
    disk.write(disk.find("Pandory-Mode"), mode)
    pathlib.Path(sys.argv[2]).write_bytes(disk.b)
    print(f"Menu entry: loader {len(packed)} -> {len(loader)} bytes, identical in memory")


if __name__ == "__main__":
    main()

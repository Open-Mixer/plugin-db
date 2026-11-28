#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
"""tests/elf_load_oracle.py: the digest of a file as README.md "The digest of a file" defines it, written from that text
and never from pin.h, so tests/pin-elf.sh holds the two to each other. For each file, one line
`<scheme> <digest> <file/1 digest> <path>`, or `- - - <path>` for a file that says ELF and cannot be walked."""
import hashlib
import struct
import sys


def digest(data):
    whole = hashlib.sha256(data).hexdigest()
    if data[:4] != b"\x7fELF":
        return "file/1", whole, whole
    if len(data) < 52 or data[4] not in (1, 2) or data[5] not in (1, 2):
        return None
    is64, end = data[4] == 2, "<" if data[5] == 1 else ">"
    if is64 and len(data) < 64:
        return None
    if is64:
        phoff, = struct.unpack_from(end + "Q", data, 32)
        phentsize, phnum = struct.unpack_from(end + "HH", data, 54)
        masks = [(40, 48), (58, 64)]
    else:
        phoff, = struct.unpack_from(end + "I", data, 28)
        phentsize, phnum = struct.unpack_from(end + "HH", data, 42)
        masks = [(32, 36), (46, 52)]
    if phentsize != (56 if is64 else 32) or phnum in (0, 0xFFFF) or phoff > len(data) or phnum * phentsize > len(data) - phoff:
        return None
    heads = []
    for n in range(phnum):
        at = phoff + n * phentsize
        if is64:
            typ, flags, off, vaddr, _paddr, filesz, memsz, align = struct.unpack_from(end + "IIQQQQQQ", data, at)
        else:
            typ, off, vaddr, _paddr, filesz, memsz, flags, align = struct.unpack_from(end + "IIIIIIII", data, at)
        heads.append((typ, flags, off, vaddr, filesz, memsz, align))
    for typ, _f, off, _v, filesz, _m, align in heads:
        if typ != 4:
            continue
        if off > len(data) or filesz > len(data) - off:
            return None
        al, at = (8 if align == 8 else 4), 0
        while at + 12 <= filesz:
            namesz, descsz, ntype = struct.unpack_from(end + "III", data, off + at)
            desc = (at + 12 + namesz + al - 1) & ~(al - 1)
            nxt = (desc + descsz + al - 1) & ~(al - 1)
            if desc > filesz or descsz > filesz - desc:
                return None
            if ntype == 3 and namesz == 4 and data[off + at + 12:off + at + 16] == b"GNU\0":
                masks.append((off + desc, off + desc + descsz))
            at = nxt
    loads = [h for h in heads if h[0] == 1]
    if not loads:
        return None
    view = bytearray(data)
    for a, b in masks:
        view[a:b] = bytes(b - a)
    h = hashlib.sha256(b"elf-load/1\n")
    for _t, flags, off, vaddr, filesz, memsz, align in loads:
        if off > len(data) or filesz > len(data) - off:
            return None
        h.update(struct.pack("<QQQQQ", vaddr, memsz, filesz, flags, align))
        h.update(bytes(view[off:off + filesz]))
    return "elf-load/1", h.hexdigest(), whole


def main(paths):
    rc = 0
    for p in paths:
        with open(p, "rb") as f:
            r = digest(f.read())
        if r is None:
            print(f"- - - {p}")
            rc = 1
        else:
            print(f"{r[0]} {r[1]} {r[2]} {p}")
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

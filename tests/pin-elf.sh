#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
#
# tests/pin-elf.sh <pin_digest>: the digest of a file (README, "The digest of a file") on files built here.
#   - a debug-only rebuild (the same source, another directory in the debug info, so another build id), unstripped and
#     stripped with a .gnu_debuglink: its file/1 digest moves (the pin of before 2026-11-28 re-pinned it) and its
#     elf-load/1 digest, the pin, does not;
#   - a change of one constant of the code moves the pin; so does a change of a segment's permissions (-z execstack);
#   - pin.h (tests/pin_digest) and tests/elf_load_oracle.py, written from the README alone, agree on every file built
#     here, on system ELF files, on a text file, on synthetic ELF files of both classes and byte orders, and on files
#     that say ELF and cannot be walked (no digest from either).
set -eu
DIGEST=$1
HERE=$(cd "$(dirname "$0")" && pwd)
CC=${CC:-cc}
T=$(mktemp -d "${TMPDIR:-/tmp}/pin-elf.XXXXXX")
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "PASS pin-elf: $*"; }
no() { echo "FAIL pin-elf: $*"; fail=1; }

cat > "$T/fx.c" <<'C'
#ifndef ANSWER
#define ANSWER 42
#endif
static const char said[] = "the answer";
int fx_answer(void) { return ANSWER + (int)sizeof(said); }
const char *fx_said(void) { return said; }
C
mkdir -p "$T/one/build" "$T/two/deeper/build"
cp "$T/fx.c" "$T/one/build/fx.c"
cp "$T/fx.c" "$T/two/deeper/build/fx.c"
(cd "$T/one/build" && $CC -shared -fPIC -O2 -g -Wl,--build-id=sha1 -o "$T/a.so" fx.c)
(cd "$T/two/deeper/build" && $CC -shared -fPIC -O2 -g -Wl,--build-id=sha1 -o "$T/b.so" fx.c)
(cd "$T/one/build" && $CC -shared -fPIC -O2 -g -Wl,--build-id=sha1 -DANSWER=43 -o "$T/c.so" fx.c)
(cd "$T/one/build" && $CC -shared -fPIC -O2 -g -Wl,--build-id=sha1 -Wl,-z,execstack -o "$T/x.so" fx.c 2>/dev/null) || cp "$T/a.so" "$T/x.so"
for s in a b; do
  objcopy --only-keep-debug "$T/$s.so" "$T/$s.debug"
  objcopy --strip-debug --add-gnu-debuglink="$T/$s.debug" "$T/$s.so" "$T/$s.stripped.so"
done
col() { "$DIGEST" "$1" | cut -d' ' -f"$2"; }

# the injection landed: the two builds differ where the debugger looks
[ "$(cmp -s "$T/a.so" "$T/b.so" && echo same)" != same ] || no "the two debug-only builds are the same file: the test changed nothing"
ida=$(readelf -n "$T/a.so" | sed -n 's/.*Build ID: //p'); idb=$(readelf -n "$T/b.so" | sed -n 's/.*Build ID: //p')
[ -n "$ida" ] && [ "$ida" != "$idb" ] && ok "a debug-only rebuild has another build id ($ida, $idb)" || no "the debug-only rebuild kept its build id ($ida, $idb)"
for v in "" .stripped; do
  fa=$(col "$T/a$v.so" 3); fb=$(col "$T/b$v.so" 3); pa=$(col "$T/a$v.so" 2); pb=$(col "$T/b$v.so" 2)
  [ "$fa" != "$fb" ] && ok "a debug-only rebuild${v:+, stripped,} has another file/1 digest: the old pin moved (${fa%"${fa#????????????}"} -> ${fb%"${fb#????????????}"})" || no "the debug-only rebuild${v} kept its file/1 digest"
  [ "$pa" = "$pb" ] && ok "a debug-only rebuild${v:+, stripped,} keeps its pin (elf-load/1 ${pa%"${pa#????????????}"})" || no "a debug-only rebuild${v} moved the pin: $pa -> $pb"
  [ "$(col "$T/a$v.so" 1)" = elf-load/1 ] || no "a$v.so is not read as elf-load/1"
done
[ "$(col "$T/a.so" 2)" = "$(col "$T/a.stripped.so" 2)" ] && ok "stripping the debug info keeps the pin" || no "stripping the debug info moved the pin"
[ "$(col "$T/a.so" 2)" != "$(col "$T/c.so" 2)" ] && ok "one constant of the code changed moves the pin" || no "a code change kept the pin"
if readelf -lW "$T/x.so" | grep -q 'GNU_STACK.*RWE'; then
  [ "$(col "$T/a.so" 2)" != "$(col "$T/x.so" 2)" ] && ok "a segment's permissions changed (-z execstack) move the pin" || no "-z execstack kept the pin"
fi

# synthetic files: both classes and byte orders, a build id note, a section header offset; and broken ones
python3 - "$T" <<'PY'
import struct, sys
t = sys.argv[1]
def elf(is64, msb, note_id=b"\x11" * 20, code=b"\x90" * 40, shoff=0):
    e = ">" if msb else "<"
    ehsize, phsize = (64, 56) if is64 else (52, 32)
    phoff = ehsize
    phnum = 3
    body_at = phoff + phnum * phsize
    note = struct.pack(e + "III", 4, len(note_id), 3) + b"GNU\0" + note_id
    note_at = body_at
    code_at = note_at + len(note)
    size = code_at + len(code)
    ident = b"\x7fELF" + bytes([2 if is64 else 1, 2 if msb else 1, 1, 0]) + bytes(8)
    if is64:
        hdr = ident + struct.pack(e + "HHIQQQIHHHHHH", 3, 62, 1, 0, phoff, shoff, 0, ehsize, phsize, phnum, 64, 0, 0)
        ph = lambda typ, flags, off, va, fs, ms, al: struct.pack(e + "IIQQQQQQ", typ, flags, off, va, va, fs, ms, al)
    else:
        hdr = ident + struct.pack(e + "HHIIIIIHHHHHH", 3, 3, 1, 0, phoff, shoff, 0, ehsize, phsize, phnum, 40, 0, 0)
        ph = lambda typ, flags, off, va, fs, ms, al: struct.pack(e + "IIIIIIII", typ, off, va, va, fs, ms, flags, al)
    phs = ph(1, 5, 0, 0, code_at, code_at, 0x1000) + ph(4, 4, note_at, note_at, len(note), len(note), 4) + ph(1, 6, code_at, 0x2000 + code_at, len(code), len(code) + 16, 0x1000)
    return hdr + phs + note + code
for is64 in (0, 1):
    for msb in (0, 1):
        n = f"{t}/syn{32 + 32 * is64}{'msb' if msb else 'lsb'}"
        open(n + ".a", "wb").write(elf(is64, msb))
        open(n + ".id", "wb").write(elf(is64, msb, note_id=b"\x22" * 20, shoff=0x1234))
        open(n + ".code", "wb").write(elf(is64, msb, code=b"\x90" * 39 + b"\xc3"))
good = elf(1, 0)
open(f"{t}/bad.truncated", "wb").write(good[:100])
open(f"{t}/bad.class", "wb").write(good[:4] + b"\x03" + good[5:])
open(f"{t}/bad.noload", "wb").write(elf(1, 0)[:64] + bytes(56 * 3) + good[64 + 56 * 3:])
open(f"{t}/text.ttl", "wb").write(b"@prefix lv2: <http://lv2plug.in/ns/lv2core#> .\n")
open(f"{t}/short", "wb").write(b"\x7fEL")
PY
for s in syn32lsb syn32msb syn64lsb syn64msb; do
  a=$(col "$T/$s.a" 2); i=$(col "$T/$s.id" 2); c=$(col "$T/$s.code" 2)
  [ "$a" = "$i" ] && [ "$a" != "$c" ] && [ "$a" != - ] && ok "$s: another build id and section header offset keep the pin, one byte of code moves it" || no "$s: build id/shoff kept=$([ "$a" = "$i" ] && echo y || echo n), code moved=$([ "$a" != "$c" ] && echo y || echo n) ($a)"
done
for b in bad.truncated bad.class bad.noload; do
  [ "$(col "$T/$b" 1)" = - ] && ok "$b says ELF and cannot be walked: no digest" || no "$b got a digest: $("$DIGEST" "$T/$b")"
done
[ "$(col "$T/text.ttl" 1)" = file/1 ] && [ "$(col "$T/text.ttl" 2)" = "$(sha256sum "$T/text.ttl" | cut -d' ' -f1)" ] && ok "a text file is file/1, sha256sum's digest" || no "a text file: $("$DIGEST" "$T/text.ttl")"
[ "$(col "$T/short" 1)" = file/1 ] && ok "a file of three bytes is no ELF file: file/1" || no "a three-byte file: $("$DIGEST" "$T/short")"

# the header and the README's oracle agree on every file
set -- "$T"/*.so "$T"/*.debug "$T"/syn* "$T"/bad.* "$T/text.ttl" "$T/short"
for f in /usr/lib64/libc.so.6 /usr/lib/x86_64-linux-gnu/libc.so.6 /usr/lib/aarch64-linux-gnu/libc.so.6 /usr/lib64/libcrypto.so.3 /bin/sh; do
  [ -f "$f" ] && set -- "$@" "$(readlink -f "$f")"
done
"$DIGEST" "$@" > "$T/c.txt" || true
python3 "$HERE/elf_load_oracle.py" "$@" > "$T/py.txt" || true
if cmp -s "$T/c.txt" "$T/py.txt"; then ok "pin.h and the README's oracle agree on $# files ($(grep -c '^elf-load/1' "$T/c.txt") elf-load/1, $(grep -c '^file/1' "$T/c.txt") file/1, $(grep -c '^- ' "$T/c.txt") without a digest)"
else no "pin.h and the README's oracle differ:"; diff "$T/c.txt" "$T/py.txt" | sed 's/^/  /'; fi
exit "$fail"

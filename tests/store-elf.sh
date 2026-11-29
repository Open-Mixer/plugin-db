#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
#
# The store and an ELF plugin file (README, "The digest of a file"): a CLAP file pinned, then rebuilt from the same
# source in another directory (another build id and debug info), is the same files; a code change is not; a pinned
# layer written before the schemes (the whole file's digest) holds for that very file and for no rebuild of it.
set -eu
PDB=${PDB:-build/plugin-db}
CC=${CC:-cc}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
store=$tmp/store
fail=0
HERE="--machine-class rpi5 --host plugin-hostd --host-version 1.4.0 --hosting-epoch 2 --rules rules-7 --record-schema record-3 --rate 48000 --quantum 128"
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
pdb() { "$PDB" --store "$store" "$@"; }
files() { pdb show "$@" $HERE | sed -n 's/^files  *//p'; }
build() { # <out> <dir> <answer>
    mkdir -p "$2"
    printf 'int fx_answer(void) { return %s; }\n' "$3" > "$2/fx.c"
    (cd "$2" && $CC -shared -fPIC -O2 -g -Wl,--build-id=sha1 -o "$1" fx.c)
}
build "$tmp/one.so" "$tmp/src/one/build" 42
build "$tmp/two.so" "$tmp/src/two/deeper/build" 42
build "$tmp/code.so" "$tmp/src/one/build" 43
cmp -s "$tmp/one.so" "$tmp/two.so" && bad "the debug-only rebuild is the same bytes: nothing was changed" || ok "the debug-only rebuild is other bytes"
mkdir -p "$tmp/clap"
clap=$tmp/clap/fx.clap
cp "$tmp/one.so" "$clap"
pdb pin clap:org.example.fx --file "$clap"
[ "$(files clap:org.example.fx)" = same ] && ok "pinned: same" || bad "pinned: $(files clap:org.example.fx)"
cp "$tmp/two.so" "$clap"
[ "$(files clap:org.example.fx)" = same ] && ok "the debug-only rebuild keeps the pin: same" || bad "the debug-only rebuild: $(files clap:org.example.fx)"
cp "$tmp/code.so" "$clap"
[ "$(files clap:org.example.fx)" = changed ] && ok "a code change: changed" || bad "a code change: $(files clap:org.example.fx)"
# a pinned layer of before: the whole file's digest in place of the file's own
cp "$tmp/one.so" "$clap"
layer=$(find "$store" -name pinned.json | head -1)
own=$(sed -n 's/.*"sha256": *"\([0-9a-f]\{64\}\)".*/\1/p' "$layer" | head -1)
whole=$(sha256sum "$clap" | cut -d' ' -f1)
[ -n "$own" ] && [ "$own" != "$whole" ] && ok "the layer holds the file's elf-load/1 digest, not the whole file's" || bad "the layer's digest is '$own' (whole $whole)"
sed -i "s/$own/$whole/" "$layer"
[ "$(files clap:org.example.fx)" = same ] && ok "a layer of before holds for the very file it was taken of" || bad "a layer of before: $(files clap:org.example.fx)"
cp "$tmp/two.so" "$clap"
[ "$(files clap:org.example.fx)" = changed ] && ok "and for no rebuild of it: changed" || bad "a layer of before and a rebuild: $(files clap:org.example.fx)"
[ "$fail" = 0 ] || exit 1
echo "ok   store-elf: a debug-only rebuild keeps the pin, a layer of before holds for its own file"

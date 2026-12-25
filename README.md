# plugin-db

The plugin database, in layers: one path for a plugin from install to load. It holds the pin of a plugin, the one
address form, which files are a plugin (the LV2 bundle rule included), the store of layers, the one state function,
and the command that asks it: `plugin-db show` and `plugin-db verify`. It depends on libc and libcrypto only, and it
loads no plugin: it reads LV2 manifests as text and hashes files.

## What is declared, and where

Everything a reader compares is declared once in plugin-db's domains under `contract.d/` and derived from there, never
typed twice:

- `contract.d/plugin-db/plugin-db.json`, the domain plugin-db: the words of a pin (optional keys, what counts as changed,
  layout formats; a pin's verdict and pool words are plugin-hostd-protocol's domain pin), the address formats, the
  bundle rule, the layers, the attributes the check reports (files, layout, record), what changes a record and the
  action each change asks for, the states with how each runs, the reasons, the sources, the hosts an isolated verdict
  must be measured under, and the hex length of a digest.
- `contract.d/lv2/lv2.json`, the domain lv2: the LV2 terms, and their mapping to the standard units, meanings and scales.
- `contract.d/format/format.json`, the domain format: the kinds and statuses of a format's terms.
- `contract.d/plugin-feature/plugin-feature.json`, the domain plugin-feature: the plugin features, each from its
  format's term.
- `data/store.schema.json`: the JSON Schema of a layer file, with the store's layout in `x-plugin-db-store`.
- `contract.d/plugin-db/plugin-db.json`: the domain `plugin-db`, kept by hand at its own version: the address formats
  (`PLUGIN_DB_ADDRESS_FORMATS`, `clap` and `lv2`). They are in no other file: the command reads the words at start-up
  through omx-contract's loader (`libomx-contract-domain`, `OMX_CONTRACT_PATH` for a test), and the C that switches on a format
  reads the codes in `<plugin-db/codes.h>`, which `make render-codes` renders from the domain and
  `make check-codes` (part of `make check-tools`) holds to it.

omx-contract renders the words of `pin.json` and `db.json` to `<plugin-db/vocabulary.h>`, and the package
`plugin-db-contract` puts them in its contract directory. `tools/render-db.py` derives
`<plugin-db/tables.h>` from all three: each word's index as an enum, the group each word of a grouped item
falls in (a change's action, an action's record attribute, a state's run, a reason's state), the store's layout and
every key the schema names. The verdict and pool words of a pin are not plugin-db's: they are the domain `pin` of
plugin-hostd-protocol (`PIN_VERDICTS`, `PIN_POOLS`, its package `plugin-hostd-protocol-contract` 0.8.0), which the
renders read from the installed contract directory (`PIN_DOMAIN_DIR` names another) and `pin.h`'s validators take
from `tables.h`. `make test` holds that header to `data/` and that domain; `make check-tools` holds the vocabulary header.

## The one address form

`<format>:<id>`, or `clap@<sha256>:<id>` when several files share one CLAP id. The format is a word of `PLUGIN_DB_ADDRESS_FORMATS` in the domain, `clap` or `lv2`; the id is
the CLAP plugin's id or the LV2 plugin's URI; the sha256 is the `.clap` file's digest (below). An LV2 address carries none: the
bundle rule makes one bundle the plugin. A path is never part of an address, so a session keeps its plugins on another machine: `clap:<path>#<id>` and `urn:clap:<id>`
are not addresses.

## Which files are a plugin

For CLAP, the `.clap` file the plugin's code is loaded from; its path is given when the entry is pinned (plugin-db
cannot read an id out of a binary without loading it). For LV2, the plugin's bundle in the search path (`LV2_PATH`,
else `~/.lv2:/usr/local/lib/lv2:/usr/lib/lv2`): its `manifest.ttl` and every file the manifest names for the plugin
with `lv2:binary` or `rdfs:seeAlso`. A manifest that sets a base, or names a file that is not percent-encoded or climbs
out of the bundle, cannot be pinned. This is plugin-hostd's collection (`lv2.c`, `formats.c`), moved.

**The bundle rule, `newest-version`.** When several bundles of the search path name one LV2 plugin, the candidates
are the bundles whose manifest gives it an `lv2:binary`, or, when none does, the bundles that name it (a MOD GUI, a
preset bundle). Of the candidates, the one whose manifest gives the plugin the highest `lv2:minorVersion`, then the
highest `lv2:microVersion` wins, a version not stated counting as 0; of equal versions, the first in the search path,
its directories in order and the bundles of one directory in byte order of their names. This is lilv's rule, so the
host loads the bundle plugin-db pins; plugin-hostd took the first bundle in path order.

## The digest of a file

A pin holds one digest for every file of the plugin (`phd_pin_fd_digest`, `pin.h`), and a pin holds while every
digest is the same: the pin keeps the plugin's qualification. The digest is of what the plugin IS when it runs, so a
change that only the debugger sees (debug info, the build id, a `.gnu_debuglink` CRC) keeps the pin and the
qualification (owner, 2026-11-28). Two schemes, named as `omx-layout/1` is (`PHD_PIN_FILE_SCHEME_ELF_LOAD`,
`PHD_PIN_FILE_SCHEME_FILE` in `pin.h`); the scheme is the file's,
decided by its first four bytes and never by its name:

- **`elf-load/1`**, a file whose first four bytes are `0x7f 'E' 'L' 'F'` (a `.clap`, an LV2 binary): the SHA-256 of
  the segments the loader maps, and of nothing else. The bytes hashed, in order:
  1. the 11 bytes `elf-load/1\n`;
  2. for each program header of type `PT_LOAD`, in the order of the program header table: its `p_vaddr`, `p_memsz`,
     `p_filesz`, `p_flags` and `p_align`, each as 8 bytes little-endian whatever the file's byte order, then the
     segment's `p_filesz` bytes of the file from `p_offset`, in which two ranges read as zero bytes: the ELF header's
     `e_shoff`, `e_shentsize`, `e_shnum` and `e_shstrndx` (where the section headers are, which the loader never
     reads, and which move when the debug info grows), and the descriptor of every `NT_GNU_BUILD_ID` note (name
     `GNU`, type 3) of a `PT_NOTE` segment (a hash the linker takes over the whole output, the debug info included).

  So the section headers, every section that is not loaded (`.debug_*`, `.symtab`, `.strtab`, `.comment`,
  `.gnu_debuglink` and its CRC) and the build id never change the digest; a byte of code, of data, of the dynamic
  table or of the ELF header otherwise, and a segment's address, size, permissions or alignment, do. A file that says
  ELF and that the reader cannot walk has no digest (-1, so its pin refuses, as for a file that cannot be read): a
  class other than 32 or 64 bits, a byte order other than LSB or MSB, an `e_phentsize` that is not the class's, `e_phnum`
  `PN_XNUM` (0xffff), a program header table, a `PT_LOAD` or a `PT_NOTE` that lies outside the file, a note that
  runs past its segment, or no `PT_LOAD` at all.
- **`file/1`**, every other file (an LV2 `.ttl`, a preset): the SHA-256 of all its bytes.

`phd_pin_fd_scheme` names the scheme of an open file; `phd_pin_fd_digest_file` is the `file/1` digest of ANY file, an
ELF one included. Every digest recorded before the schemes (plugin-db 0.5.3 and earlier, plugin-hostd's pin store and
pin files, the qualification store's `record_file`, a probe output) is a `file/1` digest of the whole file, an ELF
file's too. A reader that holds such a digest for an ELF file compares it with `phd_pin_fd_digest_file` of the
installed file: equal, the file is the one the digest was taken of and its `elf-load/1` digest replaces it (the
store's own migration, never a new measurement); different, or the file is gone, the old digest is kept and named
`file/1`, and it holds for that file and for no other.

## The store

A directory: `$PLUGIN_DB_STORE`, else `/var/lib/plugin-db` for a system service (`--system`), else
`$XDG_STATE_HOME/plugin-db` (`~/.local/state/plugin-db`). It holds `entries/<sha256 of the address>/`, and in each entry
one file per layer, named by its word of `PLUGIN_DB_LAYERS`: `pinned.json`, `judged.json`, `reference.json`,
`warned-override.json` and the others as their writers arrive. Each file is written to a temporary name in its entry and
renamed over its own, so a reader sees the old file or the new one. Each records the pin it was written for (the
`omx-files/1` digest of the files and the layout fingerprint), so a layer written for other bytes is found stale and
never trusted. The entry is the join of its files at read time; no file holds it.

## The state

`pdb_state()` is the one function that answers what a plugin is. It takes the attributes the check found (files:
same, changed, absent, could-not-test; layout: same, changed, not-yet-known), the local record, a shipped record, a
warned override and the facts of here (machine class, host and its hosting epoch, judgement rules, record schema, rate,
quantum, conditions), and answers the record attribute (current, stale, none) with the change that made it stale and
the action it asks for, the state (unqualified, qualified, isolated-only, conditions-unmet, refused, absent), how it
runs (shared, alone, not-loaded), the reason and the source. No reader computes this for itself.

## Use

```
plugin-db pin lv2:http://example.org/amp --layout omx-layout/1:<sha256>
plugin-db pin clap:com.example.synth --file /usr/lib/clap/synth.clap
plugin-db put lv2:http://example.org/amp judged --writer plugin-qualify < record.json
plugin-db show lv2:http://example.org/amp --machine-class rpi5 --host plugin-hostd --host-version 1.4.0 \
    --hosting-epoch 2 --rules rules-7 --record-schema record-3 --rate 48000 --quantum 128
plugin-db query --json lv2:http://example.org/amp --machine-class rpi5 --host plugin-hostd --host-version 1.4.0 \
    --hosting-epoch 2 --rules rules-7 --record-schema record-3 --rate 48000 --quantum 128
plugin-db verify
```

`show` prints the attributes, the change and its action, the state, how it runs, the reason, the source, the verdict
and what it was measured under, and the first thing the check found. `verify` checks every entry as `rpm -V` does: one
line for each entry that is not files same, layout same and record current, and exit 1 when there is one (`-v` prints
every entry). A fact of here that is not given is not known, and no record matches it: could not test is never passed.

`query --json` gives the same answer as one JSON object for scripts and Zynthian, with the record's tier and the figures
at the rate and quantum: the latency measured there, the latency line the record declares (plugin-qualify's judgement
writes it beside the figure of each cell) and whether the figure is within it, over it or unmeasured. A record that
lacks the line or the figure is unmeasured; the reader never guesses one. Over the line is information: the plugin
loads. The bar a person sets for what may load (qualified-only, warn-on-crashes, load-all) is declared in the domain plugin-db
and read from there by plugin-hostd and the surfaces.

The console reads the TypeScript twin in `ts/` (`ts/src/reader.ts`, with its words generated from `data/` into
`ts/src/vocabulary.ts` by `make render-ts`). It is given the entry's layers and what the check found of the files, and
answers as the C reader does. `tests/golden/` holds one fixture for each state of the spec, and the way to it, that
`plugin-db query --json` (`make test-golden`) and the twin (`make test-twin`, node 22.18 or later) must both
answer exactly. No source types a state, run, reason, tier, bar or standing word, or a sentence of `data/`; the
conformance test in `ts/test/` refuses it.

Zynthian and other Python surfaces read the module `plugin_db` in `python/` (the package python3-plugin-db), with its
words generated from `data/` into `python/plugin_db/vocabulary.py` by `make render-py`:

```python
from plugin_db import query, read, why, vocabulary as v

answer = query("lv2:http://example.org/plugins/amp", here)   # asks the command plugin-db
if answer["state"] == v.states.qualified: ...
why(answer, "ca")                                            # the sentence of its reason, in Catalan
```

`query()` runs `plugin-db query --json`, the complete answer for a plugin of this machine. `read(entry, here)` is the
Python twin of the reader, for layers already in hand; the same fixtures hold it to the C reader and to the TypeScript
twin (`make test-py`), and a rule one of them reads differently is red. `text()` and `why()` give the sentence of a
word from the catalog of a language (`/usr/share/plugin-db/catalogs`), else the source sentence in English. The
module has no words of its own: a surface shows the reader's state and reason, never a verdict it computed.

A C program includes `<plugin-db/api.h>` (and `<plugin-db/pin.h>`, which it includes) and links `libplugin-db.a`:

```
cc $(pkg-config --cflags plugin-db) your.c $(pkg-config --libs plugin-db)
```

## Install

Fedora 45 (x86_64, aarch64):

```
sudo dnf install https://www.openmixer.org/rpm/openmixer-release.noarch.rpm
sudo dnf install plugin-db plugin-db-devel
```

Debian trixie (amd64, arm64), also Raspberry Pi OS and Zynthian:

```
curl -fsSLO https://www.openmixer.org/deb/openmixer-release.deb && sudo apt install ./openmixer-release.deb
sudo apt install plugin-db plugin-db-dev
```

## Build and test

```
make
make test
make test-asan
make install PREFIX=/usr/local
```

`make test` needs a C compiler, python3 and libcrypto's headers, and no plugin: the pin's known answers, the tables
derived from `data/`, the state function by table (every state, reason, change and action reached by a fixture), the
address form, the bundle rule and the collection over fixture bundles, the store, `show` and `verify` through the
command, a consumer of an install, and the sabotage arms, each of which breaks one rule and must go red.
`make test-twin` runs the TypeScript twin's tests and the arms that must turn them red; the Python twin's, which need
python3 only, are part of `make test` (`make test-py`).
`make test-asan` runs the C tests and the command under AddressSanitizer and UBSan. `make check-tools` also holds the
rendered vocabulary header to `data/` and validates the package against the contract directory; it needs omx-contract
and omx-contract-devel. After a change to `data/`, `make render-words render-tables` renders both headers again.
`make contract-ratchet` runs omx-contract's `omx-contract-ratchet` over the whole tree: every function a change touches,
internal ones too, states its `PRE:` and `POST:` and checks both, and a C struct that keeps state its invariant.

## Licence

GPL-3.0-or-later. See [COPYING](COPYING).

# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
CC ?= gcc
PKG_CONFIG ?= pkg-config

# the one version: VERSION holds it, and `make version-check` holds the spec's Version and the newest debian/changelog
# entry to it
VERSION := $(strip $(shell cat VERSION))
NAME = plugin-db

PREFIX = /usr/local
BINDIR = $(PREFIX)/bin
INCLUDEDIR = $(PREFIX)/include
LIBDIR = $(PREFIX)/lib
DATADIR = $(PREFIX)/share
MANDIR = $(DATADIR)/man

HEADERS = include/plugin-db/pin.h include/plugin-db/vocabulary.h include/plugin-db/api.h \
          include/plugin-db/tables.h include/plugin-db/constants.h include/plugin-db/codes.h

# the format words are read from the domain plugin-db through omx-contract's loader (libomx-contract-domain-devel)
DOMAIN_CFLAGS = $(shell $(PKG_CONFIG) --cflags omx-contract-domain)
DOMAIN_LIBS = $(shell $(PKG_CONFIG) --libs omx-contract-domain)
# the command and the test harnesses read the domain from the owner's contract.d (OMX_CONTRACT_PATH, omx-contract's
# docs/consumer-move.md step 5); the library entry never reads it
export OMX_CONTRACT_PATH ?= $(CURDIR)/contract.d

CFLAGS ?= -O2 -g
CFLAGS += -Wall -Wextra -std=gnu99 -D_GNU_SOURCE
CRYPTO_CFLAGS = $(shell $(PKG_CONFIG) --cflags libcrypto)
CRYPTO_LIBS = $(shell $(PKG_CONFIG) --libs libcrypto)
# the pin path codec is plugin-hostd-protocol's (phd_pin_path_*, header inline): plugin-hostd-protocol-devel
PROTOCOL_CFLAGS = $(shell $(PKG_CONFIG) --cflags plugin-hostd-protocol)

# libplugin-db.a and the command plugin-db; pin.h stays header-only
BUILD = build
LIB_SRC = src/address.c src/collect.c src/json.c src/manifest.c src/pinpath.c src/state.c src/store.c
LIB_OBJ = $(LIB_SRC:src/%.c=$(BUILD)/%.o)
LIB = $(BUILD)/lib$(NAME).a
BIN = $(BUILD)/$(NAME)
ALL_CFLAGS = -Iinclude -Isrc $(CRYPTO_CFLAGS) $(PROTOCOL_CFLAGS) $(DOMAIN_CFLAGS) $(CFLAGS) -Werror

all: $(LIB) $(BIN)

# position-independent, so a shared object may link the archive too
$(BUILD)/%.o: src/%.c $(HEADERS) $(wildcard src/*.h)
	@mkdir -p $(BUILD)
	$(CC) $(ALL_CFLAGS) -fPIC -c -o $@ $<

$(LIB): $(LIB_OBJ)
	rm -f $@
	$(AR) rcs $@ $(LIB_OBJ)

$(BIN): src/cli.c $(LIB)
	$(CC) $(ALL_CFLAGS) $(LDFLAGS) -o $@ src/cli.c $(LIB) $(CRYPTO_LIBS) $(DOMAIN_LIBS)

install: all
	install -d $(DESTDIR)$(INCLUDEDIR)/$(NAME) $(DESTDIR)$(LIBDIR)/pkgconfig $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1 $(DESTDIR)$(LIBDIR) \
	  $(DESTDIR)$(DATADIR)/$(NAME)
	install -m 644 $(HEADERS) $(DESTDIR)$(INCLUDEDIR)/$(NAME)/
	install -m 644 $(LIB) $(DESTDIR)$(LIBDIR)/
	install -m 755 $(BIN) $(DESTDIR)$(BINDIR)/
	install -m 644 man/$(NAME).1 $(DESTDIR)$(MANDIR)/man1/
	install -m 644 data/store.schema.json $(DESTDIR)$(DATADIR)/$(NAME)/
	sed -e 's,@PREFIX@,$(PREFIX),g' -e 's,@LIBDIR@,$(LIBDIR),g' -e 's,@INCLUDEDIR@,$(INCLUDEDIR),g' \
	  -e 's,@VERSION@,$(VERSION),g' $(NAME).pc.in > $(DESTDIR)$(LIBDIR)/pkgconfig/$(NAME).pc
	chmod 644 $(DESTDIR)$(LIBDIR)/pkgconfig/$(NAME).pc

# the Python twin, the module plugin_db: PYTHONDIR is where this python3 keeps pure modules under PREFIX, and a
# package build names its own (the spec's python3_sitelib, Debian's dist-packages)
PYTHONDIR = $(shell python3 -c 'import sysconfig; print(sysconfig.get_path("purelib", vars={"base": "$(PREFIX)"}))')

install-python:
	install -d $(DESTDIR)$(PYTHONDIR)/plugin_db
	install -m 644 python/plugin_db/*.py $(DESTDIR)$(PYTHONDIR)/plugin_db/

# ---------------------------------------------------------------------------------------------------------------------
# tests: no plugin, no daemon

# no translation unit sees both plugin-hostd-protocol/surface.h and codes.h (tests/tu-split.sh)
test-tu-split:
	CC='$(CC)' CFLAGS='$(PROTOCOL_CFLAGS) $(DOMAIN_CFLAGS) $(CRYPTO_CFLAGS)' sh tests/tu-split.sh

test: test-tu-split test-constants-alone test-pin test-pin-elf test-pin-read test-pin-old-items check-tables check-ts test-py test-state test-collect test-store test-golden test-install test-owner-manifest test-fuzz-record-lines test-sabotage test-db-sabotage version-check test-version-check check-control

tests/pin_test: tests/pin_test.c $(HEADERS)
	$(CC) -Iinclude $(CRYPTO_CFLAGS) $(CFLAGS) -Werror -o $@ tests/pin_test.c $(CRYPTO_LIBS)

# the verdict and pool words of a pin are plugin-hostd-protocol's (its domain pin); the validators and the twins read them there
# (tests/pin_read_test.py; PIN_DOMAIN_DIR names a contract directory holding pin/pin.json, the installed one by default)
.PHONY: test-pin-read
test-pin-read:
	PIN_DOMAIN_DIR='$(PIN_DOMAIN_DIR)' CC='$(CC)' python3 tests/pin_read_test.py

# plugin-db holds none of the four pin items that are plugin-hostd-protocol's (its domain pin), in data/, the vocabulary or any file (tests/pin_old_items_test.py)
.PHONY: test-pin-old-items
test-pin-old-items:
	python3 tests/pin_old_items_test.py

test-pin: tests/pin_test
	./tests/pin_test

# the digest of a file on files built here (README, "The digest of a file"): a debug-only rebuild keeps the pin and
# moves the file/1 digest, a code change moves the pin, and pin.h agrees with tests/elf_load_oracle.py, the README's
tests/pin_digest: tests/pin_digest.c $(HEADERS)
	$(CC) -Iinclude $(CRYPTO_CFLAGS) $(CFLAGS) -Werror -o $@ tests/pin_digest.c $(CRYPTO_LIBS)

.PHONY: test-pin-elf
test-pin-elf: tests/pin_digest
	CC='$(CC)' sh tests/pin-elf.sh ./tests/pin_digest
	@# a consumer that compiles under strict ISO C (plugin-qualification-db's reader) includes pin.h with no feature macro
	printf '#include <plugin-db/pin.h>\nint main(void) { char h[65]; return phd_pin_fd_digest(0, h); }\n' | \
	  $(CC) -std=c11 -Wall -Wextra -Werror -Iinclude $(CRYPTO_CFLAGS) -fsyntax-only -x c - && echo "PASS pin-elf: pin.h builds under -std=c11 with no feature macro"

# tables.h is what tools/render-db.py derives from data/ (python3 only: part of make test)
check-tables:
	python3 tools/render-db.py --check data include/plugin-db/tables.h

render-tables:
	python3 tools/render-db.py data include/plugin-db/tables.h

$(BUILD)/%_test: tests/%_test.c $(LIB)
	$(CC) $(ALL_CFLAGS) $(LDFLAGS) -o $@ $< $(LIB) $(CRYPTO_LIBS) $(DOMAIN_LIBS)

# the state function by table: every state, reason, change, action, run and source of the domain plugin-db reached
test-state: $(BUILD)/state_test $(BUILD)/state_door_test
	$(BUILD)/state_test
	$(BUILD)/state_door_test

# the address form, the bundle rule and the file collection, over fixture bundles
test-collect: $(BUILD)/collect_test
	$(BUILD)/collect_test

# the store, show and verify through the command
test-store: $(BIN)
	PDB=$(BIN) sh tests/store.sh
	PDB=$(BIN) CC='$(CC)' sh tests/store-elf.sh

# the reader's answer through the command: `plugin-db query --json` over a store built for each of tests/golden/*.json,
# which ts/test/golden.test.ts holds the TypeScript twin to as well
test-golden: $(BIN)
	python3 tests/golden.py $(BIN) tests/golden

# ts/src/vocabulary.ts is what tools/render-ts.py derives from data/ (python3 only: part of make test)
check-ts:
	python3 tools/render-ts.py --check data ts/src/vocabulary.ts

render-ts:
	python3 tools/render-ts.py data ts/src/vocabulary.ts

# the TypeScript twin of the reader (node >= 22.18, no ceiling; no package is installed): its tests over the golden fixtures,
# the vocabulary and the conformance check, then the arms that must turn them red. CI runs it in its own job.
test-twin: $(BIN) check-ts
	cd ts && node --test "test/*.test.ts"
	sh tests/twin-sabotage.sh

# python/plugin_db/vocabulary.py is what tools/render-py.py derives from data/
check-py:
	python3 tools/render-py.py --check data python/plugin_db/vocabulary.py

render-py:
	python3 tools/render-py.py data python/plugin_db/vocabulary.py

# the Python twin of the reader (python3 only, no package is installed: part of make test): its tests over the golden
# fixtures, the sentences and the conformance check, then the arms that must turn them red
test-py: check-py
	PYTHONPATH=python python3 -W error -m unittest discover -s python/tests
	sh tests/py-sabotage.sh

# every rule of the state function, the bundle rule, the collection and the store has an arm that must go red
test-db-sabotage:
	sh tests/db-sabotage.sh

# the library, the command and their tests under AddressSanitizer and UBSan, in a build directory of their own
test-asan:
	$(MAKE) --no-print-directory BUILD=build/asan CFLAGS="-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer \
	  -fno-sanitize-recover=all" LDFLAGS="-fsanitize=address,undefined" test-state test-collect test-store test-golden

# the constants header alone, with an OpenSSL header that fails put before the system's: a consumer that needs a digest's
# hex length and no digest builds without OpenSSL; and that length is SHA-256's, under the name pin.h gives it too
test-constants-alone:
	@mkdir -p $(BUILD)
	$(CC) -Iinclude -Itests/no-openssl $(CFLAGS) -Werror -o $(BUILD)/constants_alone tests/constants_alone.c
	$(BUILD)/constants_alone
	$(CC) -Iinclude $(CRYPTO_CFLAGS) $(CFLAGS) -Werror -fsyntax-only tests/sha256_hex_len.c
	@echo "ok   the constants header alone gives a digest's hex length, with no OpenSSL; it is SHA-256's, as pin.h names it"

# a consumer compiled and linked with what pkg-config plugin-db says of a scratch install, and nothing else
# a dependency between this source's packages has one shape in both formats, self-tested
check-control:
	sh tests/no-backcompat.sh
	sh tests/dep-shape.sh --self-test

# no hand-kept version floor (ops wave 2026-11-24): the spec and debian/control name each dependency with no version,
# and Open-Mixer/.github's deps-render (CI runs it as that action) refuses a ceiling in them; locally name a checkout
# of it, make deps-check DOTGITHUB=<dir>
DOTGITHUB ?=
.PHONY: deps-check
deps-check:
	@test -n "$(DOTGITHUB)" || { echo "$@: name a checkout of Open-Mixer/.github: make $@ DOTGITHUB=<dir>" >&2; exit 2; }
	$(DOTGITHUB)/.github/actions/deps-render/render.sh --check .

test-install:
	sh tests/install-check.sh

# plugin-db owns its domains: install-contract writes its owner manifest (#84)
.PHONY: test-owner-manifest
test-owner-manifest:
	sh tests/owner-manifest.sh

# every rule and every byte of the format has an arm that must go red
test-sabotage:
	sh tests/sabotage.sh

# VERSION, the spec's Version and the newest debian/changelog entry say the same (the shared release workflows require it)
version-check:
	@spec=$$(sed -n 's/^Version:[[:space:]]*//p' packaging/$(NAME).spec | head -1); \
	deb=$$(sed -n '1s/^[^ ]* (\([^)]*\)).*/\1/p' debian/changelog); deb=$${deb%%[~+]git*}; \
	test "$$spec" = "$(VERSION)" && test "$$deb" = "$(VERSION)" || \
	  { echo "version-check: VERSION $(VERSION), spec $$spec, debian/changelog $$deb" >&2; exit 1; }; \
	echo "ok   version $(VERSION) in VERSION, the spec and debian/changelog"

# version-check in the trees a DEB build sees: a +git or ~git snapshot entry is green, another version red (#89)
.PHONY: test-version-check
test-version-check:
	sh tests/version-check.sh

# The contract ratchet (omx-contract's omx-contract-ratchet, installed with omx-contract; never a copy here): every function
# a change touches, internal ones too, states PRE: and POST: (or doxygen's @pre and @post) in its doc comment and checks
# both, and a C struct that keeps state between calls says its invariant and checks it. Judged against the merge base with
# origin/devel (CONTRACT_BASE=<ref> names another), so only touched code is held to it. CI runs it on every pull request.
OMX_CONTRACT_RATCHET ?= omx-contract-ratchet
.PHONY: contract-ratchet
contract-ratchet:
	$(OMX_CONTRACT_RATCHET) --self-test
	$(OMX_CONTRACT_RATCHET) .

# ---------------------------------------------------------------------------------------------------------------------
# The checks that need tools a package build does not: run by CI (.github/workflows/ci.yml, job words).
#   check-rendered      vocabulary.h and constants.h are what omx-contract renders from the domain plugin-db
#   test-rendered-sabotage  check-rendered fails on a header changed by hand and on the domain changed and not rendered again
#   check-contract-dir  the installed domains validate with the installed contract directory, and catalogs/ against them
#   check-ci-matrix     no CI matrix names bookworm: we build Debian trixie only, self-tested
OMX_CONTRACT ?= omx-contract
CONTRACTDIR = $(or $(shell $(PKG_CONFIG) --variable=contractdir omx-contract 2>/dev/null),$(DATADIR)/omx-contract/contract.d)
# the contract directory holding plugin-hostd-protocol's domain pin (pin/pin.json), the words of a pin's verdict and pool
PIN_DOMAIN_DIR ?= $(CONTRACTDIR)
export PIN_DOMAIN_DIR
INSTALL_CONTRACT_DIR = $(firstword $(wildcard $(shell $(PKG_CONFIG) --variable=datadir omx-contract 2>/dev/null)/install-contract-dir.sh) $(wildcard $(OMX_CONTRACT_DIR)/tools/install-contract-dir.sh))

check-tools: check-rendered check-codes test-rendered-sabotage check-contract-dir test-domain check-ci-matrix test-lv2-domain test-lv2-coverage test-plugin-feature test-db-domain test-old-home

# the LV2 terms and the F1 mapping are plugin-db's domains lv2 and format (tests/lv2_domain_test.py): golden, the installed
# omx-contract's standard words, and the sabotage arms; OMX_STANDARD_DIR names another contract directory
.PHONY: test-lv2-domain
test-lv2-domain:
	python3 tests/lv2_domain_test.py

# every installed LV2 term is mapped by the domain lv2, with its status, and nothing more (tools/lv2_inventory.py coverage
# against inventory/lv2.json, tests/lv2_coverage_test.py); inventory-check reads the installed LV2 again (serdi, the lv2
# bundles) and holds inventory/lv2.json to it
.PHONY: test-lv2-coverage inventory-check
test-lv2-coverage:
	python3 tests/lv2_coverage_test.py
inventory-check:
	python3 tools/lv2_inventory.py --check

# the plugin features are plugin-db's domain plugin-feature (tests/plugin_feature_test.py): it names no CLAP domain, the CLAP
# level being outer to plugin-db
.PHONY: test-plugin-feature
test-plugin-feature:
	python3 tests/plugin_feature_test.py

# the domains are the one source of what moved into them: no test or tool reads omx-contract's old homes of the moved
# items (tests/old_home_test.py, against a standard holding a poisoned copy of each)
.PHONY: test-old-home
test-old-home:
	python3 tests/old_home_test.py

# plugin-db's words and numbers are its domain plugin-db, which every render reads (tests/db_domain_test.py, tools/dbwords.py)
.PHONY: test-db-domain
test-db-domain:
	python3 tests/db_domain_test.py

check-ci-matrix:
	sh tests/ci-matrix-follows-set.sh --self-test

# plugin-db's domains, each as omx-contract's script installs a domain at <contractdir>/<domain>/, and the owner
# manifest that names them, <contractdir>/plugin-db/MANIFEST.json (#84: a domain requiring plugin-db reads the package
# as installed); data/store.schema.json is a JSON Schema of the store, not a file of omx-contract's: it is
# installed to $(DATADIR)/plugin-db/, never into the contract directory
CONTRACT_DOMAINS = plugin-db format lv2 plugin-feature
install-contract:
	@test -n "$(INSTALL_CONTRACT_DIR)" || { echo "install-contract: no install-contract-dir.sh: install omx-contract-devel (its --domain mode names the installing package), or set OMX_CONTRACT_DIR to a checkout" >&2; exit 1; }
	for d in $(CONTRACT_DOMAINS); do sh $(INSTALL_CONTRACT_DIR) --domain contract.d/$$d $(DESTDIR)$(CONTRACTDIR) $(NAME) || exit 1; done
	sh $(INSTALL_CONTRACT_DIR) --owner $(NAME) $(VERSION) $(DESTDIR)$(CONTRACTDIR) $(CONTRACT_DOMAINS)
	install -d $(DESTDIR)$(DATADIR)/$(NAME)/catalogs
	install -m 644 catalogs/*.json $(DESTDIR)$(DATADIR)/$(NAME)/catalogs/

check-contract-dir:
	@command -v $(OMX_CONTRACT) >/dev/null || { echo "$@: no $(OMX_CONTRACT) command: install omx-contract" >&2; exit 1; }
	@set -e; tmp=$$(mktemp -d); trap 'rm -rf $$tmp' EXIT; \
	$(MAKE) --no-print-directory install-contract DESTDIR=$$tmp >/dev/null; \
	OMX_CONTRACT_PATH=$$tmp$(CONTRACTDIR)$(if $(OMX_CONTRACT_PATH),:$(OMX_CONTRACT_PATH)):$(CONTRACTDIR) $(OMX_CONTRACT) validate --installed --catalogs catalogs

test-rendered-sabotage:
	sh tests/rendered-sabotage.sh

# our domains with the ones they require (info.x-requires: format takes the words of omx-contract's term), staged as one
# contract directory: what omx-contract reads for the checks and renders below
CONTRACT_READ = $(BUILD)/contract-read
.PHONY: contract-read
contract-read:
	python3 tools/contract-read.py contract.d $(CONTRACTDIR) $(CONTRACT_READ)

# contract.d/plugin-db/plugin-db.json is the domain, kept by hand: it is in the one formatting and validates, and
# include/plugin-db/codes.h is what omx-contract renders from it (its x-c-codes items only)
check-codes render-codes: contract-read
	@command -v $(firstword $(OMX_CONTRACT)) >/dev/null || { echo "$@: no omx-contract command: install omx-contract" >&2; exit 1; }
	python3 tools/one-source.py data contract.d
	$(OMX_CONTRACT) fmt --check --contract-dir $(CONTRACT_READ)
	$(OMX_CONTRACT) validate --contract-dir $(CONTRACT_READ)
	$(OMX_CONTRACT) render --target c --package plugin-db --contract-dir $(CONTRACT_READ) --out include $(if $(filter check-codes,$@),--check)

# the domain installed, opened by the loader (omx-domain), the codes header, the start-up read and its refusals
test-domain: $(BIN) $(BUILD)/formats_test
	INSTALL_CONTRACT_DIR='$(INSTALL_CONTRACT_DIR)' MAKE='$(MAKE)' OMX_CONTRACT='$(OMX_CONTRACT)' PDB='$(BIN)' \
	  FORMATS_TEST='$(BUILD)/formats_test' sh tests/domain-formats.sh

# the domain plugin-db's items that carry an x-file render as the words and numbers they declare (omx-contract's
# docs/render.md, render --with-domain, 3.21.0): from the contract directory alone, so each item's provenance is its
# domain document, contract.d/plugin-db/plugin-db.json, as it is in plugin-hostd-protocol's copy of the header
render-words check-rendered: contract-read
	@command -v $(firstword $(OMX_CONTRACT)) >/dev/null || { echo "$@: no $(OMX_CONTRACT) command: install omx-contract" >&2; exit 1; }
	$(OMX_CONTRACT) render --target c --package $(NAME) --contract-dir $(CONTRACT_READ) --with-domain contract.d/plugin-db --out include \
	  $(if $(filter check-rendered,$@),--check)

# ---------------------------------------------------------------------------------------------------------------------
# fuzz (fuzz/README.md): one libFuzzer harness per input surface of pin.h (the text of a pin, the bytes of a layout, the
# digest), built with clang, AddressSanitizer and UndefinedBehaviorSanitizer into build/fuzz. `make test` runs only
# test-fuzz-record-lines, which needs no compiler; ci.yml runs fuzz-corpus-check and fuzz-records on a pull request's head,
# fuzz.yml all of it at a tag.
#   make fuzz                   build every harness
#   make fuzz-run FUZZ_TIME=60  fuzz each for the budget; red on any crash, the input left in fuzz/findings/
#   make fuzz-sabotage          each patch of fuzz/sabotage/ must make its harness abort on a seed, in the property its
#                               header names
#   make fuzz-records           each check's mutant: and input: record, alone, must make that check abort on that seed;
#                               red on a check with no record and no not-a-property line
#   make test-fuzz-record-lines each record's old text is still once on the line it names
#   make fuzz-coverage          line coverage of the header over each seed corpus, red below fuzz/coverage-floor.txt
#                               or on a property check no seed reaches
#   make fuzz-corpus            write fuzz/corpus/ again; fuzz-corpus-check is red when it is not what that writes
FUZZ_CC        ?= clang
FUZZ_TIME      ?= 60
FUZZ_BUILD     := build/fuzz
FUZZ_HARNESSES := pin layout digest
FUZZ_SAN       := -fsanitize=address,undefined -fno-sanitize-recover=all
FUZZ_CFLAGS    := -O1 -g -std=gnu99 -D_GNU_SOURCE -Wall -Wextra -fno-omit-frame-pointer -Iinclude -Ifuzz
FUZZ_DEPS      := fuzz/fuzz.h fuzz/spec.h $(HEADERS)

$(FUZZ_BUILD)/fuzz_%: fuzz/fuzz_%.c $(FUZZ_DEPS)
	@mkdir -p $(@D)
	$(FUZZ_CC) $(FUZZ_CFLAGS) $(CRYPTO_CFLAGS) $(FUZZ_SAN) -fsanitize=fuzzer $< -o $@ $(CRYPTO_LIBS)

fuzz: $(FUZZ_HARNESSES:%=$(FUZZ_BUILD)/fuzz_%)

fuzz-run: fuzz
	FUZZ_BUILD=$(FUZZ_BUILD) FUZZ_TIME=$(FUZZ_TIME) fuzz/run.sh $(FUZZ_HARNESSES)

fuzz-sabotage:
	FUZZ_BUILD=$(FUZZ_BUILD) MAKE="$(MAKE)" fuzz/sabotage.sh

# every record and sabotage patch names a line of include/ that still holds its text (fuzz/record-lines.sh)
.PHONY: test-fuzz-record-lines
test-fuzz-record-lines:
	sh fuzz/record-lines.sh

# each record built plain and native with fuzz/standalone.c for its driver, no sanitizer, as the OSS Verify coverage
# build is
fuzz-records:
	FUZZ_BUILD=$(FUZZ_BUILD) FUZZ_CC=$(FUZZ_CC) fuzz/records.sh $(FUZZ_HARNESSES)

# the same harnesses without sanitizers, instrumented for llvm-cov, each run once over its seed corpus (-runs=0 runs the
# corpus and nothing else); the llvm-cov and llvm-profdata of FUZZ_CC's own LLVM
FUZZ_COV_BUILD := $(FUZZ_BUILD)/cov
FUZZ_COV_FLAGS := -O0 -g -std=gnu99 -D_GNU_SOURCE -Iinclude -Ifuzz -fprofile-instr-generate -fcoverage-mapping
LLVM_COV       ?= llvm-cov
LLVM_PROFDATA  ?= llvm-profdata

$(FUZZ_COV_BUILD)/fuzz_%: fuzz/fuzz_%.c $(FUZZ_DEPS)
	@mkdir -p $(@D)
	$(FUZZ_CC) $(FUZZ_COV_FLAGS) $(CRYPTO_CFLAGS) -fsanitize=fuzzer $< -o $@ $(CRYPTO_LIBS)

fuzz-coverage: $(FUZZ_HARNESSES:%=$(FUZZ_COV_BUILD)/fuzz_%)
	@set -e; for h in $(FUZZ_HARNESSES); do \
	  rm -f $(FUZZ_COV_BUILD)/$$h.profraw; \
	  LLVM_PROFILE_FILE=$(FUZZ_COV_BUILD)/$$h.profraw $(FUZZ_COV_BUILD)/fuzz_$$h -runs=0 fuzz/corpus/$$h/ \
	      >$(FUZZ_COV_BUILD)/$$h.log 2>&1 || \
	    { cat $(FUZZ_COV_BUILD)/$$h.log; echo "fuzz-coverage: fuzz_$$h failed on its own corpus"; exit 1; }; \
	  $(LLVM_PROFDATA) merge -sparse $(FUZZ_COV_BUILD)/$$h.profraw -o $(FUZZ_COV_BUILD)/$$h.profdata; \
	done
	@LLVM_COV=$(LLVM_COV) fuzz/coverage.sh $(FUZZ_COV_BUILD) $(FUZZ_HARNESSES)

# the seed corpus is written by fuzz/gen-corpus.c, never taken from a capture, and committed
FUZZ_GEN := build/fuzz-gen-corpus
$(FUZZ_GEN): fuzz/gen-corpus.c
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) -o $@ $<

fuzz-corpus: $(FUZZ_GEN)
	rm -rf fuzz/corpus
	$(FUZZ_GEN) fuzz/corpus

fuzz-corpus-check: $(FUZZ_GEN)
	@rm -rf build/fuzz-corpus-check
	@$(FUZZ_GEN) build/fuzz-corpus-check
	@diff -r build/fuzz-corpus-check fuzz/corpus && echo "fuzz/corpus is what fuzz-corpus writes"

clean:
	rm -rf build tests/pin_test

.PHONY: all install test test-pin check-tables render-tables test-state test-collect test-store test-db-sabotage test-asan test-golden check-ts render-ts test-twin check-py render-py test-py install-python \
        test-install test-sabotage version-check check-tools check-ci-matrix install-contract check-contract-dir \
        test-rendered-sabotage test-domain test-tu-split check-codes render-codes render-words check-rendered fuzz fuzz-run fuzz-sabotage fuzz-records fuzz-coverage fuzz-corpus fuzz-corpus-check clean

# The published reference: Open-Mixer/.github's docs-publish.yml runs this with DOCS_OUT, an empty absolute directory,
# then renders the Markdown and the man page and, at a release tag, publishes the tree under
# https://www.openmixer.org/reference/plugin-db/<version>/. Only what the tree generates or keeps: the C API reference
# doxygen renders from the installed headers with the Doxyfile the documentation gate reads (api/), the man page,
# README and COPYING. The gate itself (doc-gate, against the pull request's base) runs in public-sources.yml.
.PHONY: docs-site
docs-site:
	@case "$(DOCS_OUT)" in /*) ;; *) echo "docs-site: FAIL - DOCS_OUT '$(DOCS_OUT)' is not an absolute directory: name the directory the reference is written to" >&2; exit 1;; esac
	rm -rf $(BUILD)/doxygen && mkdir -p $(BUILD)/doxygen
	doxygen Doxyfile
	@test -f $(BUILD)/doxygen/html/index.html || { echo "docs-site: FAIL - doxygen wrote no $(BUILD)/doxygen/html/index.html" >&2; exit 1; }
	mkdir -p $(DOCS_OUT)/api $(DOCS_OUT)/man
	cp -a $(BUILD)/doxygen/html/. $(DOCS_OUT)/api/
	cp README.md COPYING $(DOCS_OUT)/
	cp man/plugin-db.1 $(DOCS_OUT)/man/
# the contract directory install-contract writes under (tests/owner-manifest.sh)
.PHONY: print-contractdir
print-contractdir:
	@echo $(CONTRACTDIR)

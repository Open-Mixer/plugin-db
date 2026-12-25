Name: plugin-db
Version: 0.7.0
Release: %{?omx_build}%{!?omx_build:1}%{?dist}
License: GPL-3.0-or-later
Summary: The plugin database: the pin, the address form, the store and the state
URL: https://github.com/Open-Mixer/plugin-db

Source0: %{url}/archive/v%{version}/%{name}-%{version}.tar.gz

BuildRequires: gcc
BuildRequires: make
BuildRequires: pkgconfig
BuildRequires: python3
BuildRequires: python3-devel
BuildRequires: pkgconfig(libcrypto)
BuildRequires: plugin-hostd-protocol-devel
# the verdict and pool words of a pin are the domain pin of plugin-hostd-protocol (its contract package), which the renders of the tables and the twins read
BuildRequires: plugin-hostd-protocol-contract
# install-contract installs the domains with omx-contract's script
BuildRequires: omx-contract-devel
# the format words are read from the domain plugin-db through libomx-contract-domain (omx-contract/domain.h)
BuildRequires: libomx-contract-domain-devel
# make test reads the catalogs through omx-contract's reader, imported as omx_contract.catalog
BuildRequires: python3-omx-contract

# libomx-contract-domain comes from the soname rpm finds in the command; the command reads the domain plugin-db at start-up and refuses by name without it
Requires: plugin-db-contract = %{version}-%{release}

%description
plugin-db is the plugin database, in layers: the pin of a plugin, the one
address form, which files are a plugin (the LV2 bundle rule included), the
store of layers and the one state function. The command plugin-db pins an
entry from its files, shows one entry's attributes, state and reason, and
verifies every entry as rpm -V does. It loads no plugin.
Its documentation is on openmixer.org.

%package devel
Summary: The plugin database: headers, a static library and its pkg-config file
Requires: pkgconfig(libcrypto)
# api.h includes omx-contract/domain.h, and libplugin-db.a opens the domain plugin-db
Requires: libomx-contract-domain-devel
Requires: plugin-db-contract = %{version}-%{release}

%description devel
<plugin-db/pin.h>, header-only, on libc and libcrypto; <plugin-db/api.h> and
libplugin-db.a, the address form, the file collection, the store and the state
function; the headers of the words and tables rendered from data/, with the
pkg-config file plugin-db.
Its documentation is on openmixer.org.

%package -n plugin-db-contract
Summary: The words of the plugin database in omx-contract's contract directory
Requires: omx-contract
BuildArch: noarch

%description -n plugin-db-contract
The domains of plugin-db in omx-contract's contract directory: plugin-db (the
words of a pin, the address formats, the bundle rule, the layers, the
attributes, the record changes and their actions, the states and the
reasons), lv2 (the LV2 terms and their mapping to the standard words), format
(the kinds and statuses of a format's terms) and plugin-feature (the plugin
features), under share/omx-contract/contract.d/.
Its documentation is on openmixer.org.

%package -n python3-plugin-db
Summary: The plugin database's reader for Python
BuildArch: noarch
Requires: python3
# query() asks the command; the catalogs of the sentences come with the contract package
Requires: plugin-db = %{version}-%{release}
Requires: plugin-db-contract = %{version}-%{release}
# the catalog reader of text(), imported as omx_contract.catalog (a catalog entry with its provenance, a stale one skipped)
Requires: python3-omx-contract

%description -n python3-plugin-db
The Python module plugin_db: query() gives the answer of plugin-db query --json
for a plugin of the store, read() is the Python twin of the reader for layers
in hand, and text() gives the sentence of a word from the catalog of a
language. Its words are generated from data/, and the fixtures of the C reader
and of the TypeScript twin hold it to the same answers.
Its documentation is on openmixer.org.

%prep
%autosetup -p1

%build
%make_build CFLAGS="%{optflags}"

%install
%make_install PREFIX=%{_prefix} BINDIR=%{_bindir} INCLUDEDIR=%{_includedir} LIBDIR=%{_libdir} DATADIR=%{_datadir} MANDIR=%{_mandir}
%make_build install-contract DESTDIR=%{buildroot} PREFIX=%{_prefix}
%make_build install-python DESTDIR=%{buildroot} PYTHONDIR=%{python3_sitelib}

%check
make test

%files
%license COPYING
%doc README.md
%{_bindir}/plugin-db
%{_mandir}/man1/plugin-db.1*
%dir %{_datadir}/plugin-db
%{_datadir}/plugin-db/store.schema.json

%files devel
%license COPYING
%doc README.md
%dir %{_includedir}/plugin-db
%{_includedir}/plugin-db/pin.h
%{_includedir}/plugin-db/api.h
%{_includedir}/plugin-db/vocabulary.h
%{_includedir}/plugin-db/codes.h
%{_includedir}/plugin-db/constants.h
%{_includedir}/plugin-db/tables.h
%{_libdir}/libplugin-db.a
%{_libdir}/pkgconfig/plugin-db.pc

%files -n plugin-db-contract
%license COPYING
%{omx_contract_dir}/plugin-db/
%{omx_contract_dir}/format/
%{omx_contract_dir}/lv2/
%{omx_contract_dir}/plugin-feature/
%dir %{_datadir}/plugin-db/catalogs

%files -n python3-plugin-db
%license COPYING
%{python3_sitelib}/plugin_db/

# BEGIN langpacks: generated by langpacks.py, do not edit
%package langpack-ca
Summary: The ca catalog of plugin-db's codes
BuildArch: noarch
Requires: plugin-db-contract = %{version}-%{release}
Supplements: (plugin-db-contract and langpacks-ca)

%description langpack-ca
The sentences of plugin-db's codes in the language ca, read by every surface
that shows them on a host in that locale; without it a surface shows the
English source sentence.

%files langpack-ca
%{_datadir}/plugin-db/catalogs/ca.json

%package langpack-es
Summary: The es catalog of plugin-db's codes
BuildArch: noarch
Requires: plugin-db-contract = %{version}-%{release}
Supplements: (plugin-db-contract and langpacks-es)

%description langpack-es
The sentences of plugin-db's codes in the language es, read by every surface
that shows them on a host in that locale; without it a surface shows the
English source sentence.

%files langpack-es
%{_datadir}/plugin-db/catalogs/es.json

%package langpack-fr
Summary: The fr catalog of plugin-db's codes
BuildArch: noarch
Requires: plugin-db-contract = %{version}-%{release}
Supplements: (plugin-db-contract and langpacks-fr)

%description langpack-fr
The sentences of plugin-db's codes in the language fr, read by every surface
that shows them on a host in that locale; without it a surface shows the
English source sentence.

%files langpack-fr
%{_datadir}/plugin-db/catalogs/fr.json

%package langpack-de
Summary: The de catalog of plugin-db's codes
BuildArch: noarch
Requires: plugin-db-contract = %{version}-%{release}
Supplements: (plugin-db-contract and langpacks-de)

%description langpack-de
The sentences of plugin-db's codes in the language de, read by every surface
that shows them on a host in that locale; without it a surface shows the
English source sentence.

%files langpack-de
%{_datadir}/plugin-db/catalogs/de.json

%package langpack-it
Summary: The it catalog of plugin-db's codes
BuildArch: noarch
Requires: plugin-db-contract = %{version}-%{release}
Supplements: (plugin-db-contract and langpacks-it)

%description langpack-it
The sentences of plugin-db's codes in the language it, read by every surface
that shows them on a host in that locale; without it a surface shows the
English source sentence.

%files langpack-it
%{_datadir}/plugin-db/catalogs/it.json

%package langpack-pt
Summary: The pt catalog of plugin-db's codes
BuildArch: noarch
Requires: plugin-db-contract = %{version}-%{release}
Supplements: (plugin-db-contract and langpacks-pt)

%description langpack-pt
The sentences of plugin-db's codes in the language pt, read by every surface
that shows them on a host in that locale; without it a surface shows the
English source sentence.

%files langpack-pt
%{_datadir}/plugin-db/catalogs/pt.json
# END langpacks

%changelog
* Tue Dec 22 2026 Pau Aliagas <linuxnow@gmail.com> - 0.7.0-1
- omx-contract 0.32.0: the domain format's term kinds and statuses each name
  the word of omx-contract's domain term they are, and the domain requires
  term.
- A contract ratchet gate: every function a change touches states its PRE
  and POST and checks both.

* Tue Dec 22 2026 Pau Aliagas <linuxnow@gmail.com> - 0.6.2-1
- The resource kinds and units are read from plugin-hostd-protocol's domain
  resource, where they live now.

* Sat Dec 19 2026 Pau Aliagas <linuxnow@gmail.com> - 0.6.1-1
- The word goldens follow the renames, and the trixie test builds against
  the served protocol debs; 0.6.0 was tagged before these fixes.

* Mon Dec 14 2026 Pau Aliagas <linuxnow@gmail.com> - 0.6.0-1
- The naming standard: plugin-db's headers say only what they hold,
  <plugin-db/api.h> (was db.h), codes.h, constants.h, tables.h and vocabulary.h
  beside pin.h, each guarded by its path, and the domain loader is
  libomx-contract-domain: an incompatible change, every consumer changes its
  include lines.

* Sun Nov 29 2026 Pau Aliagas <linuxnow@gmail.com> - 0.5.4-1
- plugin-feature: the role groups cite the owner ruling, not a private issue
- docs: the packages are built for Fedora 45 (x86_64, aarch64) and Debian
  trixie (amd64, arm64)
- ci: the add-openmixer steps read the wave's devel channel and its base
- contract: plugin-feature.json in omx-contract's one formatting
- ci: Debian trixie only, never bookworm
- README: a file's digest is of the segments the loader maps, so a debug-
  only change keeps the pin
- pin.h: the digest of an ELF file is of its loaded segments, so a debug-
  only rebuild keeps the pin
- README: the two schemes are named in pin.h, as omx-layout/1 is
- store: a pinned layer of before holds for the very file it was taken of
- pin.h: the digest reads with lseek and read, so a consumer under strict
  ISO C includes it

* Fri Nov 27 2026 Pau Aliagas <linuxnow@gmail.com> - 0.5.3-1
- The domain plugin-feature (0.2.0) names the role group each CLAP plugin
  feature and LV2 plugin class files under, PLUGIN_FEATURE_ROLES, as each
  word's x-group: the table a console groups its plugin picker by, read from
  the installed domain (#103).

* Thu Nov 26 2026 Pau Aliagas <linuxnow@gmail.com> - 0.5.2-1
- The RPMs are built for Fedora aarch64 as well as x86_64: the release
  matrix is Open-Mixer/.github's shared releases and architectures, with no
  list of this repository's own.
- Published by the devel release of the full matrix, with every change
  merged to devel since 0.5.1.

* Mon Nov 23 2026 Pau Aliagas <linuxnow@gmail.com> - 0.5.1-1
- The domain lv2 reads units:coef as the standard unit coef, not "x", which
  omx-contract 3.22.0 (V23d) no longer has (#72).

* Sun Nov 22 2026 Pau Aliagas <linuxnow@gmail.com> - 0.5.0-1
- The sorting pass: plugin-db's words live in its own domains. V12: the pin
  verdict and pool words are read from plugin-hostd-protocol's domain pin
  (#57, #58). V11, V13 (#60): the 18 PLUGIN_DB_* items move into the domain
  plugin-db; data/db.json, pin.json and constants.json are removed, every
  render is rebuilt from the domain byte for byte, and the contract package
  plugin-db is gone (the domains are installed). V24 (#61): the plugin
  features are the domain plugin-feature, naming no CLAP domain. V27a, F1, O1
  (#62, #63, #64): the LV2 terms are the domain lv2 and the words of format
  terms the domain format, folded from omx-formats; F1 maps LV2 units,
  designations, port properties and resource kinds to the standard words;
  the LV2 inventory and its coverage check come with the terms. Floors:
  omx-contract >= 3.21.0, plugin-hostd-protocol-contract >= 0.8.0.

* Thu Nov 19 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.7-1
- Everything merged since 0.4.6: the store schema $id moves to
  https://openmixer.org/schema/plugin-db/store.schema.json (#41); the address
  formats are published as the plugin-db domain, read through libomx-domain
  (#47). Built against omx-contract >= 3.20.0 (was 3.19.1), libomx-domain
  >= 3.20.0 (new) and plugin-hostd-protocol >= 0.5.8 (unchanged). The floors
  are declared once, in packaging/deps.txt, and the spec and debian/control are
  rendered from it; no dependency carries a ceiling.

* Thu Nov 19 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.6-1
- Built against omx-contract >= 3.19.1 (was 3.19.0); plugin-hostd-protocol
  stays at >= 0.5.8. The floors are declared once, in packaging/deps.txt, and
  the spec and debian/control are rendered from it and refused when they
  differ; no dependency carries a ceiling
- The declared words re-rendered by omx-contract 3.19.1: the constants and the
  vocabulary headers, additive only; check-rendered is green (#43)

* Tue Nov 17 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.5-1
- Built against omx-contract >= 3.19.0 (was 3.18.0); plugin-hostd-protocol
  stays at >= 0.5.8. The floors are declared once, in packaging/deps.txt, and
  the spec and debian/control are rendered from it and refused when they
  differ; no dependency carries a ceiling (#31)
- CI: the heavy workflows run by dispatch and tags, the fast checks alone on a
  pull request (#27)
- python3-plugin-db depends on plugin-db exactly, as debian does; one test
  holds the shape of every dependency between this source's packages (#29)
- tests: the Python sabotage arm of the English-read check bites against
  omx-contract 3.19.0, whose reader gives a bare-string entry no sentence (#35)
- tests: the install check's Cflags arm builds without the host's plugin-db
  headers (#39)

* Fri Nov 13 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.4-1
- Built against omx-contract >= 3.18.0 and below 4 (was 3.17.0), and plugin-
  hostd-protocol >= 0.5.8 and below 0.6 (was 0.5.2): every dependency at its
  newest served version, with its ceiling (D30). The CI jobs state the same.
- The organisation's name: FreeMixer becomes Open-Mixer and OpenMixer.

* Fri Nov 13 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.3-1
- debian: python3-plugin-db's dependency on plugin-db has its ceiling (<< 0.5)
  beside its floor, as every dependency between this source's packages does

* Fri Nov 13 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.2-1
- python3-plugin-db: the catalogs and omx-contract's catalog reader are the
  venv's when the venv holds them, else the system prefix's: the reader works
  under a venv (Zynthian's)

* Fri Nov 13 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.1-1
- plugin_db_constants.h, a new header rendered from data/constants.json: the
  length of a digest in hex, PLUGIN_DB_PIN_SHA256_HEX_LEN, for a consumer that
  needs it without OpenSSL; pin.h names it PHD_SHA256_HEX_LEN as before

* Thu Nov 12 2026 Pau Aliagas <linuxnow@gmail.com> - 0.4.0-1
- python3-plugin-db, a new package: the reader in Python, the same records
  and verdict tiers as the C and TypeScript readers
- catalogs: the Catalan entries are a person's (by: human); es, fr, de, it and
  pt are made from the English source sentences; text() reads them through
  omx-contract's own catalog reader
- one language pack per listed language, plugin-db-langpack-<lang>, each its
  one catalog
- the release builds the DEBs beside the RPMs; a staged run publishes to the
  staging channel
- built against and requires omx-contract >= 3.17.0 and < 4

* Mon Nov 09 2026 Pau Aliagas <linuxnow@gmail.com> - 0.3.1-1
- plugin-db's words carry their source sentence, the Catalan in its catalog
  (omx-contract 3.12.0)
- built against plugin-hostd-protocol >= 0.5.2 and < 0.6, its current release

* Sun Nov 08 2026 Pau Aliagas <linuxnow@gmail.com> - 0.3.0-1
- The reader's TypeScript twin, and plugin-db query --json: the records a
  console reads, the same answer from C and from TypeScript
- A failed RPM job publishes no DEB
- Builds against plugin-hostd-protocol-devel >= 0.5.0 and < 0.6

* Fri Nov 06 2026 Pau Aliagas <linuxnow@gmail.com> - 0.2.1-1
- A bundle directory with a space is matched against its own file:// IRI:
  the IRI is decoded once before the match ("my amp.lv2" is my%20amp.lv2)
- The pin path codec is plugin-hostd-protocol's phd_pin_path_encode and
  phd_pin_path_decode; plugin-db's own pdb_percent_decode and percent_encode
  are gone. A file name is escaped as the protocol says: a quote, a
  backslash and control bytes too, and UTF-8 bytes no longer
- Builds against plugin-hostd-protocol-devel >= 0.4.1 and < 0.5
* Wed Nov 04 2026 Pau Aliagas <linuxnow@gmail.com> - 0.2.0-1
- The address form, the file collection with the LV2 bundle rule (newest-version),
  the store of layers, the state function, and the command plugin-db with pin, put,
  show and verify; declared in data/db.json and data/store.schema.json.
* Wed Nov 04 2026 Pau Aliagas <linuxnow@gmail.com> - 0.1.0-1
- First release: pin.h from plugin-hostd, its SHA-256, the omx-layout/1 fingerprint
  and its records, byte for byte, with the words of a pin declared in data/pin.json.

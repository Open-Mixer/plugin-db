/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * This file is part of plugin-db.
 *
 * plugin-db is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * plugin-db is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with plugin-db.  If not, see <http://www.gnu.org/licenses/>.
 *
 * Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
 */

/** @file
 * The pin of a plugin, computed once: the digest of a file over an open descriptor (elf-load/1 of an ELF file, the
 * segments the loader maps; file/1, all its bytes, of every other: README, The digest of a file), and the fingerprint of a
 * parameter layout in the omx-layout/1 serialisation, with the rules of what is a pin's and what is not. Header-only,
 * on libc and libcrypto. A host fills the neutral records below from its own standard interface (CLAP params, LV2
 * control ports) and calls the digest; nothing else writes these bytes. A change to the serialisation is a new scheme,
 * never an edit of this one. Nothing here opens or loads a plugin: that is the host's. The words are the domain plugin-db's,
 * rendered in plugin_db_vocabulary.h.
 *
 * omx-layout/1, UTF-8, one '\n' after every line:
 *   line 1: "omx-layout/1 clap" or "omx-layout/1 lv2"
 *   CLAP: every parameter, sorted by id: <id>\t<name>\t<min>\t<max>\t<default>\t<flags>, flags 8 lowercase hex digits
 *   LV2: every control port, sorted by index: <index>\t<symbol>\t<in|out>\t<min>\t<max>\t<default>\t<properties>,
 *        properties the full URIs sorted bytewise and joined by one space, "-" when none
 *   a number: 16 lowercase hex digits of its IEEE-754 binary64 bits, "-" when none is declared
 *   in a name or symbol: '\' is "\\", a tab "\t", a newline "\n", every other byte as given */

#ifndef PLUGIN_DB_PIN_H
#define PLUGIN_DB_PIN_H

#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#include <openssl/evp.h>

#include <plugin-db/plugin_db_constants.h>
#include <plugin-db/plugin_db_tables.h> /* and through it plugin_db_vocabulary.h */

#define PHD_PIN_LAYOUT_SCHEME "omx-layout/1"
#define PHD_PIN_LAYOUT_CLAP   OMX_PLUGIN_DB_PIN_LAYOUT_FORMATS_CLAP
#define PHD_PIN_LAYOUT_LV2    OMX_PLUGIN_DB_PIN_LAYOUT_FORMATS_LV2
#define PHD_SHA256_HEX_LEN    OMX_PLUGIN_DB_PIN_SHA256_HEX_LEN

/* ---------------------------------------------------------------- SHA-256 (OpenSSL's libcrypto) */

/* one digest under way: libcrypto's context, and whether every step so far succeeded */
typedef struct PHD_SHA256_T {
    EVP_MD_CTX *ctx;
    int ok;
} phd_sha256_t;

static inline void phd_sha256_init(phd_sha256_t *c)
{
    c->ctx = EVP_MD_CTX_new();
    c->ok = c->ctx && EVP_DigestInit_ex(c->ctx, EVP_sha256(), NULL) == 1;
}

static inline void phd_sha256_update(phd_sha256_t *c, const void *data, size_t size)
{
    c->ok = c->ok && EVP_DigestUpdate(c->ctx, data, size) == 1;
}

/* a digest given up before its end: its context freed */
static inline void phd_sha256_abandon(phd_sha256_t *c)
{
    EVP_MD_CTX_free(c->ctx);
    c->ctx = NULL;
    c->ok = 0;
}

/* the digest as 64 lowercase hex digits and a NUL: 0, or -1 (and an empty string) when libcrypto failed */
static inline int phd_sha256_final(phd_sha256_t *c, char hex[PHD_SHA256_HEX_LEN + 1])
{
    static const char digits[] = "0123456789abcdef";
    unsigned char md[EVP_MAX_MD_SIZE];
    unsigned int got = 0, n;

    c->ok = c->ok && EVP_DigestFinal_ex(c->ctx, md, &got) == 1 && got == 32;
    EVP_MD_CTX_free(c->ctx);
    c->ctx = NULL;
    hex[0] = '\0';
    if (!c->ok)
        return -1;
    for (n = 0; n < 32; n++)
    {
        hex[n * 2] = digits[md[n] >> 4];
        hex[n * 2 + 1] = digits[md[n] & 15];
    }
    hex[PHD_SHA256_HEX_LEN] = '\0';
    return 0;
}

static inline int phd_sha256_hex(const void *data, size_t size, char hex[PHD_SHA256_HEX_LEN + 1])
{
    phd_sha256_t c;

    phd_sha256_init(&c);
    phd_sha256_update(&c, data, size);
    return phd_sha256_final(&c, hex);
}

/* ---------------------------------------------------------------- the digest of a file (README, The digest of a file) */

/* the two schemes of a file's digest, named as omx-layout/1 is: the scheme, a slash, its serialisation's version */
#define PHD_PIN_FILE_SCHEME_ELF_LOAD "elf-load/1" /**< of an ELF file: the segments the loader maps */
#define PHD_PIN_FILE_SCHEME_FILE     "file/1"     /**< of every other file: all its bytes */

/** @brief the file/1 digest: the SHA-256 of everything an open descriptor holds, read from its start, whatever the file
 * is. Every digest recorded before the schemes is this one.
 * @param fd the open file
 * @param hex the digest, 64 lower-case hex digits and a NUL
 * @return 0, or -1 when it cannot be read */
static inline int phd_pin_fd_digest_file(int fd, char hex[PHD_SHA256_HEX_LEN + 1])
{
    unsigned char buffer[65536];
    phd_sha256_t c;
    ssize_t got;

    hex[0] = '\0';
    if (lseek(fd, 0, SEEK_SET) != 0)
        return -1;
    phd_sha256_init(&c);
    while ((got = read(fd, buffer, sizeof(buffer))) != 0)
    {
        if (got < 0)
        {
            phd_sha256_abandon(&c);
            return -1;
        }
        phd_sha256_update(&c, buffer, (size_t)got);
    }
    return phd_sha256_final(&c, hex);
}

/** @brief `size` bytes at `offset`, all of them: lseek and read, which <unistd.h> declares under any C standard a
 * consumer compiles with (pread needs a feature macro)
 * @param fd the open file
 * @param to where the bytes go
 * @param size how many bytes
 * @param offset where in the file they start
 * @return 0, or -1 when they cannot all be read */
static inline int phd_pin_pread_all(int fd, void *to, size_t size, uint64_t offset)
{
    unsigned char *at = (unsigned char *)to;

    if (lseek(fd, (off_t)offset, SEEK_SET) != (off_t)offset)
        return -1;
    while (size)
    {
        ssize_t got = read(fd, at, size);

        if (got <= 0)
            return -1;
        at += got;
        size -= (size_t)got;
    }
    return 0;
}

/** @brief an unsigned field of an ELF file
 * @param p its bytes
 * @param size its width: 2, 4 or 8 bytes
 * @param msb 1 for a big-endian file, 0 for a little-endian one
 * @return the field's value */
static inline uint64_t phd_pin_elf_word(const unsigned char *p, int size, int msb)
{
    uint64_t v = 0;
    int n;

    for (n = 0; n < size; n++)
        v |= (uint64_t)p[msb ? size - 1 - n : n] << (8 * n);
    return v;
}

/** @brief a number fed to a digest as 8 bytes, least significant first (the framing of elf-load/1)
 * @param c the digest
 * @param v the number */
static inline void phd_pin_le64(phd_sha256_t *c, uint64_t v)
{
    unsigned char b[8];
    int n;

    for (n = 0; n < 8; n++)
        b[n] = (unsigned char)(v >> (8 * n));
    phd_sha256_update(c, b, 8);
}

/** the most file ranges read as zeros: the ELF header's section header fields and the build id notes */
#define PHD_PIN_ELF_MASKS 64

/** a range of the file the elf-load/1 digest reads as zeros */
typedef struct PHD_PIN_ELF_RANGE_T {
    uint64_t from; /**< the first byte of the range */
    uint64_t to;   /**< the byte after the range: [from, to) of the file */
} phd_pin_elf_range_t;

/** @brief whether an open file is an ELF file (its first four bytes 0x7f 'E' 'L' 'F'); a file shorter than four bytes
 * is no ELF file
 * @param fd the open file
 * @return 1 when it is, 0 when it is not, -1 when it cannot be read */
static inline int phd_pin_fd_is_elf(int fd)
{
    unsigned char magic[4];
    size_t have = 0;
    ssize_t got = 1;

    if (lseek(fd, 0, SEEK_SET) != 0)
        return -1;
    while (have < sizeof(magic) && (got = read(fd, magic + have, sizeof(magic) - have)) > 0)
        have += (size_t)got;
    if (got < 0)
        return -1;
    return have == 4 && magic[0] == 0x7f && magic[1] == 'E' && magic[2] == 'L' && magic[3] == 'F';
}

/** @brief the scheme of the digest phd_pin_fd_digest takes of an open file
 * @param fd the open file
 * @return PHD_PIN_FILE_SCHEME_ELF_LOAD or PHD_PIN_FILE_SCHEME_FILE, or NULL when it cannot be read */
static inline const char *phd_pin_fd_scheme(int fd)
{
    int elf = phd_pin_fd_is_elf(fd);

    return elf < 0 ? NULL : elf ? PHD_PIN_FILE_SCHEME_ELF_LOAD : PHD_PIN_FILE_SCHEME_FILE;
}

/** @brief the elf-load/1 digest of an open ELF file (README, The digest of a file)
 * @param fd the open file
 * @param hex the digest, 64 lower-case hex digits and a NUL
 * @return 0, or -1 when it cannot be read or walked */
static inline int phd_pin_fd_digest_elf(int fd, char hex[PHD_SHA256_HEX_LEN + 1])
{
    unsigned char eh[64], ph[56], buffer[65536];
    phd_pin_elf_range_t mask[PHD_PIN_ELF_MASKS];
    struct stat st;
    uint64_t size, phoff, k;
    int is64, msb, phentsize, phnum, nmask = 0, nload = 0, n, m;
    phd_sha256_t c;

    hex[0] = '\0';
    if (fstat(fd, &st) != 0 || st.st_size < 0)
        return -1;
    size = (uint64_t)st.st_size;
    if (size < 52 || phd_pin_pread_all(fd, eh, size < 64 ? 52 : 64, 0) != 0)
        return -1;
    if (eh[4] != 1 && eh[4] != 2) /* EI_CLASS: ELFCLASS32, ELFCLASS64 */
        return -1;
    if (eh[5] != 1 && eh[5] != 2) /* EI_DATA: ELFDATA2LSB, ELFDATA2MSB */
        return -1;
    is64 = eh[4] == 2;
    msb = eh[5] == 2;
    if (is64 && size < 64)
        return -1;
    phoff = phd_pin_elf_word(eh + (is64 ? 32 : 28), is64 ? 8 : 4, msb);
    phentsize = (int)phd_pin_elf_word(eh + (is64 ? 54 : 42), 2, msb);
    phnum = (int)phd_pin_elf_word(eh + (is64 ? 56 : 44), 2, msb);
    if (phentsize != (is64 ? 56 : 32) || phnum == 0xffff || phnum == 0)
        return -1;
    if (phoff > size || (uint64_t)phnum * (uint64_t)phentsize > size - phoff)
        return -1;
    /* e_shoff, e_shentsize, e_shnum, e_shstrndx: where the section headers are, never read by the loader */
    mask[nmask].from = is64 ? 40 : 32;
    mask[nmask].to = mask[nmask].from + (is64 ? 8 : 4);
    nmask++;
    mask[nmask].from = is64 ? 58 : 46;
    mask[nmask].to = is64 ? 64 : 52;
    nmask++;
    /* the descriptor of every GNU build id note of every PT_NOTE segment */
    for (n = 0; n < phnum; n++)
    {
        uint64_t type, off, filesz, at, al;

        if (phd_pin_pread_all(fd, ph, (size_t)phentsize, phoff + (uint64_t)n * (uint64_t)phentsize) != 0)
            return -1;
        type = phd_pin_elf_word(ph, 4, msb);
        if (type == 1)
            nload++;
        if (type != 4) /* PT_NOTE */
            continue;
        off = phd_pin_elf_word(ph + (is64 ? 8 : 4), is64 ? 8 : 4, msb);
        filesz = phd_pin_elf_word(ph + (is64 ? 32 : 16), is64 ? 8 : 4, msb);
        /* a note's descriptor and the next note begin at the segment's alignment, 8 (.note.gnu.property) or 4 */
        al = phd_pin_elf_word(ph + (is64 ? 48 : 28), is64 ? 8 : 4, msb) == 8 ? 8 : 4;
        if (off > size || filesz > size - off)
            return -1;
        for (at = 0; at + 12 <= filesz;)
        {
            unsigned char nh[12], name[4];
            uint64_t namesz, descsz, ntype, desc, next;

            if (phd_pin_pread_all(fd, nh, 12, off + at) != 0)
                return -1;
            namesz = phd_pin_elf_word(nh, 4, msb);
            descsz = phd_pin_elf_word(nh + 4, 4, msb);
            ntype = phd_pin_elf_word(nh + 8, 4, msb);
            desc = (at + 12 + namesz + al - 1) & ~(al - 1);
            next = (desc + descsz + al - 1) & ~(al - 1);
            if (desc > filesz || descsz > filesz - desc)
                return -1;
            if (ntype == 3 && namesz == 4 && phd_pin_pread_all(fd, name, 4, off + at + 12) == 0 && !memcmp(name, "GNU", 4))
            {
                if (nmask == PHD_PIN_ELF_MASKS)
                    return -1;
                mask[nmask].from = off + desc;
                mask[nmask].to = off + desc + descsz;
                nmask++;
            }
            at = next;
        }
    }
    if (!nload)
        return -1;
    phd_sha256_init(&c);
    phd_sha256_update(&c, "elf-load/1\n", 11);
    for (n = 0; n < phnum; n++)
    {
        uint64_t off, vaddr, filesz, memsz, flags, align;

        if (phd_pin_pread_all(fd, ph, (size_t)phentsize, phoff + (uint64_t)n * (uint64_t)phentsize) != 0)
            goto fail;
        if (phd_pin_elf_word(ph, 4, msb) != 1) /* PT_LOAD */
            continue;
        if (is64)
        {
            flags = phd_pin_elf_word(ph + 4, 4, msb);
            off = phd_pin_elf_word(ph + 8, 8, msb);
            vaddr = phd_pin_elf_word(ph + 16, 8, msb);
            filesz = phd_pin_elf_word(ph + 32, 8, msb);
            memsz = phd_pin_elf_word(ph + 40, 8, msb);
            align = phd_pin_elf_word(ph + 48, 8, msb);
        }
        else
        {
            off = phd_pin_elf_word(ph + 4, 4, msb);
            vaddr = phd_pin_elf_word(ph + 8, 4, msb);
            filesz = phd_pin_elf_word(ph + 16, 4, msb);
            memsz = phd_pin_elf_word(ph + 20, 4, msb);
            flags = phd_pin_elf_word(ph + 24, 4, msb);
            align = phd_pin_elf_word(ph + 28, 4, msb);
        }
        if (off > size || filesz > size - off)
            goto fail;
        phd_pin_le64(&c, vaddr);
        phd_pin_le64(&c, memsz);
        phd_pin_le64(&c, filesz);
        phd_pin_le64(&c, flags);
        phd_pin_le64(&c, align);
        for (k = 0; k < filesz;)
        {
            size_t chunk = filesz - k < sizeof(buffer) ? (size_t)(filesz - k) : sizeof(buffer);
            uint64_t from = off + k, to = from + chunk;

            if (phd_pin_pread_all(fd, buffer, chunk, from) != 0)
                goto fail;
            for (m = 0; m < nmask; m++)
                if (mask[m].from < to && mask[m].to > from)
                {
                    uint64_t a = mask[m].from > from ? mask[m].from : from, b = mask[m].to < to ? mask[m].to : to;

                    memset(buffer + (a - from), 0, (size_t)(b - a));
                }
            phd_sha256_update(&c, buffer, chunk);
            k += chunk;
        }
    }
    return phd_sha256_final(&c, hex);
fail:
    phd_sha256_abandon(&c);
    return -1;
}

/* THE digest of a file a pin holds: elf-load/1 of an ELF file, file/1 of every other (README, The digest of a file;
 * phd_pin_fd_scheme names which). 0, or -1 when the file cannot be read, or says ELF and cannot be walked. */
static inline int phd_pin_fd_digest(int fd, char hex[PHD_SHA256_HEX_LEN + 1])
{
    int elf = phd_pin_fd_is_elf(fd);

    hex[0] = '\0';
    if (elf < 0)
        return -1;
    return elf ? phd_pin_fd_digest_elf(fd, hex) : phd_pin_fd_digest_file(fd, hex);
}

/* whether s is a digest as a pin writes it: 64 lowercase hex digits */
static inline int phd_pin_hex_valid(const char *s)
{
    int n;

    for (n = 0; n < PHD_SHA256_HEX_LEN; n++)
        if (!((s[n] >= '0' && s[n] <= '9') || (s[n] >= 'a' && s[n] <= 'f')))
            return 0;
    return s[n] == '\0';
}

/* a layout pin "<scheme>:<sha256>" split at its last ':'; 0, or -1 when it is not one */
static inline int phd_pin_layout_parse(const char *token, char *scheme, size_t scheme_size,
                                       char hex[PHD_SHA256_HEX_LEN + 1])
{
    const char *colon = strrchr(token, ':');
    size_t n;

    if (!colon || colon == token || !phd_pin_hex_valid(colon + 1))
        return -1;
    n = (size_t)(colon - token);
    if (n >= scheme_size)
        return -1;
    memcpy(scheme, token, n);
    scheme[n] = '\0';
    memcpy(hex, colon + 1, PHD_SHA256_HEX_LEN + 1);
    return 0;
}

/* whether s is one of the words a vocabulary item lists */
static inline int phd_pin_word_in(const char *s, const char *const *words, size_t count)
{
    size_t n;

    for (n = 0; n < count; n++)
        if (!strcmp(s, words[n]))
            return 1;
    return 0;
}

/* whether s is a verdict a pin can carry: a word of plugin-hostd-protocol's PIN_VERDICTS (its domain pin) */
static inline int phd_pin_verdict_valid(const char *s)
{
    static const char *const words[] = PDB_PIN_VERDICTS_INIT;

    return phd_pin_word_in(s, words, PDB_PIN_VERDICTS_COUNT);
}

/* whether s is a pool word a pin can carry: a word of plugin-hostd-protocol's PIN_POOLS (its domain pin) */
static inline int phd_pin_pool_valid(const char *s)
{
    static const char *const words[] = PDB_PIN_POOLS_INIT;

    return phd_pin_word_in(s, words, PDB_PIN_POOLS_COUNT);
}

/* ---------------------------------------------------------------- omx-layout/1 */

/* one CLAP parameter as clap_param_info gives it */
typedef struct PHD_LAYOUT_CLAP_PARAM_T {
    uint32_t id;
    const char *name;
    double min, max, def;
    uint32_t flags;
} phd_layout_clap_param_t;

/* which numbers an LV2 port declares */
#define PHD_LAYOUT_HAS_MIN 1u
#define PHD_LAYOUT_HAS_MAX 2u
#define PHD_LAYOUT_HAS_DEF 4u

/* one LV2 control port as the loaded world describes it; a float is widened to double, which is exact */
typedef struct PHD_LAYOUT_LV2_PORT_T {
    uint32_t index;
    const char *symbol;
    int output;
    unsigned has;
    double min, max, def;
    const char *const *properties;
    size_t nproperties;
} phd_layout_lv2_port_t;

/* where the bytes go: a digest, a buffer, or both */
typedef void (*phd_layout_sink_t)(void *ctx, const char *data, size_t size);

static inline void phd_layout_put(phd_layout_sink_t sink, void *ctx, const char *s)
{
    sink(ctx, s, strlen(s));
}

static inline void phd_layout_number(phd_layout_sink_t sink, void *ctx, double value, int declared)
{
    static const char digits[] = "0123456789abcdef";
    char text[17];
    uint64_t bits;
    int n;

    if (!declared)
    {
        sink(ctx, "-", 1);
        return;
    }
    memcpy(&bits, &value, sizeof(bits));
    for (n = 0; n < 16; n++)
        text[n] = digits[(bits >> (60 - 4 * n)) & 15];
    sink(ctx, text, 16);
}

static inline void phd_layout_text(phd_layout_sink_t sink, void *ctx, const char *s)
{
    const char *run = s;

    for (; *s; s++)
    {
        const char *esc = *s == '\\' ? "\\\\" : *s == '\t' ? "\\t" : *s == '\n' ? "\\n" : NULL;

        if (!esc)
            continue;
        sink(ctx, run, (size_t)(s - run));
        sink(ctx, esc, 2);
        run = s + 1;
    }
    sink(ctx, run, (size_t)(s - run));
}

static inline void phd_layout_uint(phd_layout_sink_t sink, void *ctx, uint32_t value, int hex8)
{
    char text[16];
    int n = 0, k;

    if (hex8)
    {
        static const char digits[] = "0123456789abcdef";

        for (k = 0; k < 8; k++)
            text[k] = digits[(value >> (28 - 4 * k)) & 15];
        sink(ctx, text, 8);
        return;
    }
    do
    {
        text[15 - n++] = (char)('0' + value % 10);
        value /= 10;
    } while (value);
    sink(ctx, text + 16 - n, (size_t)n);
}

static inline int phd_layout_clap_order(const void *a, const void *b)
{
    const phd_layout_clap_param_t *x = *(const phd_layout_clap_param_t *const *)a;
    const phd_layout_clap_param_t *y = *(const phd_layout_clap_param_t *const *)b;

    return x->id != y->id ? (x->id < y->id ? -1 : 1) : (x < y ? -1 : x > y);
}

static inline int phd_layout_lv2_order(const void *a, const void *b)
{
    const phd_layout_lv2_port_t *x = *(const phd_layout_lv2_port_t *const *)a;
    const phd_layout_lv2_port_t *y = *(const phd_layout_lv2_port_t *const *)b;

    return x->index != y->index ? (x->index < y->index ? -1 : 1) : (x < y ? -1 : x > y);
}

static inline int phd_layout_bytewise(const void *a, const void *b)
{
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

/* the omx-layout/1 bytes of a CLAP layout into sink; 0, or -1 when memory runs out */
static inline int phd_layout_clap_write(const phd_layout_clap_param_t *params, size_t count, phd_layout_sink_t sink,
                                        void *ctx)
{
    const phd_layout_clap_param_t **order = (const phd_layout_clap_param_t **)malloc((count ? count : 1) * sizeof(*order));
    size_t n;

    if (!order)
        return -1;
    for (n = 0; n < count; n++)
        order[n] = &params[n];
    qsort(order, count, sizeof(*order), phd_layout_clap_order);
    phd_layout_put(sink, ctx, PHD_PIN_LAYOUT_SCHEME " " PHD_PIN_LAYOUT_CLAP "\n");
    for (n = 0; n < count; n++)
    {
        const phd_layout_clap_param_t *p = order[n];

        phd_layout_uint(sink, ctx, p->id, 0);
        sink(ctx, "\t", 1);
        phd_layout_text(sink, ctx, p->name ? p->name : "");
        sink(ctx, "\t", 1);
        phd_layout_number(sink, ctx, p->min, 1);
        sink(ctx, "\t", 1);
        phd_layout_number(sink, ctx, p->max, 1);
        sink(ctx, "\t", 1);
        phd_layout_number(sink, ctx, p->def, 1);
        sink(ctx, "\t", 1);
        phd_layout_uint(sink, ctx, p->flags, 1);
        sink(ctx, "\n", 1);
    }
    free(order);
    return 0;
}

/* the omx-layout/1 bytes of an LV2 layout into sink; 0, or -1 when memory runs out */
static inline int phd_layout_lv2_write(const phd_layout_lv2_port_t *ports, size_t count, phd_layout_sink_t sink,
                                       void *ctx)
{
    const phd_layout_lv2_port_t **order = (const phd_layout_lv2_port_t **)malloc((count ? count : 1) * sizeof(*order));
    size_t n, k;

    if (!order)
        return -1;
    for (n = 0; n < count; n++)
        order[n] = &ports[n];
    qsort(order, count, sizeof(*order), phd_layout_lv2_order);
    phd_layout_put(sink, ctx, PHD_PIN_LAYOUT_SCHEME " " PHD_PIN_LAYOUT_LV2 "\n");
    for (n = 0; n < count; n++)
    {
        const phd_layout_lv2_port_t *p = order[n];
        const char **props = NULL;

        if (p->nproperties)
        {
            props = (const char **)malloc(p->nproperties * sizeof(*props));
            if (!props)
            {
                free(order);
                return -1;
            }
            memcpy(props, p->properties, p->nproperties * sizeof(*props));
            qsort(props, p->nproperties, sizeof(*props), phd_layout_bytewise);
        }
        phd_layout_uint(sink, ctx, p->index, 0);
        sink(ctx, "\t", 1);
        phd_layout_text(sink, ctx, p->symbol ? p->symbol : "");
        sink(ctx, "\t", 1);
        phd_layout_put(sink, ctx, p->output ? "out" : "in");
        sink(ctx, "\t", 1);
        phd_layout_number(sink, ctx, p->min, (p->has & PHD_LAYOUT_HAS_MIN) != 0);
        sink(ctx, "\t", 1);
        phd_layout_number(sink, ctx, p->max, (p->has & PHD_LAYOUT_HAS_MAX) != 0);
        sink(ctx, "\t", 1);
        phd_layout_number(sink, ctx, p->def, (p->has & PHD_LAYOUT_HAS_DEF) != 0);
        sink(ctx, "\t", 1);
        if (!p->nproperties)
            sink(ctx, "-", 1);
        for (k = 0; k < p->nproperties; k++)
        {
            if (k)
                sink(ctx, " ", 1);
            phd_layout_put(sink, ctx, props[k]);
        }
        sink(ctx, "\n", 1);
        free(props);
    }
    free(order);
    return 0;
}

static inline void phd_layout_hash_sink(void *ctx, const char *data, size_t size)
{
    phd_sha256_update((phd_sha256_t *)ctx, data, size);
}

/* the fingerprint of a CLAP layout, 64 hex digits; 0, or -1 when memory runs out or libcrypto fails */
static inline int phd_layout_clap_digest(const phd_layout_clap_param_t *params, size_t count,
                                         char hex[PHD_SHA256_HEX_LEN + 1])
{
    phd_sha256_t c;

    phd_sha256_init(&c);
    if (phd_layout_clap_write(params, count, phd_layout_hash_sink, &c) != 0)
    {
        phd_sha256_abandon(&c);
        return -1;
    }
    return phd_sha256_final(&c, hex);
}

/* the fingerprint of an LV2 layout, 64 hex digits; 0, or -1 when memory runs out or libcrypto fails */
static inline int phd_layout_lv2_digest(const phd_layout_lv2_port_t *ports, size_t count,
                                        char hex[PHD_SHA256_HEX_LEN + 1])
{
    phd_sha256_t c;

    phd_sha256_init(&c);
    if (phd_layout_lv2_write(ports, count, phd_layout_hash_sink, &c) != 0)
    {
        phd_sha256_abandon(&c);
        return -1;
    }
    return phd_sha256_final(&c, hex);
}

#endif

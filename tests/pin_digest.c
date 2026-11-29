/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * This file is part of plugin-hostd.
 *
 * plugin-hostd is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * plugin-hostd is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with plugin-hostd.  If not, see <http://www.gnu.org/licenses/>.
 *
 * Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
 */

/* tests/pin_digest: for each file named, one line `<scheme> <digest> <file/1 digest> <path>` from include/plugin-db/pin.h
 * (phd_pin_fd_scheme, phd_pin_fd_digest, phd_pin_fd_digest_file), `- - - <path>` for a file with no digest; exit 1 when
 * any had none. tests/pin-elf.sh compares it with tests/elf_load_oracle.py, which reads the README and not this header. */

#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>

#include <plugin-db/pin.h>

int main(int argc, char **argv)
{
    int n, rc = 0;

    for (n = 1; n < argc; n++)
    {
        char hex[PHD_SHA256_HEX_LEN + 1], whole[PHD_SHA256_HEX_LEN + 1];
        int fd = open(argv[n], O_RDONLY | O_CLOEXEC);
        const char *scheme = fd < 0 ? NULL : phd_pin_fd_scheme(fd);

        if (!scheme || phd_pin_fd_digest(fd, hex) != 0 || phd_pin_fd_digest_file(fd, whole) != 0)
        {
            printf("- - - %s\n", argv[n]);
            rc = 1;
        }
        else
            printf("%s %s %s %s\n", scheme, hex, whole, argv[n]);
        if (fd >= 0)
            close(fd);
    }
    return rc;
}

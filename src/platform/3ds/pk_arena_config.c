/* SPDX-License-Identifier: MIT */
#include "platform/3ds/pk_arena_config.h"
#include "core/pk_fs.h"
#include "core/pk_log.h"
#include "game/pk_arena_game.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

void pk_3ds_create_arena_config(const char *pref)
{
    static const char contents[] =
        "# N-Gage Arena account; enter the same credentials as on Android.\n"
        "host=" PK_3DS_DEFAULT_ARENA_HOST "\n"
        "user=\n"
        "password=\n";
    char path[PK_PATH_MAX];
    size_t written = 0;
    int fd, n;

    n = snprintf(path, sizeof(path), "%s%sarena.cfg", pref, *pref && pref[strlen(pref) - 1] == '/' ? "" : "/");
    if (!*pref || n < 0 || (size_t)n >= sizeof(path)) {
        PK_WARN("arena: invalid preference folder for arena.cfg");
        return;
    }
    fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0) {
        if (errno != EEXIST) {
            PK_WARN("arena: cannot create arena.cfg: %s", strerror(errno));
        }
        return;
    }
    while (written < sizeof(contents) - 1) {
        ssize_t count = write(fd, contents + written, sizeof(contents) - 1 - written);
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            PK_WARN("arena: cannot write arena.cfg: %s", count < 0 ? strerror(errno) : "short write");
            break;
        }
        written += (size_t)count;
    }
    if (close(fd) != 0) {
        PK_WARN("arena: cannot close arena.cfg: %s", strerror(errno));
    }
}

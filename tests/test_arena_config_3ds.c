/* SPDX-License-Identifier: MIT */
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "core/pk_log.h"
#include "platform/3ds/pk_arena_config.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int warnings;

void pk_log(pk_log_level level, const char *fmt, ...)
{
    (void)fmt;
    if (level >= PK_LOG_WARN) {
        ++warnings;
    }
}

int main(void)
{
    char dir[] = "/tmp/pk-arena-config-XXXXXX";
    char path[256], data[512];
    FILE *f;
    size_t n;
    assert(mkdtemp(dir));
    snprintf(path, sizeof(path), "%s/arena.cfg", dir);
    pk_3ds_create_arena_config(dir);
    f = fopen(path, "rb");
    assert(f);
    n = fread(data, 1, sizeof(data) - 1, f);
    data[n] = '\0';
    assert(fclose(f) == 0);
    assert(strstr(data, "host=phantom-kingdom.de\n"));
    assert(strstr(data, "user=\n"));
    assert(strstr(data, "password=\n"));

    f = fopen(path, "wb");
    assert(f && fputs("existing settings\n", f) >= 0 && fclose(f) == 0);
    pk_3ds_create_arena_config(dir);
    f = fopen(path, "rb");
    assert(f && fgets(data, sizeof(data), f) && fclose(f) == 0);
    assert(strcmp(data, "existing settings\n") == 0 && warnings == 0);

    pk_3ds_create_arena_config("");
    assert(warnings == 1);
    assert(unlink(path) == 0 && rmdir(dir) == 0);
    puts("3DS Arena config tests passed");
    return 0;
}

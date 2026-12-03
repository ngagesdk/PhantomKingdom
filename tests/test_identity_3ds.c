#ifdef NDEBUG
#undef NDEBUG
#endif
#include "core/pk_log.h"
#include "net/pk_identity.h"
#include <3ds.h>
#include <assert.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

static char stored[512];
static int init_calls, hash_calls, exit_calls, save_calls, errors;
static int fail_init, fail_hash, fail_save;
static u64 console_hash;

Result cfguInit(void)
{
    ++init_calls;
    return fail_init ? -1 : 0;
}
void cfguExit(void) { ++exit_calls; }
Result CFGU_GenHashConsoleUnique(u32 salt, u64 *hash)
{
    assert(salt == 0x6a2d1);
    ++hash_calls;
    if (fail_hash) {
        return -1;
    }
    *hash = console_hash;
    return 0;
}
void pk_log(pk_log_level level, const char *fmt, ...)
{
    (void)fmt;
    if (level == PK_LOG_ERROR) {
        ++errors;
    }
}
void *pk_fs_load_pref(const char *name, size_t *len)
{
    char *result;
    assert(strcmp(name, "identity.cfg") == 0);
    if (!stored[0]) {
        return NULL;
    }
    *len = strlen(stored);
    result = malloc(*len + 1);
    assert(result);
    memcpy(result, stored, *len + 1);
    return result;
}
bool pk_fs_save_pref(const char *name, const void *data, size_t len)
{
    assert(strcmp(name, "identity.cfg") == 0);
    ++save_calls;
    if (fail_save) {
        return false;
    }
    assert(len < sizeof(stored));
    memcpy(stored, data, len);
    stored[len] = '\0';
    return true;
}

int main(void)
{
    char first[16];
    assert(pk_identity_init("490154203237518"));
    assert(strcmp(pk_identity_imei(), "490154203237518") == 0 && init_calls == 0);
    assert(!pk_identity_init("invalid") && init_calls == 0);
    strcpy(stored, "imei=001234567890128\n");
    assert(pk_identity_init(NULL));
    assert(strcmp(pk_identity_imei(), "001234567890128") == 0 && init_calls == 0 && save_calls == 0);
    stored[0] = '\0';

    fail_init = 1;
    assert(!pk_identity_init(NULL) && errors == 2 && hash_calls == 0 && exit_calls == 0);
    assert(pk_identity_imei()[0] == '\0' && save_calls == 0);
    fail_init = 0;
    fail_hash = 1;
    assert(!pk_identity_init(NULL) && errors == 3 && exit_calls == 1 && save_calls == 0);
    fail_hash = 0;

    console_hash = 1234567890123ULL;
    assert(pk_identity_init(NULL));
    assert(strncmp(pk_identity_imei(), "00234567890123", 14) == 0);
    assert(pk_imei_is_valid(pk_identity_imei()) && strlen(pk_identity_imei()) == 15);
    strcpy(first, pk_identity_imei());
    assert(save_calls == 1 && strstr(stored, first));
    console_hash = 42;
    assert(pk_identity_init(NULL) && strcmp(pk_identity_imei(), first) == 0);
    assert(hash_calls == 2 && save_calls == 1);

    stored[0] = '\0';
    fail_save = 1;
    assert(pk_identity_init(NULL));
    assert(strncmp(pk_identity_imei(), "00000000000042", 14) == 0);
    assert(pk_imei_is_valid(pk_identity_imei()));
    strcpy(first, pk_identity_imei());
    assert(pk_identity_init(NULL) && strcmp(pk_identity_imei(), first) == 0);
    assert(exit_calls == 4);
    return 0;
}

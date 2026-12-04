#ifdef NDEBUG
#undef NDEBUG
#endif
#include "core/pk_log.h"
#include "net/pk_identity.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>

#ifdef SDL_PLATFORM_PSP
#include <pspopenpsid.h>
#else
#include <psp2/kernel/openpsid.h>
#endif

static char stored[512];
static unsigned char console_id[16];
static int id_calls, save_calls, errors, fail_id, fail_save;

#ifdef SDL_PLATFORM_PSP
int sceOpenPSIDGetOpenPSID(PspOpenPSID *id)
{
    ++id_calls;
    if (fail_id) {
        return -1;
    }
    memcpy(id->data, console_id, sizeof(console_id));
    return 0;
}
#else
int sceKernelGetOpenPsId(SceKernelOpenPsId *id)
{
    ++id_calls;
    if (fail_id) {
        return -1;
    }
    memcpy(id->id, console_id, sizeof(console_id));
    return 0;
}
#endif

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
    int i;
    assert(pk_identity_init("490154203237518"));
    assert(strcmp(pk_identity_imei(), "490154203237518") == 0 && id_calls == 0);
    assert(!pk_identity_init("invalid") && id_calls == 0);
    strcpy(stored, "imei=001234567890128\n");
    assert(pk_identity_init(NULL));
    assert(strcmp(pk_identity_imei(), "001234567890128") == 0 && id_calls == 0 && save_calls == 0);
    stored[0] = '\0';
    fail_id = 1;
    assert(!pk_identity_init(NULL) && errors == 2 && save_calls == 0);
    assert(pk_identity_imei()[0] == '\0');
    fail_id = 0;
    for (i = 0; i < 16; ++i) {
        console_id[i] = (unsigned char)i;
    }
    assert(pk_identity_init(NULL));
    assert(pk_imei_is_valid(pk_identity_imei()));
    assert(strncmp(pk_identity_imei(), "00", 2) == 0);
#ifdef SDL_PLATFORM_PSP
    assert(strcmp(pk_identity_imei(), "006539214219892") == 0);
#else
    assert(strcmp(pk_identity_imei(), "003195163232197") == 0);
#endif
    strcpy(first, pk_identity_imei());
    assert(strstr(stored, first) != NULL && save_calls == 1);
    console_id[0] = 17;
    assert(pk_identity_init(NULL) && strcmp(pk_identity_imei(), first) == 0);
    stored[0] = '\0';
    fail_save = 1;
    assert(pk_identity_init(NULL) && strcmp(pk_identity_imei(), first) != 0);
    strcpy(first, pk_identity_imei());
    assert(pk_identity_init(NULL) && strcmp(pk_identity_imei(), first) == 0);
    return 0;
}

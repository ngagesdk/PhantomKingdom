#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define memalign test_memalign
#define free     test_free
#include "../src/platform/3ds/sdl_net_3ds.c"
#undef memalign
#undef free

static int allocations, frees, soc_inits, soc_exits, net_inits, net_quits;
static int fail_alloc, fail_soc_init, fail_soc_exit, fail_net_init, logs;
static char last_error[256];

void *test_memalign(size_t alignment, size_t size)
{
    void *buffer = NULL;
    assert(alignment == SOC_BUFFER_ALIGNMENT);
    assert(size == SOC_BUFFER_SIZE);
    if (fail_alloc || posix_memalign(&buffer, alignment, size) != 0) {
        return NULL;
    }
    ++allocations;
    return buffer;
}

void test_free(void *ptr)
{
    ++frees;
    free(ptr);
}

void LightLock_Lock(LightLock *lock)
{
    assert(*lock == 0);
    *lock = 1;
}
void LightLock_Unlock(LightLock *lock)
{
    assert(*lock == 1);
    *lock = 0;
}
Result socInit(u32 *buffer, u32 size)
{
    assert(buffer != NULL && ((uintptr_t)buffer % SOC_BUFFER_ALIGNMENT) == 0);
    assert(size == SOC_BUFFER_SIZE);
    ++soc_inits;
    return fail_soc_init ? -1 : 0;
}
Result socExit(void)
{
    ++soc_exits;
    return fail_soc_exit ? -1 : 0;
}
bool SDL_SetError(const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    vsnprintf(last_error, sizeof(last_error), format, ap);
    va_end(ap);
    return false;
}
void SDL_Log(const char *format, ...)
{
    (void)format;
    ++logs;
}
bool pk_sdl_net_init(void)
{
    ++net_inits;
    if (fail_net_init) {
        return SDL_SetError("resolver startup failed");
    }
    return true;
}
void pk_sdl_net_quit(void) { ++net_quits; }

int main(void)
{
    NET_Quit();
    assert(soc_exits == 0);

    fail_alloc = 1;
    assert(!NET_Init() && strstr(last_error, "allocate") != NULL);
    assert(soc_inits == 0);
    fail_alloc = 0;

    fail_soc_init = 1;
    assert(!NET_Init() && strstr(last_error, "socInit failed") != NULL);
    assert(allocations == 1 && frees == 1 && soc_exits == 0);
    fail_soc_init = 0;

    fail_net_init = 1;
    assert(!NET_Init() && strcmp(last_error, "resolver startup failed") == 0);
    assert(allocations == 2 && frees == 2 && soc_exits == 1 && net_quits == 0);
    fail_net_init = 0;

    assert(NET_Init());
    assert(NET_Init());
    assert(soc_inits == 3 && net_inits == 2);
    NET_Quit();
    assert(soc_exits == 1 && net_quits == 0);
    NET_Quit();
    assert(soc_exits == 2 && net_quits == 1 && allocations == frees);
    NET_Quit();
    assert(soc_exits == 2);

    assert(NET_Init());
    fail_soc_exit = 1;
    NET_Quit();
    assert(soc_exits == 3 && net_quits == 2 && logs == 1);
    assert(allocations == frees + 1);
    assert(!NET_Init() && strstr(last_error, "shutdown previously failed") != NULL);
    free(soc_buffer);
    return 0;
}

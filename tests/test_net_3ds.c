#ifdef NDEBUG
#undef NDEBUG
#endif
#include <arpa/inet.h>
#include <assert.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

static int test_bind(int fd, const struct sockaddr *addr, socklen_t len);
#define bind     test_bind
#define memalign test_memalign
#define free     test_free
#include "../src/platform/3ds/sdl_net_3ds.c"
#undef bind
#undef memalign
#undef free

static int allocations, frees, soc_inits, soc_exits, net_inits, net_quits;
static int fail_alloc, fail_soc_init, fail_soc_exit, fail_net_init, logs;
static char last_error[256];
static int bind_calls, busy_calls, bind_error;
static unsigned short bind_ports[128];

Uint64 SDL_GetTicks(void) { return 16383; }

static int test_bind(int fd, const struct sockaddr *addr, socklen_t len)
{
    const struct sockaddr_in *in = (const struct sockaddr_in *)addr;
    assert(fd == 42 && len == sizeof(*in) && addr->sa_family == AF_INET);
    assert(bind_calls < 128);
    bind_ports[bind_calls++] = ntohs(in->sin_port);
    if (bind_calls <= busy_calls || bind_error) {
        errno = bind_error ? bind_error : EADDRINUSE;
        return -1;
    }
    return 0;
}

static void test_datagram_bind(void)
{
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(1234);
    assert(pk_3ds_bind_datagram(42, (const struct sockaddr *)&addr, sizeof(addr), 1234) == 0);
    assert(bind_calls == 1 && bind_ports[0] == 1234);

    bind_calls = 0;
    busy_calls = 2;
    addr.sin_port = 0;
    assert(pk_3ds_bind_datagram(42, (const struct sockaddr *)&addr, sizeof(addr), 0) == 0);
    assert(bind_calls == 3 && bind_ports[0] == 65535 && bind_ports[1] == 49152 && bind_ports[2] == 49153);
    assert(addr.sin_port == 0);

    bind_calls = 0;
    busy_calls = 0;
    bind_error = EINVAL;
    assert(pk_3ds_bind_datagram(42, (const struct sockaddr *)&addr, sizeof(addr), 0) == -1);
    assert(bind_calls == 1 && errno == EINVAL);

    bind_calls = 0;
    bind_error = 0;
    busy_calls = 128;
    assert(pk_3ds_bind_datagram(42, (const struct sockaddr *)&addr, sizeof(addr), 0) == -1);
    assert(bind_calls == 128 && errno == EADDRINUSE);
}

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
    test_datagram_bind();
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

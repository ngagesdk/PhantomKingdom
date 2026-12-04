#ifdef NDEBUG
#undef NDEBUG
#endif
#include <arpa/inet.h>
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

typedef int SDL_SpinLock;
#define SDL_calloc calloc
#define sin_len    sin_zero[0]
static void SDL_LockSpinlock(SDL_SpinLock *lock)
{
    assert(!*lock);
    *lock = 1;
}
static void SDL_UnlockSpinlock(SDL_SpinLock *lock)
{
    assert(*lock);
    *lock = 0;
}
#include "../src/platform/psp/sdl_net_psp.c"
#undef sin_len

static int calls, fail_step, cleanup[8], net_inits, net_quits, fail_net_init;
static int dns_creates, dns_deletes, dns_lookups, dns_error, dns_delete_error, logs;
static char last_error[256];

static int start_step(void) { return ++calls == fail_step ? -42 : 0; }
int sceUtilityLoadNetModule(int module)
{
    assert(module == (calls ? PSP_NET_MODULE_INET : PSP_NET_MODULE_COMMON));
    return start_step();
}
int sceUtilityUnloadNetModule(int module)
{
    ++cleanup[module == PSP_NET_MODULE_INET ? 2 : 1];
    return 0;
}
int sceNetInit(int a, int b, int c, int d, int e)
{
    (void)a;
    (void)b;
    (void)c;
    (void)d;
    (void)e;
    return start_step();
}
int sceNetTerm(void)
{
    ++cleanup[3];
    return 0;
}
int sceNetInetInit(void) { return start_step(); }
int sceNetInetTerm(void)
{
    ++cleanup[4];
    return 0;
}
int sceNetResolverInit(void) { return start_step(); }
int sceNetResolverTerm(void)
{
    ++cleanup[5];
    return 0;
}
int sceNetApctlInit(int a, int b)
{
    (void)a;
    (void)b;
    return start_step();
}
int sceNetApctlTerm(void)
{
    ++cleanup[6];
    return 0;
}
int sceNetApctlAddHandler(void (*handler)(int, int, int, int, void *), void *arg)
{
    int rc = start_step();
    assert(handler == ap_event && !arg);
    return rc < 0 ? rc : 7;
}
int sceNetApctlDelHandler(int id)
{
    assert(id == 7);
    ++cleanup[7];
    return 0;
}
int sceUtilityCheckNetParam(int id)
{
    assert(id == 1);
    return start_step();
}
int sceNetApctlConnect(int id)
{
    assert(id == 1);
    return start_step();
}
int sceNetApctlDisconnect(void)
{
    ++cleanup[0];
    return 0;
}
int sceNetResolverCreate(int *id, void *buffer, size_t len)
{
    assert(buffer && len == 1024);
    ++dns_creates;
    *id = 37;
    return 0;
}
int sceNetResolverDelete(int id)
{
    assert(id == 37);
    ++dns_deletes;
    return dns_delete_error ? -42 : 0;
}
int sceNetResolverStartNtoA(int id, const char *name, struct in_addr *address, unsigned int timeout, int retry)
{
    assert(id == 37 && !strcmp(name, "example.test") && timeout == 5 && retry == 2);
    ++dns_lookups;
    if (dns_error) {
        return -42;
    }
    assert(inet_pton(AF_INET, "192.0.2.7", address) == 1);
    return 0;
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
        return SDL_SetError("resolver threads failed");
    }
    return true;
}
void pk_sdl_net_quit(void) { ++net_quits; }

static void test_lifecycle(void)
{
    int i, j;
    for (i = 1; i <= 9; ++i) {
        calls = 0;
        fail_step = i;
        memset(cleanup, 0, sizeof(cleanup));
        assert(!NET_Init());
        assert(strstr(last_error, "PSP could not") != NULL);
        assert(cleanup[0] == 0);
        for (j = 1; j <= 6; ++j) {
            assert(cleanup[j] == (j < i));
        }
        assert(cleanup[7] == (i > 7));
        NET_Quit();
    }
    calls = 0;
    fail_step = 0;
    fail_net_init = 1;
    memset(cleanup, 0, sizeof(cleanup));
    assert(!NET_Init());
    assert(!strcmp(last_error, "resolver threads failed"));
    for (j = 0; j <= 7; ++j) {
        assert(cleanup[j] == 1);
    }
    fail_net_init = 0;
    calls = 0;
    memset(cleanup, 0, sizeof(cleanup));
    assert(NET_Init());
    assert(NET_Init());
    assert(calls == 9 && net_inits == 2);
    ap_event(2, 0, PSP_NET_APCTL_EVENT_ERROR, -42, NULL);
    assert(logs == 1);
    NET_Quit();
    assert(net_quits == 0 && cleanup[0] == 0);
    NET_Quit();
    assert(net_quits == 1);
    for (j = 0; j <= 7; ++j) {
        assert(cleanup[j] == 1);
    }
    NET_Quit();
    assert(net_quits == 1);
}

static void test_resolver(void)
{
    struct addrinfo hints, *info = NULL;
    struct sockaddr_in *address;
    char host[16], port[6], tiny[2];
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    hints.ai_flags = AI_PASSIVE | AI_NUMERICHOST | AI_NUMERICSERV;
    assert(pk_psp_getaddrinfo(NULL, "9090", &hints, &info) == 0);
    address = (struct sockaddr_in *)info->ai_addr;
    assert(info->ai_family == AF_INET && info->ai_socktype == SOCK_DGRAM);
    assert(address->sin_addr.s_addr == htonl(INADDR_ANY) && ntohs(address->sin_port) == 9090);
    assert(pk_psp_getnameinfo(info->ai_addr, info->ai_addrlen, host, sizeof(host), port, sizeof(port), NI_NUMERICHOST | NI_NUMERICSERV) == 0);
    assert(!strcmp(host, "0.0.0.0") && !strcmp(port, "9090"));
    assert(pk_psp_getnameinfo(info->ai_addr, info->ai_addrlen, NULL, 0, tiny, sizeof(tiny), NI_NUMERICSERV) == EAI_OVERFLOW);
    pk_psp_freeaddrinfo(info);
    assert(pk_psp_getaddrinfo("example.test", NULL, &hints, &info) == EAI_NONAME && !info);
    assert(dns_creates == 0);
    assert(pk_psp_getaddrinfo("192.0.2.7", "65536", &hints, &info) == EAI_SERVICE && !info);
    assert(pk_psp_getaddrinfo("192.0.2.7", "1x", &hints, &info) == EAI_SERVICE && !info);
    hints.ai_family = AF_INET6;
    assert(pk_psp_getaddrinfo("192.0.2.7", NULL, &hints, &info) == EAI_FAMILY && !info);
    assert(pk_psp_getaddrinfo("example.test", NULL, NULL, &info) == 0);
    assert(dns_creates == 1 && dns_lookups == 1 && dns_deletes == 1);
    assert(pk_psp_getnameinfo(info->ai_addr, info->ai_addrlen, host, sizeof(host), NULL, 0, NI_NUMERICHOST) == 0);
    assert(!strcmp(host, "192.0.2.7"));
    pk_psp_freeaddrinfo(info);
    dns_error = 1;
    assert(pk_psp_getaddrinfo("example.test", NULL, NULL, &info) == EAI_NONAME && !info);
    assert(dns_creates == 2 && dns_deletes == 2 && logs > 0);
    dns_error = 0;
    dns_delete_error = 1;
    assert(pk_psp_getaddrinfo("example.test", NULL, NULL, &info) == EAI_FAIL && !info);
    assert(dns_creates == 3 && dns_deletes == 3);
}

int main(void)
{
    test_lifecycle();
    test_resolver();
    puts("PSP network adapter tests passed");
    return 0;
}

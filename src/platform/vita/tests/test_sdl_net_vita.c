#ifdef NDEBUG
#undef NDEBUG
#endif
#include <SDL3/SDL.h>
#include <arpa/inet.h>
#include <assert.h>
#include <psp2/net/net.h>
#include <psp2/sysmodule.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char error_text[256];
static int loaded, net_active, ctl_active, net_init_rc, ctl_init_rc, core_failure, net_term_rc;
static int module_loads, module_unloads, net_inits, net_terms, ctl_inits, ctl_terms, core_inits, core_quits;
static int resolver_rc, resolver_destroy_rc;

void SDLCALL SDL_LockSpinlock(SDL_SpinLock *p) { (void)p; }
void SDLCALL SDL_UnlockSpinlock(SDL_SpinLock *p) { (void)p; }
bool SDLCALL SDL_SetError(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(error_text, sizeof(error_text), fmt, ap);
    va_end(ap);
    return false;
}
const char *SDLCALL SDL_GetError(void) { return error_text; }
char *SDLCALL SDL_strdup(const char *s)
{
    size_t n = strlen(s) + 1;
    char *p = malloc(n);
    if (p) {
        memcpy(p, s, n);
    }
    return p;
}
void SDLCALL SDL_free(void *p) { free(p); }
void SDLCALL SDL_Log(const char *fmt, ...) { (void)fmt; }
int sceSysmoduleIsLoaded(int id)
{
    (void)id;
    return loaded ? 0 : SCE_SYSMODULE_ERROR_UNLOADED;
}
int sceSysmoduleLoadModule(int id)
{
    (void)id;
    loaded = 1;
    ++module_loads;
    return 0;
}
int sceSysmoduleUnloadModule(int id)
{
    (void)id;
    loaded = 0;
    ++module_unloads;
    return 0;
}
int sceNetInit(SceNetInitParam *p)
{
    ++net_inits;
    assert(p->memory && p->size > 0);
    if (net_init_rc) {
        return net_init_rc;
    }
    net_active = 1;
    return 0;
}
int sceNetTerm(void)
{
    ++net_terms;
    if (net_term_rc) {
        return net_term_rc;
    }
    net_active = 0;
    return 0;
}
int sceNetCtlInit(void)
{
    ++ctl_inits;
    if (ctl_init_rc) {
        return ctl_init_rc;
    }
    ctl_active = 1;
    return 0;
}
void sceNetCtlTerm(void)
{
    ++ctl_terms;
    ctl_active = 0;
}
bool SDLCALL pk_vita_sdl_net_init(void)
{
    ++core_inits;
    if (core_failure) {
        return SDL_SetError("core failure");
    }
    return true;
}
void SDLCALL pk_vita_sdl_net_quit(void) { ++core_quits; }
int sceNetResolverCreate(const char *n, void *p, int f)
{
    (void)n;
    (void)p;
    (void)f;
    return 42;
}
int sceNetResolverStartNtoa(int r, const char *h, SceNetInAddr *a, int t, int q, int f)
{
    (void)r;
    (void)h;
    (void)t;
    (void)q;
    (void)f;
    a->s_addr = htonl(0x7f000001);
    return resolver_rc;
}
int sceNetResolverDestroy(int r)
{
    assert(r == 42);
    return resolver_destroy_rc;
}
int sceNetInetPton(int af, const char *s, void *p) { return inet_pton(af, s, p); }
const char *sceNetInetNtop(int af, const void *p, char *s, unsigned int n) { return inet_ntop(af, p, s, n); }

#include "../sdl_net_vita.c"

extern int mock_epoll_failure, mock_epoll_destroy_failure;
static void test_sockets(void)
{
    struct addrinfo hints = { 0 }, *addr = NULL;
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_DGRAM;
    hints.ai_flags = AI_PASSIVE;
    assert(pk_vita_getaddrinfo("127.0.0.1", "0", &hints, &addr) == 0);
    int server = pk_vita_socket(AF_INET, SOCK_DGRAM, 0), client = pk_vita_socket(AF_INET, SOCK_DGRAM, 0);
    assert(server >= 0 && client >= 0 && pk_vita_nonblocking(server) == 0);
    assert(pk_vita_bind(server, addr->ai_addr, addr->ai_addrlen) == 0);
    struct sockaddr_in bound;
    socklen_t len = sizeof(bound);
    assert(getsockname(server, (struct sockaddr *)&bound, &len) == 0);
    char buf[32], host[32], service[16];
    assert(pk_vita_recv(server, buf, sizeof(buf)) < 0 && pk_vita_would_block(pk_vita_last_error()));
    assert(pk_vita_sendto(client, "ping", 4, 0, (struct sockaddr *)&bound, len) == 4);
    struct pollfd fds[2] = { { server, POLLIN, 0 }, { server, POLLIN, 0 } };
    mock_epoll_failure = 1;
    assert(pk_vita_poll(fds, 2, 0) == -1 && pk_vita_last_error() == (int)0x80410109u);
    mock_epoll_destroy_failure = 1;
    assert(pk_vita_poll(fds, 2, 0) == -1 && pk_vita_last_error() == (int)0x80410109u);
    mock_epoll_failure = 0;
    assert(pk_vita_poll(fds, 2, 0) == -1 && pk_vita_last_error() == (int)0x80410116u);
    mock_epoll_destroy_failure = 0;
    assert(pk_vita_poll(fds, 2, 1000) == 2 && (fds[0].revents & POLLIN) && (fds[1].revents & POLLIN));
    struct sockaddr_storage from;
    socklen_t fromlen = sizeof(from);
    assert(pk_vita_recvfrom(server, buf, sizeof(buf), 0, (struct sockaddr *)&from, &fromlen) == 4);
    assert(!memcmp(buf, "ping", 4));
    assert(pk_vita_getnameinfo((struct sockaddr *)&from, fromlen, host, sizeof(host), service, sizeof(service), 0) == 0);
    assert(!strcmp(host, "127.0.0.1") && atoi(service) > 0);
    pk_vita_close(client);
    pk_vita_close(server);
    pk_vita_freeaddrinfo(addr);
    hints.ai_socktype = SOCK_STREAM;
    assert(pk_vita_getaddrinfo("127.0.0.1", "0", &hints, &addr) == 0);
    server = pk_vita_socket(AF_INET, SOCK_STREAM, 0);
    assert(pk_vita_bind(server, addr->ai_addr, addr->ai_addrlen) == 0 && pk_vita_listen(server, 4) == 0);
    len = sizeof(bound);
    assert(getsockname(server, (struct sockaddr *)&bound, &len) == 0);
    client = pk_vita_socket(AF_INET, SOCK_STREAM, 0);
    assert(pk_vita_connect(client, (struct sockaddr *)&bound, len) == 0);
    fromlen = sizeof(from);
    int peer = pk_vita_accept(server, (struct sockaddr *)&from, &fromlen);
    assert(peer >= 0 && pk_vita_send(client, "ok", 2) == 2 && pk_vita_recv(peer, buf, sizeof(buf)) == 2 && !memcmp(buf, "ok", 2));
    pk_vita_close(peer);
    pk_vita_close(client);
    pk_vita_close(server);
    pk_vita_freeaddrinfo(addr);
    assert(pk_vita_getaddrinfo("not-numeric", "1", &hints, &addr) == EAI_NONAME);
    assert(pk_vita_getaddrinfo("127.0.0.1", "65536", &hints, &addr) == EAI_SERVICE);
}

int main(void)
{
    assert(NET_Init());
    assert(NET_Init());
    assert(net_inits == 1 && ctl_inits == 1 && core_inits == 1);
    NET_Quit();
    assert(net_active && ctl_active && !core_quits);
    NET_Quit();
    assert(!net_active && !ctl_active && core_quits == 1 && net_terms == 1 && module_unloads == 1);
    NET_Quit();
    assert(net_terms == 1);
    net_init_rc = -42;
    assert(!NET_Init());
    assert(strstr(SDL_GetError(), "sceNetInit"));
    assert(!loaded && net_terms == 1);
    net_init_rc = 0;
    ctl_init_rc = -43;
    assert(!NET_Init());
    assert(strstr(SDL_GetError(), "sceNetCtlInit"));
    assert(!loaded && !net_active && net_terms == 2);
    ctl_init_rc = 0;
    core_failure = 1;
    assert(!NET_Init());
    assert(strstr(SDL_GetError(), "core failure"));
    assert(!loaded && !net_active && !ctl_active);
    core_failure = 0;
    loaded = net_active = ctl_active = 1;
    net_init_rc = (int)0x80410110u;
    ctl_init_rc = (int)0x80412102u;
    assert(NET_Init());
    NET_Quit();
    assert(loaded && net_active && ctl_active);
    net_init_rc = ctl_init_rc = 0;
    loaded = net_active = ctl_active = 0;
    assert(NET_Init());
    NET_Quit();
    struct addrinfo hints = { 0 }, *out = NULL;
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    assert(pk_vita_resolve("example.test", &hints, &out) == 0 && out);
    pk_vita_freeaddrinfo(out);
    resolver_rc = -123;
    out = NULL;
    assert(pk_vita_resolve("example.test", &hints, &out) < 0 && !out && strstr(SDL_GetError(), "DNS lookup failed"));
    resolver_rc = 0;
    resolver_destroy_rc = -44;
    assert(pk_vita_resolve("example.test", &hints, &out) < 0 && !out && strstr(SDL_GetError(), "resolver destruction failed"));
    resolver_destroy_rc = 0;
    test_sockets();
    assert(NET_Init());
    net_term_rc = -44;
    NET_Quit();
    assert(loaded && net_active && !ctl_active && net_memory);
    assert(!NET_Init() && strstr(SDL_GetError(), "shutdown failed"));
    puts("Vita lifecycle and resolver tests passed");
    return 0;
}

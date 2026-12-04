#include "sdl_net_vita_native.h"
#include <SDL3/SDL.h>
#include <arpa/inet.h>
#include <limits.h>
#include <netinet/in.h>
#include <psp2/net/net.h>
#include <stdlib.h>
#include <string.h>

/* Socket errors are per-thread, as in SceNet. Preserve the actual SDK code. */
static int fail(int rc)
{
    *sceNetErrnoLoc() = rc;
    return -1;
}
int pk_vita_last_error(void) { return *sceNetErrnoLoc(); }
int pk_vita_would_block(int err)
{
    unsigned int code = (unsigned int)err & 0xffu;
    return code == SCE_NET_EWOULDBLOCK || code == SCE_NET_EINPROGRESS || code == SCE_NET_EALREADY;
}
char *pk_vita_error_string(int err)
{
    char buf[64];
    SDL_snprintf(buf, sizeof(buf), "SceNet error 0x%08x", (unsigned int)err);
    return SDL_strdup(buf);
}

static int to_native(const struct sockaddr *addr, socklen_t len, SceNetSockaddrIn *out)
{
    const struct sockaddr_in *in = (const struct sockaddr_in *)addr;
    if (!addr || len < sizeof(*in) || addr->sa_family != AF_INET) {
        return fail((int)SCE_NET_ERROR_EINVAL);
    }
    memset(out, 0, sizeof(*out));
    out->sin_len = sizeof(*out);
    out->sin_family = SCE_NET_AF_INET;
    out->sin_port = in->sin_port;
    out->sin_addr.s_addr = in->sin_addr.s_addr;
    return 0;
}
static void from_native(const SceNetSockaddrIn *in, struct sockaddr *addr, socklen_t *len)
{
    struct sockaddr_in out;
    memset(&out, 0, sizeof(out));
#ifdef __vita__
    out.sin_len = sizeof(out);
#endif
    out.sin_family = AF_INET;
    out.sin_port = in->sin_port;
    out.sin_addr.s_addr = in->sin_addr.s_addr;
    if (*len > sizeof(out)) {
        *len = sizeof(out);
    }
    memcpy(addr, &out, *len);
    *len = sizeof(out);
}
int pk_vita_socket(int family, int type, int protocol)
{
    if (family != AF_INET || (type != SOCK_STREAM && type != SOCK_DGRAM)) {
        return fail((int)SCE_NET_ERROR_EAFNOSUPPORT);
    }
    int rc = sceNetSocket("SDL3_net", SCE_NET_AF_INET, type == SOCK_STREAM ? SCE_NET_SOCK_STREAM : SCE_NET_SOCK_DGRAM, protocol);
    return rc < 0 ? fail(rc) : rc;
}
int pk_vita_close(int fd)
{
    int rc = sceNetSocketClose(fd);
    return rc < 0 ? fail(rc) : 0;
}
int pk_vita_bind(int fd, const struct sockaddr *addr, socklen_t len)
{
    SceNetSockaddrIn in;
    if (to_native(addr, len, &in)) {
        return -1;
    }
    int rc = sceNetBind(fd, (const SceNetSockaddr *)&in, sizeof(in));
    return rc < 0 ? fail(rc) : 0;
}
int pk_vita_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    SceNetSockaddrIn in;
    if (to_native(addr, len, &in)) {
        return -1;
    }
    int rc = sceNetConnect(fd, (const SceNetSockaddr *)&in, sizeof(in));
    return rc < 0 ? fail(rc) : 0;
}
int pk_vita_listen(int fd, int backlog)
{
    int rc = sceNetListen(fd, backlog);
    return rc < 0 ? fail(rc) : 0;
}
int pk_vita_accept(int fd, struct sockaddr *addr, socklen_t *len)
{
    SceNetSockaddrIn in;
    unsigned int n = sizeof(in);
    int rc = sceNetAccept(fd, (SceNetSockaddr *)&in, &n);
    if (rc < 0) {
        return fail(rc);
    }
    if (addr && len) {
        from_native(&in, addr, len);
    }
    return rc;
}
int pk_vita_send(int fd, const void *buf, size_t len)
{
    int rc = sceNetSend(fd, buf, (unsigned int)len, 0);
    return rc < 0 ? fail(rc) : rc;
}
int pk_vita_recv(int fd, void *buf, size_t len)
{
    int rc = sceNetRecv(fd, buf, (unsigned int)len, 0);
    return rc < 0 ? fail(rc) : rc;
}
int pk_vita_sendto(int fd, const void *buf, size_t len, int flags, const struct sockaddr *addr, socklen_t addrlen)
{
    SceNetSockaddrIn in;
    if (to_native(addr, addrlen, &in)) {
        return -1;
    }
    int rc = sceNetSendto(fd, buf, (unsigned int)len, flags, (const SceNetSockaddr *)&in, sizeof(in));
    return rc < 0 ? fail(rc) : rc;
}
int pk_vita_recvfrom(int fd, void *buf, size_t len, int flags, struct sockaddr *addr, socklen_t *addrlen)
{
    SceNetSockaddrIn in;
    unsigned int n = sizeof(in);
    int rc = sceNetRecvfrom(fd, buf, (unsigned int)len, flags, (SceNetSockaddr *)&in, &n);
    if (rc < 0) {
        return fail(rc);
    }
    if (addr && addrlen) {
        from_native(&in, addr, addrlen);
    }
    return rc;
}
static int option(int name)
{
    if (name == SO_REUSEADDR) {
        return SCE_NET_SO_REUSEADDR;
    }
    if (name == SO_BROADCAST) {
        return SCE_NET_SO_BROADCAST;
    }
    if (name == SO_ERROR) {
        return SCE_NET_SO_ERROR;
    }
    return -1;
}
int pk_vita_setsockopt(int fd, int level, int name, const void *value, socklen_t len)
{
    int opt = option(name);
    if (level != SOL_SOCKET || opt < 0) {
        return fail((int)SCE_NET_ERROR_ENOPROTOOPT);
    }
    int rc = sceNetSetsockopt(fd, SCE_NET_SOL_SOCKET, opt, value, len);
    return rc < 0 ? fail(rc) : 0;
}
int pk_vita_getsockopt(int fd, int level, int name, void *value, socklen_t *len)
{
    int opt = option(name);
    if (level != SOL_SOCKET || opt < 0) {
        return fail((int)SCE_NET_ERROR_ENOPROTOOPT);
    }
    unsigned int n = *len;
    int rc = sceNetGetsockopt(fd, SCE_NET_SOL_SOCKET, opt, value, &n);
    *len = n;
    return rc < 0 ? fail(rc) : 0;
}
int pk_vita_nonblocking(int fd)
{
    int one = 1;
    int rc = sceNetSetsockopt(fd, SCE_NET_SOL_SOCKET, SCE_NET_SO_NBIO, &one, sizeof(one));
    return rc < 0 ? fail(rc) : 0;
}

int pk_vita_poll(struct pollfd *fds, unsigned int count, int timeout)
{
    if (!count) {
        if (timeout > 0) {
            SDL_Delay((Uint32)timeout);
        }
        return 0;
    }
    if (count > INT_MAX / sizeof(SceNetEpollEvent)) {
        return fail((int)SCE_NET_ERROR_EINVAL);
    }
    SceNetEpollEvent *events = SDL_calloc(count, sizeof(*events));
    if (!events) {
        return fail((int)SCE_NET_ERROR_ENOMEM);
    }
    int ep = sceNetEpollCreate("SDL3_net", 0), result = -1;
    if (ep < 0) {
        fail(ep);
        goto done;
    }
    for (unsigned int i = 0; i < count; ++i) {
        fds[i].revents = 0;
        if (fds[i].fd < 0) {
            continue;
        }
        bool duplicate = false;
        unsigned int mask = 0;
        for (unsigned int j = 0; j < count; ++j) {
            if (fds[j].fd != fds[i].fd) {
                continue;
            }
            if (j < i) {
                duplicate = true;
            }
            if (fds[j].events & POLLIN) {
                mask |= SCE_NET_EPOLLIN;
            }
            if (fds[j].events & POLLOUT) {
                mask |= SCE_NET_EPOLLOUT;
            }
        }
        if (duplicate) {
            continue;
        }
        SceNetEpollEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.events = mask;
        ev.data.fd = fds[i].fd;
        int rc = sceNetEpollControl(ep, SCE_NET_EPOLL_CTL_ADD, fds[i].fd, &ev);
        if (rc < 0) {
            fail(rc);
            goto close_ep;
        }
    }
    int wait_us = timeout < 0 ? -1 : (timeout > INT_MAX / 1000 ? INT_MAX : timeout * 1000);
    int rc = sceNetEpollWait(ep, events, (int)count, wait_us);
    if (rc < 0) {
        fail(rc);
        goto close_ep;
    }
    for (int i = 0; i < rc; ++i) {
        for (unsigned int j = 0; j < count; ++j) {
            if (fds[j].fd != events[i].data.fd) {
                continue;
            }
            if ((events[i].events & SCE_NET_EPOLLIN) && (fds[j].events & POLLIN)) {
                fds[j].revents |= POLLIN;
            }
            if ((events[i].events & SCE_NET_EPOLLOUT) && (fds[j].events & POLLOUT)) {
                fds[j].revents |= POLLOUT;
            }
            if (events[i].events & SCE_NET_EPOLLERR) {
                fds[j].revents |= POLLERR;
            }
            if (events[i].events & SCE_NET_EPOLLHUP) {
                fds[j].revents |= POLLHUP;
            }
        }
    }
    result = 0;
    for (unsigned int i = 0; i < count; ++i) {
        if (fds[i].revents) {
            ++result;
        }
    }
close_ep:
{
    bool had_error = result < 0;
    int saved_error = pk_vita_last_error();
    int destroy_rc = sceNetEpollDestroy(ep);
    if (destroy_rc < 0) {
        SDL_Log("SDL3_net: Vita poll cleanup failed: 0x%08x", (unsigned int)destroy_rc);
        if (!had_error) {
            result = fail(destroy_rc);
        }
    }
    if (had_error) {
        *sceNetErrnoLoc() = saved_error;
    }
}
done:
    SDL_free(events);
    return result;
}

int pk_vita_getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **out)
{
    *out = NULL;
    if (hints && hints->ai_family != AF_INET && hints->ai_family != AF_UNSPEC) {
        return EAI_FAMILY;
    }
    int type = hints ? hints->ai_socktype : SOCK_STREAM;
    if (type != SOCK_STREAM && type != SOCK_DGRAM) {
        return EAI_SOCKTYPE;
    }
    unsigned int port = 0;
    if (service) {
        if (!*service) {
            return EAI_SERVICE;
        }
        for (const char *p = service; *p; ++p) {
            if (*p < '0' || *p > '9' || port > 6553 || (port == 6553 && *p > '5')) {
                return EAI_SERVICE;
            }
            port = port * 10 + (unsigned int)(*p - '0');
        }
    }
    SceNetInAddr ip;
    ip.s_addr = sceNetHtonl(node ? SCE_NET_INADDR_LOOPBACK : ((hints && (hints->ai_flags & AI_PASSIVE)) ? SCE_NET_INADDR_ANY : SCE_NET_INADDR_LOOPBACK));
    if (node && sceNetInetPton(SCE_NET_AF_INET, node, &ip) != 1) {
        return EAI_NONAME;
    }
    struct addrinfo *ai = SDL_calloc(1, sizeof(*ai));
    struct sockaddr_in *sin = SDL_calloc(1, sizeof(*sin));
    if (!ai || !sin) {
        SDL_free(ai);
        SDL_free(sin);
        return EAI_MEMORY;
    }
#ifdef __vita__
    sin->sin_len = sizeof(*sin);
#endif
    sin->sin_family = AF_INET;
    sin->sin_port = sceNetHtons((unsigned short)port);
    sin->sin_addr.s_addr = ip.s_addr;
    ai->ai_family = AF_INET;
    ai->ai_socktype = type;
    ai->ai_protocol = 0;
    ai->ai_addrlen = sizeof(*sin);
    ai->ai_addr = (struct sockaddr *)sin;
    *out = ai;
    return 0;
}
void pk_vita_freeaddrinfo(struct addrinfo *ai)
{
    while (ai) {
        struct addrinfo *next = ai->ai_next;
        SDL_free(ai->ai_addr);
        SDL_free(ai);
        ai = next;
    }
}
int pk_vita_getnameinfo(const struct sockaddr *sa, socklen_t len, char *host, socklen_t hostlen, char *serv, socklen_t servlen, int flags)
{
    (void)flags;
    if (!sa || len < sizeof(struct sockaddr_in) || sa->sa_family != AF_INET) {
        return EAI_FAMILY;
    }
    const struct sockaddr_in *in = (const struct sockaddr_in *)sa;
    if (host && !sceNetInetNtop(SCE_NET_AF_INET, &in->sin_addr.s_addr, host, hostlen)) {
        return EAI_OVERFLOW;
    }
    if (serv && (SDL_snprintf(serv, servlen, "%u", (unsigned int)sceNetNtohs(in->sin_port)) >= (int)servlen)) {
        return EAI_OVERFLOW;
    }
    return 0;
}

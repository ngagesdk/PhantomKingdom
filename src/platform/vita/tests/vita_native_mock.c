#include <SDL3/SDL.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <psp2/net/net.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

void *SDLCALL SDL_calloc(size_t n, size_t s) { return calloc(n, s); }
int SDLCALL SDL_snprintf(char *buf, size_t size, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, size, fmt, ap);
    va_end(ap);
    return n;
}
void SDLCALL SDL_Delay(Uint32 ms) { (void)ms; }
static int net_errno;
int *sceNetErrnoLoc(void) { return &net_errno; }
static int result(int r)
{
    if (r >= 0) {
        return r;
    }
    if (errno == EAGAIN) {
        return (int)0x80410123u;
    }
    if (errno == EINPROGRESS) {
        return (int)0x80410124u;
    }
    return (int)0x80410116u;
}
static void in(const SceNetSockaddr *a, struct sockaddr_in *s)
{
    const SceNetSockaddrIn *p = (const SceNetSockaddrIn *)a;
    memset(s, 0, sizeof(*s));
    s->sin_family = AF_INET;
    s->sin_port = p->sin_port;
    s->sin_addr.s_addr = p->sin_addr.s_addr;
}
static void out(const struct sockaddr_in *s, SceNetSockaddr *a, unsigned int *n)
{
    SceNetSockaddrIn *p = (SceNetSockaddrIn *)a;
    memset(p, 0, sizeof(*p));
    p->sin_len = sizeof(*p);
    p->sin_family = SCE_NET_AF_INET;
    p->sin_port = s->sin_port;
    p->sin_addr.s_addr = s->sin_addr.s_addr;
    *n = sizeof(*p);
}
unsigned int sceNetHtonl(unsigned int n) { return htonl(n); }
unsigned short sceNetHtons(unsigned short n) { return htons(n); }
unsigned short sceNetNtohs(unsigned short n) { return ntohs(n); }
int sceNetSocket(const char *n, int f, int t, int p)
{
    (void)n;
    (void)f;
    return result(socket(AF_INET, t, p));
}
int sceNetSocketClose(int fd) { return result(close(fd)); }
int sceNetBind(int fd, const SceNetSockaddr *a, unsigned int n)
{
    struct sockaddr_in s;
    (void)n;
    in(a, &s);
    return result(bind(fd, (struct sockaddr *)&s, sizeof(s)));
}
int sceNetConnect(int fd, const SceNetSockaddr *a, unsigned int n)
{
    struct sockaddr_in s;
    (void)n;
    in(a, &s);
    return result(connect(fd, (struct sockaddr *)&s, sizeof(s)));
}
int sceNetListen(int fd, int n) { return result(listen(fd, n)); }
int sceNetAccept(int fd, SceNetSockaddr *a, unsigned int *n)
{
    struct sockaddr_in s;
    socklen_t len = sizeof(s);
    int rc = accept(fd, (struct sockaddr *)&s, &len);
    if (rc >= 0) {
        out(&s, a, n);
    }
    return result(rc);
}
int sceNetSend(int fd, const void *b, unsigned int n, int f) { return result((int)send(fd, b, n, f)); }
int sceNetRecv(int fd, void *b, unsigned int n, int f) { return result((int)recv(fd, b, n, f)); }
int sceNetSendto(int fd, const void *b, unsigned int n, int f, const SceNetSockaddr *a, unsigned int l)
{
    struct sockaddr_in s;
    (void)l;
    in(a, &s);
    return result((int)sendto(fd, b, n, f, (struct sockaddr *)&s, sizeof(s)));
}
int sceNetRecvfrom(int fd, void *b, unsigned int n, int f, SceNetSockaddr *a, unsigned int *l)
{
    struct sockaddr_in s;
    socklen_t len = sizeof(s);
    int rc = recvfrom(fd, b, n, f, (struct sockaddr *)&s, &len);
    if (rc >= 0) {
        out(&s, a, l);
    }
    return result(rc);
}
int sceNetSetsockopt(int fd, int level, int opt, const void *v, unsigned int n)
{
    (void)level;
    if (opt == SCE_NET_SO_NBIO) {
        return result(fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK));
    }
    if (opt == SCE_NET_SO_REUSEADDR) {
        opt = SO_REUSEADDR;
    } else if (opt == SCE_NET_SO_BROADCAST) {
        opt = SO_BROADCAST;
    }
    return result(setsockopt(fd, SOL_SOCKET, opt, v, n));
}
int sceNetGetsockopt(int fd, int level, int opt, void *v, unsigned int *n)
{
    (void)level;
    (void)opt;
    socklen_t len = *n;
    int rc = getsockopt(fd, SOL_SOCKET, SO_ERROR, v, &len);
    *n = len;
    return result(rc);
}
static struct pollfd pfds[128];
static int npfds;
int mock_epoll_failure, mock_epoll_destroy_failure;
int sceNetEpollCreate(const char *n, int f)
{
    (void)n;
    (void)f;
    npfds = 0;
    return 55;
}
int sceNetEpollControl(int ep, int op, int fd, SceNetEpollEvent *e)
{
    (void)ep;
    (void)op;
    if (mock_epoll_failure) {
        return (int)0x80410109u;
    }
    pfds[npfds].fd = fd;
    pfds[npfds].events = ((e->events & SCE_NET_EPOLLIN) ? POLLIN : 0) | ((e->events & SCE_NET_EPOLLOUT) ? POLLOUT : 0);
    ++npfds;
    return 0;
}
int sceNetEpollWait(int ep, SceNetEpollEvent *events, int count, int us)
{
    (void)ep;
    int rc = poll(pfds, npfds, us < 0 ? -1 : (us + 999) / 1000);
    if (rc <= 0) {
        return result(rc);
    }
    int n = 0;
    for (int i = 0; i < npfds && n < count; ++i) {
        if (!pfds[i].revents) {
            continue;
        }
        events[n].data.fd = pfds[i].fd;
        events[n].events = ((pfds[i].revents & POLLIN) ? SCE_NET_EPOLLIN : 0) | ((pfds[i].revents & POLLOUT) ? SCE_NET_EPOLLOUT : 0) | ((pfds[i].revents & POLLERR) ? SCE_NET_EPOLLERR : 0) | ((pfds[i].revents & POLLHUP) ? SCE_NET_EPOLLHUP : 0);
        ++n;
    }
    return n;
}
int sceNetEpollDestroy(int ep)
{
    (void)ep;
    net_errno = 123;
    return mock_epoll_destroy_failure ? (int)0x80410116u : 0;
}

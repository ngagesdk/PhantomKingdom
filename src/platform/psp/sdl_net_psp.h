/* SPDX-License-Identifier: MIT */
#ifndef PK_SDL_NET_PSP_H
#define PK_SDL_NET_PSP_H

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pspnet_inet.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>

struct addrinfo
{
    int ai_flags, ai_family, ai_socktype, ai_protocol;
    socklen_t ai_addrlen;
    struct sockaddr *ai_addr;
    char *ai_canonname;
    struct addrinfo *ai_next;
};

#define AI_PASSIVE     1
#define AI_NUMERICHOST 2
#define AI_NUMERICSERV 4
#define NI_NUMERICHOST 1
#define NI_NUMERICSERV 2
#define EAI_SYSTEM     -1
#define EAI_NONAME     -2
#define EAI_MEMORY     -3
#define EAI_FAMILY     -4
#define EAI_SERVICE    -5
#define EAI_FAIL       -6
#define EAI_OVERFLOW   -7

int pk_psp_getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **result);
int pk_psp_getnameinfo(const struct sockaddr *addr, socklen_t addrlen, char *host, socklen_t hostlen, char *service, socklen_t servicelen, int flags);
void pk_psp_freeaddrinfo(struct addrinfo *info);
const char *pk_psp_gai_strerror(int error);

#define getaddrinfo    pk_psp_getaddrinfo
#define getnameinfo    pk_psp_getnameinfo
#define freeaddrinfo   pk_psp_freeaddrinfo
#define gai_strerror   pk_psp_gai_strerror
#define socket         sceNetInetSocket
#define connect        sceNetInetConnect
#define bind           sceNetInetBind
#define listen         sceNetInetListen
#define accept         sceNetInetAccept
#define getsockopt     sceNetInetGetsockopt
#define setsockopt     sceNetInetSetsockopt
#define recvfrom       sceNetInetRecvfrom
#define sendto         sceNetInetSendto
#define close          sceNetInetClose
#define poll           sceNetInetPoll
#define pollfd         SceNetInetPollfd
#define POLLIN         SCE_NET_INET_POLLIN
#define POLLOUT        SCE_NET_INET_POLLOUT
#define POLLERR        SCE_NET_INET_POLLERR
#define POLLHUP        SCE_NET_INET_POLLHUP
#define POLLNVAL       SCE_NET_INET_POLLNVAL
#define read(s, b, n)  sceNetInetRecv((s), (b), (n), 0)
#define write(s, b, n) sceNetInetSend((s), (b), (n), 0)

#endif

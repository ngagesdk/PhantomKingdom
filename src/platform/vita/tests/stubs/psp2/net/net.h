#pragma once
#include <stddef.h>
typedef struct
{
    void *memory;
    int size;
    int flags;
} SceNetInitParam;
typedef struct
{
    unsigned int s_addr;
} SceNetInAddr;
#define SCE_NET_AF_INET 2
int sceNetInit(SceNetInitParam *);
int sceNetTerm(void);
int sceNetResolverCreate(const char *, void *, int);
int sceNetResolverStartNtoa(int, const char *, SceNetInAddr *, int, int, int);
int sceNetResolverDestroy(int);
int sceNetInetPton(int, const char *, void *);
const char *sceNetInetNtop(int, const void *, char *, unsigned int);
typedef struct
{
    unsigned char sin_len, sin_family;
    unsigned short sin_port;
    SceNetInAddr sin_addr;
    unsigned short sin_vport;
    char sin_zero[6];
} SceNetSockaddrIn;
typedef struct
{
    unsigned char sa_len, sa_family;
    char data[14];
} SceNetSockaddr;
typedef struct
{
    unsigned int events, reserved, system[4];
    union
    {
        int fd;
        void *ptr;
        unsigned long long u64;
    } data;
} SceNetEpollEvent;
#define SCE_NET_EWOULDBLOCK        35
#define SCE_NET_EINPROGRESS        36
#define SCE_NET_EALREADY           37
#define SCE_NET_ERROR_EINVAL       0x80410116u
#define SCE_NET_ERROR_ENOMEM       0x8041010cu
#define SCE_NET_ERROR_EAFNOSUPPORT 0x8041012fu
#define SCE_NET_ERROR_ENOPROTOOPT  0x8041012au
#define SCE_NET_SOCK_STREAM        1
#define SCE_NET_SOCK_DGRAM         2
#define SCE_NET_SOL_SOCKET         0xffff
#define SCE_NET_SO_REUSEADDR       4
#define SCE_NET_SO_BROADCAST       32
#define SCE_NET_SO_ERROR           0x1007
#define SCE_NET_SO_NBIO            0x1100
#define SCE_NET_EPOLLIN            1
#define SCE_NET_EPOLLOUT           2
#define SCE_NET_EPOLLERR           8
#define SCE_NET_EPOLLHUP           16
#define SCE_NET_EPOLL_CTL_ADD      1
#define SCE_NET_INADDR_ANY         0u
#define SCE_NET_INADDR_LOOPBACK    0x7f000001u
int *sceNetErrnoLoc(void);
int sceNetSocket(const char *, int, int, int);
int sceNetSocketClose(int);
int sceNetBind(int, const SceNetSockaddr *, unsigned int);
int sceNetConnect(int, const SceNetSockaddr *, unsigned int);
int sceNetListen(int, int);
int sceNetAccept(int, SceNetSockaddr *, unsigned int *);
int sceNetSend(int, const void *, unsigned int, int);
int sceNetRecv(int, void *, unsigned int, int);
int sceNetSendto(int, const void *, unsigned int, int, const SceNetSockaddr *, unsigned int);
int sceNetRecvfrom(int, void *, unsigned int, int, SceNetSockaddr *, unsigned int *);
int sceNetSetsockopt(int, int, int, const void *, unsigned int);
int sceNetGetsockopt(int, int, int, void *, unsigned int *);
int sceNetEpollCreate(const char *, int);
int sceNetEpollControl(int, int, int, SceNetEpollEvent *);
int sceNetEpollWait(int, SceNetEpollEvent *, int, int);
int sceNetEpollDestroy(int);
unsigned int sceNetHtonl(unsigned int);
unsigned short sceNetHtons(unsigned short);
unsigned short sceNetNtohs(unsigned short);

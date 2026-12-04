/* SPDX-License-Identifier: MIT */
#include "sdl_net_psp.h"
#include <SDL3/SDL.h>
#include <SDL3_net/SDL_net.h>
#include <limits.h>
#include <pspnet.h>
#include <pspnet_apctl.h>
#include <pspnet_resolver.h>
#include <psputility_netmodules.h>
#include <psputility_netparam.h>
#include <stdlib.h>

extern bool SDLCALL pk_sdl_net_init(void);
extern void SDLCALL pk_sdl_net_quit(void);

static SDL_SpinLock net_lock;
static unsigned int net_refs;
static int init_stage;
static int ap_handler = -1;
static bool ap_started;

static void ap_event(int old_state, int new_state, int event, int error, void *userdata)
{
    (void)old_state;
    (void)new_state;
    (void)userdata;
    if (event == PSP_NET_APCTL_EVENT_ERROR) {
        SDL_Log("SDL3_net: PSP Wi-Fi connection 1 failed: 0x%08x; check Network Settings and the access point", (unsigned int)error);
    }
}

static void shutdown_network(void)
{
    int rc;
    if (ap_started) {
        rc = sceNetApctlDisconnect();
        if (rc < 0) {
            SDL_Log("SDL3_net: PSP disconnect failed: 0x%08x", (unsigned int)rc);
        }
        ap_started = false;
    }
    if (ap_handler >= 0) {
        rc = sceNetApctlDelHandler(ap_handler);
        if (rc < 0) {
            SDL_Log("SDL3_net: PSP Wi-Fi handler removal failed: 0x%08x", (unsigned int)rc);
        }
        ap_handler = -1;
    }
    if (init_stage >= 6 && (rc = sceNetApctlTerm()) < 0) {
        SDL_Log("SDL3_net: PSP apctl shutdown failed: 0x%08x", (unsigned int)rc);
    }
    if (init_stage >= 5 && (rc = sceNetResolverTerm()) < 0) {
        SDL_Log("SDL3_net: PSP resolver shutdown failed: 0x%08x", (unsigned int)rc);
    }
    if (init_stage >= 4 && (rc = sceNetInetTerm()) < 0) {
        SDL_Log("SDL3_net: PSP inet shutdown failed: 0x%08x", (unsigned int)rc);
    }
    if (init_stage >= 3 && (rc = sceNetTerm()) < 0) {
        SDL_Log("SDL3_net: PSP network shutdown failed: 0x%08x", (unsigned int)rc);
    }
    if (init_stage >= 2 && (rc = sceUtilityUnloadNetModule(PSP_NET_MODULE_INET)) < 0) {
        SDL_Log("SDL3_net: PSP inet module unload failed: 0x%08x", (unsigned int)rc);
    }
    if (init_stage >= 1 && (rc = sceUtilityUnloadNetModule(PSP_NET_MODULE_COMMON)) < 0) {
        SDL_Log("SDL3_net: PSP common module unload failed: 0x%08x", (unsigned int)rc);
    }
    init_stage = 0;
}

static bool start_network(void)
{
    int rc;
    const char *step = "load common module";
    if ((rc = sceUtilityLoadNetModule(PSP_NET_MODULE_COMMON)) < 0) {
        goto failed;
    }
    init_stage = 1;
    step = "load inet module";
    if ((rc = sceUtilityLoadNetModule(PSP_NET_MODULE_INET)) < 0) {
        goto failed;
    }
    init_stage = 2;
    step = "initialize network";
    if ((rc = sceNetInit(0x20000, 0x20, 0x1000, 0x20, 0x1000)) < 0) {
        goto failed;
    }
    init_stage = 3;
    step = "initialize inet";
    if ((rc = sceNetInetInit()) < 0) {
        goto failed;
    }
    init_stage = 4;
    step = "initialize resolver";
    if ((rc = sceNetResolverInit()) < 0) {
        goto failed;
    }
    init_stage = 5;
    step = "initialize access point";
    if ((rc = sceNetApctlInit(0x1600, 0x42)) < 0) {
        goto failed;
    }
    init_stage = 6;
    step = "register Wi-Fi error handler";
    if ((rc = sceNetApctlAddHandler(ap_event, NULL)) < 0) {
        goto failed;
    }
    ap_handler = rc;
    step = "find Wi-Fi connection 1 (configure it in PSP Network Settings)";
    if ((rc = sceUtilityCheckNetParam(1)) < 0) {
        goto failed;
    }
    step = "connect Wi-Fi connection 1";
    if ((rc = sceNetApctlConnect(1)) < 0) {
        goto failed;
    }
    ap_started = true;
    return true;
failed:
    SDL_SetError("SDL3_net: PSP could not %s: 0x%08x", step, (unsigned int)rc);
    shutdown_network();
    return false;
}

bool SDLCALL NET_Init(void)
{
    bool result = false;
    SDL_LockSpinlock(&net_lock);
    if (net_refs) {
        if (net_refs == UINT_MAX) {
            SDL_SetError("SDL3_net: too many NET_Init calls");
        } else {
            ++net_refs;
            result = true;
        }
    } else if (start_network()) {
        if (pk_sdl_net_init()) {
            net_refs = 1;
            result = true;
        } else {
            shutdown_network();
        }
    }
    SDL_UnlockSpinlock(&net_lock);
    return result;
}

void SDLCALL NET_Quit(void)
{
    SDL_LockSpinlock(&net_lock);
    if (net_refs && --net_refs == 0) {
        pk_sdl_net_quit();
        shutdown_network();
    }
    SDL_UnlockSpinlock(&net_lock);
}

int pk_psp_getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **result)
{
    struct addrinfo *info;
    struct sockaddr_in *address;
    struct in_addr ip;
    unsigned long port = 0;
    char *end;
    int rc, resolver;
    unsigned char buffer[1024];

    *result = NULL;
    if (hints && hints->ai_family != AF_UNSPEC && hints->ai_family != AF_INET) {
        return EAI_FAMILY;
    }
    if (service) {
        if (!*service || *service < '0' || *service > '9') {
            return EAI_SERVICE;
        }
        port = strtoul(service, &end, 10);
        if (*end || port > 65535) {
            return EAI_SERVICE;
        }
    }
    if (!node) {
        ip.s_addr = htonl(hints && (hints->ai_flags & AI_PASSIVE) ? INADDR_ANY : INADDR_LOOPBACK);
    } else if (inet_pton(AF_INET, node, &ip) != 1) {
        if (hints && (hints->ai_flags & AI_NUMERICHOST)) {
            return EAI_NONAME;
        }
        rc = sceNetResolverCreate(&resolver, buffer, sizeof(buffer));
        if (rc < 0) {
            SDL_Log("SDL3_net: PSP resolver creation failed: 0x%08x", (unsigned int)rc);
            return EAI_FAIL;
        }
        rc = sceNetResolverStartNtoA(resolver, node, &ip, 5, 2);
        if (rc < 0) {
            SDL_Log("SDL3_net: PSP DNS lookup failed: 0x%08x", (unsigned int)rc);
        }
        {
            int delete_rc = sceNetResolverDelete(resolver);
            if (delete_rc < 0) {
                SDL_Log("SDL3_net: PSP resolver deletion failed: 0x%08x", (unsigned int)delete_rc);
                return EAI_FAIL;
            }
        }
        if (rc < 0) {
            return EAI_NONAME;
        }
    }
    info = SDL_calloc(1, sizeof(*info) + sizeof(*address));
    if (!info) {
        return EAI_MEMORY;
    }
    address = (struct sockaddr_in *)(info + 1);
    address->sin_len = sizeof(*address);
    address->sin_family = AF_INET;
    address->sin_port = htons((unsigned short)port);
    address->sin_addr = ip;
    info->ai_family = AF_INET;
    info->ai_socktype = hints ? hints->ai_socktype : 0;
    info->ai_protocol = hints ? hints->ai_protocol : 0;
    info->ai_addrlen = sizeof(*address);
    info->ai_addr = (struct sockaddr *)address;
    *result = info;
    return 0;
}

int pk_psp_getnameinfo(const struct sockaddr *addr, socklen_t addrlen, char *host, socklen_t hostlen, char *service, socklen_t servicelen, int flags)
{
    const struct sockaddr_in *address = (const struct sockaddr_in *)addr;
    char port[6];
    (void)flags;
    if (!addr || addrlen < sizeof(*address) || addr->sa_family != AF_INET) {
        return EAI_FAMILY;
    }
    if (host && !inet_ntop(AF_INET, &address->sin_addr, host, hostlen)) {
        return EAI_OVERFLOW;
    }
    if (service) {
        SDL_snprintf(port, sizeof(port), "%u", (unsigned int)ntohs(address->sin_port));
        if (SDL_strlcpy(service, port, servicelen) >= servicelen) {
            return EAI_OVERFLOW;
        }
    }
    return 0;
}

void pk_psp_freeaddrinfo(struct addrinfo *info)
{
    SDL_free(info);
}

const char *pk_psp_gai_strerror(int error)
{
    switch (error) {
    case EAI_NONAME:
        return "host not found";
    case EAI_MEMORY:
        return "out of memory";
    case EAI_FAMILY:
        return "unsupported address family";
    case EAI_SERVICE:
        return "invalid numeric port";
    case EAI_OVERFLOW:
        return "address buffer too small";
    default:
        return "PSP resolver failure";
    }
}

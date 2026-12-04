#include "sdl_net_vita_native.h"
#include <SDL3/SDL.h>
#include <SDL3_net/SDL_net.h>
#include <limits.h>
#include <netdb.h>
#include <psp2/net/net.h>
#include <psp2/net/netctl.h>
#include <psp2/sysmodule.h>
#include <stdlib.h>
#include <sys/socket.h>

#define PK_NET_MEMORY_SIZE            (256 * 1024)
#define PK_NET_ALREADY_INITIALIZED    ((int)0x80410110u)
#define PK_NETCTL_ALREADY_INITIALIZED ((int)0x80412102u)

extern bool SDLCALL pk_vita_sdl_net_init(void);
extern void SDLCALL pk_vita_sdl_net_quit(void);

static SDL_SpinLock lock;
static unsigned int refs;
static void *net_memory;
static bool own_module, own_net, own_netctl, shutdown_failed;

int pk_vita_resolve(const char *hostname, const struct addrinfo *hints, struct addrinfo **out)
{
    SceNetInAddr addr;
    char numeric[16];
    int rc;
    if (sceNetInetPton(SCE_NET_AF_INET, hostname, &addr) != 1) {
        const int resolver = sceNetResolverCreate("SDL3_net", NULL, 0);
        if (resolver < 0) {
            SDL_SetError("sceNetResolverCreate failed: 0x%08x", (unsigned int)resolver);
            return -1;
        }
        rc = sceNetResolverStartNtoa(resolver, hostname, &addr, 0, 0, 0);
        int destroy_rc = sceNetResolverDestroy(resolver);
        if (destroy_rc < 0) {
            SDL_Log("SDL3_net: Vita resolver destruction failed: 0x%08x", (unsigned int)destroy_rc);
        }
        if (rc < 0) {
            SDL_SetError("DNS lookup failed: 0x%08x", (unsigned int)rc);
            return -1;
        }
        if (destroy_rc < 0) {
            SDL_SetError("Vita resolver destruction failed: 0x%08x", (unsigned int)destroy_rc);
            return -1;
        }
    }
    if (!sceNetInetNtop(SCE_NET_AF_INET, &addr, numeric, sizeof(numeric))) {
        SDL_SetError("Failed to format resolved IPv4 address");
        return -1;
    }
    rc = pk_vita_getaddrinfo(numeric, NULL, hints, out);
    if (rc) {
        SDL_SetError("Failed to prepare resolved address: %d", rc);
        return -1;
    }
    return 0;
}

static void shutdown_network(void)
{
    if (own_netctl) {
        sceNetCtlTerm();
        own_netctl = false;
    }
    if (own_net) {
        const int rc = sceNetTerm();
        if (rc < 0) {
            shutdown_failed = true;
            SDL_Log("SDL3_net: sceNetTerm failed: 0x%08x", (unsigned int)rc);
            return;
        }
        own_net = false;
    }
    free(net_memory);
    net_memory = NULL;
    if (own_module) {
        const int rc = sceSysmoduleUnloadModule(SCE_SYSMODULE_NET);
        if (rc < 0) {
            shutdown_failed = true;
            SDL_Log("SDL3_net: sceSysmoduleUnloadModule failed: 0x%08x", (unsigned int)rc);
            return;
        }
        own_module = false;
    }
}

bool SDLCALL NET_Init(void)
{
    bool result = false;
    SDL_LockSpinlock(&lock);
    if (refs) {
        if (refs == UINT_MAX) {
            SDL_SetError("SDL3_net: too many NET_Init calls");
        } else {
            ++refs;
            result = true;
        }
        goto done;
    }
    if (shutdown_failed) {
        SDL_SetError("SDL3_net: previous network shutdown failed");
        goto done;
    }

    int rc = sceSysmoduleIsLoaded(SCE_SYSMODULE_NET);
    if (rc < 0) {
        if (rc != (int)SCE_SYSMODULE_ERROR_UNLOADED) {
            SDL_SetError("SDL3_net: sceSysmoduleIsLoaded failed: 0x%08x", (unsigned int)rc);
            goto done;
        }
        rc = sceSysmoduleLoadModule(SCE_SYSMODULE_NET);
        if (rc < 0) {
            SDL_SetError("SDL3_net: sceSysmoduleLoadModule failed: 0x%08x", (unsigned int)rc);
            goto done;
        }
        own_module = true;
    }
    net_memory = malloc(PK_NET_MEMORY_SIZE);
    if (!net_memory) {
        SDL_SetError("SDL3_net: unable to allocate network memory");
        goto failed;
    }
    SceNetInitParam param = { net_memory, PK_NET_MEMORY_SIZE, 0 };
    rc = sceNetInit(&param);
    if (rc == PK_NET_ALREADY_INITIALIZED) {
        free(net_memory);
        net_memory = NULL;
    } else if (rc < 0) {
        SDL_SetError("SDL3_net: sceNetInit failed: 0x%08x", (unsigned int)rc);
        goto failed;
    } else {
        own_net = true;
    }
    rc = sceNetCtlInit();
    if (rc == PK_NETCTL_ALREADY_INITIALIZED) {
        /* Another subsystem owns NetCtl. */
    } else if (rc < 0) {
        SDL_SetError("SDL3_net: sceNetCtlInit failed: 0x%08x", (unsigned int)rc);
        goto failed;
    } else {
        own_netctl = true;
    }
    if (!pk_vita_sdl_net_init()) {
        goto failed;
    }
    refs = 1;
    result = true;
    goto done;

failed:
{
    char *error = SDL_strdup(SDL_GetError());
    shutdown_network();
    if (error) {
        SDL_SetError("%s", error);
        SDL_free(error);
    }
}
done:
    SDL_UnlockSpinlock(&lock);
    return result;
}

void SDLCALL NET_Quit(void)
{
    SDL_LockSpinlock(&lock);
    if (refs && --refs == 0) {
        pk_vita_sdl_net_quit();
        shutdown_network();
    }
    SDL_UnlockSpinlock(&lock);
}

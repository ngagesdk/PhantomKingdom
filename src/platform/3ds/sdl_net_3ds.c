#include <3ds.h>
#include <SDL3/SDL.h>
#include <SDL3_net/SDL_net.h>
#include <arpa/inet.h>
#include <errno.h>
#include <limits.h>
#include <malloc.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

#define SOC_BUFFER_SIZE      0x100000
#define SOC_BUFFER_ALIGNMENT 0x1000

extern bool SDLCALL pk_sdl_net_init(void);
extern void SDLCALL pk_sdl_net_quit(void);

static LightLock net_lock = __LOCK_INITIALIZER;
static unsigned int net_refs;
static u32 *soc_buffer;
static bool soc_shutdown_failed;

int pk_3ds_bind_datagram(int handle, const struct sockaddr *addr, socklen_t len, unsigned int port)
{
    struct sockaddr_in local;
    unsigned int i, start;

    if (port != 0 || addr->sa_family != AF_INET || len < sizeof(local)) {
        return bind(handle, addr, len);
    }
    memcpy(&local, addr, sizeof(local));
    start = (unsigned int)(SDL_GetTicks() % 16384);
    for (i = 0; i < 128; ++i) {
        local.sin_port = htons((unsigned short)(49152 + (start + i) % 16384));
        if (bind(handle, (const struct sockaddr *)&local, sizeof(local)) == 0) {
            return 0;
        }
        if (errno != EADDRINUSE) {
            return -1;
        }
    }
    return -1;
}

static void shutdown_soc(void)
{
    Result rc = socExit();
    if (R_FAILED(rc)) {
        soc_shutdown_failed = true;
        SDL_Log("SDL3_net: socExit failed: 0x%08lx", (unsigned long)(u32)rc);
        return;
    }
    free(soc_buffer);
    soc_buffer = NULL;
}

bool SDLCALL NET_Init(void)
{
    bool result = false;
    LightLock_Lock(&net_lock);
    if (net_refs) {
        if (net_refs == UINT_MAX) {
            SDL_SetError("SDL3_net: too many NET_Init calls");
        } else {
            ++net_refs;
            result = true;
        }
    } else if (soc_shutdown_failed) {
        SDL_SetError("SDL3_net: SOC shutdown previously failed");
    } else {
        soc_buffer = memalign(SOC_BUFFER_ALIGNMENT, SOC_BUFFER_SIZE);
        if (!soc_buffer) {
            SDL_SetError("SDL3_net: unable to allocate SOC buffer");
        } else {
            Result rc = socInit(soc_buffer, SOC_BUFFER_SIZE);
            if (R_FAILED(rc)) {
                free(soc_buffer);
                soc_buffer = NULL;
                SDL_SetError("SDL3_net: socInit failed: 0x%08lx", (unsigned long)(u32)rc);
            } else if (!pk_sdl_net_init()) {
                shutdown_soc();
            } else {
                net_refs = 1;
                result = true;
            }
        }
    }
    LightLock_Unlock(&net_lock);
    return result;
}

void SDLCALL NET_Quit(void)
{
    LightLock_Lock(&net_lock);
    if (net_refs && --net_refs == 0) {
        pk_sdl_net_quit();
        shutdown_soc();
    }
    LightLock_Unlock(&net_lock);
}

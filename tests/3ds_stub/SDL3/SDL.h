#pragma once
#include <SDL3/SDL_stdinc.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define SDLCALL
#define SDL_memcpy   memcpy
#define SDL_strlen   strlen
#define SDL_strncmp  strncmp
#define SDL_snprintf snprintf
#define SDL_free     free
#define SDL_zeroa(a) memset((a), 0, sizeof(a))
static inline size_t SDL_strlcpy(char *dst, const char *src, size_t cap)
{
    size_t len = strlen(src);
    if (cap) {
        size_t n = len < cap - 1 ? len : cap - 1;
        memcpy(dst, src, n);
        dst[n] = '\0';
    }
    return len;
}
bool SDL_SetError(const char *format, ...);
void SDL_Log(const char *format, ...);
Uint64 SDL_GetTicks(void);

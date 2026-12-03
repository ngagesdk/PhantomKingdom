#pragma once
#include <stddef.h>
#include <stdint.h>

typedef uint32_t u32;
typedef uint64_t u64;
typedef int32_t Result;
typedef int LightLock;
#define __LOCK_INITIALIZER 0
#define R_FAILED(rc)       ((rc) < 0)

void LightLock_Lock(LightLock *lock);
void LightLock_Unlock(LightLock *lock);
Result socInit(u32 *buffer, u32 size);
Result socExit(void);
Result cfguInit(void);
void cfguExit(void);
Result CFGU_GenHashConsoleUnique(u32 salt, u64 *hash);

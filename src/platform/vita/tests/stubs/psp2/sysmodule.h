#pragma once
#define SCE_SYSMODULE_NET            1
#define SCE_SYSMODULE_ERROR_UNLOADED ((int)0x805a1001u)
int sceSysmoduleIsLoaded(int);
int sceSysmoduleLoadModule(int);
int sceSysmoduleUnloadModule(int);

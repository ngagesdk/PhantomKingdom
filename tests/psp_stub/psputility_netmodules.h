#pragma once
#define PSP_NET_MODULE_COMMON 1
#define PSP_NET_MODULE_INET   3
int sceUtilityLoadNetModule(int);
int sceUtilityUnloadNetModule(int);

#pragma once
#define PSP_NET_APCTL_EVENT_ERROR 6
int sceNetApctlInit(int, int);
int sceNetApctlTerm(void);
int sceNetApctlAddHandler(void (*)(int, int, int, int, void *), void *);
int sceNetApctlDelHandler(int);
int sceNetApctlConnect(int);
int sceNetApctlDisconnect(void);

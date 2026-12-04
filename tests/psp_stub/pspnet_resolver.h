#pragma once
#include <netinet/in.h>
#include <stddef.h>
int sceNetResolverInit(void);
int sceNetResolverTerm(void);
int sceNetResolverCreate(int *, void *, size_t);
int sceNetResolverDelete(int);
int sceNetResolverStartNtoA(int, const char *, struct in_addr *, unsigned int, int);

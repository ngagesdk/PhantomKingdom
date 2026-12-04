#pragma once

typedef struct SceKernelOpenPsId
{
    char id[16];
} SceKernelOpenPsId;
int sceKernelGetOpenPsId(SceKernelOpenPsId *id);

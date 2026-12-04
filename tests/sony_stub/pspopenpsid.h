#pragma once

typedef struct PspOpenPSID
{
    unsigned char data[16];
} PspOpenPSID;
int sceOpenPSIDGetOpenPSID(PspOpenPSID *id);

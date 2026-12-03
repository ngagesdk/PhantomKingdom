/* SPDX-License-Identifier: MIT */
#include "core/pk_reset.h"

void pk_reset_all(void)
{
#define PK_RESET_CALL(m) pk_reset_##m();
    PK_RESET_MODULES(PK_RESET_CALL)
#undef PK_RESET_CALL
}

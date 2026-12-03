/* SPDX-License-Identifier: MIT */
#include "platform/pk_host.h"

#include <stddef.h>

/* host configuration, not game state: not reset (core/pk_reset.h) */
static pk_host_haptic_fn s_host_haptic;
static pk_host_event_fn s_host_event;

void pk_host_set_haptic(pk_host_haptic_fn fn) { s_host_haptic = fn; }
void pk_host_set_event(pk_host_event_fn fn) { s_host_event = fn; }
pk_host_haptic_fn pk_host_get_haptic(void) { return s_host_haptic; }
pk_host_event_fn pk_host_get_event(void) { return s_host_event; }

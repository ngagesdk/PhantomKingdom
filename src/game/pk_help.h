/* SPDX-License-Identifier: MIT */
#ifndef PK_HELP_H
#define PK_HELP_H
#include "engine/pk_game.h"
/* pk_help() itself is declared in game/pk_rules.h. */
bool pk_help_active(void);
/* New game: area pop-ups are shown again. */
void pk_help_reset_popups(void);
/* game+0x574: the word a pop-up shows in place of "XXX" */
void pk_help_set_word(const Uint16 *w);
/* game+0x144: areas whose path was just opened by an area boss (pairs
 * 0x53, area; 0xffff ends). Each one gets trigger009.txt ("The path to
 * XXX has been opened!") with the area's name; see pk_help.c. */
void pk_help_queue_area(int area);
void pk_help_show_opened_area(pk_game *g);
void pk_help_input(pk_game *g);  /* before the screens: turns pages, eats the key */
void pk_help_render(pk_game *g); /* after the objects */
#endif

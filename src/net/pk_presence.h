/* SPDX-License-Identifier: MIT */
#ifndef PK_PRESENCE_H
#define PK_PRESENCE_H
#include <SDL3/SDL_stdinc.h>
#include <stdbool.h>

/* Port: the number of players online, shown on the world map and under
 * the Play Now rooms when enabled (--online-count, the Android setting
 * "Players online"). Off by default: then nothing is fetched or drawn and
 * the game looks as it did.
 *
 * The numbers come from PhantomLink's leaderboard snapshot, GET
 * /pk/data.json on the Arena host's HTTP port (80), array onlineUsers
 * {name, areaId, mode}: the players registered in a Pocket Kingdom room,
 * mode "Ranked" or "Scrimmage" (null elsewhere). A server without the
 * site (pk_web_root unset) answers with an error and nothing is shown.
 *
 * The fetch runs only while a screen that shows the numbers calls
 * pk_presence_want() every frame: at once, then every 15 s (60 s after a
 * failure). Data older than 60 s counts as unknown. */

#define PK_PRESENCE_UNKNOWN (-1)

void pk_presence_set_enabled(bool on);
bool pk_presence_enabled(void);

/* Test mode for the online visuals without a server (--online-preview
 * [FILE]): the counts come from FILE, a JSON file with the server's
 * onlineUsers array (read again every 15 s, so it can be edited while
 * the game runs), or without FILE from fictional built-in players in
 * every area. Turns the counts on; the N-Gage Arena entry is always
 * selectable, its Play Now screen needs no account or save and choosing
 * a room only sets the room for the world map, which then shows its
 * counts offline too. Nothing connects to a server and nothing is
 * saved. */
void pk_presence_set_preview(bool on, const char *file);
bool pk_presence_preview(void);

/* Call every frame on a screen that shows the numbers; drives the
 * non-blocking request to `host`. */
void pk_presence_want(const char *host);

/* Players in `room` ("Scrimmage" or "Ranked"), or PK_PRESENCE_UNKNOWN.
 * `self` (may be NULL) is left out, compared case-insensitively. */
int pk_presence_room(const char *room, const char *self);
/* The same for the players whose last reported area is `area`. */
int pk_presence_area(const char *room, int area, const char *self);

/* Exposed for tests: the HTTP answer (status line, headers, body) or
 * the JSON alone replaces the snapshot; false keeps the old one. */
bool pk_presence_parse_response(const char *resp, int len);
bool pk_presence_parse_json(const char *json, int len);
void pk_presence_reset(void);

#endif

/* SPDX-License-Identifier: MIT */
#ifndef PK_HOST_H
#define PK_HOST_H

/* Port: hooks for an app that embeds the game and calls its main()
 * itself (the iOS app, ios/; PK_EMBEDDED_MAIN in src/main.c). The app
 * sets them once before the first start; they are not part of the
 * game's state and survive pk_reset_all(). Without hooks (desktop,
 * Android) nothing changes. */

/* Touch feedback, called with the values of pk_haptic
 * (input/pk_haptics.h). When set, it replaces the SDL haptic device. */
typedef void (*pk_host_haptic_fn)(int kind);

/* Achievement and leaderboard events, the calls of
 * platform/pk_play_games.h: event is a pk_host_event, a and b its
 * arguments (0 when unused). */
typedef enum pk_host_event
{
    PK_HOST_TREASURES = 0,       /* a: mask of the saved boss treasures */
    PK_HOST_ONLINE_CREST = 1,    /* no arguments */
    PK_HOST_ACHIEVEMENT = 2,     /* a: PK_PLAY_GAMES_* achievement */
    PK_HOST_AREA_VISITED = 3,    /* a: area 0..41 */
    PK_HOST_LAB_ACTION = 4,      /* a: PK_PLAY_GAMES_LAB_* */
    PK_HOST_QUEST_COMPLETED = 5, /* no arguments */
    PK_HOST_RANKED_RESULT = 6    /* a: won (0/1), b: opponent units owned */
} pk_host_event;
typedef void (*pk_host_event_fn)(int event, int a, int b);

/* The game's main() for such an app (src/main.c built with
 * PK_EMBEDDED_MAIN): runs one game with the command line of the desktop
 * program (docs/USAGE.md) and returns when it ends. Call it on the main
 * thread; it may be called again after it has returned. */
int pk_embedded_main(int argc, char **argv);

void pk_host_set_haptic(pk_host_haptic_fn fn);
void pk_host_set_event(pk_host_event_fn fn);
pk_host_haptic_fn pk_host_get_haptic(void);
pk_host_event_fn pk_host_get_event(void);

#endif

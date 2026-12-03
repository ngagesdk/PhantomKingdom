/* SPDX-License-Identifier: MIT */
#ifndef PK_RESET_H
#define PK_RESET_H

/* Port: puts every module's static state back to its value at program
 * start, so the engine can run more than once in one process. The
 * desktop and Android builds start a new process for every game; the
 * iOS app cannot, so it runs main() again (PK_EMBEDDED_MAIN, src/main.c),
 * which calls pk_reset_all() first. Nothing the game shows or does
 * changes.
 *
 * Every file with static or global variables has a pk_reset_<module>()
 * that sets each of them to its initial value. tools/check_reset.py
 * (CI) checks that no variable is missing. */

#define PK_RESET_MODULES(X) \
    X(app)                  \
    X(audio)                \
    X(battle)               \
    X(data)                 \
    X(font)                 \
    X(fs)                   \
    X(game)                 \
    X(gfx)                  \
    X(haptics)              \
    X(help)                 \
    X(identity)             \
    X(input)                \
    X(log)                  \
    X(online)               \
    X(pause)                \
    X(platform)             \
    X(rules)                \
    X(textq)                \
    X(world)                \
    X(scene_arena)          \
    X(scene_attract)        \
    X(scene_auction)        \
    X(scene_ending)         \
    X(scene_field)          \
    X(scene_lab)            \
    X(scene_list)           \
    X(scene_map)            \
    X(scene_quest)          \
    X(scene_viewer)

#define PK_RESET_DECLARE(m) void pk_reset_##m(void);
PK_RESET_MODULES(PK_RESET_DECLARE)
#undef PK_RESET_DECLARE

void pk_reset_all(void);

#endif

/* SPDX-License-Identifier: MIT */
#ifndef PK_PLAY_GAMES_H
#define PK_PLAY_GAMES_H

enum
{
    PK_PLAY_GAMES_MASTER_OF_THE_LAB,
    PK_PLAY_GAMES_CARTOGRAPHER,
    PK_PLAY_GAMES_FULL_HOUSE,
    PK_PLAY_GAMES_QUESTING_HERO,
    PK_PLAY_GAMES_LAST_ONE_STANDING,
    PK_PLAY_GAMES_HOME_IS_DEFENDED,
    PK_PLAY_GAMES_ARENA_VETERAN,
    PK_PLAY_GAMES_CONQUEROR,
    PK_PLAY_GAMES_CREDITS_COMPLETE
};

enum
{
    PK_PLAY_GAMES_LAB_COMBINE,
    PK_PLAY_GAMES_LAB_VAULT,
    PK_PLAY_GAMES_LAB_RANK_UP,
    PK_PLAY_GAMES_LAB_UPGRADE
};

void pk_play_games_treasures(int mask);
void pk_play_games_online_crest(void);
void pk_play_games_achievement(int id);
void pk_play_games_area_visited(int area);
void pk_play_games_lab_action(int action);
void pk_play_games_quest_completed(void);
void pk_play_games_ranked_result(int won, int owned);

#endif

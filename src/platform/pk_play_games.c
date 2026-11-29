/* SPDX-License-Identifier: MIT */
#include "platform/pk_play_games.h"
#include "core/pk_log.h"
#include "platform/pk_host.h"
#include <SDL3/SDL.h>

#ifdef SDL_PLATFORM_ANDROID
#include <jni.h>

static void send(const char *method, const char *signature, int a, int b)
{
    JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
    jobject activity;
    jclass cls;
    jmethodID mid;
    if (!env || !(activity = (jobject)SDL_GetAndroidActivity())) {
        PK_WARN("play games: Android activity unavailable");
        return;
    }
    cls = (*env)->GetObjectClass(env, activity);
    mid = cls ? (*env)->GetMethodID(env, cls, method, signature) : NULL;
    if (mid) {
        if (signature[1] == ')') {
            (*env)->CallVoidMethod(env, activity, mid);
        } else if (signature[2] == ')') {
            (*env)->CallVoidMethod(env, activity, mid, (jint)a);
        } else {
            (*env)->CallVoidMethod(env, activity, mid, (jint)a, (jint)b);
        }
    }
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionDescribe(env);
        (*env)->ExceptionClear(env);
        PK_WARN("play games: Android call %s failed", method);
    } else if (!mid) {
        PK_WARN("play games: Android method %s unavailable", method);
    }
    if (cls) {
        (*env)->DeleteLocalRef(env, cls);
    }
    (*env)->DeleteLocalRef(env, activity);
}

void pk_play_games_treasures(int mask) { send("playGamesTreasures", "(I)V", mask, 0); }
void pk_play_games_online_crest(void) { send("playGamesOnlineCrest", "()V", 0, 0); }
void pk_play_games_achievement(int id) { send("playGamesAchievement", "(I)V", id, 0); }
void pk_play_games_area_visited(int area) { send("playGamesAreaVisited", "(I)V", area, 0); }
void pk_play_games_lab_action(int action) { send("playGamesLabAction", "(I)V", action, 0); }
void pk_play_games_quest_completed(void) { send("playGamesQuestCompleted", "()V", 0, 0); }
void pk_play_games_ranked_result(int won, int owned) { send("playGamesRankedResult", "(II)V", won, owned); }
#else
/* Elsewhere: to the embedding app, if it has set a hook (platform/pk_host.h;
 * iOS: Game Center, ios/). Without one the events are dropped. */
static void send(pk_host_event event, int a, int b)
{
    pk_host_event_fn host = pk_host_get_event();
    if (host) {
        host((int)event, a, b);
    }
}

void pk_play_games_treasures(int mask) { send(PK_HOST_TREASURES, mask, 0); }
void pk_play_games_online_crest(void) { send(PK_HOST_ONLINE_CREST, 0, 0); }
void pk_play_games_achievement(int id) { send(PK_HOST_ACHIEVEMENT, id, 0); }
void pk_play_games_area_visited(int area) { send(PK_HOST_AREA_VISITED, area, 0); }
void pk_play_games_lab_action(int action) { send(PK_HOST_LAB_ACTION, action, 0); }
void pk_play_games_quest_completed(void) { send(PK_HOST_QUEST_COMPLETED, 0, 0); }
void pk_play_games_ranked_result(int won, int owned) { send(PK_HOST_RANKED_RESULT, won, owned); }
#endif

// SPDX-License-Identifier: MIT
package de.ngagesdk.phantomkingdom;

import android.app.Activity;

public final class PlayGamesBridge {
    private PlayGamesBridge() {}
    public static boolean enabled() { return false; }
    public static void initialize(Activity activity) {}
    public static void treasures(Activity activity, int mask) {}
    public static void onlineCrest(Activity activity) {}
    public static void achievement(Activity activity, int id) {}
    public static void areaVisited(Activity activity, int area) {}
    public static void labAction(Activity activity, int action) {}
    public static void questCompleted(Activity activity) {}
    public static void rankedResult(Activity activity, int won, int owned) {}
    public static void showAchievements(Activity activity) {}
    public static void showLeaderboards(Activity activity) {}
    /* cloud save needs Play Games: not in this build */
    public static boolean cloudSupported() { return false; }
    public static boolean cloudSignIn(Activity activity, boolean interactive) { return false; }
    public static CloudFile cloudRead(Activity activity) { return null; }
    public static void cloudWrite(Activity activity, byte[] data, String description) {}
}

// SPDX-License-Identifier: MIT
package de.ngagesdk.phantomkingdom;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.widget.Toast;

import com.google.android.gms.games.AnnotatedData;
import com.google.android.gms.games.AuthenticationResult;
import com.google.android.gms.games.PlayGames;
import com.google.android.gms.games.SnapshotsClient;
import com.google.android.gms.games.snapshot.Snapshot;
import com.google.android.gms.games.snapshot.SnapshotMetadata;
import com.google.android.gms.games.snapshot.SnapshotMetadataBuffer;
import com.google.android.gms.games.snapshot.SnapshotMetadataChange;
import com.google.android.gms.games.event.Event;
import com.google.android.gms.games.event.EventBuffer;
import com.google.android.gms.tasks.Task;
import com.google.android.gms.tasks.Tasks;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.Executor;

public final class PlayGamesBridge {
    private static final String TAG = "PlayGames";
    private static final String EVENT_OWNED = "CgkI28-4n5oKEAIQCw";
    private static final String EVENT_WINS = "CgkI28-4n5oKEAIQDA";
    private static final String BOARD_OWNED = "CgkI28-4n5oKEAIQDQ";
    private static final String BOARD_WINS = "CgkI28-4n5oKEAIQDg";
    private static final String ONLINE_CREST = "CgkI28-4n5oKEAIQDw";
    private static final String[] ACHIEVEMENTS = {
        "CgkI28-4n5oKEAIQEA", "CgkI28-4n5oKEAIQEQ", "CgkI28-4n5oKEAIQEg", "CgkI28-4n5oKEAIQEw",
        "CgkI28-4n5oKEAIQFA", "CgkI28-4n5oKEAIQFQ", "CgkI28-4n5oKEAIQFg", "CgkI28-4n5oKEAIQFw",
        "CgkI28-4n5oKEAIQGA"
    };
    private static final String PREFS = "play_games_achievement_progress";
    private static final String KEY_LAB = "lab_actions";
    private static final String KEY_AREAS = "visited_areas";
    private static final long ALL_AREAS = (1L << 42) - 1;
    private static final String[] TREASURES = {
        "CgkI28-4n5oKEAIQAQ", "CgkI28-4n5oKEAIQAg", "CgkI28-4n5oKEAIQAw", "CgkI28-4n5oKEAIQBA",
        "CgkI28-4n5oKEAIQBQ", "CgkI28-4n5oKEAIQBg", "CgkI28-4n5oKEAIQBw", "CgkI28-4n5oKEAIQCA"
    };
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final Executor MAIN_EXECUTOR = MAIN::post;
    private PlayGamesBridge() {}
    public static boolean enabled() { return true; }

    public static void initialize(Activity activity) {
        activity.runOnUiThread(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated()
            .addOnSuccessListener(auth -> {
                if (auth.isAuthenticated()) {
                    syncTrackedAchievements(activity);
                    syncInBackground(activity);
                }
            })
            .addOnFailureListener(e -> Log.w(TAG, "Authentication check failed", e)));
    }

    public static void achievement(Activity activity, int id) {
        if (id < 0 || id >= ACHIEVEMENTS.length) {
            Log.w(TAG, "Unknown achievement index: " + id);
            return;
        }
        unlock(activity, ACHIEVEMENTS[id], "Achievement " + id);
    }

    public static void areaVisited(Activity activity, int area) {
        if (area < 0 || area >= 42) {
            Log.w(TAG, "Invalid visited area: " + area);
            return;
        }
        long visited = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
            .getLong(KEY_AREAS, 0) | (1L << area);
        activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE).edit().putLong(KEY_AREAS, visited).apply();
        if (visited == ALL_AREAS) {
            achievement(activity, 1);
        }
    }

    public static void labAction(Activity activity, int action) {
        if (action < 0 || action >= 4) {
            Log.w(TAG, "Unknown Lab action: " + action);
            return;
        }
        long completed = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
            .getLong(KEY_LAB, 0) | (1L << action);
        activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE).edit().putLong(KEY_LAB, completed).apply();
        if (completed == 0xf) {
            achievement(activity, 0);
        }
    }

    private static void syncTrackedAchievements(Activity activity) {
        android.content.SharedPreferences prefs = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE);
        if ((prefs.getLong(KEY_LAB, 0) & 0xf) == 0xf) {
            achievement(activity, 0);
        }
        if ((prefs.getLong(KEY_AREAS, 0) & ALL_AREAS) == ALL_AREAS) {
            achievement(activity, 1);
        }
    }

    private static void unlock(Activity activity, String id, String label) {
        activity.runOnUiThread(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated().addOnSuccessListener(auth -> {
            if (!auth.isAuthenticated()) {
                Log.i(TAG, label + " unlock deferred until Play Games sign-in");
                return;
            }
            PlayGames.getAchievementsClient(activity).unlockImmediate(id)
                .addOnFailureListener(e -> Log.w(TAG, label + " unlock failed", e));
        }).addOnFailureListener(e -> Log.w(TAG, label + " authentication check failed", e)));
    }

    public static void questCompleted(Activity activity) {
        incrementAchievement(activity, 3, "Questing Hero");
    }

    private static void incrementAchievement(Activity activity, int index, String label) {
        activity.runOnUiThread(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated().addOnSuccessListener(auth -> {
            if (!auth.isAuthenticated()) {
                Log.i(TAG, label + " progress not recorded: Play Games is not signed in");
                return;
            }
            PlayGames.getAchievementsClient(activity).incrementImmediate(ACHIEVEMENTS[index], 1)
                .addOnFailureListener(e -> Log.w(TAG, label + " progress update failed", e));
        }).addOnFailureListener(e -> Log.w(TAG, label + " authentication check failed", e)));
    }

    public static void onlineCrest(Activity activity) {
        activity.runOnUiThread(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated()
            .addOnSuccessListener(auth -> {
                if (!auth.isAuthenticated()) {
                    Log.i(TAG, "Online Crest achievement sync deferred until sign-in and next save load");
                    return;
                }
                PlayGames.getAchievementsClient(activity).unlockImmediate(ONLINE_CREST)
                    .addOnFailureListener(e -> Log.w(TAG, "Online Crest unlock failed", e));
            }).addOnFailureListener(e -> Log.w(TAG, "Online Crest authentication check failed", e)));
    }

    public static void treasures(Activity activity, int mask) {
        activity.runOnUiThread(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated()
            .addOnSuccessListener(auth -> {
                if (!auth.isAuthenticated()) {
                    Log.i(TAG, "Treasure sync deferred until sign-in and next save load");
                    return;
                }
                for (int i = 0; i < TREASURES.length; i++) {
                    if ((mask & (1 << i)) != 0) {
                        PlayGames.getAchievementsClient(activity).unlockImmediate(TREASURES[i])
                            .addOnFailureListener(e -> Log.w(TAG, "Treasure unlock failed", e));
                    }
                }
            }).addOnFailureListener(e -> Log.w(TAG, "Treasure authentication check failed", e)));
    }

    public static void rankedResult(Activity activity, int won, int owned) {
        activity.runOnUiThread(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated()
            .addOnSuccessListener(auth -> {
                if (!auth.isAuthenticated()) {
                    Log.w(TAG, "Ranked result not recorded: Play Games is not signed in");
                    Toast.makeText(activity, "Play Games is not signed in; this ranked result was not recorded.", Toast.LENGTH_LONG).show();
                    return;
                }
                if (owned > 0) PlayGames.getEventsClient(activity).increment(EVENT_OWNED, owned);
                if (won != 0) {
                    PlayGames.getEventsClient(activity).increment(EVENT_WINS, 1);
                    incrementAchievement(activity, 6, "Arena Veteran");
                }
                Log.i(TAG, "Ranked result queued: won=" + won + ", owned=" + owned);
                syncInBackground(activity);
                MAIN.postDelayed(() -> { if (!activity.isFinishing()) syncInBackground(activity); }, 30000);
            }).addOnFailureListener(e -> {
                Log.w(TAG, "Ranked result authentication check failed", e);
                Toast.makeText(activity, "Play Games unavailable; this ranked result was not recorded.", Toast.LENGTH_LONG).show();
            }));
    }

    private static void syncInBackground(Activity activity) {
        sync(activity).addOnFailureListener(e -> Log.w(TAG, "Leaderboard sync failed", e));
    }

    private static Task<Void> sync(Activity activity) {
        return PlayGames.getEventsClient(activity).loadByIds(true, EVENT_OWNED, EVENT_WINS)
            .onSuccessTask(data -> {
                EventBuffer events = data.get();
                if (events == null) {
                    return Tasks.forException(new IllegalStateException("Ranked event data unavailable"));
                }
                List<Task<?>> submissions = new ArrayList<>();
                try {
                    for (Event event : events) {
                        String board = EVENT_OWNED.equals(event.getEventId()) ? BOARD_OWNED
                            : EVENT_WINS.equals(event.getEventId()) ? BOARD_WINS : null;
                        if (board != null && event.getValue() > 0) {
                            submissions.add(PlayGames.getLeaderboardsClient(activity)
                                .submitScoreImmediate(board, event.getValue()));
                        }
                    }
                } finally {
                    events.release();
                }
                return Tasks.whenAll(submissions);
            });
    }

    public static void showAchievements(Activity activity) { show(activity, true); }
    public static void showLeaderboards(Activity activity) { show(activity, false); }

    private static void show(Activity activity, boolean achievements) {
        PlayGames.getGamesSignInClient(activity).isAuthenticated().addOnSuccessListener(auth -> {
            if (auth.isAuthenticated()) open(activity, achievements);
            else PlayGames.getGamesSignInClient(activity).signIn().addOnSuccessListener(result -> {
                if (result.isAuthenticated()) open(activity, achievements);
                else Toast.makeText(activity, "Play Games sign-in was not completed.", Toast.LENGTH_LONG).show();
            }).addOnFailureListener(e -> showError(activity, e));
        }).addOnFailureListener(e -> showError(activity, e));
    }

    private static void open(Activity activity, boolean achievements) {
        syncTrackedAchievements(activity);
        if (achievements) {
            PlayGames.getAchievementsClient(activity).getAchievementsIntent()
                .addOnSuccessListener(intent -> activity.startActivityForResult(intent, 9003))
                .addOnFailureListener(e -> showError(activity, e));
        } else {
            sync(activity).addOnCompleteListener(result -> {
                if (!result.isSuccessful()) {
                    Log.w(TAG, "Leaderboard sync failed", result.getException());
                    Toast.makeText(activity, "Could not update leaderboard scores. Please try again.", Toast.LENGTH_LONG).show();
                }
                if (!activity.isFinishing()) {
                    PlayGames.getLeaderboardsClient(activity).getAllLeaderboardsIntent()
                        .addOnSuccessListener(intent -> activity.startActivityForResult(intent, 9004))
                        .addOnFailureListener(e -> showError(activity, e));
                }
            });
        }
    }

    private static void showError(Activity activity, Exception e) {
        Log.w(TAG, "Could not open Play Games", e);
        Toast.makeText(activity, "Could not open Play Games. Please try again.", Toast.LENGTH_LONG).show();
    }

    /* ---- cloud save (Play Games saved games, see CloudSave.kt) ---- */

    public static boolean cloudSupported() { return true; }

    /* Starts a Play Games call on the main thread and waits for its result.
     * Blocking: only from a background thread. */
    private static <T> T await(Callable<Task<T>> call) throws Exception {
        Task<T> task = Tasks.await(Tasks.call(MAIN_EXECUTOR, call));
        return Tasks.await(task);
    }

    /* True when signed in; interactive may show the sign-in. */
    public static boolean cloudSignIn(Activity activity, boolean interactive) throws Exception {
        AuthenticationResult auth = await(() -> PlayGames.getGamesSignInClient(activity).isAuthenticated());
        if (!auth.isAuthenticated() && interactive) {
            auth = await(() -> PlayGames.getGamesSignInClient(activity).signIn());
        }
        return auth.isAuthenticated();
    }

    /* Opens the saved game, settling conflicts between devices' cached
     * versions by the most recent one (the start screen compares the
     * result with this device's save itself). */
    private static Snapshot openSnapshot(Activity activity, boolean create) throws Exception {
        SnapshotsClient client = PlayGames.getSnapshotsClient(activity);
        SnapshotsClient.DataOrConflict<Snapshot> result = await(() -> client.open(CloudSync.SNAPSHOT_NAME, create,
            SnapshotsClient.RESOLUTION_POLICY_MOST_RECENTLY_MODIFIED));
        for (int i = 0; result.isConflict() && i < 5; i++) {
            SnapshotsClient.SnapshotConflict conflict = result.getConflict();
            Snapshot newer = conflict.getSnapshot().getMetadata().getLastModifiedTimestamp()
                >= conflict.getConflictingSnapshot().getMetadata().getLastModifiedTimestamp()
                ? conflict.getSnapshot() : conflict.getConflictingSnapshot();
            result = await(() -> client.resolveConflict(conflict.getConflictId(), newer));
        }
        if (result.isConflict()) throw new IllegalStateException("Saved game conflict could not be resolved");
        return result.getData();
    }

    /* The saved game, or null when there is none yet. */
    public static CloudFile cloudRead(Activity activity) throws Exception {
        SnapshotsClient client = PlayGames.getSnapshotsClient(activity);
        AnnotatedData<SnapshotMetadataBuffer> list = await(() -> client.load(true));
        boolean found = false;
        SnapshotMetadataBuffer buffer = list.get();
        if (buffer != null) {
            try {
                for (SnapshotMetadata m : buffer) {
                    if (CloudSync.SNAPSHOT_NAME.equals(m.getUniqueName())) found = true;
                }
            } finally {
                buffer.release();
            }
        }
        if (!found) return null;
        Snapshot snapshot = openSnapshot(activity, false);
        try {
            return new CloudFile(snapshot.getSnapshotContents().readFully(),
                snapshot.getMetadata().getLastModifiedTimestamp());
        } finally {
            await(() -> client.discardAndClose(snapshot));
        }
    }

    public static void cloudWrite(Activity activity, byte[] data, String description) throws Exception {
        SnapshotsClient client = PlayGames.getSnapshotsClient(activity);
        Snapshot snapshot = openSnapshot(activity, true);
        if (!snapshot.getSnapshotContents().writeBytes(data)) {
            await(() -> client.discardAndClose(snapshot));
            throw new IllegalStateException("Saved game could not be written");
        }
        SnapshotMetadataChange change = new SnapshotMetadataChange.Builder()
            .setDescription(description)
            .build();
        await(() -> client.commitAndClose(snapshot, change));
    }
}

/*
 * Cloud save: keeps the save and the N-Gage ID (the files of a save
 * backup, see SaveArchive) in the player's Play Games saved game, so a
 * second phone or a new installation continues the same kingdom with
 * the same Arena identity.
 *
 * Runs only on the start screen, never while the game runs: the game
 * process holds game.lock (PocketKingdomActivity), so a sync can neither
 * read a save that is being written nor replace files under the game,
 * and nothing is synced during an N-Gage Arena session. The game itself
 * is not changed; it reads and writes save.dat as before.
 *
 * The decision compares three fingerprints: this device, the cloud and
 * the state of the last successful sync (the base). Only one side
 * changed: that side wins without asking. Both changed: the player
 * chooses. A save that is replaced is kept in no_backup/save-before-cloud.zip.
 *
 * SPDX-License-Identifier: MIT
 */
package de.ngagesdk.phantomkingdom

import android.app.Activity
import android.content.Context
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.security.MessageDigest

/** A saved game as the cloud returns it (Java access from PlayGamesBridge). */
class CloudFile(@JvmField val data: ByteArray, @JvmField val modified: Long)

/** What a save shows in the conflict dialog: from the save header (docs/FORMATS.md). */
internal data class SaveSummary(val name: String, val points: Int, val loot: Int, val modified: Long) {
    companion object {
        /** save is a plain save (0x2958 bytes, CRC checked) or an imported phone save with salt. */
        fun of(archive: SaveArchive, modified: Long): SaveSummary {
            val save = if (PhoneSave.isPhoneSave(archive.save)) {
                PhoneSave.decrypt(archive.save, SaveArchive.identityImei(archive.identity))
            } else archive.save
            val name = save.copyOfRange(0x20, 0x34).takeWhile { it != 0.toByte() }.toByteArray()
                .toString(Charsets.ISO_8859_1)
            fun be24(o: Int) = ((save[o].toInt() and 255) shl 16) or ((save[o + 1].toInt() and 255) shl 8) or
                (save[o + 2].toInt() and 255)
            return SaveSummary(name, be24(9), be24(12), modified)
        }
    }
}

internal object CloudSync {
    /** The saved game's name in Play Games. */
    const val SNAPSHOT_NAME = "phantomkingdom-save"
    private const val PREFS = "cloud_save"
    private const val KEY_BASE = "base"
    private const val KEY_LAST = "last_sync"

    enum class Action { NONE, UPLOAD, DOWNLOAD, CONFLICT }

    /**
     * local / cloud: fingerprints, null when that side has no save.
     * base: the fingerprint both sides had after the last sync, null if never synced.
     */
    fun decide(local: String?, cloud: String?, base: String?): Action = when {
        local == null && cloud == null -> Action.NONE
        local == cloud -> Action.NONE
        cloud == null -> Action.UPLOAD
        local == null -> Action.DOWNLOAD
        local == base -> Action.DOWNLOAD
        cloud == base -> Action.UPLOAD
        else -> Action.CONFLICT
    }

    /** Content fingerprint: zip bytes carry timestamps, so the files are hashed instead. */
    fun fingerprint(archive: SaveArchive): String {
        val md = MessageDigest.getInstance("SHA-256")
        md.update(archive.save)
        md.update(0)
        md.update(archive.identity)
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    fun encode(archive: SaveArchive): ByteArray = ByteArrayOutputStream().also { archive.write(it) }.toByteArray()

    fun decode(data: ByteArray): SaveArchive = SaveArchive.read(ByteArrayInputStream(data))

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun base(context: Context): String? = prefs(context).getString(KEY_BASE, null)

    /** Time of the last successful sync (ms), 0 if none. */
    fun lastSync(context: Context): Long = prefs(context).getLong(KEY_LAST, 0)

    private fun remember(context: Context, fingerprint: String) {
        prefs(context).edit().putString(KEY_BASE, fingerprint).putLong(KEY_LAST, System.currentTimeMillis()).apply()
    }

    /** Forgets the base, e.g. when cloud save is turned off: the next sync compares from scratch. */
    fun forget(context: Context) {
        prefs(context).edit().clear().apply()
    }

    sealed interface Result {
        data object Disabled : Result
        data object NotSignedIn : Result
        /** The game process is still running (game.lock); try again later. */
        data object Busy : Result
        data object InSync : Result
        data object Uploaded : Result
        data object Downloaded : Result
        /** Both sides changed; resolve with keep(). */
        data class Conflict(val local: SaveSummary, val cloud: SaveSummary) : Result
        data class Failed(val message: String) : Result
    }

    /**
     * Brings this device and the cloud together. Blocking: call from a
     * background thread. interactive = may show the Play Games sign-in.
     */
    fun sync(activity: Activity, interactive: Boolean): Result {
        if (!PlayGamesBridge.cloudSupported()) return Result.Disabled
        return try {
            if (!PlayGamesBridge.cloudSignIn(activity, interactive)) return Result.NotSignedIn
            val local = SaveBackup.readLocal(activity)
            val cloudFile = PlayGamesBridge.cloudRead(activity)
            val cloud = cloudFile?.let { readCloud(it) }
            val lf = local?.let { fingerprint(it) }
            val cf = cloud?.let { fingerprint(it) }
            when (decide(lf, cf, base(activity))) {
                Action.NONE -> {
                    if (lf != null) remember(activity, lf)
                    Result.InSync
                }
                Action.UPLOAD -> {
                    upload(activity, local!!)
                    Result.Uploaded
                }
                Action.DOWNLOAD -> {
                    download(activity, cloud!!)
                    Result.Downloaded
                }
                Action.CONFLICT -> Result.Conflict(
                    SaveSummary.of(local!!, SaveBackup.localModified(activity)),
                    SaveSummary.of(cloud!!, cloudFile!!.modified),
                )
            }
        } catch (_: GameRunningException) {
            Result.Busy
        } catch (e: IOException) {
            AppLog.e("Cloud save failed: ${e.message}")
            Result.Failed(e.message ?: "Cloud save failed.")
        } catch (e: Exception) {
            AppLog.e("Cloud save failed: $e")
            Result.Failed("Play Games could not be reached.")
        }
    }

    /** Resolves a conflict: keepLocal uploads this device's save, else the cloud save replaces it. */
    fun keep(activity: Activity, keepLocal: Boolean): Result = try {
        if (keepLocal) {
            val local = SaveBackup.readLocal(activity) ?: throw IOException("No save on this device.")
            upload(activity, local)
            Result.Uploaded
        } else {
            val file = PlayGamesBridge.cloudRead(activity) ?: throw IOException("No cloud save found.")
            download(activity, readCloud(file) ?: throw IOException("The cloud save is damaged."))
            Result.Downloaded
        }
    } catch (_: GameRunningException) {
        Result.Busy
    } catch (e: IOException) {
        AppLog.e("Cloud save failed: ${e.message}")
        Result.Failed(e.message ?: "Cloud save failed.")
    } catch (e: Exception) {
        AppLog.e("Cloud save failed: $e")
        Result.Failed("Play Games could not be reached.")
    }

    /** An empty or unreadable saved game counts as none. */
    private fun readCloud(file: CloudFile): SaveArchive? {
        if (file.data.isEmpty()) return null
        return try {
            decode(file.data)
        } catch (e: IOException) {
            AppLog.e("Cloud save ignored, it is damaged: ${e.message}")
            null
        }
    }

    private fun upload(activity: Activity, local: SaveArchive) {
        val summary = SaveSummary.of(local, System.currentTimeMillis())
        val description = "${summary.name.ifBlank { "Kingdom" }}: ${summary.points} points, ${summary.loot} loot"
        PlayGamesBridge.cloudWrite(activity, encode(local), description)
        remember(activity, fingerprint(local))
        AppLog.i("Cloud save uploaded.")
    }

    private fun download(activity: Activity, cloud: SaveArchive) {
        SaveBackup.replaceFromCloud(activity, cloud)
        remember(activity, fingerprint(cloud))
        AppLog.i("Cloud save downloaded.")
    }
}

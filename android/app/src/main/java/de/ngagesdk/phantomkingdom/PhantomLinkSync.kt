/* SPDX-License-Identifier: MIT */
package de.ngagesdk.phantomkingdom

import android.content.Context
import android.util.Base64
import java.io.IOException
import java.net.URI
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection

internal object PhantomLinkSync {
    private const val LIMIT = 1024 * 1024
    private const val PATH = "/v1/phantom-kingdom/save"
    private const val PREFS = "phantomlink_save"
    private val etagPattern = Regex("\"[1-9][0-9]*\"")

    data class Remote(val archive: SaveArchive, val etag: String)
    data class Conflict(val local: SaveSummary, val remote: SaveSummary, val localFingerprint: String,
                        val remoteFingerprint: String, val remoteEtag: String)
    sealed interface Result {
        data object InSync : Result
        data object Uploaded : Result
        data object Downloaded : Result
        data object Busy : Result
        data class NeedsChoice(val conflict: Conflict) : Result
        data class Failed(val message: String) : Result
    }

    internal fun endpoint(origin: String): URL {
        val uri = try { URI(origin.trim()) } catch (_: java.net.URISyntaxException) {
            throw IOException("Enter a valid HTTPS sync server origin.")
        }
        if (!uri.scheme.equals("https", true) || uri.host.isNullOrEmpty() || uri.userInfo != null ||
            uri.query != null || uri.fragment != null || (uri.path.isNotEmpty() && uri.path != "/") ||
            uri.port == 0 || uri.port > 65535) throw IOException("Enter an HTTPS origin without a path, user name or query.")
        return URI("https", null, uri.host, uri.port, PATH, null, null).toURL()
    }

    internal fun validEtag(tag: String): Boolean {
        if (!etagPattern.matches(tag)) return false
        val revision = tag.substring(1, tag.length - 1)
        val max = "18446744073709551615"
        return revision.length < max.length || (revision.length == max.length && revision <= max)
    }

    private fun scope(settings: AppSettings): String {
        val user = settings.arenaUser.map { if (it in 'A'..'Z') it + 32 else it }.joinToString("")
        val key = endpoint(settings.syncServer).toString() + "\n" + user
        return MessageDigest.getInstance("SHA-256").digest(key.toByteArray()).joinToString("") { "%02x".format(it) }
    }

    private fun connection(settings: AppSettings, method: String): HttpsURLConnection {
        if (!settings.hasAccount || ':' in settings.arenaUser || '\u0000' in settings.arenaUser || '\u0000' in settings.arenaPass) {
            throw IOException("Enter an existing Arena account (user names cannot contain a colon).")
        }
        val conn = endpoint(settings.syncServer).openConnection() as HttpsURLConnection
        conn.instanceFollowRedirects = false
        conn.connectTimeout = 10000
        conn.readTimeout = 30000
        conn.requestMethod = method
        conn.useCaches = false
        val credentials = "${settings.arenaUser}:${settings.arenaPass}".toByteArray(Charsets.UTF_8)
        conn.setRequestProperty("Authorization", "Basic " + Base64.encodeToString(credentials, Base64.NO_WRAP))
        conn.setRequestProperty("Cache-Control", "no-store")
        return conn
    }

    private fun read(settings: AppSettings): Remote? {
        val conn = connection(settings, "GET")
        try {
            when (val status = conn.responseCode) {
                404 -> return null
                200 -> {
                    val tag = conn.getHeaderField("ETag") ?: throw IOException("Server did not return a revision.")
                    if (!validEtag(tag)) throw IOException("Invalid server revision.")
                    val bytes = conn.inputStream.use { SaveArchive.readLimited(it, LIMIT) }
                    val archive = CloudSync.decode(bytes)
                    if (PhoneSave.isPhoneSave(archive.save)) PhoneSave.decrypt(archive.save, SaveArchive.identityImei(archive.identity))
                    return Remote(archive, tag)
                }
                401 -> throw IOException("Arena account authentication failed.")
                else -> throw IOException("Sync server returned HTTP $status.")
            }
        } finally { conn.disconnect() }
    }

    private fun write(settings: AppSettings, archive: SaveArchive, etag: String?) {
        val bytes = CloudSync.encode(archive)
        if (bytes.size > LIMIT) throw IOException("Save archive is too large.")
        val conn = connection(settings, "PUT")
        try {
            conn.doOutput = true
            conn.setFixedLengthStreamingMode(bytes.size)
            conn.setRequestProperty("Content-Type", "application/octet-stream")
            if (etag == null) conn.setRequestProperty("If-None-Match", "*") else conn.setRequestProperty("If-Match", etag)
            conn.outputStream.use { it.write(bytes) }
            when (val status = conn.responseCode) {
                if (etag == null) 201 else 200 -> {
                    val tag = conn.getHeaderField("ETag") ?: throw IOException("Server did not return a revision; sync again.")
                    if (!validEtag(tag)) throw IOException("Invalid server revision; sync again.")
                }
                412 -> throw IOException("Server save changed; sync again before choosing.")
                401 -> throw IOException("Arena account authentication failed.")
                else -> throw IOException("Sync server returned HTTP $status; sync again to check the result.")
            }
        } finally { conn.disconnect() }
    }

    private fun remember(context: Context, settings: AppSettings, fingerprint: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(scope(settings), fingerprint).apply()
    }

    private fun base(context: Context, settings: AppSettings): String? =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(scope(settings), null)

    fun sync(context: Context, settings: AppSettings): Result = attempt { SaveBackup.locked(context) {
        val local = SaveBackup.readLocalLocked(context, requireIdentity = true)
        val remote = read(settings)
        val lf = local?.let(CloudSync::fingerprint)
        val rf = remote?.archive?.let(CloudSync::fingerprint)
        when (CloudSync.decide(lf, rf, base(context, settings))) {
            CloudSync.Action.NONE -> { if (lf != null) remember(context, settings, lf); Result.InSync }
            CloudSync.Action.UPLOAD -> {
                write(settings, local!!, remote?.etag)
                remember(context, settings, lf!!)
                Result.Uploaded
            }
            CloudSync.Action.DOWNLOAD -> {
                SaveBackup.replaceFromCloudLocked(context, remote!!.archive, "save-before-phantomlink.zip")
                remember(context, settings, rf!!)
                Result.Downloaded
            }
            CloudSync.Action.CONFLICT -> Result.NeedsChoice(Conflict(
                SaveSummary.of(local!!, SaveBackup.localModified(context)),
                SaveSummary.of(remote!!.archive, 0), lf!!, rf!!, remote.etag,
            ))
        }
    } }

    fun keep(context: Context, settings: AppSettings, conflict: Conflict, local: Boolean): Result = attempt { SaveBackup.locked(context) {
        val current = SaveBackup.readLocalLocked(context, requireIdentity = true) ?: throw IOException("The local save changed; sync again.")
        if (CloudSync.fingerprint(current) != conflict.localFingerprint) throw IOException("The local save changed; sync again.")
        val remote = read(settings) ?: throw IOException("The server save changed; sync again.")
        if (remote.etag != conflict.remoteEtag || CloudSync.fingerprint(remote.archive) != conflict.remoteFingerprint) {
            throw IOException("The server save changed; sync again.")
        }
        if (local) {
            write(settings, current, remote.etag)
            remember(context, settings, conflict.localFingerprint)
            Result.Uploaded
        } else {
            SaveBackup.replaceFromCloudLocked(context, remote.archive, "save-before-phantomlink.zip")
            remember(context, settings, CloudSync.fingerprint(remote.archive))
            Result.Downloaded
        }
    } }

    private inline fun attempt(action: () -> Result): Result = try {
        action()
    } catch (_: GameRunningException) {
        Result.Busy
    } catch (e: IOException) {
        AppLog.e("PhantomLink save sync failed: ${e.message}")
        Result.Failed(e.message ?: "Could not reach the sync server.")
    }
}

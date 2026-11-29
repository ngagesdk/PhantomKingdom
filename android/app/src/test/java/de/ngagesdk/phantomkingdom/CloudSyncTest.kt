/* SPDX-License-Identifier: MIT */
package de.ngagesdk.phantomkingdom

import de.ngagesdk.phantomkingdom.CloudSync.Action
import java.util.zip.CRC32
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class CloudSyncTest {
    private val identity = "# identity\nimei=490154203237518\n".toByteArray()

    private fun save(points: Int = 1234, loot: Int = 56789, name: String = "dangerboy"): ByteArray {
        val data = ByteArray(0x2958)
        data[9] = (points shr 16).toByte(); data[10] = (points shr 8).toByte(); data[11] = points.toByte()
        data[12] = (loot shr 16).toByte(); data[13] = (loot shr 8).toByte(); data[14] = loot.toByte()
        name.toByteArray(Charsets.ISO_8859_1).copyInto(data, 0x20)
        val crc = CRC32().apply { update(data, 0, data.size - 4) }.value
        repeat(4) { data[data.size - 4 + it] = (crc shr (it * 8)).toByte() }
        return data
    }

    @Test fun nothingAnywhere() = assertEquals(Action.NONE, CloudSync.decide(null, null, null))
    @Test fun equalSides() = assertEquals(Action.NONE, CloudSync.decide("a", "a", null))
    @Test fun onlyLocal() = assertEquals(Action.UPLOAD, CloudSync.decide("a", null, null))
    @Test fun onlyCloud() = assertEquals(Action.DOWNLOAD, CloudSync.decide(null, "a", "x"))
    @Test fun localChanged() = assertEquals(Action.UPLOAD, CloudSync.decide("b", "a", "a"))
    @Test fun cloudChanged() = assertEquals(Action.DOWNLOAD, CloudSync.decide("a", "b", "a"))
    @Test fun bothChanged() = assertEquals(Action.CONFLICT, CloudSync.decide("b", "c", "a"))
    @Test fun neverSyncedButDifferent() = assertEquals(Action.CONFLICT, CloudSync.decide("b", "c", null))

    @Test fun roundTripKeepsFingerprint() {
        val archive = SaveArchive(save(), identity)
        val back = CloudSync.decode(CloudSync.encode(archive))
        assertEquals(CloudSync.fingerprint(archive), CloudSync.fingerprint(back))
    }

    @Test fun identityChangesFingerprint() {
        val other = "imei=000000000000000\n".toByteArray()
        assertNotEquals(
            CloudSync.fingerprint(SaveArchive(save(), identity)),
            CloudSync.fingerprint(SaveArchive(save(), other)),
        )
    }

    @Test fun summaryFromHeader() {
        val s = SaveSummary.of(SaveArchive(save(), identity), 42)
        assertEquals(SaveSummary("dangerboy", 1234, 56789, 42), s)
    }
}

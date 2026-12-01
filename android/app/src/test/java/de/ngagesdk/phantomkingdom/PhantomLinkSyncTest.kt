/* SPDX-License-Identifier: MIT */
package de.ngagesdk.phantomkingdom

import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class PhantomLinkSyncTest {
    @Test fun endpointUsesHttpsOriginAndFixedPath() {
        assertEquals("https://sync.example.org:8443/v1/phantom-kingdom/save",
            PhantomLinkSync.endpoint("https://sync.example.org:8443/").toString())
    }

    @Test fun rejectsUnsafeOrigins() {
        for (origin in listOf("", "http://example.org", "https://user@example.org", "https://example.org/path",
                "https://example.org?x=1", "https://example.org#fragment", "https://example.org:0")) {
            assertThrows(origin, IOException::class.java) { PhantomLinkSync.endpoint(origin) }
        }
    }

    @Test fun validatesRevisions() {
        for (tag in listOf("1", "W/\"1\"", "\"0\"", "\"01\"", "\"1\",\"2\"", "\"18446744073709551616\"")) {
            org.junit.Assert.assertFalse(tag, PhantomLinkSync.validEtag(tag))
        }
        org.junit.Assert.assertTrue(PhantomLinkSync.validEtag("\"18446744073709551615\""))
    }
}

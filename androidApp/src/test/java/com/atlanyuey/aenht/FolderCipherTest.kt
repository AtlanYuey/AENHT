package com.atlanyuey.aenht

import com.atlanyuey.aenht.core.FolderCipher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The sync folder's encryption. The two sample files are in the iOS tests too: each app opens the other's. */
class FolderCipherTest {
    private val text = "{\"device\":\"iPad 小米\"}"
    private val plain = "AQAAAQIDBAUGBwgJCgsMDQ4PAAECAwQFBgcICQoLybZOCKKPkzMtfY8pJS6Ui/ZLxV7ibkRm60eOymgpdQChkxtG8+OIBg=="
    private val locked = "AQEQERITFBUWFxgZGhscHR4fDA0ODxAREhMUFRYXOJ5m0kVdjsXR438R60B2l3CzHjB2Oh5XmVDluOHcKGatFi2+mrgFHQ=="

    @Test fun opensTheSampleFiles() {
        assertEquals(text, FolderCipher(null).open(plain))
        assertEquals(text, FolderCipher("密码 pässword").open(locked))
    }

    @Test fun nothingCanBeReadInTheFile() {
        val a = FolderCipher("one")
        val file = a.seal(text)
        assertFalse(file.contains("iPad"))
        assertNotEquals(file, a.seal(text))
        assertEquals(text, FolderCipher("one").open(file))
    }

    @Test fun anotherPasswordIsLocked() {
        val file = FolderCipher("one").seal(text)
        for (other in listOf(FolderCipher("two"), FolderCipher(null))) {
            assertNull(other.open(file))
            assertTrue(other.isLocked(file))
        }
        assertTrue(FolderCipher("one").isLocked(FolderCipher(null).seal(text)))
        assertFalse(FolderCipher("one").isLocked(file))
    }

    @Test fun aDamagedOrForeignFileIsPassedOver() {
        val cipher = FolderCipher(null)
        for (file in listOf("", "{\"device\":\"x\"}", plain.take(40), plain.dropLast(8) + "AAAAAAA=")) {
            assertNull(cipher.open(file))
            assertFalse(cipher.isLocked(file))
        }
    }
}

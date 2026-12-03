package com.eslam.ghbuilder

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CertDigestTest {
    @Test
    fun normalizeAcceptsColonSeparatedUppercase() {
        val colon = (0 until 32).joinToString(":") { "AB" }
        assertEquals("ab".repeat(32), CertDigest.normalizeSha256(colon))
    }

    @Test
    fun normalizeAcceptsPlainLowercase() {
        val plain = "0123456789abcdef".repeat(4)
        assertEquals(plain, CertDigest.normalizeSha256(plain))
    }

    @Test
    fun normalizeRejectsWrongLength() {
        assertNull(CertDigest.normalizeSha256("abcd"))
        assertNull(CertDigest.normalizeSha256("a".repeat(63)))
        assertNull(CertDigest.normalizeSha256("a".repeat(65)))
    }

    @Test
    fun normalizeRejectsNonHex() {
        assertNull(CertDigest.normalizeSha256("z".repeat(64)))
    }

    @Test
    fun sha256HexOfEmptyIsKnownDigest() {
        assertEquals(
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            CertDigest.sha256Hex(ByteArray(0))
        )
    }
}

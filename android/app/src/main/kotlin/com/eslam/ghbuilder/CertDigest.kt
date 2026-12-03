package com.eslam.ghbuilder

import java.security.MessageDigest

/** Pure helpers for signer-certificate digests (unit-testable on the JVM). */
object CertDigest {
    /** Normalizes a SHA-256 fingerprint (colon/space separated, any case) to
     *  lowercase hex; returns null when it is not exactly 64 hex chars. */
    fun normalizeSha256(raw: String): String? {
        val cleaned = raw.replace(":", "").replace(" ", "").lowercase()
        if (cleaned.length != 64) return null
        if (!cleaned.all { it in '0'..'9' || it in 'a'..'f' }) return null
        return cleaned
    }

    fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        return digest.joinToString("") { "%02x".format(it) }
    }
}

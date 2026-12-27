package com.atlanyuey.aenht.core

import java.text.Normalizer
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * What the sync folder's files are encrypted with (AES-256-GCM), the same in
 * both apps. Without a [password] the key is one every copy of the app has:
 * the files can't be read by looking at them, but any AENHT opens them.
 *
 * A file is base64 of: format (1), whether a password is used (0/1), salt
 * (16), nonce (12), the encrypted text with its tag. The first two parts are
 * authenticated too.
 */
internal class FolderCipher(password: String?) {
    private val password = password?.takeIf { it.isNotEmpty() }?.let { Normalizer.normalize(it, Normalizer.Form.NFC) }
    private val flag: Byte = if (this.password == null) 0 else 1
    private val salt = random(SALT)
    private val keys = HashMap<String, SecretKeySpec>()

    /** Whether [file] is one this cipher can't open: with another password, or only one side uses one. */
    fun isLocked(file: String): Boolean {
        val bytes = decode(file) ?: return false
        return bytes[1] != flag || (password != null && open(file) == null)
    }

    fun open(file: String): String? {
        val bytes = decode(file)?.takeIf { it[1] == flag } ?: return null
        return runCatching {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(bytes.copyOfRange(2, HEADER)), GCMParameterSpec(128, bytes, HEADER, NONCE))
            cipher.updateAAD(bytes, 0, HEADER)
            cipher.doFinal(bytes, HEADER + NONCE, bytes.size - HEADER - NONCE).decodeToString()
        }.getOrNull()
    }

    fun seal(text: String): String {
        val header = byteArrayOf(FORMAT, flag) + salt
        val nonce = random(NONCE)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(salt), GCMParameterSpec(128, nonce))
        cipher.updateAAD(header)
        return Base64.getEncoder().encodeToString(header + nonce + cipher.doFinal(text.encodeToByteArray()))
    }

    private fun decode(file: String): ByteArray? = runCatching { Base64.getDecoder().decode(file.trim()) }.getOrNull()
        ?.takeIf { it.size >= HEADER + NONCE + 16 && it[0] == FORMAT }

    /** Slow on purpose with a password, so each is worked out once. */
    private fun key(salt: ByteArray): SecretKeySpec = synchronized(keys) {
        keys.getOrPut(salt.toList().toString()) {
            val spec = PBEKeySpec((password ?: "AENHT").toCharArray(), salt, if (password == null) 1_000 else 300_000, 256)
            SecretKeySpec(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded, "AES")
        }
    }

    private companion object {
        const val FORMAT: Byte = 1
        const val SALT = 16
        const val NONCE = 12
        const val HEADER = 2 + SALT
        fun random(size: Int) = ByteArray(size).also { java.security.SecureRandom().nextBytes(it) }
    }
}

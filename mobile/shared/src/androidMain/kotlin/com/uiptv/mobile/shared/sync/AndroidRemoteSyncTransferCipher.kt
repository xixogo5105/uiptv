package com.uiptv.mobile.shared.sync

import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.security.SecureRandom
import java.io.File
import java.util.Arrays
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

internal object AndroidRemoteSyncTransferCipher {
    private val magic = "UIPTVRS2".toByteArray(Charsets.US_ASCII)
    private const val keyAlgorithm = "PBKDF2WithHmacSHA256"
    private const val cipherAlgorithm = "AES/GCM/NoPadding"
    private const val iterations = 210_000
    private const val keyBits = 256
    private const val saltBytes = 16
    private const val nonceBytes = 12
    private const val tagBits = 128
    private const val bufferBytes = 256 * 1024

    fun encrypt(source: File, destination: File, verificationCode: String, sessionId: String) {
        encrypt(source, destination, verificationCode, sessionId, SecureRandom())
    }

    internal fun encrypt(
        source: File,
        destination: File,
        verificationCode: String,
        sessionId: String,
        random: SecureRandom
    ) {
        val salt = ByteArray(saltBytes).also(random::nextBytes)
        val nonce = ByteArray(nonceBytes).also(random::nextBytes)
        val cipher = initCipher(Cipher.ENCRYPT_MODE, verificationCode, sessionId, salt, nonce)
        BufferedOutputStream(destination.outputStream()).use { output ->
            output.write(magic)
            output.write(salt)
            output.write(nonce)
            javax.crypto.CipherOutputStream(output, cipher).use { encryptedOutput ->
                BufferedInputStream(source.inputStream()).use { input -> input.copyTo(encryptedOutput) }
            }
        }
    }

    fun decrypt(source: File, destination: File, verificationCode: String, sessionId: String) {
        BufferedInputStream(source.inputStream()).use { input ->
            val header = input.readExact(magic.size, "header")
            require(Arrays.equals(magic, header)) { "Remote sync transfer is not encrypted." }
            val salt = input.readExact(saltBytes, "salt")
            val nonce = input.readExact(nonceBytes, "nonce")
            val cipher = initCipher(Cipher.DECRYPT_MODE, verificationCode, sessionId, salt, nonce)
            BufferedOutputStream(destination.outputStream()).use { output ->
                val inputBuffer = ByteArray(bufferBytes)
                var outputBuffer = ByteArray(cipher.getOutputSize(inputBuffer.size))
                while (true) {
                    val bytesRead = input.read(inputBuffer)
                    if (bytesRead < 0) {
                        break
                    }
                    val requiredOutputSize = cipher.getOutputSize(bytesRead)
                    if (outputBuffer.size < requiredOutputSize) {
                        outputBuffer = ByteArray(requiredOutputSize)
                    }
                    val bytesDecrypted = cipher.update(inputBuffer, 0, bytesRead, outputBuffer, 0)
                    if (bytesDecrypted > 0) {
                        output.write(outputBuffer, 0, bytesDecrypted)
                    }
                }
                val finalOutputSize = cipher.getOutputSize(0)
                if (outputBuffer.size < finalOutputSize) {
                    outputBuffer = ByteArray(finalOutputSize)
                }
                val finalBytes = cipher.doFinal(outputBuffer, 0)
                if (finalBytes > 0) {
                    output.write(outputBuffer, 0, finalBytes)
                }
            }
        }
    }

    private fun initCipher(
        mode: Int,
        verificationCode: String,
        sessionId: String,
        salt: ByteArray,
        nonce: ByteArray
    ): Cipher {
        val keyBytes = deriveKey(verificationCode, sessionId, salt)
        val key = try {
            SecretKeySpec(keyBytes, "AES")
        } finally {
            keyBytes.fill(0)
        }
        return Cipher.getInstance(cipherAlgorithm).apply {
            init(mode, key, GCMParameterSpec(tagBits, nonce))
        }
    }

    private fun deriveKey(verificationCode: String, sessionId: String, salt: ByteArray): ByteArray {
        val password = "$verificationCode:$sessionId".toCharArray()
        val spec = PBEKeySpec(password, salt, iterations, keyBits)
        return try {
            SecretKeyFactory.getInstance(keyAlgorithm).generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
            password.fill('\u0000')
        }
    }

    private fun BufferedInputStream.readExact(size: Int, label: String): ByteArray {
        val bytes = ByteArray(size)
        var offset = 0
        while (offset < size) {
            val count = read(bytes, offset, size - offset)
            if (count < 0) {
                break
            }
            offset += count
        }
        require(offset == size) { "Remote sync encrypted transfer is missing $label." }
        return bytes
    }
}

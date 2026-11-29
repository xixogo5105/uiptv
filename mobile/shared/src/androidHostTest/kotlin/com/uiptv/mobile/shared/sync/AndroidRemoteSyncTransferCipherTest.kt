package com.uiptv.mobile.shared.sync

import java.io.File
import java.security.SecureRandom
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class AndroidRemoteSyncTransferCipherTest {
    private val transferSecret = "AbCdEfGhIjKlMnOpQrStUw"
    private val sessionId = "cross-platform-session-1"
    private val vectorHex = "5549505456525332000102030405060708090a0b0c0d0e0f101112131415161718191a1b5c2604f15ac119582d2e0d00891f5893896b834d3247de2a5cd41d3c06d45c2b354e7dc9787dd7191a0ab91e0272ac8749c1a68343563bb3"

    @Test
    fun decryptsTheDesktopVersionTwoTransferVector() {
        val source = File.createTempFile("uiptv-transfer-vector-", ".bin")
        val destination = File.createTempFile("uiptv-transfer-output-", ".txt")
        try {
            source.writeBytes(vectorHex.hexBytes())
            AndroidRemoteSyncTransferCipher.decrypt(source, destination, transferSecret, sessionId)
            assertEquals("UIPTV remote sync cross-platform vector\n", destination.readText(Charsets.UTF_8))
        } finally {
            source.delete()
            destination.delete()
        }
    }

    @Test
    fun encryptsTheDesktopVersionTwoTransferVector() {
        val source = File.createTempFile("uiptv-transfer-payload-", ".txt")
        val destination = File.createTempFile("uiptv-transfer-vector-", ".bin")
        try {
            source.writeText("UIPTV remote sync cross-platform vector\n", Charsets.UTF_8)
            AndroidRemoteSyncTransferCipher.encrypt(source, destination, transferSecret, sessionId, VectorSecureRandom())
            assertEquals(vectorHex, destination.readBytes().hexString())
        } finally {
            source.delete()
            destination.delete()
        }
    }

    @Test
    fun rejectsWrongSecretAndModifiedTag() {
        val source = File.createTempFile("uiptv-transfer-vector-", ".bin")
        val destination = File.createTempFile("uiptv-transfer-output-", ".txt")
        try {
            val vector = vectorHex.hexBytes()
            source.writeBytes(vector)
            assertFailsWith<Exception> {
                AndroidRemoteSyncTransferCipher.decrypt(source, destination, "AAAAAAAAAAAAAAAAAAAAAA", sessionId)
            }
            vector[vector.lastIndex] = (vector.last().toInt() xor 1).toByte()
            source.writeBytes(vector)
            assertFailsWith<Exception> {
                AndroidRemoteSyncTransferCipher.decrypt(source, destination, transferSecret, sessionId)
            }
        } finally {
            source.delete()
            destination.delete()
        }
    }

    @Test
    fun remoteSyncTransportAllowsHttpsAndLoopbackOnlyHttp() {
        assertEquals("https://desktop.example:8443", validateRemoteSyncBaseUrl("HTTPS://desktop.example:8443/"))
        assertEquals("http://127.0.0.1:8888", validateRemoteSyncBaseUrl("http://127.0.0.1:8888/"))
        assertFailsWith<java.io.IOException> { validateRemoteSyncBaseUrl("http://192.168.1.25:8888") }
        assertFailsWith<java.io.IOException> { validateRemoteSyncBaseUrl("https://desktop.example:8443/other-path") }
    }

    private fun String.hexBytes(): ByteArray = chunked(2).map { it.toInt(16).toByte() }.toByteArray()

    private fun ByteArray.hexString(): String = joinToString("") { "%02x".format(it.toInt() and 0xff) }

    private class VectorSecureRandom : SecureRandom() {
        private var next = 0

        override fun nextBytes(bytes: ByteArray) {
            for (index in bytes.indices) bytes[index] = next++.toByte()
        }
    }
}

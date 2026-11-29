package com.uiptv.service.remotesync;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HexFormat;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class RemoteSyncTransferCipherInteropTest {
    private static final String TRANSFER_SECRET = "AbCdEfGhIjKlMnOpQrStUw";
    private static final String SESSION_ID = "cross-platform-session-1";
    private static final String EXPECTED_PAYLOAD = "UIPTV remote sync cross-platform vector\n";
    private static final String VERSION_TWO_VECTOR_HEX = "5549505456525332000102030405060708090a0b0c0d0e0f101112131415161718191a1b5c2604f15ac119582d2e0d00891f5893896b834d3247de2a5cd41d3c06d45c2b354e7dc9787dd7191a0ab91e0272ac8749c1a68343563bb3";

    @TempDir
    Path tempDir;

    @Test
    void decryptsVersionTwoCrossPlatformVector() throws Exception {
        Path encrypted = tempDir.resolve("vector.bin");
        Path decrypted = tempDir.resolve("vector.txt");
        Files.write(encrypted, HexFormat.of().parseHex(VERSION_TWO_VECTOR_HEX));

        RemoteSyncTransferCipher.decrypt(encrypted, decrypted, TRANSFER_SECRET, SESSION_ID);

        assertEquals(EXPECTED_PAYLOAD, Files.readString(decrypted, StandardCharsets.UTF_8));
    }

    @Test
    void encryptsVersionTwoCrossPlatformVector() throws Exception {
        Path source = tempDir.resolve("payload.txt");
        Path encrypted = tempDir.resolve("encrypted.bin");
        Files.writeString(source, EXPECTED_PAYLOAD, StandardCharsets.UTF_8);

        RemoteSyncTransferCipher.encrypt(source, encrypted, TRANSFER_SECRET, SESSION_ID, new VectorSecureRandom());

        assertEquals(VERSION_TWO_VECTOR_HEX, HexFormat.of().formatHex(Files.readAllBytes(encrypted)));
    }

    @Test
    void wrongSecretAndModifiedAuthenticationTagAreRejected() throws Exception {
        byte[] vector = HexFormat.of().parseHex(VERSION_TWO_VECTOR_HEX);
        Path encrypted = tempDir.resolve("vector.bin");
        Path decrypted = tempDir.resolve("vector.txt");

        Files.write(encrypted, vector);
        assertThrows(IOException.class, () -> RemoteSyncTransferCipher.decrypt(encrypted, decrypted, "AAAAAAAAAAAAAAAAAAAAAA", SESSION_ID));

        vector[vector.length - 1] ^= 0x01;
        Files.write(encrypted, vector);
        assertThrows(IOException.class, () -> RemoteSyncTransferCipher.decrypt(encrypted, decrypted, TRANSFER_SECRET, SESSION_ID));
        assertTrue(Files.size(encrypted) > 8);
    }

    private static final class VectorSecureRandom extends java.security.SecureRandom {
        private int next;

        @Override
        public void nextBytes(byte[] bytes) {
            for (int index = 0; index < bytes.length; index++) {
                bytes[index] = (byte) next++;
            }
        }
    }
}

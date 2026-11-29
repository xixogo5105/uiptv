package com.uiptv.service.remotesync;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class VerificationCodeGeneratorTest {
    @Test
    void transferSecretHas128BitsOfUrlSafeRandomMaterial() {
        String first = VerificationCodeGenerator.createTransferSecret();
        String second = VerificationCodeGenerator.createTransferSecret();

        assertTrue(first.matches("[A-Za-z0-9_-]{22}"));
        assertTrue(second.matches("[A-Za-z0-9_-]{22}"));
        assertNotEquals(first, second);
    }
}

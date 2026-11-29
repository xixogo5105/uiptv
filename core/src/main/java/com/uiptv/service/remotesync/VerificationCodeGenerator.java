package com.uiptv.service.remotesync;

import java.security.SecureRandom;
import java.util.Base64;

public final class VerificationCodeGenerator {
    private static final SecureRandom RANDOM = new SecureRandom();

    private VerificationCodeGenerator() {
    }

    /** Returns a 128-bit, URL-safe, one-time transfer secret. */
    public static String createTransferSecret() {
        byte[] secret = new byte[16];
        RANDOM.nextBytes(secret);
        try {
            return Base64.getUrlEncoder().withoutPadding().encodeToString(secret);
        } finally {
            java.util.Arrays.fill(secret, (byte) 0);
        }
    }
}

package com.uiptv.util;

import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import java.util.prefs.BackingStoreException;
import java.util.prefs.Preferences;

/** Machine-local LAN access state and a revocable shared pairing key. */
public final class LanAccessSettings {
    private static final String ENABLED_KEY = "lanAccessEnabled";
    private static final String ACCESS_KEY_REQUIRED_KEY = "lanAccessKeyRequired";
    private static final String SALT_KEY = "lanAccessKeySalt";
    private static final String HASH_KEY = "lanAccessKeyHash";
    private static final SecureRandom SECURE_RANDOM = new SecureRandom();
    private static final LanAccessSettings INSTANCE = new LanAccessSettings(
            Preferences.userNodeForPackage(LanAccessSettings.class));

    private final Preferences preferences;

    LanAccessSettings(Preferences preferences) {
        this.preferences = preferences;
    }

    public static LanAccessSettings getInstance() {
        return INSTANCE;
    }

    public boolean isEnabled() {
        return preferences.getBoolean(ENABLED_KEY, false);
    }

    /** Older LAN-enabled installations continue to require their existing pairing key. */
    public boolean isAccessKeyRequired() {
        return preferences.getBoolean(ACCESS_KEY_REQUIRED_KEY, true);
    }

    /** Enables LAN access and returns a one-time 256-bit key for the owner to share with devices. */
    public synchronized String enableAndCreateAccessKey() {
        byte[] tokenBytes = new byte[32];
        byte[] salt = new byte[16];
        SECURE_RANDOM.nextBytes(tokenBytes);
        SECURE_RANDOM.nextBytes(salt);
        String accessKey = Base64.getUrlEncoder().withoutPadding().encodeToString(tokenBytes);
        byte[] hash = hash(salt, tokenBytes);
        try {
            preferences.put(SALT_KEY, Base64.getEncoder().encodeToString(salt));
            preferences.put(HASH_KEY, Base64.getEncoder().encodeToString(hash));
            preferences.putBoolean(ENABLED_KEY, true);
            preferences.putBoolean(ACCESS_KEY_REQUIRED_KEY, true);
            preferences.flush();
            return accessKey;
        } catch (BackingStoreException | RuntimeException error) {
            preferences.remove(ENABLED_KEY);
            preferences.remove(SALT_KEY);
            preferences.remove(HASH_KEY);
            try {
                preferences.flush();
            } catch (BackingStoreException ignored) {
                // The original failure is surfaced below; the listener also fails closed if the preference is absent.
            }
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        } finally {
            Arrays.fill(tokenBytes, (byte) 0);
            Arrays.fill(salt, (byte) 0);
            Arrays.fill(hash, (byte) 0);
        }
    }

    /** Enables HTTPS LAN access without pairing-key authentication for legacy clients. */
    public synchronized void enableWithoutAccessKey() {
        try {
            preferences.remove(SALT_KEY);
            preferences.remove(HASH_KEY);
            preferences.putBoolean(ACCESS_KEY_REQUIRED_KEY, false);
            preferences.putBoolean(ENABLED_KEY, true);
            preferences.flush();
        } catch (BackingStoreException | RuntimeException error) {
            preferences.remove(ENABLED_KEY);
            preferences.remove(ACCESS_KEY_REQUIRED_KEY);
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        }
    }

    /** Disables LAN access and revokes the shared key. */
    public synchronized void disable() {
        preferences.remove(ENABLED_KEY);
        preferences.remove(SALT_KEY);
        preferences.remove(HASH_KEY);
        preferences.remove(ACCESS_KEY_REQUIRED_KEY);
        try {
            preferences.flush();
        } catch (BackingStoreException error) {
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        }
    }

    public boolean isAuthorized(String accessKey) {
        if (!isEnabled() || accessKey == null || accessKey.length() != 43) {
            return false;
        }
        try {
            byte[] candidate = Base64.getUrlDecoder().decode(accessKey);
            byte[] salt = Base64.getDecoder().decode(preferences.get(SALT_KEY, ""));
            byte[] expected = Base64.getDecoder().decode(preferences.get(HASH_KEY, ""));
            byte[] actual = hash(salt, candidate);
            try {
                return candidate.length == 32 && expected.length == 32 && MessageDigest.isEqual(expected, actual);
            } finally {
                Arrays.fill(candidate, (byte) 0);
                Arrays.fill(salt, (byte) 0);
                Arrays.fill(expected, (byte) 0);
                Arrays.fill(actual, (byte) 0);
            }
        } catch (IllegalArgumentException error) {
            return false;
        }
    }

    private static byte[] hash(byte[] salt, byte[] token) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            digest.update(salt);
            return digest.digest(token);
        } catch (java.security.GeneralSecurityException error) {
            throw new IllegalStateException("SHA-256 is unavailable", error);
        }
    }
}

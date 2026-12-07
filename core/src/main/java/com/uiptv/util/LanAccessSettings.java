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
    private static final String INSECURE_HTTP_ENABLED_KEY = "lanInsecureHttpEnabled";
    private static final String ACCESS_KEY_REQUIRED_KEY = "lanAccessKeyRequired";
    private static final String ALLOW_WITHOUT_KEY_KEY = "lanAccessAllowWithoutKey";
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

    /** Whether the explicitly accepted, unencrypted HTTP listener is exposed to the LAN. */
    public boolean isInsecureHttpEnabled() {
        return preferences.getBoolean(INSECURE_HTTP_ENABLED_KEY, false);
    }

    public synchronized void setInsecureHttpEnabled(boolean enabled) {
        try {
            preferences.putBoolean(INSECURE_HTTP_ENABLED_KEY, enabled);
            preferences.flush();
        } catch (BackingStoreException | RuntimeException error) {
            throw new IllegalStateException("Unable to persist insecure LAN HTTP setting", error);
        }
    }

    /** Whether non-loopback HTTPS requests must provide the saved LAN access key. */
    public boolean isAccessKeyRequired() {
        return !isAccessAllowedWithoutKey();
    }

    /** No-key access is an explicit opt-in and defaults to off. */
    public boolean isAccessAllowedWithoutKey() {
        String configured = preferences.get(ALLOW_WITHOUT_KEY_KEY, null);
        if (configured != null) {
            return Boolean.parseBoolean(configured);
        }
        // Preserve a user's earlier explicit no-key choice when upgrading from the one-time prompt.
        return !preferences.getBoolean(ACCESS_KEY_REQUIRED_KEY, true);
    }

    /** Returns whether a valid salted key hash is stored without exposing the key itself. */
    public boolean hasAccessKey() {
        try {
            byte[] salt = Base64.getDecoder().decode(preferences.get(SALT_KEY, ""));
            byte[] hash = Base64.getDecoder().decode(preferences.get(HASH_KEY, ""));
            try {
                return salt.length == 16 && hash.length == 32;
            } finally {
                Arrays.fill(salt, (byte) 0);
                Arrays.fill(hash, (byte) 0);
            }
        } catch (IllegalArgumentException error) {
            return false;
        }
    }

    /** Enables LAN access and returns a one-time 256-bit key for the owner to share with devices. */
    public synchronized String enableAndCreateAccessKey() {
        return createAndPersistAccessKey(true);
    }

    /** Enables LAN access and requires the previously issued key without changing that key. */
    public synchronized void enableWithExistingAccessKey() {
        if (!hasAccessKey()) {
            throw new IllegalStateException("No LAN access key has been issued");
        }
        try {
            preferences.putBoolean(ENABLED_KEY, true);
            preferences.putBoolean(ALLOW_WITHOUT_KEY_KEY, false);
            preferences.putBoolean(ACCESS_KEY_REQUIRED_KEY, true);
            preferences.flush();
        } catch (BackingStoreException | RuntimeException error) {
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        }
    }

    /** Rotates the active key. The old key stops authorizing requests as soon as preferences are flushed. */
    public synchronized String resetAccessKey() {
        if (!isEnabled() || isAccessAllowedWithoutKey()) {
            throw new IllegalStateException("The LAN access key can only be reset while key protection is active");
        }
        return createAndPersistAccessKey(false);
    }

    private String createAndPersistAccessKey(boolean setKeyRequired) {
        byte[] tokenBytes = new byte[32];
        byte[] salt = new byte[16];
        SECURE_RANDOM.nextBytes(tokenBytes);
        SECURE_RANDOM.nextBytes(salt);
        String accessKey = Base64.getUrlEncoder().withoutPadding().encodeToString(tokenBytes);
        byte[] hash = hash(salt, tokenBytes);
        String previousSalt = preferences.get(SALT_KEY, null);
        String previousHash = preferences.get(HASH_KEY, null);
        boolean previousEnabled = preferences.getBoolean(ENABLED_KEY, false);
        String previousAllowWithoutKey = preferences.get(ALLOW_WITHOUT_KEY_KEY, null);
        String previousKeyRequired = preferences.get(ACCESS_KEY_REQUIRED_KEY, null);
        try {
            preferences.put(SALT_KEY, Base64.getEncoder().encodeToString(salt));
            preferences.put(HASH_KEY, Base64.getEncoder().encodeToString(hash));
            preferences.putBoolean(ENABLED_KEY, true);
            if (setKeyRequired) {
                preferences.putBoolean(ALLOW_WITHOUT_KEY_KEY, false);
                preferences.putBoolean(ACCESS_KEY_REQUIRED_KEY, true);
            }
            preferences.flush();
            return accessKey;
        } catch (BackingStoreException | RuntimeException error) {
            restorePreference(SALT_KEY, previousSalt);
            restorePreference(HASH_KEY, previousHash);
            restorePreference(ALLOW_WITHOUT_KEY_KEY, previousAllowWithoutKey);
            restorePreference(ACCESS_KEY_REQUIRED_KEY, previousKeyRequired);
            preferences.putBoolean(ENABLED_KEY, previousEnabled);
            try {
                preferences.flush();
            } catch (BackingStoreException ignored) {
                // The original failure is surfaced below.
            }
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        } finally {
            Arrays.fill(tokenBytes, (byte) 0);
            Arrays.fill(salt, (byte) 0);
            Arrays.fill(hash, (byte) 0);
        }
    }

    /** Enables HTTPS LAN access without pairing-key authentication while retaining any existing key. */
    public synchronized void enableWithoutAccessKey() {
        try {
            preferences.putBoolean(ALLOW_WITHOUT_KEY_KEY, true);
            preferences.putBoolean(ACCESS_KEY_REQUIRED_KEY, false);
            preferences.putBoolean(ENABLED_KEY, true);
            preferences.flush();
        } catch (BackingStoreException | RuntimeException error) {
            preferences.remove(ENABLED_KEY);
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        }
    }

    /** Changes the no-key LAN policy without rotating or deleting the stored access key. */
    public synchronized void setAccessAllowedWithoutKey(boolean allowed) {
        try {
            preferences.putBoolean(ALLOW_WITHOUT_KEY_KEY, allowed);
            preferences.putBoolean(ACCESS_KEY_REQUIRED_KEY, !allowed);
            preferences.flush();
        } catch (BackingStoreException | RuntimeException error) {
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        }
    }

    /** Disables LAN access and revokes the shared key. */
    public synchronized void disable() {
        preferences.remove(ENABLED_KEY);
        preferences.remove(SALT_KEY);
        preferences.remove(HASH_KEY);
        preferences.remove(ALLOW_WITHOUT_KEY_KEY);
        preferences.remove(ACCESS_KEY_REQUIRED_KEY);
        try {
            preferences.flush();
        } catch (BackingStoreException error) {
            throw new IllegalStateException("Unable to persist LAN access settings", error);
        }
    }

    private void restorePreference(String key, String value) {
        if (value == null) {
            preferences.remove(key);
        } else {
            preferences.put(key, value);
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

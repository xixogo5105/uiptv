package com.uiptv.util;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.UUID;
import java.util.prefs.BackingStoreException;
import java.util.prefs.Preferences;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class LanAccessSettingsTest {
    private Preferences preferences;
    private LanAccessSettings settings;

    @BeforeEach
    void createIsolatedSettings() {
        preferences = Preferences.userRoot().node("com/uiptv/tests/lan-access-" + UUID.randomUUID());
        settings = new LanAccessSettings(preferences);
    }

    @AfterEach
    void removeIsolatedSettings() throws BackingStoreException {
        if (preferences != null && preferences.nodeExists("")) {
            preferences.removeNode();
        }
    }

    @Test
    void isDisabledByDefaultAndStoresOnlyAHashOfThePairingKey() throws BackingStoreException {
        assertFalse(settings.isEnabled());
        assertTrue(settings.isAccessKeyRequired());

        String accessKey = settings.enableAndCreateAccessKey();

        assertTrue(settings.isEnabled());
        assertTrue(accessKey.matches("[A-Za-z0-9_-]{43}"));
        assertTrue(settings.isAuthorized(accessKey));
        assertFalse(settings.isAuthorized(accessKey + "x"));
        for (String key : preferences.keys()) {
            assertNotEquals(accessKey, preferences.get(key, ""));
        }
    }

    @Test
    void enablesLanAccessWithoutPairingKeyWhenLegacyModeIsSelected() {
        settings.enableWithoutAccessKey();

        assertTrue(settings.isEnabled());
        assertFalse(settings.isAccessKeyRequired());
        assertFalse(settings.isAuthorized("any-key"));
    }

    @Test
    void disablingRevokesTheCurrentPairingKey() {
        String accessKey = settings.enableAndCreateAccessKey();

        settings.disable();

        assertFalse(settings.isEnabled());
        assertFalse(settings.isAuthorized(accessKey));
        assertTrue(settings.isAccessKeyRequired());
    }
}

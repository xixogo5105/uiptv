package com.uiptv.util;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.HashMap;
import java.util.Map;
import java.util.prefs.AbstractPreferences;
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
        preferences = new MemoryPreferences();
        settings = new LanAccessSettings(preferences);
    }

    @Test
    void isDisabledByDefaultAndStoresOnlyAHashOfThePairingKey() throws BackingStoreException {
        assertFalse(settings.isEnabled());
        assertFalse(settings.isInsecureHttpEnabled());
        assertTrue(settings.isAccessKeyRequired());
        assertFalse(settings.isAccessAllowedWithoutKey());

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
    void insecureHttpAccessIsOptInAndPersistsIndependentlyFromHttpsAccess() {
        settings.setInsecureHttpEnabled(true);
        assertTrue(settings.isInsecureHttpEnabled());

        settings.disable();

        assertTrue(settings.isInsecureHttpEnabled());
        settings.setInsecureHttpEnabled(false);
        assertFalse(settings.isInsecureHttpEnabled());
    }

    @Test
    void enablingNoKeyModeRetainsThePreviouslyIssuedKey() {
        String accessKey = settings.enableAndCreateAccessKey();

        settings.enableWithoutAccessKey();

        assertTrue(settings.isEnabled());
        assertFalse(settings.isAccessKeyRequired());
        assertTrue(settings.hasAccessKey());
        assertTrue(settings.isAuthorized(accessKey));
        assertFalse(settings.isAuthorized("any-key"));
    }

    @Test
    void noKeyModeAndTheExistingKeySurviveReopeningSettings() {
        String accessKey = settings.enableAndCreateAccessKey();
        settings.setAccessAllowedWithoutKey(true);

        LanAccessSettings reopenedSettings = new LanAccessSettings(preferences);

        assertTrue(reopenedSettings.isEnabled());
        assertFalse(reopenedSettings.isAccessKeyRequired());
        assertTrue(reopenedSettings.isAuthorized(accessKey));

        reopenedSettings.setAccessAllowedWithoutKey(false);

        assertTrue(reopenedSettings.isAccessKeyRequired());
        assertTrue(reopenedSettings.isAuthorized(accessKey));
    }

    @Test
    void resettingTheKeyRevokesThePreviousKeyAndKeepsKeyProtectionActive() {
        String previousKey = settings.enableAndCreateAccessKey();

        String newKey = settings.resetAccessKey();

        assertNotEquals(previousKey, newKey);
        assertFalse(settings.isAuthorized(previousKey));
        assertTrue(settings.isAuthorized(newKey));
        assertTrue(settings.isAccessKeyRequired());
    }

    @Test
    void keyCannotBeResetWhenLanIsDisabledOrNoKeyModeIsActive() {
        org.junit.jupiter.api.Assertions.assertThrows(IllegalStateException.class, settings::resetAccessKey);

        settings.enableAndCreateAccessKey();
        settings.setAccessAllowedWithoutKey(true);

        org.junit.jupiter.api.Assertions.assertThrows(IllegalStateException.class, settings::resetAccessKey);
    }

    @Test
    void disablingRevokesTheCurrentPairingKey() {
        String accessKey = settings.enableAndCreateAccessKey();

        settings.disable();

        assertFalse(settings.isEnabled());
        assertFalse(settings.isAuthorized(accessKey));
        assertTrue(settings.isAccessKeyRequired());
    }

    private static final class MemoryPreferences extends AbstractPreferences {
        private final Map<String, String> values = new HashMap<>();
        private final Map<String, MemoryPreferences> children = new HashMap<>();

        private MemoryPreferences() {
            super(null, "");
        }

        private MemoryPreferences(MemoryPreferences parent, String name) {
            super(parent, name);
        }

        @Override
        protected void putSpi(String key, String value) {
            values.put(key, value);
        }

        @Override
        protected String getSpi(String key) {
            return values.get(key);
        }

        @Override
        protected void removeSpi(String key) {
            values.remove(key);
        }

        @Override
        protected void removeNodeSpi() {
            values.clear();
            children.clear();
        }

        @Override
        protected String[] keysSpi() {
            return values.keySet().toArray(String[]::new);
        }

        @Override
        protected String[] childrenNamesSpi() {
            return children.keySet().toArray(String[]::new);
        }

        @Override
        protected AbstractPreferences childSpi(String name) {
            return children.computeIfAbsent(name, childName -> new MemoryPreferences(this, childName));
        }

        @Override
        protected void syncSpi() {
        }

        @Override
        protected void flushSpi() {
        }
    }
}

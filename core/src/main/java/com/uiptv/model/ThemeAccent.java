package com.uiptv.model;

import java.util.Locale;

/** The desktop theme's accent hue. The blue value preserves the existing UIPTV palette. */
public enum ThemeAccent {
    BLUE("#0d6efd", "configAccentBlue"),
    PURPLE("#bf5af2", "configAccentPurple"),
    PINK("#ec4899", "configAccentPink"),
    RED("#ff3b30", "configAccentRed"),
    ORANGE("#ff9500", "configAccentOrange"),
    YELLOW("#ffcc00", "configAccentYellow"),
    GREEN("#34c759", "configAccentGreen"),
    GRAPHITE("#8e8e93", "configAccentGraphite");

    private final String colorHex;
    private final String displayNameKey;

    ThemeAccent(String colorHex, String displayNameKey) {
        this.colorHex = colorHex;
        this.displayNameKey = displayNameKey;
    }

    public String colorHex() {
        return colorHex;
    }

    public String displayNameKey() {
        return displayNameKey;
    }

    public String persistedValue() {
        return name().toLowerCase(Locale.ROOT);
    }

    public static ThemeAccent fromPersisted(String value) {
        if (value == null || value.isBlank()) {
            return BLUE;
        }
        try {
            return valueOf(value.trim().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException _) {
            return BLUE;
        }
    }
}

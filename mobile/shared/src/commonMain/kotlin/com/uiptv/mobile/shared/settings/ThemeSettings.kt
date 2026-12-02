package com.uiptv.mobile.shared.settings

enum class MobileThemeMode(val persistedValue: String) {
    LIGHT("light"), DARK("dark"), SYSTEM("system");

    companion object {
        fun fromPersisted(value: String?): MobileThemeMode =
            entries.firstOrNull { it.persistedValue.equals(value?.trim(), ignoreCase = true) } ?: LIGHT
    }
}

enum class MobileThemeAccent(val persistedValue: String, val rgb: Int, val messageKey: String) {
    BLUE("blue", 0x0D6EFD, "configAccentBlue"),
    PURPLE("purple", 0xBF5AF2, "configAccentPurple"),
    PINK("pink", 0xEC4899, "configAccentPink"),
    RED("red", 0xFF3B30, "configAccentRed"),
    ORANGE("orange", 0xFF9500, "configAccentOrange"),
    YELLOW("yellow", 0xFFCC00, "configAccentYellow"),
    GREEN("green", 0x34C759, "configAccentGreen"),
    GRAPHITE("graphite", 0x8E8E93, "configAccentGraphite");

    companion object {
        fun fromPersisted(value: String?): MobileThemeAccent =
            entries.firstOrNull { it.persistedValue.equals(value?.trim(), ignoreCase = true) } ?: BLUE
    }
}

data class MobileThemeSettings(
    val mode: MobileThemeMode = MobileThemeMode.SYSTEM,
    val accent: MobileThemeAccent = MobileThemeAccent.BLUE
)

interface MobileThemeSettingsActions {
    suspend fun load(): MobileThemeSettings
    suspend fun saveMode(mode: MobileThemeMode)
    suspend fun saveAccent(accent: MobileThemeAccent)

    companion object {
        fun preview() = object : MobileThemeSettingsActions {
            override suspend fun load() = MobileThemeSettings()
            override suspend fun saveMode(mode: MobileThemeMode) = Unit
            override suspend fun saveAccent(accent: MobileThemeAccent) = Unit
        }
    }
}

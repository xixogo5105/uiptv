package com.uiptv.mobile.shared.settings

import kotlin.test.Test
import kotlin.test.assertEquals

class ThemeSettingsTest {
    @Test
    fun themeModeReadsAllThreePersistedChoicesCaseInsensitively() {
        assertEquals(MobileThemeMode.LIGHT, MobileThemeMode.fromPersisted("LIGHT"))
        assertEquals(MobileThemeMode.DARK, MobileThemeMode.fromPersisted("dark"))
        assertEquals(MobileThemeMode.SYSTEM, MobileThemeMode.fromPersisted("System"))
    }

    @Test
    fun unknownThemeModeDefaultsToLight() {
        assertEquals(MobileThemeMode.LIGHT, MobileThemeMode.fromPersisted("unknown"))
        assertEquals(MobileThemeMode.LIGHT, MobileThemeMode.fromPersisted(null))
    }

    @Test
    fun allDesktopAccentsAreAvailableAndPersisted() {
        assertEquals(
            listOf("blue", "purple", "pink", "red", "orange", "yellow", "green", "graphite"),
            MobileThemeAccent.entries.map { it.persistedValue }
        )
        assertEquals(MobileThemeAccent.GRAPHITE, MobileThemeAccent.fromPersisted("GRAPHITE"))
        assertEquals(MobileThemeAccent.BLUE, MobileThemeAccent.fromPersisted("unknown"))
    }

    @Test
    fun blueAndGreenUseStandardSystemAccentValues() {
        assertEquals(0x0088FF, MobileThemeAccent.BLUE.rgb)
        assertEquals(0x34C759, MobileThemeAccent.GREEN.rgb)
    }
}

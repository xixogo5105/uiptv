package com.uiptv.mobile.shared.ads

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AdCooldownPolicyTest {
    @Test
    fun cooldownUsesPersistedTimeAndNeverInterruptsPlayback() {
        val seen = 1_700_000_000_000L
        assertTrue(AdCooldownPolicy.shouldShowAd(false, 0, seen))
        assertFalse(AdCooldownPolicy.shouldShowAd(false, seen, seen - 1))
        assertFalse(AdCooldownPolicy.shouldShowAd(false, seen, seen + 1_799_999))
        assertTrue(AdCooldownPolicy.shouldShowAd(false, seen, seen + 1_800_000))
        assertFalse(AdCooldownPolicy.shouldShowAd(true, seen, seen + 36_000_000))
    }

    @Test
    fun leavingEarlyDoesNotQualifyAndBackgroundTimeIsExcluded() {
        val exposure = AdExposure()
        assertEquals(10_000L, exposure.resume(0))
        assertFalse(exposure.pause(4_000))
        assertEquals(6_000L, exposure.resume(100_000))
        assertTrue(exposure.pause(106_000))
        assertFalse(exposure.qualify())
    }

    @Test
    fun clickOrDismissalQualifiesOnlyOnce() {
        val exposure = AdExposure()
        assertTrue(exposure.qualify())
        assertFalse(exposure.qualify())
    }
}

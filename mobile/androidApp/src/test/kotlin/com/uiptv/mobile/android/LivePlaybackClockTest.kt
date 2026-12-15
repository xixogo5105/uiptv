package com.uiptv.mobile.android

import com.uiptv.mobile.android.LivePlaybackClock.State.*
import org.junit.Assert.assertEquals
import org.junit.Test

class LivePlaybackClockTest {
    private val clock = LivePlaybackClock()

    @Test fun freezesAreDetectedOneSecondAfterLastProgress() {
        assertEquals(WAITING, clock.sample(0, 500, false))
        assertEquals(WAITING, clock.sample(999, 500, false))
        assertEquals(WAITING, clock.sample(1_000, 900, false))
        assertEquals(STALLED, clock.sample(2_000, 900, false))
    }

    @Test fun newLoadGetsTimeToStart() {
        clock.sample(0, 500, false)
        clock.reset()
        assertEquals(WAITING, clock.sample(1_000, 0, false))
        assertEquals(WAITING, clock.sample(15_999, 0, false))
        assertEquals(STALLED, clock.sample(16_000, 0, false))
    }

    @Test fun userPauseDoesNotCountTowardsFreeze() {
        clock.sample(0, 500, false)
        assertEquals(WAITING, clock.sample(30_000, 500, true))
        assertEquals(WAITING, clock.sample(60_000, 500, false))
        assertEquals(STALLED, clock.sample(61_000, 500, false))
    }

    @Test fun onlySustainedProgressRestoresRetryBudget() {
        for (second in 0L..60L) {
            assertEquals(WAITING, clock.sample(second * 1000, second * 1000, false))
        }
        assertEquals(STABLE, clock.sample(61_000, 61_000, false))
        assertEquals(STALLED, clock.sample(62_000, 61_000, false))
        assertEquals(WAITING, clock.sample(63_000, 62_000, false))
    }
}

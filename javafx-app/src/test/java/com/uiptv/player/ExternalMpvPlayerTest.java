package com.uiptv.player;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ExternalMpvPlayerTest {
    @Test
    void repeatKeepsRecoveryActivePastTheNormalRetryLimit() {
        assertTrue(ExternalMpvPlayer.shouldContinueRecovery(6, true));
        assertFalse(ExternalMpvPlayer.shouldContinueRecovery(6, false));
    }

    @Test
    void recoveryBackoffStaysAtTheMaximumDelayForLaterRepeatAttempts() {
        assertEquals(1, ExternalMpvPlayer.recoveryDelaySeconds(1));
        assertEquals(20, ExternalMpvPlayer.recoveryDelaySeconds(5));
        assertEquals(20, ExternalMpvPlayer.recoveryDelaySeconds(6));
    }
}

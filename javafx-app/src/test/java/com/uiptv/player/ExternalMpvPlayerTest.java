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
    void closedAttachedMpvSessionIsNotReused() {
        assertTrue(ExternalMpvPlayer.shouldReuseSession(false, false, true, false));
        assertFalse(ExternalMpvPlayer.shouldReuseSession(false, false, false, false));
        assertFalse(ExternalMpvPlayer.shouldReuseSession(false, false, true, true));
        assertFalse(ExternalMpvPlayer.shouldReuseSession(true, false, true, false));
    }

    @Test
    void recoveryBackoffStaysAtTheMaximumDelayForLaterRepeatAttempts() {
        assertEquals(1, ExternalMpvPlayer.recoveryDelaySeconds(1));
        assertEquals(20, ExternalMpvPlayer.recoveryDelaySeconds(5));
        assertEquals(20, ExternalMpvPlayer.recoveryDelaySeconds(6));
    }

    @Test
    void requestingGuidePreviewAgainResetsItsExpiry() {
        var controls = new ExternalMpvPlayer.Controls();
        controls.setGuide("Programme", true);
        var firstPreview = controls.guideState();
        controls.setGuide("Programme", true);
        var resetPreview = controls.guideState();

        assertTrue(resetPreview.previewUntil() >= firstPreview.previewUntil());
        assertTrue(resetPreview.previewId() > firstPreview.previewId());
    }
}

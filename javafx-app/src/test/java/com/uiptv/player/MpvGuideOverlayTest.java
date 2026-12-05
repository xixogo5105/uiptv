package com.uiptv.player;

import org.json.JSONObject;
import org.junit.jupiter.api.Test;
import org.mockito.InOrder;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.endsWith;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class MpvGuideOverlayTest {
    @Test
    void keepsTheGuidePinnedAndRemovesItOnUnpinOutsideTheTitleArea() throws Exception {
        var connection = mock(MpvJsonConnection.class);
        var overlay = new MpvGuideOverlay();
        String guide = "Live TV\nNow — News\nNext — Sport";
        when(connection.command("raw", "escape-ass", guide))
                .thenReturn(success().put("data", guide));
        when(connection.command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                endsWith("Live TV\\NNow — News\\NNext — Sport"))).thenReturn(success());
        when(connection.command("get_property", "mouse-pos")).thenReturn(success()
                .put("data", new JSONObject().put("hover", false)));
        when(connection.command("osd-overlay", 1, "none", "")).thenReturn(success());

        var pinned = new ExternalMpvPlayer.Guide(guide, true, 0);
        overlay.update(connection, pinned);
        overlay.update(connection, pinned);
        overlay.update(connection, new ExternalMpvPlayer.Guide(guide, false, 0));

        InOrder calls = inOrder(connection);
        calls.verify(connection).command("raw", "escape-ass", guide);
        calls.verify(connection).command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                endsWith("Live TV\\NNow — News\\NNext — Sport"));
        calls.verify(connection).command("get_property", "mouse-pos");
        calls.verify(connection).command("osd-overlay", 1, "none", "");
        calls.verifyNoMoreInteractions();
    }

    @Test
    void manualDismissalSuppressesHoverUntilPointerLeavesThenAllowsHoverAgain() throws Exception {
        var connection = mock(MpvJsonConnection.class);
        var overlay = new MpvGuideOverlay();
        String guide = "Live TV\nNow — News";
        when(connection.command("raw", "escape-ass", guide)).thenReturn(success().put("data", guide));
        when(connection.command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                endsWith("Live TV\\NNow — News"))).thenReturn(success());
        when(connection.command("get_property", "osd-height")).thenReturn(success().put("data", 720));
        when(connection.command("get_property", "mouse-pos"))
                .thenReturn(hover(true), hover(true), hover(false), hover(true));
        when(connection.command("osd-overlay", 1, "none", "")).thenReturn(success());

        overlay.update(connection, new ExternalMpvPlayer.Guide(guide, true, 0));
        ExternalMpvPlayer.Guide dismissed = new ExternalMpvPlayer.Guide(guide, false, 0, 1);
        overlay.update(connection, dismissed);
        overlay.update(connection, dismissed);
        overlay.update(connection, dismissed);
        overlay.update(connection, dismissed);

        org.mockito.Mockito.verify(connection, org.mockito.Mockito.times(2))
                .command("raw", "escape-ass", guide);
        org.mockito.Mockito.verify(connection, org.mockito.Mockito.times(2))
                .command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                        endsWith("Live TV\\NNow — News"));
        org.mockito.Mockito.verify(connection).command("osd-overlay", 1, "none", "");
    }

    @Test
    void hoverIncludesTheTopAndControlBarButNotTheMiddleOfTheVideo() {
        assertTrue(MpvGuideOverlay.inTitleArea(30, 720));
        assertTrue(MpvGuideOverlay.inTitleArea(680, 720));
        assertFalse(MpvGuideOverlay.inTitleArea(350, 720));
        assertFalse(MpvGuideOverlay.inTitleArea(Double.NaN, 720));
    }

    private static JSONObject success() {
        return new JSONObject().put("error", "success");
    }

    private static JSONObject hover(boolean hover) {
        return success().put("data", new JSONObject().put("hover", hover).put("y", 30));
    }
}

package com.uiptv.player;

import org.json.JSONObject;
import org.junit.jupiter.api.Test;
import org.mockito.InOrder;

import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.endsWith;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class MpvGuideOverlayTest {
    @Test
    void guidePreviewExpiresAndAnotherPreviewCanBeShown() throws Exception {
        var connection = mock(MpvJsonConnection.class);
        var overlay = new MpvGuideOverlay();
        String guide = "Live TV\nNow — News\nNext — Sport";
        when(connection.command("raw", "escape-ass", guide))
                .thenReturn(success().put("data", guide));
        when(connection.command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                endsWith("Live TV\\NNow — News\\NNext — Sport"))).thenReturn(success());
        when(connection.command("osd-overlay", 1, "none", "")).thenReturn(success());

        var preview = new ExternalMpvPlayer.Guide(guide, System.nanoTime() + 15_000_000_000L, 1);
        overlay.update(connection, preview);
        overlay.update(connection, preview);
        var expired = new ExternalMpvPlayer.Guide(guide, System.nanoTime() - 1, 1);
        overlay.update(connection, expired);
        overlay.update(connection, new ExternalMpvPlayer.Guide(guide, System.nanoTime() + 15_000_000_000L, 2));

        InOrder calls = inOrder(connection);
        calls.verify(connection).command("raw", "escape-ass", guide);
        calls.verify(connection).command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                endsWith("Live TV\\NNow — News\\NNext — Sport"));
        calls.verify(connection).command("osd-overlay", 1, "none", "");
        calls.verify(connection).command("raw", "escape-ass", guide);
        calls.verify(connection).command(eq("raw"), eq("osd-overlay"), eq(1), eq("ass-events"),
                endsWith("Live TV\\NNow — News\\NNext — Sport"));
        calls.verifyNoMoreInteractions();
    }

    private static JSONObject success() {
        return new JSONObject().put("error", "success");
    }
}

package com.uiptv.ui;

import com.uiptv.application.EpgProgramme;
import com.uiptv.application.PlayerEpgApplicationService;
import com.uiptv.player.ExternalMpvPlayer;
import com.uiptv.util.I18n;
import javafx.scene.Scene;
import javafx.scene.control.ButtonBase;
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.time.Instant;

import static com.uiptv.testsupport.FxTestSupport.initJavaFx;
import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MpvNowPlayingPanelTest {
    @BeforeAll
    static void setUpJavaFx() throws Exception {
        initJavaFx();
    }

    @Test
    void dismissalAppliesToEveryHeaderAndSurvivesRecoveryUntilTheNextSelection() throws Exception {
        var panel = new MpvNowPlayingPanel();
        var selection = runOnFxThread(() -> {
            var firstHeader = panel.createControls();
            var secondHeader = panel.createControls();
            new Scene(new VBox(firstHeader, secondHeader));
            assertFalse(firstHeader.isManaged());

            var active = panel.begin(null, null, true, null);
            assertTrue(firstHeader.isVisible());
            assertTrue(secondHeader.isVisible());

            panel.dismiss();
            assertFalse(firstHeader.isManaged());
            assertFalse(secondHeader.isManaged());
            panel.status(active, new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.RETRYING, 1));
            return active;
        });

        runOnFxThread(() -> {
            var header = panel.createControls();
            new Scene(new VBox(header));
            assertFalse(header.isVisible());
            assertFalse(header.isManaged());

            panel.begin(null, null, true, null);
            panel.status(selection, new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.STOPPED, 0));
            assertTrue(header.isVisible());
            return null;
        });
        runOnFxThread(() -> {
            var header = panel.createControls();
            assertTrue(header.isVisible());
            panel.shutdown();
            return null;
        });
    }

    @Test
    void controlsUseGraphicsWithAccessibleNamesAndALargerPauseButton() throws Exception {
        runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            panel.begin(null, null, true, null);

            assertEquals(6, strip.getChildren().size());
            var buttons = strip.getChildren().stream().map(ButtonBase.class::cast).toList();
            for (var button : buttons) {
                assertNotNull(button.getGraphic());
                assertTrue(button.getText().isEmpty());
                assertFalse(button.getAccessibleText().isBlank());
            }
            assertEquals(I18n.tr("mpvPause"), buttons.get(1).getAccessibleText());
            assertTrue(buttons.get(1).getPrefWidth() > buttons.get(0).getPrefWidth());
            panel.shutdown();
            return null;
        });
    }

    @Test
    void formatsNowAndNextInSeparateLinesWithTheChannelName() {
        long start = Instant.parse("2026-01-01T12:00:00Z").toEpochMilli();
        long halfHour = 30 * 60 * 1000;
        var now = new EpgProgramme("Morning\nNews", "", start, start + halfHour);
        var next = new EpgProgramme("The $10 Report", "", start + halfHour, start + 2 * halfHour);
        var result = new PlayerEpgApplicationService.Result("News TV", now, next);

        var lines = MpvNowPlayingPanel.guideBanner("News TV", result).lines().toList();

        assertEquals(3, lines.size());
        assertEquals("News TV", lines.getFirst());
        assertTrue(lines.get(1).startsWith(I18n.tr("epgNow") + " · "));
        assertTrue(lines.get(1).endsWith(" — Morning News"));
        assertTrue(lines.get(2).startsWith(I18n.tr("epgNext") + " · "));
        assertTrue(lines.get(2).endsWith(" — The $10 Report"));
    }

    @Test
    void handlesPartialAndMissingGuideData() {
        var next = new EpgProgramme("Upcoming", "", 1_000, 2_000);
        var partial = new PlayerEpgApplicationService.Result("TV", null, next);
        var missing = new PlayerEpgApplicationService.Result("TV", null, null);

        assertEquals(2, MpvNowPlayingPanel.guideBanner("TV", partial).lines().count());
        assertEquals("", MpvNowPlayingPanel.guideBanner("TV", missing));
    }

    @Test
    void refreshesAtTheNextProgrammeBoundaryDuringPlayback() {
        var now = new EpgProgramme("Current", "", 1_000, 2_000);
        var next = new EpgProgramme("Upcoming", "", 2_500, 3_000);
        var result = new PlayerEpgApplicationService.Result("TV", now, next);

        assertEquals(2_000, MpvNowPlayingPanel.nextGuideUpdate(result, 1_500));
        assertEquals(2_500, MpvNowPlayingPanel.nextGuideUpdate(result, 2_000));
        assertEquals(0, MpvNowPlayingPanel.nextGuideUpdate(result, 2_500));
    }
}

package com.uiptv.ui;

import com.uiptv.application.EpgProgramme;
import com.uiptv.application.PlayerEpgApplicationService;
import com.uiptv.model.Channel;
import com.uiptv.player.ExternalMpvPlayer;
import com.uiptv.player.PlayerChannelNavigation;
import com.uiptv.util.I18n;
import javafx.css.PseudoClass;
import javafx.geometry.Insets;
import javafx.scene.Scene;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBase;
import javafx.scene.control.ToggleButton;
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import javafx.scene.paint.Color;
import javafx.scene.shape.SVGPath;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static com.uiptv.testsupport.FxTestSupport.initJavaFx;
import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static com.uiptv.testsupport.FxTestSupport.waitForFxEvents;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.spy;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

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

            assertEquals(10, strip.getChildren().size());
            var buttons = strip.getChildren().stream().map(ButtonBase.class::cast).toList();
            for (var button : buttons) {
                assertNotNull(button.getGraphic());
                assertTrue(button.getText().isEmpty());
                assertFalse(button.getAccessibleText().isBlank());
            }
            assertEquals(I18n.tr("mpvPause"), buttons.get(2).getAccessibleText());
            assertTrue(buttons.get(2).getPrefWidth() > buttons.get(0).getPrefWidth());
            assertEquals(I18n.tr("mpvMuteAudio"), buttons.get(3).getAccessibleText());
            assertTrue(buttons.get(6).isManaged());
            panel.shutdown();
            return null;
        });
    }

    @Test
    void transportControlsStayAvailableAcrossChannelStartupAndRecovery() throws Exception {
        record Setup(MpvNowPlayingPanel panel, HBox strip, MpvNowPlayingPanel.Selection selection) {}
        Setup setup = runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            var selection = panel.begin(null, null, false, null);
            panel.connect(selection, new ExternalMpvPlayer.Controls());
            return new Setup(panel, strip, selection);
        });

        runOnFxThread(() -> {
            ButtonBase pause = button(setup.strip(), I18n.tr("mpvPause"));
            ButtonBase rewind = button(setup.strip(), I18n.tr("mpvRewind"));
            ButtonBase fastForward = button(setup.strip(), I18n.tr("mpvFastForward"));
            ToggleButton repeat = (ToggleButton) button(setup.strip(), I18n.tr("mpvRepeat"));
            List<ButtonBase> transport = List.of(pause, rewind, fastForward, repeat);
            assertTrue(transport.stream().noneMatch(ButtonBase::isDisabled));

            setup.panel().status(setup.selection(),
                    new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.RETRYING, 1));
            return null;
        });
        waitForFxEvents();
        runOnFxThread(() -> {
            List<ButtonBase> transport = List.of(
                    button(setup.strip(), I18n.tr("mpvPause")),
                    button(setup.strip(), I18n.tr("mpvRewind")),
                    button(setup.strip(), I18n.tr("mpvFastForward")),
                    button(setup.strip(), I18n.tr("mpvRepeat")));
            assertTrue(transport.stream().noneMatch(ButtonBase::isDisabled));
            setup.panel().status(setup.selection(),
                    new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.STOPPED, 0));
            return null;
        });
        waitForFxEvents();
        runOnFxThread(() -> {
            List<ButtonBase> transport = List.of(
                    button(setup.strip(), I18n.tr("mpvPause")),
                    button(setup.strip(), I18n.tr("mpvRewind")),
                    button(setup.strip(), I18n.tr("mpvFastForward")),
                    button(setup.strip(), I18n.tr("mpvRepeat")));
            assertTrue(transport.stream().allMatch(ButtonBase::isDisabled));
            setup.panel().shutdown();
            return null;
        });
    }

    @Test
    void guideButtonIsMomentaryAndEachClickRestartsItsPreviewInterval() throws Exception {
        record Setup(MpvNowPlayingPanel panel, HBox strip, ExternalMpvPlayer.Controls controls) {}
        Setup setup = runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            Channel channel = new Channel();
            channel.setName("Test channel");
            var selection = panel.begin(null, channel, true, null);
            var controls = spy(new ExternalMpvPlayer.Controls());
            panel.connect(selection, controls);
            selection.cacheGuide("Test channel\nNow — News");
            return new Setup(panel, strip, controls);
        });

        runOnFxThread(() -> {
            ButtonBase guide = button(setup.strip(), I18n.tr("epgWebPlayerNowNext"));
            assertTrue(guide instanceof Button);
            assertFalse(guide instanceof ToggleButton);
            guide.fire();
            guide.fire();
            verify(setup.controls(), org.mockito.Mockito.times(2))
                    .setGuide("Test channel\nNow — News", true);
            setup.panel().shutdown();
            return null;
        });
    }

    @Test
    void muteAndPauseButtonsApplyEachRapidClickOnce() throws Exception {
        record Setup(MpvNowPlayingPanel panel, HBox strip, MpvNowPlayingPanel.Selection selection,
                     ExternalMpvPlayer.Controls controls) {}
        Setup setup = runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            var selection = panel.begin(null, null, false, null);
            var controls = spy(new ExternalMpvPlayer.Controls());
            panel.connect(selection, controls);
            panel.status(selection, new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.PLAYING, 0));
            return new Setup(panel, strip, selection, controls);
        });
        waitForFxEvents();

        runOnFxThread(() -> {
            ButtonBase pause = button(setup.strip(), I18n.tr("mpvPause"));
            ToggleButton mute = (ToggleButton) button(setup.strip(), I18n.tr("mpvMuteAudio"));
            pause.fire();
            pause.fire();
            mute.fire();
            assertTrue(mute.isSelected());
            assertEquals(I18n.tr("mpvUnmuteAudio"), mute.getAccessibleText());
            mute.fire();
            assertFalse(mute.isSelected());
            assertEquals(I18n.tr("mpvMuteAudio"), mute.getAccessibleText());

            verify(setup.controls()).setPaused(true);
            verify(setup.controls()).setPaused(false);
            verify(setup.controls()).setMuted(true);
            verify(setup.controls()).setMuted(false);
            setup.panel().shutdown();
            return null;
        });
    }

    @Test
    void restoredIpcSessionDisplaysControlsWithoutChannelMetadata() throws Exception {
        var panel = new MpvNowPlayingPanel();
        runOnFxThread(() -> {
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            var selection = panel.beginAttachedSession();
            var controls = new ExternalMpvPlayer.Controls();
            controls.setMuted(true);
            panel.connect(selection, controls);
            panel.status(selection, new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.PLAYING, 0, true));
            return null;
        });
        waitForFxEvents();

        runOnFxThread(() -> {
            HBox strip = (HBox) panel.createControls();
            ButtonBase pause = button(strip, I18n.tr("mpvPause"));
            ToggleButton mute = (ToggleButton) button(strip, I18n.tr("mpvUnmuteAudio"));
            ButtonBase refresh = button(strip, I18n.tr("mpvRefreshStream"));
            ToggleButton repeat = (ToggleButton) button(strip, I18n.tr("mpvRepeat"));
            assertTrue(strip.isVisible());
            assertFalse(pause.isDisabled());
            assertFalse(mute.isDisabled());
            assertTrue(mute.isSelected());
            assertTrue(refresh.isDisabled());
            assertTrue(repeat.isDisabled());
            panel.shutdown();
            return null;
        });
    }

    @Test
    void controlsUseAccentStylesWithoutDefaultButtonInsets() throws Exception {
        runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            VBox root = new VBox(strip);
            root.setStyle("-uiptv-accent: #34c759; -uiptv-selected-card-bg: #e7f9ed;"
                    + " -uiptv-selected-card-border: #b7e8c5; -uiptv-selected-card-fg: #14532d;"
                    + " -uiptv-header-action-hover-bg: #e7f9ed; -uiptv-header-action-hover-border: #b7e8c5;");
            Scene scene = new Scene(root);
            scene.getStylesheets().add(MpvNowPlayingPanelTest.class.getResource("/application.css").toExternalForm());
            root.applyCss();
            root.layout();
            panel.begin(null, null, true, null);

            ButtonBase pauseButton = button(strip, I18n.tr("mpvPause"));
            ButtonBase previousButton = button(strip, I18n.tr("playerPreviousItem"));
            ToggleButton repeatButton = (ToggleButton) button(strip, I18n.tr("mpvRepeat"));
            ToggleButton muteButton = (ToggleButton) button(strip, I18n.tr("mpvMuteAudio"));
            Button guideButton = (Button) button(strip, I18n.tr("epgWebPlayerNowNext"));
            assertEquals(Color.web("#f5f5f5"), strip.getBackground().getFills().getFirst().getFill());
            assertEquals(Color.TRANSPARENT, pauseButton.getBackground().getFills().getFirst().getFill());
            assertEquals("0x279543ff", ((SVGPath) pauseButton.getGraphic()).getFill().toString());
            assertEquals("0x279543ff", ((SVGPath) repeatButton.getGraphic()).getFill().toString());
            for (ButtonBase button : strip.getChildren().stream().map(ButtonBase.class::cast).toList()) {
                assertEquals(Insets.EMPTY, button.getBackground().getFills().getFirst().getInsets());
            }

            PseudoClass hover = PseudoClass.getPseudoClass("hover");
            PseudoClass focused = PseudoClass.getPseudoClass("focused");
            previousButton.pseudoClassStateChanged(hover, true);
            root.applyCss();
            assertEquals(Color.web("#e7f9ed"), previousButton.getBackground().getFills().getFirst().getFill());
            previousButton.pseudoClassStateChanged(hover, false);
            previousButton.pseudoClassStateChanged(focused, true);
            root.applyCss();
            assertEquals(Color.TRANSPARENT, previousButton.getBackground().getFills().getFirst().getFill());
            previousButton.pseudoClassStateChanged(focused, false);

            repeatButton.setDisable(false);
            repeatButton.fire();
            root.applyCss();
            assertEquals("0x279543ff", ((SVGPath) repeatButton.getGraphic()).getFill().toString());
            assertEquals("0x279543ff", ((SVGPath) guideButton.getGraphic()).getFill().toString());
            assertTrue(((SVGPath) repeatButton.getGraphic()).getContent().contains("a1.5 1.5"));
            assertEquals(Color.TRANSPARENT, repeatButton.getBackground().getFills().getFirst().getFill());
            assertEquals(Color.TRANSPARENT, guideButton.getBackground().getFills().getFirst().getFill());

            muteButton.setSelected(true);
            root.applyCss();
            assertEquals(Color.TRANSPARENT, muteButton.getBackground().getFills().getFirst().getFill());
            muteButton.pseudoClassStateChanged(hover, true);
            root.applyCss();
            assertEquals(Color.web("#e7f9ed"), muteButton.getBackground().getFills().getFirst().getFill());
            muteButton.pseudoClassStateChanged(hover, false);
            muteButton.pseudoClassStateChanged(focused, true);
            root.applyCss();
            assertEquals(Color.TRANSPARENT, muteButton.getBackground().getFills().getFirst().getFill());
            panel.shutdown();
            return null;
        });
    }

    @Test
    void darkThemeUsesAccentForUnselectedMpvIcons() throws Exception {
        runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            VBox root = new VBox(strip);
            root.setStyle("-uiptv-accent: #34c759;");
            Scene scene = new Scene(root);
            scene.getStylesheets().add(MpvNowPlayingPanelTest.class.getResource("/dark-application.css").toExternalForm());
            panel.begin(null, null, true, null);
            root.applyCss();
            root.layout();

            ButtonBase previousButton = button(strip, I18n.tr("playerPreviousItem"));
            ButtonBase refreshButton = button(strip, I18n.tr("mpvRefreshStream"));
            assertEquals("0x279543ff", ((SVGPath) previousButton.getGraphic()).getFill().toString());
            assertEquals("0x279543ff", ((SVGPath) refreshButton.getGraphic()).getFill().toString());
            panel.shutdown();
            return null;
        });
    }

    @Test
    void onDemandControlsKeepItemNavigationSeparateFromSeekingAndToggleRepeatIcon() throws Exception {
        record Setup(MpvNowPlayingPanel panel, HBox strip, AtomicInteger previous, AtomicInteger next,
                     ExternalMpvPlayer.Controls controls) {}
        Setup setup = runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            AtomicInteger previous = new AtomicInteger();
            AtomicInteger next = new AtomicInteger();
            var queue = new PlayerChannelNavigation.Queue(
                    List.of(previous::incrementAndGet, () -> {}, next::incrementAndGet),
                    List.of("Previous", "Current", "Next"), 1);
            PlayerChannelNavigation.setQueue(queue);
            var selection = panel.begin(null, null, false, queue);
            var controls = spy(new ExternalMpvPlayer.Controls());
            panel.connect(selection, controls);
            panel.status(selection, new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.PLAYING, 0));
            return new Setup(panel, strip, previous, next, controls);
        });

        runOnFxThread(() -> {
            ButtonBase previousButton = button(setup.strip(), I18n.tr("playerPreviousItem"));
            ButtonBase rewindButton = button(setup.strip(), I18n.tr("mpvRewind"));
            ButtonBase fastForwardButton = button(setup.strip(), I18n.tr("mpvFastForward"));
            ButtonBase nextButton = button(setup.strip(), I18n.tr("playerNextItem"));
            ToggleButton repeatButton = (ToggleButton) button(setup.strip(), I18n.tr("mpvRepeat"));

            assertTrue(rewindButton.isManaged());
            assertTrue(fastForwardButton.isManaged());
            nextButton.fire();
            assertEquals(1, setup.next().get());
            PlayerChannelNavigation.setQueue(new PlayerChannelNavigation.Queue(
                    List.of(setup.previous()::incrementAndGet, () -> {}, setup.next()::incrementAndGet),
                    List.of("Previous", "Current", "Next"), 1));
            previousButton.fire();
            rewindButton.fire();
            fastForwardButton.fire();
            assertEquals(1, setup.previous().get());
            assertEquals(1, setup.next().get());

            repeatButton.fire();
            assertTrue(repeatButton.isSelected());
            assertTrue(repeatButton.getGraphic() instanceof SVGPath);
            assertTrue(repeatButton.getGraphic().getStyleClass().contains("mpv-mini-icon"));
            assertTrue(((SVGPath) repeatButton.getGraphic()).getContent().contains("a1.5 1.5"));
            verify(setup.controls()).setRepeating(true);
            verify(setup.controls(), never()).refresh();
            repeatButton.fire();
            assertFalse(repeatButton.isSelected());
            assertTrue(repeatButton.getGraphic() instanceof SVGPath);
            assertFalse(((SVGPath) repeatButton.getGraphic()).getContent().contains("a1.5 1.5"));
            verify(setup.controls()).setRepeating(false);
            verify(setup.controls(), never()).refresh();
            setup.panel().shutdown();
            PlayerChannelNavigation.clear();
            return null;
        });
    }

    @Test
    void navigationRemainsAvailableDuringStartupAndAfterFailureAndUsesTheLatestQueuePosition() throws Exception {
        record Setup(MpvNowPlayingPanel panel, HBox strip, List<AtomicInteger> actions,
                     MpvNowPlayingPanel.Selection selection) {}
        Setup setup = runOnFxThread(() -> {
            var panel = new MpvNowPlayingPanel();
            var strip = (HBox) panel.createControls();
            new Scene(new VBox(strip));
            List<AtomicInteger> actions = List.of(new AtomicInteger(), new AtomicInteger(), new AtomicInteger(),
                    new AtomicInteger(), new AtomicInteger());
            var queue = new PlayerChannelNavigation.Queue(
                    actions.stream().<Runnable>map(counter -> counter::incrementAndGet).toList(),
                    List.of("One", "Two", "Three", "Four", "Five"), 2);
            PlayerChannelNavigation.setQueue(queue);
            var selection = panel.begin(null, null, false, queue);
            panel.connect(selection, new ExternalMpvPlayer.Controls());
            return new Setup(panel, strip, actions, selection);
        });

        runOnFxThread(() -> {
            ButtonBase previous = button(setup.strip(), I18n.tr("playerPreviousItem"));
            ButtonBase next = button(setup.strip(), I18n.tr("playerNextItem"));
            assertFalse(previous.isDisabled());
            assertFalse(next.isDisabled());

            next.fire();
            next.fire();
            assertEquals(1, setup.actions().get(3).get());
            assertEquals(1, setup.actions().get(4).get());
            assertTrue(next.isDisabled());
            previous.fire();
            assertEquals(2, setup.actions().get(3).get());
            assertFalse(previous.isDisabled());

            setup.panel().status(setup.selection(), new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.STOPPED, 0));
            assertTrue(setup.strip().isVisible());
            assertTrue(setup.strip().isManaged());
            assertFalse(previous.isDisabled());
            previous.fire();
            assertEquals(1, setup.actions().get(2).get());
            setup.panel().shutdown();
            PlayerChannelNavigation.clear();
            return null;
        });
    }

    private static ButtonBase button(HBox strip, String accessibleText) {
        return strip.getChildren().stream().map(ButtonBase.class::cast)
                .filter(candidate -> accessibleText.equals(candidate.getAccessibleText()))
                .findFirst().orElseThrow();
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

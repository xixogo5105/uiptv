package com.uiptv.ui;

import com.uiptv.application.EpgProgramme;
import com.uiptv.application.PlayerEpgApplicationService;
import com.uiptv.model.Account;
import com.uiptv.model.Channel;
import com.uiptv.player.ExternalMpvPlayer;
import com.uiptv.player.ExternalMpvPlayer.Phase;
import com.uiptv.player.PlayerChannelNavigation;
import com.uiptv.util.I18n;
import javafx.animation.PauseTransition;
import javafx.geometry.Pos;
import javafx.scene.Node;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBase;
import javafx.scene.control.ToggleButton;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Region;
import javafx.scene.shape.SVGPath;
import javafx.util.Duration;

import java.time.Instant;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.time.format.FormatStyle;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.FutureTask;
import java.util.function.Consumer;

import static javafx.application.Platform.runLater;

/** JavaFX view of UIPTV's current external MPV selection. */
final class MpvNowPlayingPanel {
    private static final String PREVIOUS_ICON = "M3 2h2v12H3z M13 2 5 8l8 6z";
    private static final String NEXT_ICON = "M11 2h2v12h-2z M3 2l8 6-8 6z";
    private static final String REWIND_ICON = "M8 3 1 8l7 5z M15 3 8 8l7 5z";
    private static final String FORWARD_ICON = "M1 3l7 5-7 5z M8 3l7 5-7 5z";
    private static final String PLAY_ICON = "M4 1l11 7-11 7z";
    private static final String PAUSE_ICON = "M3 1h4v14H3z M9 1h4v14H9z";
    private static final String SOUND_ICON =
            "M1 6v8h4l6 5V1L5 6H1z M13.5 7.3c2.8 1.4 2.8 6 0 7.4v2c4.8-1.8 4.8-9.6 0-11.4z M16 4.3c4.6 3.1 4.6 10.3 0 13.4v2c6.8-3.4 6.8-14 0-17.4z";
    private static final String MUTED_ICON =
            "M1 6v8h4l6 5V1L5 6H1z M14 8.5 15.4 7.1 18.2 9.9 21 7.1l1.4 1.4-2.8 2.8 2.8 2.8-1.4 1.4-2.8-2.8-2.8 2.8-1.4-1.4 2.8-2.8z";
    private static final String REPEAT_ICON =
            "M7 7h10v3l4-4-4-4v3H7a5 5 0 0 0-5 5v1h2v-1a3 3 0 0 1 3-3zm10 10H7v-3l-4 4 4 4v-3h10a5 5 0 0 0 5-5v-1h-2v1a3 3 0 0 1-3 3z";
    private static final String REPEAT_ENABLED_DOT =
            "M12 10.5a1.5 1.5 0 1 0 0 3a1.5 1.5 0 1 0 0-3z";
    private static final String REFRESH_ICON =
            "M8 3a5 5 0 1 0 4.8 6.5h1.8A6.7 6.7 0 1 1 12.5 3V1L16 5l-3.5 4V5A5 5 0 0 0 8 3Z";
    private static final String GUIDE_ICON =
            "M1 1h14v3H1z M1 5h3v4H1z M5 5h10v4H5z M1 10h3v4H1z M5 10h10v4H5z";
    private static final String CLOSE_ICON = "M4 2.6 8 6.6l4-4L13.4 4l-4 4 4 4-1.4 1.4-4-4-4 4L2.6 12l4-4-4-4z";
    private final List<ControlStrip> attachedStrips = new ArrayList<>();
    private Selection current;
    private boolean dismissed;
    private boolean repeating;
    private FutureTask<Void> guideTask;
    private long guideGeneration;
    private PauseTransition guideRollover;

    static final class Selection {
        private final Account account;
        private final Channel channel;
        private final String title;
        private final boolean live;
        private final PlayerChannelNavigation.Queue queue;
        private ExternalMpvPlayer.Controls controls;
        private ExternalMpvPlayer.Status status = new ExternalMpvPlayer.Status(Phase.STARTING, 0);
        private boolean showedGuide;
        private boolean attachedSession;
        private String guideText = "";

        private Selection(Account account, Channel channel, boolean live, PlayerChannelNavigation.Queue queue) {
            this.account = account;
            this.channel = channel;
            String name = channel == null ? null : channel.getName();
            title = name == null || name.isBlank() ? "MPV" : name;
            this.live = live;
            this.queue = queue;
        }

        void cacheGuide(String guideText) {
            this.guideText = guideText;
        }
    }

    Selection begin(Account account, Channel channel, boolean live, PlayerChannelNavigation.Queue queue) {
        cancelGuide();
        current = new Selection(account, channel, live, queue);
        dismissed = false;
        render();
        return current;
    }

    Selection beginAttachedSession() {
        Selection selection = begin(null, null, false, null);
        selection.attachedSession = true;
        render();
        return selection;
    }

    void connect(Selection selection, ExternalMpvPlayer.Controls controls) {
        selection.controls = controls;
        if (repeating) controls.setRepeating(true);
        if (selection == current) render();
    }

    void status(Selection selection, ExternalMpvPlayer.Status status) {
        runLater(() -> {
            if (selection != current) return;
            selection.status = status;
            if (status.phase() == Phase.STOPPED) {
                cancelGuide();
            } else if (selection.live && !selection.showedGuide && status.phase() == Phase.PLAYING) {
                selection.showedGuide = true;
                requestGuide(true, false);
            }
            render();
        });
    }

    Node createControls() {
        ControlStrip strip = new ControlStrip();
        strip.sceneProperty().addListener((_, oldScene, newScene) -> {
            if (oldScene != null) attachedStrips.remove(strip);
            if (newScene != null) {
                attachedStrips.add(strip);
                render(strip);
            }
        });
        render(strip);
        return strip;
    }

    void dismiss() {
        dismissed = true;
        render();
    }

    void shutdown() {
        cancelGuide();
        current = null;
        render();
    }

    private void showGuide() {
        Selection selection = current;
        if (selection == null || selection.controls == null) return;
        if (selection.guideText.isEmpty()) requestGuide(true, true);
        else selection.controls.setGuide(selection.guideText, true);
    }

    private void requestGuide(boolean preview, boolean manual) {
        Selection selection = current;
        if (selection == null || !selection.live || selection.channel == null || selection.controls == null) return;
        cancelGuide();
        long generation = guideGeneration;
        guideTask = new FutureTask<>(() -> {
            PlayerEpgApplicationService.Result guide;
            try {
                guide = new PlayerEpgApplicationService().currentForPlayback(selection.account, selection.channel);
            } catch (RuntimeException _) {
                guide = new PlayerEpgApplicationService.Result(selection.title, null, null);
            }
            String banner = guideBanner(selection.title, guide);
            long nextUpdate = nextGuideUpdate(guide, System.currentTimeMillis());
            if (!Thread.currentThread().isInterrupted()) {
                runLater(() -> {
                    if (selection != current || generation != guideGeneration) return;
                    selection.guideText = banner.isEmpty() && manual
                            ? selection.title + "\n" + I18n.tr("epgMobileNoGuide") : banner;
                    selection.controls.setGuide(selection.guideText, preview);
                    scheduleGuideRollover(nextUpdate);
                    render();
                });
            }
            return null;
        });
        Thread.ofVirtual().name("external-mpv-epg").start(guideTask);
    }

    private void scheduleGuideRollover(long nextUpdate) {
        if (nextUpdate == 0) return;
        guideRollover = new PauseTransition(Duration.millis(
                Math.max(1_000, nextUpdate - System.currentTimeMillis() + 250)));
        guideRollover.setOnFinished(event -> requestGuide(false, false));
        guideRollover.play();
    }

    static long nextGuideUpdate(PlayerEpgApplicationService.Result guide, long now) {
        long next = Long.MAX_VALUE;
        if (guide.now() != null && guide.now().stop() > now) next = guide.now().stop();
        if (guide.next() != null && guide.next().start() > now) next = Math.min(next, guide.next().start());
        return next == Long.MAX_VALUE ? 0 : next;
    }

    private void cancelGuide() {
        guideGeneration++;
        if (guideTask != null) {
            guideTask.cancel(true);
            guideTask = null;
        }
        if (guideRollover != null) {
            guideRollover.stop();
            guideRollover.setOnFinished(null);
            guideRollover = null;
        }
    }

    static String guideBanner(String channel, PlayerEpgApplicationService.Result guide) {
        if (guide.now() == null && guide.next() == null) return "";
        DateTimeFormatter time = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
                .withLocale(I18n.getCurrentLocale()).withZone(ZoneId.systemDefault());
        List<String> lines = new ArrayList<>();
        lines.add(oneLine(channel));
        addProgramme(lines, "epgNow", guide.now(), time);
        addProgramme(lines, "epgNext", guide.next(), time);
        return String.join("\n", lines);
    }

    private static void addProgramme(List<String> lines, String key, EpgProgramme programme, DateTimeFormatter time) {
        if (programme == null) return;
        lines.add(I18n.tr(key) + " · " + time.format(Instant.ofEpochMilli(programme.start())) + "–"
                + time.format(Instant.ofEpochMilli(programme.stop())) + " — " + oneLine(programme.title()));
    }

    private static String oneLine(String text) {
        return text == null ? "" : text.replaceAll("[\\p{Cntrl}]", " ").strip();
    }

    private void togglePause() {
        Selection selection = current;
        if (selection == null || selection.controls == null) return;
        boolean paused = selection.status.phase() != Phase.PAUSED;
        selection.controls.setPaused(paused);
        selection.status = new ExternalMpvPlayer.Status(paused ? Phase.PAUSED : Phase.PLAYING,
                selection.status.attempt(), selection.controls.isMuted());
        render();
    }

    private void setMuted(boolean muted) {
        Selection selection = current;
        if (selection == null || selection.controls == null) return;
        selection.controls.setMuted(muted);
        selection.status = new ExternalMpvPlayer.Status(selection.status.phase(), selection.status.attempt(), muted);
        render();
    }

    private void move(int offset) {
        if (current == null) return;
        if (offset < 0) PlayerChannelNavigation.previous();
        else PlayerChannelNavigation.next();
        render();
    }

    private void render() {
        attachedStrips.forEach(this::render);
    }

    private void render(ControlStrip strip) {
        Selection selection = current;
        visible(strip, selection != null && !dismissed);
        if (selection == null || dismissed) return;

        boolean live = selection.live;
        boolean connected = selection.controls != null;
        PlayerChannelNavigation.Queue queue = PlayerChannelNavigation.getQueue();
        if (queue == null) queue = selection.queue;
        // Commands queue on the IPC owner while a replacement channel starts or
        // recovers. Keep transport controls stable across next/previous switches.
        boolean transportReady = connected && selection.status.phase() != Phase.STOPPED;
        boolean paused = selection.status.phase() == Phase.PAUSED;
        boolean muted = connected ? selection.controls.isMuted() : selection.status.muted();
        strip.setAccessibleText(I18n.tr("mpvNowPlaying") + " · " + selection.title + " · " + selection.status.text());
        configureIcon(strip.pause, paused ? PLAY_ICON : PAUSE_ICON, paused ? I18n.tr("autoPlay") : I18n.tr("mpvPause"));
        strip.pause.setDisable(!transportReady);
        strip.mute.setSelected(muted);
        configureIcon(strip.mute, muted ? MUTED_ICON : SOUND_ICON,
                I18n.tr(muted ? "mpvUnmuteAudio" : "mpvMuteAudio"));
        strip.mute.setDisable(!connected || selection.status.phase() == Phase.STOPPED);

        configureIcon(strip.previous, PREVIOUS_ICON, I18n.tr("playerPreviousItem"));
        configureIcon(strip.next, NEXT_ICON, I18n.tr("playerNextItem"));
        strip.previous.setDisable(queue == null || !queue.canGoPrevious());
        strip.next.setDisable(queue == null || !queue.canGoNext());
        visible(strip.rewind, !live);
        visible(strip.fastForward, !live);
        visible(strip.repeat, true);
        configureIcon(strip.rewind, REWIND_ICON, I18n.tr("mpvRewind"));
        configureIcon(strip.fastForward, FORWARD_ICON, I18n.tr("mpvFastForward"));
        strip.rewind.setDisable(!transportReady);
        strip.fastForward.setDisable(!transportReady);
        strip.repeat.setSelected(repeating);
        configureIcon(strip.repeat, repeating ? REPEAT_ICON + REPEAT_ENABLED_DOT : REPEAT_ICON,
                I18n.tr("mpvRepeat"));
        strip.repeat.setDisable(!transportReady || selection.attachedSession);
        strip.refresh.setDisable(!connected || selection.status.phase() == Phase.REFRESHING
                || selection.attachedSession);
        visible(strip.guide, live);
        strip.guide.setDisable(!connected || selection.channel == null);
        strip.guide.getTooltip().setText(selection.guideText.isEmpty()
                ? strip.guide.getAccessibleText() : selection.guideText);
    }

    private static void visible(Node node, boolean shown) {
        node.setVisible(shown);
        node.setManaged(shown);
    }

    static Button refreshButton(String label) {
        return iconButton(new Button(), REFRESH_ICON, label, 26);
    }

    private static <T extends ButtonBase> T iconButton(T button, String icon, String label, double size) {
        button.getStyleClass().add("mpv-mini-button");
        button.setMinSize(size, size);
        button.setPrefSize(size, size);
        button.setMaxSize(size, size);
        SVGPath graphic = new SVGPath();
        graphic.getStyleClass().add("mpv-mini-icon");
        button.setGraphic(graphic);
        button.setTooltip(new Tooltip());
        configureIcon(button, icon, label);
        return button;
    }

    private static void configureIcon(ButtonBase button, String icon, String label) {
        ((SVGPath) button.getGraphic()).setContent(icon);
        button.setAccessibleText(label);
        button.getTooltip().setText(label);
    }

    private void setRepeating(boolean repeat) {
        Selection selection = current;
        if (selection == null) return;
        repeating = repeat;
        render();
        if (selection.controls != null) {
            selection.controls.setRepeating(repeat);
        }
    }

    private void command(Consumer<ExternalMpvPlayer.Controls> action) {
        if (current != null && current.controls != null) action.accept(current.controls);
    }

    private final class ControlStrip extends HBox {
        private final Button previous = iconButton(new Button(), PREVIOUS_ICON, I18n.tr("playerPreviousItem"), 26);
        private final Button rewind = iconButton(new Button(), REWIND_ICON, I18n.tr("mpvRewind"), 26);
        private final Button pause = iconButton(new Button(), PAUSE_ICON, I18n.tr("mpvPause"), 34);
        private final ToggleButton mute = muteButton();
        private final Button fastForward = iconButton(new Button(), FORWARD_ICON, I18n.tr("mpvFastForward"), 26);
        private final Button next = iconButton(new Button(), NEXT_ICON, I18n.tr("playerNextItem"), 26);
        private final ToggleButton repeat = repeatButton();
        private final Button refresh = refreshButton(I18n.tr("mpvRefreshStream"));
        private final Button guide = guideButton();

        private ControlStrip() {
            super(2);
            getStyleClass().add("mpv-mini-player");
            setAlignment(Pos.CENTER);
            setMaxWidth(Region.USE_PREF_SIZE);
            pause.getStyleClass().add("mpv-mini-primary");
            previous.setOnAction(_ -> move(-1));
            rewind.setOnAction(_ -> command(controls -> controls.seek(-10)));
            fastForward.setOnAction(_ -> command(controls -> controls.seek(10)));
            next.setOnAction(_ -> move(1));
            pause.setOnAction(_ -> togglePause());
            mute.setOnAction(_ -> setMuted(mute.isSelected()));
            repeat.setOnAction(_ -> setRepeating(repeat.isSelected()));
            refresh.setOnAction(_ -> command(ExternalMpvPlayer.Controls::refresh));
            guide.setOnAction(_ -> showGuide());
            Button close = iconButton(new Button(), CLOSE_ICON, I18n.tr("commonClose"), 26);
            close.setOnAction(_ -> dismiss());
            getChildren().setAll(previous, rewind, pause, mute, fastForward, next, repeat, refresh, guide, close);
        }
    }

    private static ToggleButton repeatButton() {
        ToggleButton button = iconButton(new ToggleButton(), REPEAT_ICON, I18n.tr("mpvRepeat"), 26);
        button.getStyleClass().add("mpv-mini-toggle-icon-only");
        return button;
    }

    private static ToggleButton muteButton() {
        ToggleButton button = iconButton(new ToggleButton(), SOUND_ICON, I18n.tr("mpvMuteAudio"), 26);
        button.getStyleClass().add("mpv-mini-toggle-icon-only");
        return button;
    }

    private static Button guideButton() {
        return iconButton(new Button(), GUIDE_ICON, I18n.tr("epgWebPlayerNowNext"), 26);
    }
}

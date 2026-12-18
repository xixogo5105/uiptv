package com.uiptv.player;

import com.uiptv.util.AppLog;
import com.uiptv.util.ExternalPlayerCommand;
import com.uiptv.util.I18n;
import com.uiptv.util.SystemUtils;
import org.json.JSONObject;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Future;
import java.util.concurrent.FutureTask;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.BiConsumer;
import java.util.function.Consumer;

/** Owns one external MPV process and keeps provider recovery off the JavaFX thread. */
public final class ExternalMpvPlayer {
    private static final int[] RECOVERY_SECONDS = {1, 2, 5, 10, 20};
    private static final long STALL_TIMEOUT = Duration.ofSeconds(25).toNanos();
    private static final long BUFFER_NOTICE = Duration.ofSeconds(3).toNanos();
    private static final long CONNECT_TIMEOUT = Duration.ofSeconds(5).toNanos();
    private static final String SUCCESS = "success";

    @FunctionalInterface
    interface IpcConnectionFactory {
        MpvJsonConnection connect(String endpoint, boolean windows, long processId) throws IOException;
    }

    private final ExecutorService worker = Executors.newSingleThreadExecutor(
            Thread.ofVirtual().name("external-mpv").factory());
    private final IpcConnectionFactory ipcConnectionFactory;
    private Future<?> current;
    private Controls activeControls;
    // Only the worker mutates the session. Shutdown can terminate its child immediately.
    private volatile Session session;
    private volatile boolean stopping;

    public ExternalMpvPlayer() {
        this(MpvJsonConnection::connect);
    }

    ExternalMpvPlayer(IpcConnectionFactory ipcConnectionFactory) {
        this.ipcConnectionFactory = ipcConnectionFactory;
    }

    @FunctionalInterface
    public interface RefreshUrl {
        String resolve() throws IOException;
    }

    public enum Phase { STARTING, PLAYING, PAUSED, BUFFERING, REFRESHING, RETRYING, STOPPED }

    public record Status(Phase phase, int attempt, boolean muted) {
        public Status(Phase phase, int attempt) {
            this(phase, attempt, false);
        }

        public String text() {
            return switch (phase) {
                case STARTING -> I18n.tr("commonLoading");
                case PLAYING -> I18n.tr("mpvPlaying");
                case PAUSED -> I18n.tr("mpvPaused");
                case BUFFERING -> I18n.tr("mpvBuffering");
                case REFRESHING -> I18n.tr("autoReloading");
                case RETRYING -> I18n.tr("autoRetryingStream") + " (" + attempt + "/" + RECOVERY_SECONDS.length + ")";
                case STOPPED -> I18n.tr("mpvStopped");
            };
        }
    }

    static boolean shouldContinueRecovery(int attempt, boolean repeating) {
        return attempt == 0 || repeating;
    }

    static int recoveryDelaySeconds(int attempt) {
        return RECOVERY_SECONDS[Math.min(Math.max(attempt - 1, 0), RECOVERY_SECONDS.length - 1)];
    }

    static boolean shouldReuseSession(boolean processOwned, boolean processAlive,
                                      boolean ipcResponsive, boolean shutdownReceived) {
        return processOwned ? processAlive : ipcResponsive && !shutdownReceived;
    }

    record Guide(String text, long previewUntil, long previewId) {
        Guide(String text, long previewUntil) {
            this(text, previewUntil, 0);
        }
    }

    /** Commands belong to a single selection and are drained only by the IPC worker. */
    public static final class Controls {
        private Runnable wakeWorker = () -> {};
        private final AtomicBoolean refresh = new AtomicBoolean();
        private final AtomicBoolean repeating = new AtomicBoolean();
        private final AtomicBoolean muted = new AtomicBoolean();
        private final AtomicLong guidePreviewSequence = new AtomicLong();
        private final AtomicReference<Guide> guide = new AtomicReference<>(new Guide("", 0));
        private final ConcurrentLinkedQueue<Object[]> commands = new ConcurrentLinkedQueue<>();

        public void refresh() {
            refresh.set(true);
            wakeWorker.run();
        }

        public void setPaused(boolean paused) {
            commands.offer(new Object[]{"set_property", "pause", paused});
        }

        public boolean isMuted() {
            return muted.get();
        }

        public void setMuted(boolean mute) {
            muted.set(mute);
            commands.offer(new Object[]{"set_property", "mute", mute});
        }

        private void updateMuted(boolean mute) {
            muted.set(mute);
        }

        public void seek(int seconds) {
            commands.offer(new Object[]{"seek", seconds, "relative"});
        }

        public void setRepeating(boolean repeat) {
            repeating.set(repeat);
        }

        private boolean isRepeating() {
            return repeating.get();
        }

        public void setGuide(String text, boolean preview) {
            Guide current = guide.get();
            long until = preview ? System.nanoTime() + Duration.ofSeconds(15).toNanos() : current.previewUntil();
            long previewId = preview ? guidePreviewSequence.incrementAndGet() : current.previewId();
            guide.set(new Guide(literalOsdText(text), until, previewId));
        }

        Guide guideState() {
            return guide.get();
        }
    }

    static String literalOsdText(String text) {
        return text.replaceAll("[\\p{Cntrl}&&[^\\n]]", " ");
    }

    public synchronized Controls play(String configuredCommand, String url, boolean live, RefreshUrl refresh,
                                      Consumer<Status> onStatus, Runnable onUnavailable, Runnable onFailure) {
        suspendRecovery();
        Controls controls = new Controls();
        if (stopping) return controls;
        activeControls = controls;
        Runnable playback = () -> run(configuredCommand, url, live, refresh, controls, onStatus,
                onUnavailable, onFailure);
        controls.wakeWorker = () -> startIfIdle(controls, playback);
        startIfIdle(controls, playback);
        return controls;
    }

    // A stopped selection still exposes Reload. Only its current owner may restart it.
    private synchronized void startIfIdle(Controls controls, Runnable playback) {
        if (stopping || activeControls != controls || current != null) return;
        current = worker.submit(() -> {
            try {
                playback.run();
            } finally {
                synchronized (ExternalMpvPlayer.this) {
                    if (activeControls == controls) {
                        current = null;
                        if (controls.refresh.get()) startIfIdle(controls, playback);
                    }
                }
            }
        });
    }

    /** Connects to the existing UIPTV MPV endpoint without starting MPV or replacing its media. */
    public synchronized void attachToExistingMpv(BiConsumer<Controls, Status> onConnected,
                                                  Consumer<Status> onStatus) {
        if (stopping) return;
        suspendRecovery();
        try {
            current = worker.submit(() -> attachExisting(onConnected, onStatus));
        } catch (RejectedExecutionException _) {
            // Application shutdown is in progress.
        }
    }

    private void attachExisting(BiConsumer<Controls, Status> onConnected, Consumer<Status> onStatus) {
        Session attached = null;
        Controls controls = new Controls();
        boolean connected = false;
        try {
            long deadline = System.nanoTime() + CONNECT_TIMEOUT;
            do {
                if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
                attached = Session.connectExisting(List.of(), ipcConnectionFactory);
                if (attached != null) break;
                if (System.nanoTime() < deadline) Thread.sleep(150);
            } while (System.nanoTime() < deadline);

            if (attached == null || stopping) return;
            session = attached;
            Status initialStatus = attached.readAttachedStatus(controls);
            if (stopping || Thread.currentThread().isInterrupted()) return;
            onConnected.accept(controls, initialStatus);
            connected = true;
            attached.monitorAttachedControls(controls, initialStatus, onStatus);
        } catch (InterruptedException _) {
            Thread.currentThread().interrupt();
        } catch (IOException | RuntimeException _) {
            // A missing or closing MPV instance is normal during startup discovery.
        } finally {
            if (attached != null) {
                if (session == attached) session = null;
                attached.close(false);
            }
            if (connected && !Thread.currentThread().isInterrupted()) {
                onStatus.accept(new Status(Phase.STOPPED, 0, controls.isMuted()));
            }
        }
    }

    /** A newer selection cancels polling and any pending token or URL refresh. */
    public synchronized void suspendRecovery() {
        activeControls = null;
        if (current != null) {
            current.cancel(true);
            current = null;
        }
    }

    public synchronized void shutdown() {
        if (stopping) return;
        stopping = true;
        suspendRecovery();
        worker.submit(() -> closeSession(false));
        worker.shutdown();
    }

    public synchronized void detach() {
        suspendRecovery();
        Session active = session;
        if (active != null) {
            active.disconnect();
            session = null;
        }
    }

    private void run(String configuredCommand, String url, boolean live, RefreshUrl refresh,
                     Controls controls, Consumer<Status> onStatus, Runnable onUnavailable, Runnable onFailure) {
        boolean manual = controls.refresh.getAndSet(false);
        try {
            List<String> command = executableCommand(configuredCommand, url);
            if (session != null && (!session.command.equals(command) || !session.isReusable())) {
                // An attached MPV has no Process handle. Disconnect from it without
                // killing it, then try the stable endpoint once before starting a new one.
                closeSession(session.process != null);
            }
            if (session == null) {
                session = Session.connectExisting(command, ipcConnectionFactory);
                if (session == null) session = Session.start(command);
            }
            if (stopping) {
                closeSession();
                return;
            }
            recoverPlayback(command, configuredCommand, url, live, manual, refresh, controls, onStatus, onFailure);
        } catch (InterruptedException _) {
            Thread.currentThread().interrupt();
        } catch (IOException | IllegalArgumentException _) {
            if (!Thread.currentThread().isInterrupted()) {
                closeSession();
                AppLog.addWarningLog(ExternalMpvPlayer.class, "Unable to start external MPV IPC playback");
                onUnavailable.run();
            }
        } finally {
            if (session != null && !session.isAlive()) closeSession();
            onStatus.accept(new Status(Phase.STOPPED, 0));
        }
    }

    private void recoverPlayback(List<String> processCommand, String configuredCommand, String initialUrl, boolean live, boolean manual,
                                 RefreshUrl refresh,
                                 Controls controls, Consumer<Status> onStatus, Runnable onFailure)
            throws InterruptedException {
        RecoveryState position = new RecoveryState();
        boolean immediate = false;
        while (shouldContinueRecovery(position.attempt, controls.isRepeating())) {
            if (Thread.interrupted()) throw new InterruptedException();
            try {
                if (session == null || !session.isAlive()) {
                    boolean intentionallyStopped = session != null && session.wasStoppedIntentionally();
                    closeSession();
                    if (intentionallyStopped) return;
                    session = Session.start(processCommand);
                }
                String url = initialUrl;
                if (position.attempt > 0 || manual) {
                    if (!manual) {
                        Status retry = new Status(Phase.RETRYING, Math.min(position.attempt, RECOVERY_SECONDS.length));
                        onStatus.accept(retry);
                        session.showStatus(retry.text());
                        long deadline = System.nanoTime() + position.delayNanos(immediate);
                        immediate = false;
                        while (System.nanoTime() < deadline && session.isAlive()) {
                            if (controls.refresh.getAndSet(false)) {
                                manual = true;
                                position.attempt = 0;
                                break;
                            }
                            if (!controls.isRepeating()) return;
                            Thread.sleep(100);
                        }
                    }
                    if (!manual && !controls.isRepeating()) return;
                    if (!session.isAlive()) {
                        boolean intentionallyStopped = session.wasStoppedIntentionally();
                        closeSession();
                        if (intentionallyStopped) return;
                        session = Session.start(processCommand);
                    }
                    if (manual) {
                        Status status = new Status(Phase.REFRESHING, 0);
                        onStatus.accept(status);
                        session.showStatus(status.text());
                    }
                    AppLog.addInfoLog(ExternalMpvPlayer.class, "External MPV recovery attempt " + position.attempt);
                    // A failed provider lookup must not tear down a healthy IPC connection.
                    try {
                        if (!manual && !controls.isRepeating()) return;
                        url = resolveInterruptibly(refresh);
                        if (!manual && !controls.isRepeating()) return;
                        executableCommand(configuredCommand, url);
                    } catch (IOException | RuntimeException _) {
                        manual = false;
                        position.attempt++;
                        continue;
                    }
                }
                if (Thread.interrupted()) throw new InterruptedException();
                MonitorResult result = session.playAndMonitor(url, live, position, controls, onStatus,
                        position.attempt > 0 || manual);
                immediate = result == MonitorResult.RECONNECT;
                if (result == MonitorResult.FINISHED) return;
                if (result == MonitorResult.REFRESH) {
                    manual = true;
                    position.attempt = 0;
                    continue;
                }
            } catch (IOException | RuntimeException _) {
                if (session != null && session.wasStoppedIntentionally()) return;
                if (session != null) session.disconnect();
            }
            manual = false;
            position.attempt++;
        }
        if (Thread.interrupted()) throw new InterruptedException();
        if (!stopping && position.attempt == 1) onFailure.run();
    }

    // The IPC worker must be free to switch channels even if provider I/O ignores interruption.
    private static String resolveInterruptibly(RefreshUrl refresh) throws IOException, InterruptedException {
        var lookup = new FutureTask<>(refresh::resolve);
        Thread.ofVirtual().name("mpv-provider-refresh").start(lookup);
        try {
            return lookup.get();
        } catch (InterruptedException cancelled) {
            lookup.cancel(true);
            throw cancelled;
        } catch (ExecutionException failure) {
            if (failure.getCause() instanceof Error error) throw error;
            throw new IOException("Provider refresh failed", failure.getCause());
        }
    }

    private enum MonitorResult { FINISHED, FAILED, RECONNECT, REFRESH }

    private static List<String> executableCommand(String configuredCommand, String url) {
        List<String> arguments = ExternalPlayerCommand.forPlayback(configuredCommand, url).arguments();
        List<String> command = arguments.subList(0, arguments.size() - 2);
        // A user-supplied options terminator must stay after the IPC flags we add.
        int separator = command.indexOf("--");
        return List.copyOf(separator < 0 ? command : command.subList(0, separator));
    }

    private void closeSession() {
        closeSession(true);
    }

    private void closeSession(boolean terminateProcess) {
        if (session != null) {
            session.close(terminateProcess);
            session = null;
        }
    }

    static final class RecoveryState {
        double seconds;
        int attempt;
        private long stableSince;
        private boolean advancing;

        long delayNanos(boolean immediate) {
            // Explicit live errors and confirmed freezes need no extra first delay.
            return immediate && attempt == 1 ? 0 : Duration.ofSeconds(recoveryDelaySeconds(attempt)).toNanos();
        }

        void progress(long now, boolean playing) {
            if (!playing) {
                advancing = false;
            } else if (!advancing) {
                advancing = true;
                stableSince = now;
            } else if (now - stableSince >= Duration.ofMinutes(1).toNanos()) {
                attempt = 0;
            }
        }

        static long timeout(boolean liveRepeat, boolean started) {
            if (!liveRepeat) return STALL_TIMEOUT;
            return Duration.ofSeconds(started ? 1 : 15).toNanos();
        }
    }

    private static final class Session {
        private final List<String> command;
        private final Process process;
        private final Path socketDirectory;
        private final String endpoint;
        private MpvJsonConnection connection;
        private MpvGuideOverlay guideOverlay = new MpvGuideOverlay();
        private boolean loadedMedia;
        private boolean preserveWindowApplied;

        private Session(List<String> command, Process process, Path socketDirectory, String endpoint) {
            this.command = command;
            this.process = process;
            this.socketDirectory = socketDirectory;
            this.endpoint = endpoint;
        }

        static Session start(List<String> command) throws IOException {
            boolean windows = SystemUtils.IS_OS_WINDOWS;
            Path directory = windows ? null : endpointDirectory();
            String endpoint = endpoint(directory, windows);
            if (!windows) {
                Files.createDirectories(directory);
                Files.setPosixFilePermissions(directory, PosixFilePermissions.fromString("rwx------"));
            }
            if (!windows) Files.deleteIfExists(Path.of(endpoint));
            List<String> launch = new ArrayList<>(command);
            launch.addAll(List.of("--input-ipc-server=" + endpoint, "--idle=yes", "--force-window=yes", "--terminal=no"));
            try {
                Process process = new ProcessBuilder(launch)
                        .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                        .redirectError(ProcessBuilder.Redirect.DISCARD)
                        .start();
                process.onExit().thenRun(() -> deleteSocket(directory));
                return new Session(command, process, directory, endpoint);
            } catch (IOException | RuntimeException error) {
                deleteSocket(directory);
                throw error;
            }
        }

        static Session connectExisting(List<String> command, IpcConnectionFactory ipcConnectionFactory)
                throws InterruptedException {
            boolean windows = SystemUtils.IS_OS_WINDOWS;
            Path directory = windows ? null : endpointDirectory();
            String endpoint = endpoint(directory, windows);
            try {
                MpvJsonConnection connection = ipcConnectionFactory.connect(endpoint, windows, 0);
                JSONObject version = connection.command("get_property", "mpv-version");
                if (!SUCCESS.equals(version.optString("error"))) {
                    connection.close();
                    return null;
                }
                Session session = new Session(command, null, null, endpoint);
                session.connection = connection;
                return session;
            } catch (IOException _) {
                return null;
            }
        }

        private static Path endpointDirectory() {
            String user = System.getProperty("user.name", "default");
            String suffix = Integer.toUnsignedString(user.hashCode(), 36);
            return Path.of(System.getProperty("java.io.tmpdir", "/tmp"), "uiptv-mpv-" + suffix);
        }

        private static String endpoint(Path directory, boolean windows) {
            if (!windows) return directory.resolve("ipc").toString();
            String user = System.getProperty("user.name", "default");
            return "\\\\.\\pipe\\uiptv-mpv-" + Integer.toUnsignedString(user.hashCode(), 36);
        }

        private boolean isAlive() {
            return process == null
                    ? connection != null && !connection.isClosed() && !connection.shutdownReceived()
                    : process.isAlive();
        }

        private boolean isReusable() throws InterruptedException {
            if (process != null) {
                return shouldReuseSession(true, process.isAlive(), false, false);
            }
            if (connection == null || connection.isClosed()) {
                return false;
            }
            boolean responsive;
            try {
                JSONObject version = connection.command("get_property", "mpv-version");
                responsive = SUCCESS.equals(version.optString("error"));
            } catch (IOException _) {
                responsive = false;
                disconnect();
            }
            return shouldReuseSession(false, false, responsive,
                    connection != null && connection.shutdownReceived());
        }

        private void connect() throws IOException, InterruptedException {
            if (connection != null && connection.isClosed()) {
                disconnect();
            }
            long deadline = System.nanoTime() + CONNECT_TIMEOUT;
            while (connection == null && isAlive() && System.nanoTime() < deadline) {
                try {
                    connection = MpvJsonConnection.connect(endpoint, SystemUtils.IS_OS_WINDOWS,
                            process == null ? 0 : process.pid());
                } catch (IOException _) {
                    Thread.sleep(75);
                }
            }
            if (connection == null) throw new IOException("MPV IPC endpoint was unavailable");
        }

        MonitorResult playAndMonitor(String url, boolean live, RecoveryState resume, Controls controls,
                                     Consumer<Status> onStatus, boolean recovering)
                throws IOException, InterruptedException {
            connect();
            guideOverlay.clear(connection);
            connection.expectNewFile();
            preserveWindowOnReplacement();
            requireSuccess(connection.command("loadfile", url, "replace"));
            loadedMedia = true;
            requireSuccess(connection.command("set_property", "pause", false));
            PlaybackMonitor monitor = new PlaybackMonitor(resume, live, recovering, controls, onStatus);
            while (isAlive()) {
                Thread.sleep(350);
                if (controls.refresh.getAndSet(false)) return MonitorResult.REFRESH;
                Object[] command;
                while ((command = controls.commands.poll()) != null) {
                    connection.command(command);
                }
                MonitorResult result = monitor.sample();
                if (result != null) {
                    if (result == MonitorResult.FINISHED) guideOverlay.clear(connection);
                    return result;
                }
                if (live) guideOverlay.update(connection, controls.guide.get());
            }
            return wasStoppedIntentionally() ? MonitorResult.FINISHED : MonitorResult.FAILED;
        }

        private Status readAttachedStatus(Controls controls) throws IOException, InterruptedException {
            connect();
            boolean paused = connection.command("get_property", "pause").optBoolean("data", false);
            boolean muted = connection.command("get_property", "mute").optBoolean("data", false);
            boolean buffering = connection.command("get_property", "paused-for-cache").optBoolean("data", false);
            controls.updateMuted(muted);
            return new Status(paused ? Phase.PAUSED : buffering ? Phase.BUFFERING : Phase.PLAYING, 0, muted);
        }

        private void monitorAttachedControls(Controls controls, Status initialStatus, Consumer<Status> onStatus)
                throws IOException, InterruptedException {
            Status previous = initialStatus;
            while (isAlive()) {
                Object[] command;
                while ((command = controls.commands.poll()) != null) {
                    connection.command(command);
                }
                boolean paused = connection.command("get_property", "pause").optBoolean("data", false);
                boolean muted = connection.command("get_property", "mute").optBoolean("data", controls.isMuted());
                controls.updateMuted(muted);
                boolean buffering = connection.command("get_property", "paused-for-cache").optBoolean("data", false);
                Status next = new Status(paused ? Phase.PAUSED : buffering ? Phase.BUFFERING : Phase.PLAYING,
                        0, muted);
                if (!next.equals(previous)) {
                    onStatus.accept(next);
                    previous = next;
                }
                Thread.sleep(350);
            }
        }

        private boolean wasStoppedIntentionally() {
            boolean cleanExit = process != null && !process.isAlive() && process.exitValue() == 0;
            if (connection == null) return cleanExit;
            try {
                connection.drainAvailable();
            } catch (IOException _) {
                // Retain any shutdown event received before the IPC transport closed.
            }
            String end = connection.takeEndReason();
            return connection.shutdownReceived() || "quit".equals(end) || "stop".equals(end) || cleanExit;
        }

        private void preserveWindowOnReplacement() throws IOException, InterruptedException {
            if (!loadedMedia || preserveWindowApplied) return;
            // Let MPV apply its normal startup geometry, then keep the active window
            // from being resized and repositioned as the incoming video size changes.
            connection.command("set_property", "auto-window-resize", false);
            connection.command("set_property", "force-window-position", false);
            preserveWindowApplied = true;
        }

        private final class PlaybackMonitor {
            private final RecoveryState resume;
            private final boolean live;
            private final Consumer<Status> onStatus;
            private final Controls controls;
            private long lastProgressAt = System.nanoTime();
            private double lastTime = Double.NaN;
            private double duration = Double.NaN;
            private boolean started;
            private boolean needsSeek;
            private boolean recovering;
            private Phase phase;
            private boolean muted;

            private PlaybackMonitor(RecoveryState resume, boolean live, boolean recovering, Controls controls,
                                    Consumer<Status> onStatus) {
                this.resume = resume;
                resume.advancing = false;
                this.live = live;
                this.recovering = recovering;
                this.controls = controls;
                this.onStatus = onStatus;
                needsSeek = !live && resume.seconds > 0;
            }

            private MonitorResult sample() throws IOException, InterruptedException {
                boolean paused = connection.command("get_property", "pause").optBoolean("data", false);
                boolean muted = connection.command("get_property", "mute").optBoolean("data", controls.isMuted());
                controls.updateMuted(muted);
                boolean buffering = connection.command("get_property", "paused-for-cache").optBoolean("data", false);
                double time = connection.command("get_property", "time-pos").optDouble("data", Double.NaN);
                String end = connection.takeEndReason();
                if ("quit".equals(end) || "stop".equals(end)) return MonitorResult.FINISHED;
                if ("eof".equals(end)) {
                    boolean complete = !live && (!Double.isFinite(duration) || resume.seconds + 5 >= duration);
                    if (complete && !controls.isRepeating()) return MonitorResult.FINISHED;
                    if (complete) resume.seconds = 0;
                    return live && controls.isRepeating() ? MonitorResult.RECONNECT : MonitorResult.FAILED;
                }
                if ("error".equals(end) || "unknown".equals(end)) {
                    return live ? MonitorResult.RECONNECT : MonitorResult.FAILED;
                }

                long now = System.nanoTime();
                boolean progressing = Double.isFinite(time) && Double.isFinite(lastTime)
                        && Math.abs(time - lastTime) >= 0.05;
                if (live) resume.progress(now, progressing && !paused && !buffering);
                if (progressing) {
                    started = true;
                    lastProgressAt = now;
                    if (!live && !Double.isFinite(duration)) {
                        duration = connection.command("get_property", "duration").optDouble("data", Double.NaN);
                    }
                    if (needsSeek) {
                        connection.command("seek", resume.seconds, "absolute");
                        needsSeek = false;
                    } else if (!live) {
                        resume.seconds = time;
                    }
                    if (recovering && !paused && !buffering) {
                        showStatus(I18n.tr("mpvPlaybackRestored"));
                        recovering = false;
                    }
                }
                if (paused || phase == Phase.PAUSED) lastProgressAt = now;
                boolean liveRepeat = live && controls.isRepeating();
                if ((!live || liveRepeat) && now - lastProgressAt >= RecoveryState.timeout(liveRepeat, started)) {
                    return liveRepeat ? MonitorResult.RECONNECT : MonitorResult.FAILED;
                }
                lastTime = time;
                publish(paused ? Phase.PAUSED : buffering || now - lastProgressAt >= BUFFER_NOTICE ? Phase.BUFFERING
                        : progressing || phase == Phase.PLAYING ? Phase.PLAYING
                        : Phase.STARTING, muted);
                return null;
            }

            private void publish(Phase next, boolean muted) throws InterruptedException {
                if (phase == next && this.muted == muted) return;
                phase = next;
                this.muted = muted;
                Status status = new Status(next, 0, muted);
                onStatus.accept(status);
                if (next == Phase.BUFFERING) showStatus(status.text());
            }
        }

        private void showStatus(String text) throws InterruptedException {
            if (connection == null || connection.isClosed()) return;
            try {
                connection.command("raw", "show-text", literalOsdText(text), 2500);
            } catch (IOException _) {
                // A status message must not interfere with recovery.
            }
        }

        private static void requireSuccess(JSONObject reply) throws IOException {
            if (!SUCCESS.equals(reply.optString("error"))) throw new IOException("MPV rejected a playback command");
        }

        private void disconnect() {
            if (connection == null) return;
            try {
                connection.close();
            } catch (IOException _) {
                // The child process may already have closed the connection.
            }
            connection = null;
            guideOverlay = new MpvGuideOverlay();
        }

        private void close(boolean terminateProcess) {
            disconnect();
            if (terminateProcess && process != null) process.destroyForcibly();
        }

        private static void deleteSocket(Path directory) {
            if (directory == null) return;
            try {
                Files.deleteIfExists(directory.resolve("ipc"));
                Files.deleteIfExists(directory);
            } catch (IOException _) {
                AppLog.addWarningLog(ExternalMpvPlayer.class, "Unable to remove the private MPV socket");
            }
        }
    }
}

package com.uiptv.player;

import org.json.JSONObject;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.ServerSocketChannel;
import java.nio.channels.SocketChannel;
import java.net.StandardProtocolFamily;
import java.net.UnixDomainSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assumptions.assumeFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ExternalMpvPlayerTest {
    @Test
    void onlyRepeatEnablesAutomaticRecovery() {
        assertTrue(ExternalMpvPlayer.shouldContinueRecovery(0, false));
        assertFalse(ExternalMpvPlayer.shouldContinueRecovery(1, false));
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

    @Test
    void startupAttachConnectsToExistingMpvWithoutReplacingItsMedia() throws Exception {
        assumeFalse(com.uiptv.util.SystemUtils.IS_OS_WINDOWS);
        Path socket = Files.createTempDirectory("mpv-attach-test").resolve("ipc");
        ServerSocketChannel server = ServerSocketChannel.open(StandardProtocolFamily.UNIX);
        server.bind(UnixDomainSocketAddress.of(socket));
        CountDownLatch attached = new CountDownLatch(1);
        AtomicReference<ExternalMpvPlayer.Controls> controls = new AtomicReference<>();
        AtomicReference<ExternalMpvPlayer.Status> initialStatus = new AtomicReference<>();
        ConcurrentLinkedQueue<String> requests = new ConcurrentLinkedQueue<>();
        Thread serverThread = Thread.ofVirtual().start(() -> serveFakeMpv(server, requests, new LinkedBlockingQueue<>(), new ConcurrentLinkedQueue<>()));
        ExternalMpvPlayer player = new ExternalMpvPlayer((_, _, _) ->
                MpvJsonConnection.connect(socket.toString(), false, 0));
        try {
            player.attachToExistingMpv((connectedControls, status) -> {
                controls.set(connectedControls);
                initialStatus.set(status);
                attached.countDown();
            }, _ -> {});

            assertTrue(attached.await(2, TimeUnit.SECONDS));
            assertNotNull(controls.get());
            assertEquals(new ExternalMpvPlayer.Status(ExternalMpvPlayer.Phase.PLAYING, 0, true),
                    initialStatus.get(), requests.toString());
            assertTrue(requests.contains("mpv-version"));
            assertTrue(requests.contains("mute"));
            assertFalse(requests.contains("loadfile"));
        } finally {
            player.shutdown();
            server.close();
            serverThread.join(1_000);
            Files.deleteIfExists(socket);
            Files.deleteIfExists(socket.getParent());
        }
    }

    @Test
    void liveRepeatCountsTheFreezeOnceAndResetsBackoffAfterStablePlayback() {
        var state = new ExternalMpvPlayer.RecoveryState();
        assertEquals(TimeUnit.SECONDS.toNanos(1), ExternalMpvPlayer.RecoveryState.timeout(true, true));
        assertEquals(TimeUnit.SECONDS.toNanos(15), ExternalMpvPlayer.RecoveryState.timeout(true, false));
        assertEquals(TimeUnit.SECONDS.toNanos(25), ExternalMpvPlayer.RecoveryState.timeout(false, true));
        state.attempt = 1;
        assertEquals(0, state.delayNanos(true));
        assertEquals(TimeUnit.SECONDS.toNanos(1), state.delayNanos(false));
        state.attempt = 3;
        assertEquals(TimeUnit.SECONDS.toNanos(5), state.delayNanos(true));
        state.progress(0, true);
        state.progress(TimeUnit.SECONDS.toNanos(59), false);
        state.progress(TimeUnit.SECONDS.toNanos(60), true);
        assertEquals(3, state.attempt);
        state.progress(TimeUnit.SECONDS.toNanos(120), true);
        assertEquals(0, state.attempt);
    }

    @Test
    void frozenLiveStreamAndManualReloadReplaceUrlsOnSameSocket() throws Exception {
        assumeFalse(com.uiptv.util.SystemUtils.IS_OS_WINDOWS);
        Path socket = Files.createTempDirectory("mpv-live").resolve("ipc");
        ServerSocketChannel server = ServerSocketChannel.open(StandardProtocolFamily.UNIX);
        server.bind(UnixDomainSocketAddress.of(socket));
        var loads = new LinkedBlockingQueue<String>();
        var requests = new ConcurrentLinkedQueue<String>();
        var ends = new ConcurrentLinkedQueue<String>();
        var stopped = new LinkedBlockingQueue<Boolean>();
        Thread thread = Thread.ofVirtual().start(() -> serveFakeMpv(server, requests, loads, ends));
        var player = new ExternalMpvPlayer((_, _, _) -> MpvJsonConnection.connect(socket.toString(), false, 0));
        var calls = new AtomicInteger();
        String url = "https://example.invalid/live/";
        try {
            var controls = player.play(socket.resolveSibling("mpv").toString(), url + "0", true,
                    () -> url + calls.incrementAndGet(), status -> {
                        if (status.phase() == ExternalMpvPlayer.Phase.STOPPED) stopped.add(true);
                    }, () -> {}, () -> {});
            controls.setRepeating(true);
            assertEquals(url + "0 replace", loads.poll(3, TimeUnit.SECONDS));
            assertEquals(url + "1 replace", loads.poll(6, TimeUnit.SECONDS));
            controls.refresh();
            assertEquals(url + "2 replace", loads.poll(2, TimeUnit.SECONDS));
            ends.add("error");
            assertEquals(url + "3 replace", loads.poll(3, TimeUnit.SECONDS));
            ends.add("stop");
            assertEquals(Boolean.TRUE, stopped.poll(2, TimeUnit.SECONDS));
            assertTrue(loads.isEmpty());
            controls.refresh();
            assertEquals(url + "4 replace", loads.poll(2, TimeUnit.SECONDS));
            controls.setRepeating(false);
            ends.add("error");
            assertEquals(Boolean.TRUE, stopped.poll(2, TimeUnit.SECONDS));
            assertEquals(4, calls.get(), "Repeat off must not request a token or URL");
            assertTrue(loads.isEmpty());
            controls.refresh();
            assertEquals(url + "5 replace", loads.poll(2, TimeUnit.SECONDS));
            assertFalse(requests.contains("stop"));
            assertFalse(requests.contains("quit"));
        } finally {
            player.shutdown();
            server.close();
            thread.join(1_000);
            Files.deleteIfExists(socket);
            Files.deleteIfExists(socket.getParent());
        }
    }

    @Test
    void switchingChannelDoesNotWaitForUninterruptibleProviderRefresh() throws Exception {
        assumeFalse(com.uiptv.util.SystemUtils.IS_OS_WINDOWS);
        Path socket = Files.createTempDirectory("mpv-switch").resolve("ipc");
        var server = ServerSocketChannel.open(StandardProtocolFamily.UNIX);
        server.bind(UnixDomainSocketAddress.of(socket));
        var loads = new LinkedBlockingQueue<String>();
        var entered = new CountDownLatch(1);
        var release = new java.util.concurrent.CompletableFuture<String>();
        Thread thread = Thread.ofVirtual().start(() ->
                serveFakeMpv(server, new ConcurrentLinkedQueue<>(), loads, new ConcurrentLinkedQueue<>()));
        var player = new ExternalMpvPlayer((_, _, _) -> MpvJsonConnection.connect(socket.toString(), false, 0));
        String command = socket.resolveSibling("mpv").toString();
        String url = "https://example.invalid/live/";
        try {
            var controls = player.play(command, url + "old", true, () -> {
                entered.countDown();
                return release.join();
            }, _ -> {}, () -> {}, () -> {});
            assertEquals(url + "old replace", loads.poll(3, TimeUnit.SECONDS));
            controls.refresh();
            assertTrue(entered.await(3, TimeUnit.SECONDS));
            player.play(command, url + "new", true, () -> url + "new", _ -> {}, () -> {}, () -> {});
            assertEquals(url + "new replace", loads.poll(3, TimeUnit.SECONDS));
            release.complete(url + "late");
            assertTrue(loads.isEmpty());
        } finally {
            release.complete(url + "late");
            player.shutdown();
            server.close();
            thread.join(1_000);
            Files.deleteIfExists(socket);
            Files.deleteIfExists(socket.getParent());
        }
    }

    private static void serveFakeMpv(ServerSocketChannel server, ConcurrentLinkedQueue<String> requests,
                                     LinkedBlockingQueue<String> loads, ConcurrentLinkedQueue<String> ends) {
        int entry = 0;
        int ticks = 0;
        try (SocketChannel client = server.accept()) {
            ByteBuffer buffer = ByteBuffer.allocate(1024);
            ByteArrayOutputStream line = new ByteArrayOutputStream();
            while (client.read(buffer) >= 0) {
                buffer.flip();
                while (buffer.hasRemaining()) {
                    byte next = buffer.get();
                    if (next == '\n') {
                        JSONObject request = new JSONObject(line.toString(StandardCharsets.UTF_8));
                        line.reset();
                        var command = request.getJSONArray("command");
                        String name = command.getString(0);
                        String property = "get_property".equals(name) ? command.getString(1) : name;
                        requests.add(property);
                        String events = "";
                        if ("loadfile".equals(name)) {
                            events = new JSONObject().put("event", "start-file").put("playlist_entry_id", ++entry) + "\n";
                            loads.add(command.getString(1) + " " + command.getString(2));
                            ticks = 0;
                        }
                        String end = "time-pos".equals(property) ? ends.poll() : null;
                        if (end != null) {
                            events = new JSONObject().put("event", "end-file").put("playlist_entry_id", entry)
                                    .put("reason", end) + "\n";
                        }
                        Object data = switch (property) {
                            case "time-pos" -> Math.min(++ticks, 2);
                            case "mpv-version" -> "mpv 0.40";
                            case "mute" -> true;
                            default -> false;
                        };
                        JSONObject response = new JSONObject()
                                .put("request_id", request.getInt("request_id"))
                                .put("error", "success")
                                .put("data", data);
                        ByteBuffer responseBytes = ByteBuffer.wrap(
                                (events + response + "\n").getBytes(StandardCharsets.UTF_8));
                        while (responseBytes.hasRemaining()) client.write(responseBytes);
                    } else {
                        line.write(next);
                    }
                }
                buffer.clear();
            }
        } catch (IOException _) {
            // The test closes the fake MPV socket after detaching the client.
        }
    }
}

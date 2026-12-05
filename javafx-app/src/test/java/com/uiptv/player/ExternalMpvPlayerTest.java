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
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assumptions.assumeFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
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
        Thread serverThread = Thread.ofVirtual().start(() -> serveFakeMpv(server, requests));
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

    private static void serveFakeMpv(ServerSocketChannel server, ConcurrentLinkedQueue<String> requests) {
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
                        Object data = switch (property) {
                            case "mpv-version" -> "mpv 0.40";
                            case "mute" -> true;
                            default -> false;
                        };
                        JSONObject response = new JSONObject()
                                .put("request_id", request.getInt("request_id"))
                                .put("error", "success")
                                .put("data", data);
                        ByteBuffer responseBytes = ByteBuffer.wrap(
                                (response + "\n").getBytes(StandardCharsets.UTF_8));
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

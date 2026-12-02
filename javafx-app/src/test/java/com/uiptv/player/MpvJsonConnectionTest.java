package com.uiptv.player;

import org.json.JSONObject;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledOnOs;
import org.junit.jupiter.api.condition.OS;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.IOException;
import java.net.StandardProtocolFamily;
import java.net.UnixDomainSocketAddress;
import java.nio.channels.Channels;
import java.nio.channels.ServerSocketChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

@EnabledOnOs({OS.MAC, OS.LINUX})
class MpvJsonConnectionTest {
    @Test
    void replacesUrlsOnTheSameConnectionAndSeparatesEventsFromReplies() throws Exception {
        Path directory = Files.createTempDirectory(Path.of("/tmp"), "uiptv-ipc-test-");
        Path socket = directory.resolve("ipc");
        String initialUrl = "https://provider.test/live/one?token=old";
        String freshUrl = "https://provider.test/live/two?token=fresh&other=1";
        try (ServerSocketChannel listener = ServerSocketChannel.open(StandardProtocolFamily.UNIX)) {
            listener.bind(UnixDomainSocketAddress.of(socket));
            FutureTask<Void> peer = new FutureTask<>(() -> {
                try (var channel = listener.accept()) {
                    var reader = new BufferedReader(Channels.newReader(channel, StandardCharsets.UTF_8));
                    var writer = new BufferedWriter(Channels.newWriter(channel, StandardCharsets.UTF_8));
                    assertLoadCommand(reader, writer, initialUrl);
                    writer.write("{\"event\":\"start-file\",\"playlist_entry_id\":2}\n");
                    writer.write("{\"event\":\"end-file\",\"reason\":\"error\",\"playlist_entry_id\":2}\n");
                    writer.write("{\"event\":\"end-file\",\"reason\":\"stop\",\"playlist_entry_id\":1}\n");
                    writer.flush();
                    assertLoadCommand(reader, writer, freshUrl,
                            new JSONObject().put("event", "shutdown").toString());
                }
                return null;
            });
            Thread.ofVirtual().start(peer);
            try (MpvJsonConnection connection = MpvJsonConnection.connect(socket.toString(), false, 0)) {
                assertEquals("success", connection.command("loadfile", initialUrl, "replace").getString("error"));
                assertEquals("success", connection.command("loadfile", freshUrl, "replace").getString("error"));
                assertEquals("error", connection.takeEndReason());
                connection.drainAvailable();
                assertTrue(connection.shutdownReceived());
            }
            peer.get(5, TimeUnit.SECONDS);
        } finally {
            Files.deleteIfExists(socket);
            Files.deleteIfExists(directory);
        }
    }

    private void assertLoadCommand(BufferedReader reader, BufferedWriter writer, String expectedUrl) throws IOException {
        assertLoadCommand(reader, writer, expectedUrl, null);
    }

    private void assertLoadCommand(BufferedReader reader, BufferedWriter writer, String expectedUrl,
                                   String notification) throws IOException {
        var request = new JSONObject(reader.readLine());
        var command = request.getJSONArray("command");
        assertEquals("loadfile", command.getString(0));
        assertEquals(expectedUrl, command.getString(1));
        assertEquals("replace", command.getString(2));
        writer.write(new JSONObject().put("request_id", request.getInt("request_id")).put("error", "success") + "\n");
        if (notification != null) writer.write(notification + "\n");
        writer.flush();
    }
}

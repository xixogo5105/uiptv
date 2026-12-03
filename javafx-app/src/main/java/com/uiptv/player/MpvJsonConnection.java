package com.uiptv.player;

import com.sun.jna.Native;
import com.sun.jna.Pointer;
import com.sun.jna.WString;
import com.sun.jna.ptr.IntByReference;
import com.sun.jna.win32.StdCallLibrary;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.StandardProtocolFamily;
import java.net.UnixDomainSocketAddress;
import java.nio.ByteBuffer;
import java.nio.channels.SocketChannel;
import java.nio.charset.StandardCharsets;
import java.time.Duration;

final class MpvJsonConnection implements AutoCloseable {
    private static final long COMMAND_TIMEOUT = Duration.ofSeconds(3).toNanos();
    private final Transport transport;
    private final ByteArrayOutputStream line = new ByteArrayOutputStream();
    private final ByteBuffer input = ByteBuffer.allocate(4096).flip();
    private int requestId;
    private String endReason;
    private long currentEntry;
    private boolean startedFile;
    private boolean shutdownReceived;
    private boolean closed;

    private MpvJsonConnection(Transport transport) {
        this.transport = transport;
    }

    static MpvJsonConnection connect(String endpoint, boolean windows, long processId) throws IOException {
        return new MpvJsonConnection(windows ? new NamedPipe(endpoint, processId) : new UnixSocket(endpoint));
    }

    JSONObject command(Object... arguments) throws IOException, InterruptedException {
        int id = ++requestId;
        byte[] bytes = (new JSONObject().put("command", new JSONArray(arguments))
                .put("request_id", id) + "\n").getBytes(StandardCharsets.UTF_8);
        long deadline = System.nanoTime() + COMMAND_TIMEOUT;
        try {
            transport.write(ByteBuffer.wrap(bytes), deadline);
        } catch (InterruptedException error) {
            // Discard the connection if a cancellation interrupted a JSON line mid-write.
            try {
                close();
            } catch (IOException ignored) {
                error.addSuppressed(ignored);
            }
            throw error;
        }
        while (System.nanoTime() < deadline) {
            if (!input.hasRemaining()) {
                input.clear();
                int count = transport.read(input);
                input.flip();
                if (count < 0) throw new IOException("MPV closed its IPC connection");
                if (count == 0) {
                    Thread.sleep(10);
                    continue;
                }
            }
            while (input.hasRemaining()) {
                byte next = input.get();
                if (next != '\n') {
                    if (line.size() >= 65_536) throw new IOException("MPV IPC response is too large");
                    line.write(next);
                    continue;
                }
                String message = line.toString(StandardCharsets.UTF_8);
                line.reset();
                try {
                    JSONObject reply = new JSONObject(message);
                    if (reply.optInt("request_id") == id) {
                        return reply;
                    }
                    recordPlaybackEvent(reply);
                } catch (JSONException _) {
                    // Ignore malformed unsolicited notifications.
                }
            }
        }
        throw new IOException("MPV IPC command timed out");
    }

    /** Reads notifications already queued by MPV without waiting for a command reply. */
    void drainAvailable() throws IOException {
        while (true) {
            if (!input.hasRemaining()) {
                input.clear();
                int count = transport.read(input);
                input.flip();
                if (count <= 0) return;
            }
            while (input.hasRemaining()) {
                byte next = input.get();
                if (next != '\n') {
                    if (line.size() >= 65_536) throw new IOException("MPV IPC response is too large");
                    line.write(next);
                    continue;
                }
                String message = line.toString(StandardCharsets.UTF_8);
                line.reset();
                try {
                    recordPlaybackEvent(new JSONObject(message));
                } catch (JSONException _) {
                    // Ignore malformed unsolicited notifications.
                }
            }
        }
    }

    void expectNewFile() {
        startedFile = false;
        endReason = null;
    }

    private void recordPlaybackEvent(JSONObject event) {
        switch (event.optString("event")) {
            case "start-file" -> {
                currentEntry = event.optLong("playlist_entry_id");
                startedFile = true;
                endReason = null;
            }
            case "end-file" -> {
                if (startedFile && currentEntry == event.optLong("playlist_entry_id")) {
                    endReason = event.optString("reason");
                }
            }
            case "shutdown" -> shutdownReceived = true;
            default -> { }
        }
    }

    String takeEndReason() {
        String result = endReason;
        endReason = null;
        return result;
    }

    boolean isClosed() {
        return closed;
    }

    boolean shutdownReceived() {
        return shutdownReceived;
    }

    @Override
    public void close() throws IOException {
        if (!closed) {
            closed = true;
            transport.close();
        }
    }

    private interface Transport extends AutoCloseable {
        int read(ByteBuffer target) throws IOException;
        void write(ByteBuffer source, long deadline) throws IOException, InterruptedException;
        @Override void close() throws IOException;
    }

    private static final class UnixSocket implements Transport {
        private final SocketChannel channel;

        private UnixSocket(String path) throws IOException {
            channel = SocketChannel.open(StandardProtocolFamily.UNIX);
            try {
                channel.connect(UnixDomainSocketAddress.of(path));
                channel.configureBlocking(false);
            } catch (IOException | RuntimeException error) {
                channel.close();
                throw error;
            }
        }

        @Override public int read(ByteBuffer target) throws IOException {
            return channel.read(target);
        }

        @Override public void write(ByteBuffer source, long deadline) throws IOException, InterruptedException {
            while (source.hasRemaining()) {
                if (System.nanoTime() >= deadline) throw new IOException("MPV IPC write timed out");
                if (channel.write(source) == 0) Thread.sleep(10);
            }
        }

        @Override public void close() throws IOException {
            channel.close();
        }
    }

    public interface Kernel32 extends StdCallLibrary {
        Pointer CreateFileW(WString path, int access, int share, Pointer security,
                            int creation, int flags, Pointer template);
        boolean PeekNamedPipe(Pointer pipe, Pointer buffer, int size, Pointer read,
                              IntByReference available, Pointer remaining);
        boolean ReadFile(Pointer pipe, byte[] buffer, int length, IntByReference read, Pointer overlapped);
        boolean WriteFile(Pointer pipe, byte[] buffer, int length, IntByReference written, Pointer overlapped);
        boolean SetNamedPipeHandleState(Pointer pipe, IntByReference mode, Pointer maxCollection, Pointer timeout);
        boolean GetNamedPipeServerProcessId(Pointer pipe, IntByReference processId);
        boolean CloseHandle(Pointer handle);
    }

    private static final class NamedPipe implements Transport {
        private static final Kernel32 KERNEL = Native.load("kernel32", Kernel32.class);
        private static final int READ_WRITE = 0xC0000000;
        private static final int OPEN_EXISTING = 3;
        private static final int PIPE_NOWAIT = 1;
        private final Pointer pipe;

        private NamedPipe(String path, long processId) throws IOException {
            pipe = KERNEL.CreateFileW(new WString(path), READ_WRITE, 0, null, OPEN_EXISTING, 0, null);
            if (pipe == null || Pointer.nativeValue(pipe) == -1L) {
                throw new IOException("MPV named pipe is unavailable");
            }
            IntByReference serverPid = new IntByReference();
            if (!KERNEL.GetNamedPipeServerProcessId(pipe, serverPid)
                    || (processId != 0 && Integer.toUnsignedLong(serverPid.getValue()) != processId)
                    || !KERNEL.SetNamedPipeHandleState(pipe, new IntByReference(PIPE_NOWAIT), null, null)) {
                KERNEL.CloseHandle(pipe);
                throw new IOException("Cannot establish a nonblocking connection to the MPV process");
            }
        }

        @Override public int read(ByteBuffer target) throws IOException {
            IntByReference available = new IntByReference();
            if (!KERNEL.PeekNamedPipe(pipe, null, 0, null, available, null)) {
                throw new IOException("MPV named pipe disconnected");
            }
            int count = Math.min(target.remaining(), available.getValue());
            if (count == 0) return 0;
            byte[] buffer = new byte[count];
            IntByReference read = new IntByReference();
            if (!KERNEL.ReadFile(pipe, buffer, count, read, null)) {
                throw new IOException("Cannot read from MPV named pipe");
            }
            target.put(buffer, 0, read.getValue());
            return read.getValue();
        }

        @Override public void write(ByteBuffer source, long deadline) throws IOException, InterruptedException {
            while (source.hasRemaining()) {
                if (System.nanoTime() >= deadline) throw new IOException("MPV IPC write timed out");
                byte[] buffer = new byte[Math.min(source.remaining(), 4096)];
                source.get(source.position(), buffer, 0, buffer.length);
                IntByReference written = new IntByReference();
                if (!KERNEL.WriteFile(pipe, buffer, buffer.length, written, null)) {
                    throw new IOException("Cannot write to MPV named pipe");
                }
                int count = written.getValue();
                source.position(source.position() + count);
                if (count == 0) Thread.sleep(10);
            }
        }

        @Override public void close() {
            KERNEL.CloseHandle(pipe);
        }
    }
}

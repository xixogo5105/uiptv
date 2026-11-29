package com.uiptv.server;

import com.uiptv.util.Platform;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.mockito.MockedStatic;

import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.Mockito.mockStatic;

class HttpCssServerTest {
    @TempDir
    Path temporaryDirectory;

    @Test
    void servesWoff2AsBinaryFontInsteadOfCssText() throws Exception {
        Path fontFile = temporaryDirectory.resolve("css/vendor/fonts/bootstrap-icons.woff2");
        Files.createDirectories(fontFile.getParent());
        byte[] fontBytes = new byte[]{0x77, 0x4f, 0x46, 0x32, 0, 1, 2, 3};
        Files.write(fontFile, fontBytes);

        try (MockedStatic<Platform> platform = mockStatic(Platform.class)) {
            platform.when(Platform::getWebServerRootPath).thenReturn(temporaryDirectory.toString());
            TestHttpExchange exchange = new TestHttpExchange("/css/vendor/fonts/bootstrap-icons.woff2", "GET");

            new HttpCssServer().handle(exchange);

            assertEquals(200, exchange.getResponseCode());
            assertEquals("font/woff2", exchange.getResponseHeaders().getFirst("Content-Type"));
            assertArrayEquals(fontBytes, exchange.getResponseBodyBytes());
        }
    }
}

package com.uiptv.server;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import com.uiptv.util.StringUtils;

import java.io.IOException;
import java.nio.file.Path;

import static com.uiptv.util.ServerUtils.generateCssResponse;
import static com.uiptv.util.ServerUtils.writeFileResponse;

public class HttpCssServer implements HttpHandler {
    private static final String FONT_WOFF2_CONTENT_TYPE = "font/woff2";
    private static final String FONT_WOFF_CONTENT_TYPE = "font/woff";

    @Override
    public void handle(HttpExchange ex) throws IOException {
        if (!"GET".equalsIgnoreCase(ex.getRequestMethod())) {
            ex.getResponseHeaders().set("Allow", "GET");
            ex.sendResponseHeaders(405, -1);
            return;
        }
        try {
            Path filePath = StaticWebFileResolver.resolve(ex);
            String fontContentType = fontContentTypeFor(filePath.getFileName().toString());
            if (fontContentType != null) {
                ex.getResponseHeaders().set("Cache-Control", "public, max-age=86400");
                writeFileResponse(ex, 200, filePath, fontContentType);
                return;
            }
            generateCssResponse(ex, StringUtils.EMPTY + StaticWebFileResolver.readUtf8(filePath), filePath.getFileName().toString());
        } catch (IOException _) {
            ex.sendResponseHeaders(404, -1);
        }
    }

    static String fontContentTypeFor(String fileName) {
        if (fileName == null) return null;
        String normalized = fileName.toLowerCase(java.util.Locale.ROOT);
        if (normalized.endsWith(".woff2")) return FONT_WOFF2_CONTENT_TYPE;
        if (normalized.endsWith(".woff")) return FONT_WOFF_CONTENT_TYPE;
        return null;
    }
}

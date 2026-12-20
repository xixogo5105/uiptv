package com.uiptv.server;

import org.junit.jupiter.api.Test;

import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.regex.Pattern;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class WebVendorAssetsTest {
    @Test
    void videoJsStaticAndLazyImportsArePackaged() throws Exception {
        Path root = resourcePath("/web/javascript/vendor/videojs/video.js").getParent();
        var imports = Pattern.compile("(?:from|import\\s*\\(?)\\s*[\"'`](\\.\\.?/[^\"'`]+)[\"'`]");
        try (var files = Files.walk(root)) {
            for (Path file : files.filter(path -> path.toString().endsWith(".js")).toList()) {
                var matches = imports.matcher(Files.readString(file));
                while (matches.find()) {
                    Path dependency = file.resolveSibling(matches.group(1)).normalize();
                    assertTrue(dependency.startsWith(root) && Files.isRegularFile(dependency),
                            file.getFileName() + " imports missing module " + dependency);
                }
            }
        }
    }

    @Test
    void webRuntimeHasNoThirdPartyCdnReferences() throws Exception {
        Path index = resourcePath("/web/index.html");
        Path webRoot = index.getParent();
        try (var files = Files.walk(webRoot)) {
            List<Path> runtimeFiles = files
                    .filter(Files::isRegularFile)
                    .filter(path -> !path.startsWith(webRoot.resolve("vendor/licenses")))
                    .filter(path -> path.toString().endsWith(".html") || path.toString().endsWith(".js")
                            || path.toString().endsWith(".mjs") || path.toString().endsWith(".css"))
                    .toList();
            for (Path runtimeFile : runtimeFiles) {
                String content = Files.readString(runtimeFile);
                assertFalse(content.contains("cdn.jsdelivr.net"), runtimeFile.toString());
                assertFalse(content.contains("unpkg.com"), runtimeFile.toString());
            }
        }
    }

    @Test
    void packagedWebResourcesContainTheLocalPlayerDependenciesAndLicenses() throws Exception {
        for (String resource : List.of(
                "/web/javascript/vendor/vue.global.prod.js",
                "/web/javascript/vendor/shaka-player.compiled.js",
                "/web/javascript/vendor/mpegts.min.js",
                "/web/javascript/vendor/mediabunny.min.mjs",
                "/web/javascript/vendor/mediabunny-ac3.min.mjs",
                "/web/javascript/vendor/videojs/video.js",
                "/web/javascript/vendor/videojs/media/hlsjs-video.js",
                "/web/javascript/vendor/videojs/media/dash-video.js",
                "/web/css/vendor/bootstrap-icons.min.css",
                "/web/css/vendor/videojs-global.css",
                "/web/css/vendor/fonts/bootstrap-icons.woff2",
                "/web/vendor/licenses/vue-3.5.44-LICENSE.txt",
                "/web/vendor/licenses/shaka-player-5.2.14-LICENSE.txt",
                "/web/vendor/licenses/mpegts.js-1.8.2-LICENSE.txt",
                "/web/vendor/licenses/mediabunny-1.62.1-LICENSE.txt",
                "/web/vendor/licenses/mediabunny-ac3-1.62.1-LICENSE.txt",
                "/web/vendor/licenses/bootstrap-icons-1.13.2-LICENSE.txt",
                "/web/vendor/licenses/videojs-cdn-10.1.0-LICENSE.txt",
                "/web/vendor/licenses/dashjs-embedded-LICENSE.txt"
        )) {
            assertTrue(resourcePath(resource).toFile().length() > 0L, resource);
        }
        assertTrue(Files.exists(resourcePath("/web/vendor/THIRD_PARTY_NOTICES.md")));
    }

    @Test
    void bootstrapIconStylesheetResolvesFontsWithinTheServedCssPath() throws Exception {
        String css = Files.readString(resourcePath("/web/css/vendor/bootstrap-icons.min.css"));

        assertTrue(css.contains("fonts/bootstrap-icons.woff2"));
        assertTrue(css.contains("fonts/bootstrap-icons.woff"));
        assertEquals("font/woff2", HttpCssServer.fontContentTypeFor("bootstrap-icons.woff2"));
        assertEquals("font/woff", HttpCssServer.fontContentTypeFor("bootstrap-icons.woff"));
    }

    private static Path resourcePath(String name) throws Exception {
        var resource = WebVendorAssetsTest.class.getResource(name);
        assertNotNull(resource, "Missing packaged web resource " + name);
        URI uri = resource.toURI();
        return Path.of(uri);
    }
}

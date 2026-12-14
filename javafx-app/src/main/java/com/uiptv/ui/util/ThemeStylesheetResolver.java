package com.uiptv.ui.util;

import com.uiptv.model.ThemeAccent;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public final class ThemeStylesheetResolver {
    private static final double DEFAULT_FONT_SIZE_PX = 13.0;
    private static final String DEFAULT_ACCENT_COLOR = "#0088ff";
    private static final Hsl DEFAULT_ACCENT = hslFromHex(DEFAULT_ACCENT_COLOR);
    // Existing CSS tint values were authored from this blue. Keep it as the source
    // palette reference so every tint shifts consistently to the selected accent.
    private static final Hsl SOURCE_PALETTE_ACCENT = hslFromHex("#0d6efd");
    private static final Pattern HEX_COLOUR = Pattern.compile("#[0-9a-fA-F]{6}");
    private static final Pattern RGB_COLOUR = Pattern.compile(
            "rgba?\\(\\s*(\\d{1,3})\\s*,\\s*(\\d{1,3})\\s*,\\s*(\\d{1,3})(\\s*,\\s*[0-9.]+%?)?\\s*\\)",
            Pattern.CASE_INSENSITIVE
    );
    private static final String LIGHT_THEME_RESOURCE = "/application.css";
    private static final String DARK_THEME_RESOURCE = "/dark-application.css";

    private ThemeStylesheetResolver() {
    }

    public static String resolveStylesheetUrl(Class<?> resourceAnchor, boolean darkTheme) {
        String resourcePath = getDefaultResourcePath(darkTheme);
        java.net.URL themeUrl = resourceAnchor.getResource(resourcePath);
        return themeUrl != null ? themeUrl.toExternalForm() : resourcePath;
    }

    public static String resolveStylesheetUrl(Class<?> resourceAnchor, boolean darkTheme, int zoomPercent) {
        return resolveStylesheetUrl(resourceAnchor, darkTheme, zoomPercent, ThemeAccent.BLUE);
    }

    public static String resolveStylesheetUrl(Class<?> resourceAnchor, boolean darkTheme, int zoomPercent,
                                              ThemeAccent accent) {
        String css = readDefaultStylesheetContentUnchecked(resourceAnchor, darkTheme);
        StringBuilder themed = new StringBuilder(applyAccentHue(css, accent, darkTheme));
        // Append after recolouring so each Settings swatch keeps its own hue.
        for (ThemeAccent option : ThemeAccent.values()) {
            themed.append("\n.theme-swatch-").append(option.persistedValue())
                    .append(" { -fx-fill: ").append(accentHex(option, darkTheme)).append("; }");
        }
        return toDataUrl(themed + "\n" + buildZoomOverrideCss(zoomPercent));
    }

    public static String getDefaultResourcePath(boolean darkTheme) {
        return darkTheme ? DARK_THEME_RESOURCE : LIGHT_THEME_RESOURCE;
    }

    public static String readDefaultStylesheetContent(Class<?> resourceAnchor, boolean darkTheme) throws IOException {
        String resourcePath = getDefaultResourcePath(darkTheme);
        try (InputStream inputStream = resourceAnchor.getResourceAsStream(resourcePath)) {
            if (inputStream == null) {
                throw new IOException("Missing theme resource: " + resourcePath);
            }
            return new String(inputStream.readAllBytes(), StandardCharsets.UTF_8);
        }
    }

    private static String readDefaultStylesheetContentUnchecked(Class<?> resourceAnchor, boolean darkTheme) {
        try {
            return readDefaultStylesheetContent(resourceAnchor, darkTheme);
        } catch (IOException e) {
            throw new IllegalStateException("Unable to resolve theme stylesheet", e);
        }
    }

    public static String buildZoomOverrideCss(int zoomPercent) {
        String fontSize = formatPx(DEFAULT_FONT_SIZE_PX * zoomPercent / 100.0);
        return ".root {\n"
                + "    -uiptv-base-font-size: " + fontSize + ";\n"
                + "    -fx-font-size: " + fontSize + ";\n"
                + "}";
    }

    public static String buildSceneRootStyle(int zoomPercent) {
        String fontSize = formatPx(DEFAULT_FONT_SIZE_PX * zoomPercent / 100.0);
        return "-uiptv-base-font-size: " + fontSize + "; -fx-font-size: " + fontSize + ";";
    }

    private static String formatPx(double value) {
        return String.format(Locale.ROOT, "%.3f", value);
    }

    private static String toDataUrl(String cssContent) {
        String encoded = Base64.getEncoder().encodeToString(cssContent.getBytes(StandardCharsets.UTF_8));
        return "data:text/css;base64," + encoded;
    }

    static String applyAccentHue(String cssContent, ThemeAccent requestedAccent) {
        return applyAccentHue(cssContent, requestedAccent, true);
    }

    private static String accentHex(ThemeAccent selected, boolean darkTheme) {
        return darkTheme ? selected.colorHex() : switch (selected) {
            case BLUE -> "#0066cc";
            case GREEN -> "#14803c";
            case PURPLE -> "#8e35b5";
            case PINK -> "#c2185b";
            case RED -> "#c62828";
            case ORANGE -> "#b45309";
            case YELLOW -> "#8a6500";
            case GRAPHITE -> "#59595e";
        };
    }

    static String applyAccentHue(String cssContent, ThemeAccent requestedAccent, boolean darkTheme) {
        String accent = accentHex(requestedAccent == null ? ThemeAccent.BLUE : requestedAccent, darkTheme);
        Hsl target = hslFromHex(accent);
        double hueShift = target.hue() - SOURCE_PALETTE_ACCENT.hue();
        double saturationScale = target.saturation() / SOURCE_PALETTE_ACCENT.saturation();

        Matcher hexMatcher = HEX_COLOUR.matcher(cssContent);
        StringBuffer withHexColours = new StringBuffer();
        while (hexMatcher.find()) {
            String replacement = recolour(hexMatcher.group(), accent, hueShift, saturationScale);
            hexMatcher.appendReplacement(withHexColours, Matcher.quoteReplacement(replacement));
        }
        hexMatcher.appendTail(withHexColours);

        Matcher rgbMatcher = RGB_COLOUR.matcher(withHexColours.toString());
        StringBuffer result = new StringBuffer();
        while (rgbMatcher.find()) {
            String replacement = recolourRgbFunction(rgbMatcher, accent, hueShift, saturationScale);
            rgbMatcher.appendReplacement(result, Matcher.quoteReplacement(replacement));
        }
        rgbMatcher.appendTail(result);
        return result.toString();
    }

    private static String recolourRgbFunction(Matcher matcher, String accent, double hueShift,
                                               double saturationScale) {
        int red = Integer.parseInt(matcher.group(1));
        int green = Integer.parseInt(matcher.group(2));
        int blue = Integer.parseInt(matcher.group(3));
        if (matchesDefaultAccent(red, green, blue)) {
            int[] targetRgb = rgbFromHsl(hslFromHex(accent));
            String alpha = matcher.group(4);
            return "rgba(" + targetRgb[0] + ", " + targetRgb[1] + ", " + targetRgb[2]
                    + (alpha == null ? ", 1" : alpha) + ")";
        }
        Hsl hsl = hslFromRgb(red, green, blue);
        if (!isBlueHue(hsl)) {
            return matcher.group();
        }
        int[] rgb = rgbFromHsl(shifted(hsl, hueShift, saturationScale));
        String alpha = matcher.group(4);
        return "rgba(" + rgb[0] + ", " + rgb[1] + ", " + rgb[2]
                + (alpha == null ? ", 1" : alpha) + ")";
    }

    private static String recolour(String hexColour, String accent, double hueShift,
                                   double saturationScale) {
        if (DEFAULT_ACCENT_COLOR.equalsIgnoreCase(hexColour)) {
            return accent;
        }
        int red = Integer.parseInt(hexColour.substring(1, 3), 16);
        int green = Integer.parseInt(hexColour.substring(3, 5), 16);
        int blue = Integer.parseInt(hexColour.substring(5, 7), 16);
        Hsl hsl = hslFromRgb(red, green, blue);
        if (!isBlueHue(hsl)) {
            return hexColour;
        }
        int[] rgb = rgbFromHsl(shifted(hsl, hueShift, saturationScale));
        return String.format(Locale.ROOT, "#%02x%02x%02x", rgb[0], rgb[1], rgb[2]);
    }

    private static boolean matchesDefaultAccent(int red, int green, int blue) {
        int[] defaultRgb = rgbFromHsl(DEFAULT_ACCENT);
        return red == defaultRgb[0] && green == defaultRgb[1] && blue == defaultRgb[2];
    }

    private static boolean isBlueHue(Hsl hsl) {
        return hsl.saturation() >= 0.08 && hsl.hue() >= 180 && hsl.hue() <= 260;
    }

    private static Hsl shifted(Hsl source, double hueShift, double saturationScale) {
        return new Hsl((source.hue() + hueShift + 360) % 360,
                Math.clamp(source.saturation() * saturationScale, 0, 1),
                source.lightness());
    }

    private static Hsl hslFromHex(String hex) {
        return hslFromRgb(Integer.parseInt(hex.substring(1, 3), 16),
                Integer.parseInt(hex.substring(3, 5), 16),
                Integer.parseInt(hex.substring(5, 7), 16));
    }

    private static Hsl hslFromRgb(int red, int green, int blue) {
        double r = red / 255.0;
        double g = green / 255.0;
        double b = blue / 255.0;
        double max = Math.max(r, Math.max(g, b));
        double min = Math.min(r, Math.min(g, b));
        double delta = max - min;
        double lightness = (max + min) / 2;
        if (delta == 0) {
            return new Hsl(0, 0, lightness);
        }
        double saturation = delta / (1 - Math.abs(2 * lightness - 1));
        double hue;
        if (max == r) {
            hue = 60 * (((g - b) / delta) % 6);
        } else if (max == g) {
            hue = 60 * ((b - r) / delta + 2);
        } else {
            hue = 60 * ((r - g) / delta + 4);
        }
        return new Hsl((hue + 360) % 360, saturation, lightness);
    }

    private static int[] rgbFromHsl(Hsl hsl) {
        double chroma = (1 - Math.abs(2 * hsl.lightness() - 1)) * hsl.saturation();
        double huePart = hsl.hue() / 60;
        double x = chroma * (1 - Math.abs(huePart % 2 - 1));
        double r;
        double g;
        double b;
        if (huePart < 1) {
            r = chroma;
            g = x;
            b = 0;
        } else if (huePart < 2) {
            r = x;
            g = chroma;
            b = 0;
        } else if (huePart < 3) {
            r = 0;
            g = chroma;
            b = x;
        } else if (huePart < 4) {
            r = 0;
            g = x;
            b = chroma;
        } else if (huePart < 5) {
            r = x;
            g = 0;
            b = chroma;
        } else {
            r = chroma;
            g = 0;
            b = x;
        }
        double offset = hsl.lightness() - chroma / 2;
        return new int[]{channel(r + offset), channel(g + offset), channel(b + offset)};
    }

    private static int channel(double value) {
        return (int) Math.round(Math.clamp(value, 0, 1) * 255);
    }

    private record Hsl(double hue, double saturation, double lightness) {
    }
}
